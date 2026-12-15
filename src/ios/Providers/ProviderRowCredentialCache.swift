import Foundation
#if os(iOS)
import Combine

/// [T-ios-provider-row-keychain-in-body] Per-row credential display state, resolved
/// ONCE per (instance, authRevision) instead of on every SwiftUI body evaluation.
///
/// `isConfigured` and `credentialSummary` were each reading Keychain directly from
/// `body`. Every `SecItemCopyMatching` is a synchronous XPC round-trip to
/// `securityd`, so one body pass over N provider rows cost 2N blocking IPCs on the
/// MAIN THREAD — a real user log shows 110 `caller=isConfigured` +
/// 110 `caller=credentialSummary` reads in a single session (655 Keychain reads
/// overall). A crash report from that same session caught the main thread parked
/// inside `SecItemCopyMatching` under `InstanceRow.body`.
///
/// This is the same hazard `ProviderCredentialCache`
/// ([T-new-session-hang-credential-cache]) already exists for; the row simply
/// bypassed it. A separate cache is used rather than `hasAnyCredential` because
/// the row needs strictly more than a Bool — it renders the MASKED KEY, and its
/// OAuth notion of "authenticated" is per-provider-manager, not the router's
/// any-credential test. Reusing `hasAnyCredential` here would silently change
/// what the row displays.
///
/// Keying on `authRevision` (bumped by `notifyAuthChanged` on every credential
/// write/delete) makes invalidation exact: the UI still updates immediately after
/// the user adds or removes a key. The TTL is only a backstop for credential
/// changes that happen outside the app (Keychain iCloud sync).
final class ProviderRowCredentialCache: ObservableObject, @unchecked Sendable {
    static let shared = ProviderRowCredentialCache()

    struct Display: Equatable, Sendable {
        let isConfigured: Bool
        let summary: String
        /// [T-oauth-keep-credentials] OAuth credential kept but its refresh was
        /// rejected — row renders red until the user signs in again.
        var needsReauth = false
    }

    struct ProbeDescriptor: Sendable {
        let id: String
        let credentialType: ProviderCredential
        let providerType: ProviderType
        let allowsEmptyAPIKey: Bool
    }

    /// Bumped on `@MainActor` when async Keychain probes populate the cache so
    /// visible `InstanceRow`s refresh without ever blocking `body` on IPC.
    @MainActor @Published private(set) var cacheRevision: UInt = 0
    /// Bumped only by `invalidateAll()` (foreground / Keychain iCloud view-change)
    /// so an already-open `ProviderInstancesView` re-triggers async prewarm
    /// without looping when `cacheRevision` increments after probe completion.
    @MainActor @Published private(set) var invalidationGeneration: UInt = 0

    /// Generous backstop TTL (5 min); primary invalidation is exact via
    /// `authRevision` + `invalidateAll()` on foreground / Keychain view-change.
    private static let ttl: TimeInterval = 300

    private let lock = NSLock()
    private var entries: [String: (value: Display, revision: UInt, at: Date)] = [:]
    // A newer auth revision supersedes an outstanding probe. A foreground
    // invalidation may also repeat the same revision, so fence by generation.
    private var inFlight: [String: UInt] = [:]
    private var generation: UInt = 0

    private init() {}

    /// Drop everything. Called from the SAME places that clear
    /// `ProviderCredentialCache`, because those events (Keychain iCloud
    /// `view-change`, app foreground) change credentials WITHOUT bumping
    /// `authRevision` — so the revision key alone would not notice them.
    func invalidateAll() {
        lock.lock()
        entries.removeAll()
        generation &+= 1
        inFlight.removeAll()
        lock.unlock()
        Task { @MainActor [weak self] in
            self?.invalidationGeneration &+= 1
            self?.cacheRevision &+= 1
        }
    }

    /// Non-blocking O(1) lookup for SwiftUI `body` — never blocks the main
    /// thread on `SecItemCopyMatching`.
    func cachedValue(for instanceId: String, revision: UInt) -> Display? {
        let now = Date()
        lock.lock()
        defer { lock.unlock() }
        if let e = entries[instanceId], e.revision == revision,
           now.timeIntervalSince(e.at) < Self.ttl {
            return e.value
        }
        return nil
    }

    /// Prewarms any missing or stale provider rows off the main thread so
    /// pushing `ProviderInstancesView` pays zero main-thread Keychain XPC.
    @MainActor
    func prewarmAsync(instances: [ProviderInstance], revision: UInt) {
        let now = Date()
        var pending: [ProbeDescriptor] = []
        lock.lock()
        let batch = generation
        for inst in instances {
            if let e = entries[inst.id], e.revision == revision,
               now.timeIntervalSince(e.at) < Self.ttl {
                continue
            }
            if inFlight[inst.id] == revision { continue }
            inFlight[inst.id] = revision
            pending.append(ProbeDescriptor(
                id: inst.id,
                credentialType: inst.credentialType,
                providerType: inst.providerType,
                allowsEmptyAPIKey: inst.allowsEmptyAPIKey
            ))
        }
        lock.unlock()
        guard !pending.isEmpty else { return }

        Task.detached(priority: .userInitiated) { [weak self, pending] in
            guard let self else { return }
            var results: [(String, Display)] = []
            results.reserveCapacity(pending.count)
            for desc in pending {
                let display = await Self.probeDescriptor(desc)
                results.append((desc.id, display))
            }
            guard self.publish(results, revision: revision, batch: batch) else { return }
            await MainActor.run {
                self.cacheRevision &+= 1
            }
        }
    }

    private func publish(_ results: [(String, Display)], revision: UInt, batch: UInt) -> Bool {
        let stampedAt = Date()
        lock.lock()
        defer { lock.unlock() }
        guard batch == generation else { return false }
        var changed = false
        for (id, display) in results where inFlight[id] == revision {
            entries[id] = (display, revision, stampedAt)
            inFlight.removeValue(forKey: id)
            changed = true
        }
        return changed
    }

    private static func probeDescriptor(_ desc: ProbeDescriptor) async -> Display {
        switch desc.credentialType {
        case .apiKey:
            let key = ProviderKeychainHelper.loadAPIKey(instanceId: desc.id)
            if key == nil, desc.allowsEmptyAPIKey {
                let summary = await MainActor.run { AppLocalized("No key required") }
                return Display(isConfigured: true, summary: summary, needsReauth: false)
            }
            let summary: String
            if let key {
                summary = maskKey(key)
            } else {
                summary = await MainActor.run { AppLocalized("No API key") }
            }
            return Display(isConfigured: key != nil, summary: summary, needsReauth: false)
        case .oauth:
            let hasManualToken = ProviderKeychainHelper.loadOAuthString(instanceId: desc.id, account: "manual-oauth-token") != nil
            let authed: Bool
            if hasManualToken {
                authed = true
            } else {
                authed = await MainActor.run {
                    Self.probeOAuthAuthenticated(instanceId: desc.id, providerType: desc.providerType)
                }
            }
            let needsReauth = authed && ProviderKeychainHelper.oauthNeedsReauth(instanceId: desc.id)
            let configured = authed && !needsReauth
            let summary = await MainActor.run {
                needsReauth ? AppLocalized("Sign-in expired")
                    : authed ? AppLocalized("Authenticated")
                    : AppLocalized("Not authenticated")
            }
            return Display(isConfigured: configured, summary: summary, needsReauth: needsReauth)
        }
    }

    @MainActor
    private static func probeOAuthAuthenticated(instanceId: String, providerType: ProviderType) -> Bool {
        switch providerType {
        case .anthropic: return ClaudeOAuthManager.shared.isAuthenticated(instanceId: instanceId)
        case .gemini: return GeminiOAuthManager.shared.isAuthenticated(instanceId: instanceId)
        case .openAI: return CodexOAuthManager.shared.isAuthenticated(instanceId: instanceId)
        case .antigravity: return AntigravityOAuthManager.shared.isAuthenticated(instanceId: instanceId)
        case .openRouter: return OpenRouterOAuthManager.shared.isAuthenticated(instanceId: instanceId)
        case .openAIResponses: return false // API key only
        case .xAI: return XAIOAuthManager.shared.isAuthenticated(instanceId: instanceId)
        case .kimiCode: return KimiOAuthManager.shared.isAuthenticated(instanceId: instanceId)
        case .githubCopilot: return CopilotOAuthManager.shared.isAuthenticated(instanceId: instanceId)
        case .unsupported: return false // synced from newer build
        }
    }

    private static func maskKey(_ key: String) -> String {
        guard key.count > 8 else { return "****" }
        return String(key.prefix(6)) + "..." + String(key.suffix(4))
    }
}
#else

/// [T-ios-provider-row-keychain-in-body] Per-row credential display state, resolved
/// ONCE per (instance, authRevision) instead of on every SwiftUI body evaluation.
///
/// `isConfigured` and `credentialSummary` were each reading Keychain directly from
/// `body`. Every `SecItemCopyMatching` is a synchronous XPC round-trip to
/// `securityd`, so one body pass over N provider rows cost 2N blocking IPCs on the
/// MAIN THREAD — a real user log shows 110 `caller=isConfigured` +
/// 110 `caller=credentialSummary` reads in a single session (655 Keychain reads
/// overall). A crash report from that same session caught the main thread parked
/// inside `SecItemCopyMatching` under `InstanceRow.body`.
///
/// This is the same hazard `ProviderCredentialCache`
/// ([T-new-session-hang-credential-cache]) already exists for; the row simply
/// bypassed it. A separate cache is used rather than `hasAnyCredential` because
/// the row needs strictly more than a Bool — it renders the MASKED KEY, and its
/// OAuth notion of "authenticated" is per-provider-manager, not the router's
/// any-credential test. Reusing `hasAnyCredential` here would silently change
/// what the row displays.
///
/// Keying on `authRevision` (bumped by `notifyAuthChanged` on every credential
/// write/delete) makes invalidation exact: the UI still updates immediately after
/// the user adds or removes a key. The TTL is only a backstop for credential
/// changes that happen outside the app (Keychain iCloud sync).
final class ProviderRowCredentialCache: @unchecked Sendable {
    static let shared = ProviderRowCredentialCache()

    struct Display {
        let isConfigured: Bool
        let summary: String
        /// [T-oauth-keep-credentials] OAuth credential kept but its refresh was
        /// rejected — row renders red until the user signs in again.
        var needsReauth = false
    }

    /// Backstop only — `authRevision` is the primary invalidation signal.
    private static let ttl: TimeInterval = 15

    private let lock = NSLock()
    private var entries: [String: (value: Display, revision: UInt, at: Date)] = [:]

    private init() {}

    /// Drop everything. Called from the SAME places that clear
    /// `ProviderCredentialCache`, because those events (Keychain iCloud
    /// `view-change`, app foreground) change credentials WITHOUT bumping
    /// `authRevision` — so the revision key alone would not notice them.
    func invalidateAll() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }

    func value(for instanceId: String, revision: UInt, probe: () -> Display) -> Display {
        let now = Date()
        lock.lock()
        if let e = entries[instanceId], e.revision == revision,
           now.timeIntervalSince(e.at) < Self.ttl {
            lock.unlock()
            return e.value
        }
        lock.unlock()

        // Probe runs OUTSIDE the lock — it does Keychain XPC and must not
        // serialize concurrent probes for different instances.
        let fresh = probe()

        lock.lock()
        entries[instanceId] = (fresh, revision, now)
        lock.unlock()
        return fresh
    }
}
#endif
