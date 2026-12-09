import SwiftUI
import UniformTypeIdentifiers

/// Lists all configured provider instances grouped by provider type.
/// Replaces the old ProvidersView for the new multi-instance model.
struct ProviderInstancesView: View {
    @ObservedObject private var store = ProviderConfigStore.shared
    @ObservedObject private var credentialCache = ProviderRowCredentialCache.shared
    @State private var showAddProvider = false
    @State private var showImportFile = false
    @State private var importMessage: String?
    @State private var showImportResult = false
    @State private var forceSyncToast: String?
    @State private var editMode: EditMode = .inactive
    @AppStorage("cloudSync.v2.enabled") private var iCloudSyncEnabled: Bool = false
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    /// [T-provider-group-swipe-actions] Swipe-to-edit target. Value-driven so
    /// the swipe opens the SAME detail screen the row's NavigationLink does,
    /// rather than a second editor that could drift from it.
    @State private var editingInstanceId: String?
    /// Swipe-to-delete target. Deletion goes through the existing confirmation
    /// alert — a provider carries API keys and every model entry under it, so
    /// it must never be a one-swipe irreversible act.
    @State private var pendingDeleteInstance: ProviderInstance?
    @State private var shadowVoiceRows: [ProviderConfigStore.ShadowVoiceProvider] = []
    @State private var foldedShadowDuplicates: Bool = false

    var body: some View {
        let instancesByType = Dictionary(grouping: store.instances, by: \.providerType)
        let entryCounts = store.visibleEntryCountsByInstance()
        List {
            // [T-mimo-shadow-voice] EVERY instance appears under its providerType
            // section now (no voice-only exclusion) — a mixed vendor like MiMo
            // shows its text models here AND a shadow voice row below ("dual
            // visibility"). Pure-voice vendors (ElevenLabs etc.) still appear here
            // too; they just have no usable text models, which is expected.
            ForEach(ProviderType.allCases, id: \.self) { type in
                if let instancesOfType = instancesByType[type], !instancesOfType.isEmpty {
                    Section(type.displayName) {
                        ForEach(instancesOfType) { instance in
                            NavigationLink {
                                ProviderInstanceDetailView(instanceId: instance.id)
                            } label: {
                                InstanceRow(
                                    instance: instance,
                                    modelCount: entryCounts[instance.id] ?? 0
                                )
                            }
                            .nagramPreseedNavTitle(instance.label)
                            // [T-provider-group-swipe-actions] Swipe actions and
                            // `.onMove` coexist without extra work: UIKit routes a
                            // horizontal drag to the row's swipe actions and a
                            // vertical one to the reorder engine, and in edit mode
                            // the drag handles take over entirely. No custom
                            // gesture is introduced here precisely so that
                            // arbitration stays UIKit's.
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                // Destructive first = rightmost, the platform's
                                // position for Delete. `allowsFullSwipe: false`
                                // so a long swipe cannot delete a provider (and
                                // its keys) without the confirmation below.
                                Button(role: .destructive) {
                                    pendingDeleteInstance = instance
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    editingInstanceId = instance.id
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                .tint(Color(NagramOpticsThemeBridge.controlTintColor()))
                            }
                        }
                        .onMove { source, destination in
                            moveInstances(in: type, from: source, to: destination)
                        }
                    }
                }
            }
            // [T-mimo-shadow-voice] Voice Services = a read-only SHADOW view of any
            // instance that has audio-modality models, FOLDED by base URL so two
            // instances on the same host show one row (shares that instance's
            // credential/endpoint). Tapping opens the shadow detail (voice models
            // + a "disable this voice row" toggle).
            if !shadowVoiceRows.isEmpty {
                Section("Voice Services") {
                    if foldedShadowDuplicates {
                        // Non-destructive hint: same MiMo service configured twice.
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "info.circle")
                                .foregroundStyle(.secondary)
                            Text("A voice service is configured more than once. Voice is merged into a single row here; you can delete the extra provider above if you want.",
                                 comment: "Duplicate voice provider hint")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(shadowVoiceRows) { shadow in
                        NavigationLink {
                            ShadowVoiceProviderDetailView(instanceId: shadow.instanceId)
                        } label: {
                            ShadowVoiceRow(shadow: shadow)
                        }
                    }
                }
            }

            if store.instances.isEmpty {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "key.slash")
                            .font(.system(size: 32))
                            .foregroundStyle(.quaternary)
                        Text("No providers configured")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Add a provider to get started.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
            }
        }
        .environment(\.editMode, $editMode)
        .onChange(of: store.instances.isEmpty) { isEmpty in
            if isEmpty && editMode.isEditing {
                editMode = .inactive
            }
        }
        .navigationTitle("Providers")
        .navigationBarTitleDisplayMode(.inline)
        .nagramSettingsTrailingBar {
            // Follow Nagram / iOS 26 navigation bar rule: keep ONLY the `<` back
            // capsule on the leading edge and place Edit as an independent glass
            // text pill beside the trailing `+` circle.
            if !store.instances.isEmpty {
                Button {
                    withAnimation {
                        editMode = editMode.isEditing ? .inactive : .active
                    }
                } label: {
                    Text(editMode.isEditing ? "Done" : "Edit")
                        .modifier(LiquidGlassNavBarPillChrome())
                }
            }
            if #available(iOS 26.0, *) {
                Menu {
                    Button {
                        showAddProvider = true
                    } label: {
                        Label(AppLocalized("Add Provider"), systemImage: "plus")
                    }
                    Button {
                        showImportFile = true
                    } label: {
                        Label(AppLocalized("Import Provider"), systemImage: "square.and.arrow.down")
                    }
                    if #available(iOS 17.0, *), iCloudSyncEnabled {
                        Divider()
                        Button {
                            Task { await forceSyncProviders() }
                        } label: {
                            Label(AppLocalized("Force iCloud Sync"),
                                  systemImage: "arrow.triangle.2.circlepath.icloud")
                        }
                    }
                } label: {
                    Image(systemName: "plus")
                }
            } else if liquidGlassEnabled {
                Button {
                    let primary: [LiquidGlassMenuItem] = [
                        LiquidGlassMenuItem(title: AppLocalized("Add Provider"), systemImage: "plus") {
                            showAddProvider = true
                        },
                        LiquidGlassMenuItem(title: AppLocalized("Import Provider"), systemImage: "square.and.arrow.down") {
                            showImportFile = true
                        },
                    ]
                    var sections = [LiquidGlassMenuSection(items: primary)]
                    if #available(iOS 17.0, *), iCloudSyncEnabled {
                        sections.append(LiquidGlassMenuSection(items: [
                            LiquidGlassMenuItem(title: AppLocalized("Force iCloud Sync"), systemImage: "arrow.triangle.2.circlepath.icloud") {
                                Task { await forceSyncProviders() }
                            }
                        ]))
                    }
                    LiquidGlassPopoverMenu.present(sections: sections)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .medium))
                        .modifier(LiquidGlassNavBarIconChrome())
                }
            } else {
                Menu {
                    Button {
                        showAddProvider = true
                    } label: {
                        Label(AppLocalized("Add Provider"), systemImage: "plus")
                    }
                    Button {
                        showImportFile = true
                    } label: {
                        Label(AppLocalized("Import Provider"), systemImage: "square.and.arrow.down")
                    }
                    if #available(iOS 17.0, *), iCloudSyncEnabled {
                        Divider()
                        Button {
                            Task { await forceSyncProviders() }
                        } label: {
                            Label(AppLocalized("Force iCloud Sync"),
                                  systemImage: "arrow.triangle.2.circlepath.icloud")
                        }
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAddProvider) {
            NavigationStack {
                AddProviderView()
            }
        }
        .fileImporter(isPresented: $showImportFile, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                guard url.startAccessingSecurityScopedResource() else {
                    importMessage = AppLocalized("Cannot access the selected file.")
                    showImportResult = true
                    return
                }
                defer { url.stopAccessingSecurityScopedResource() }
                guard let data = try? Data(contentsOf: url),
                      let json = String(data: data, encoding: .utf8) else {
                    importMessage = AppLocalized("Failed to read file.")
                    showImportResult = true
                    return
                }
                if let label = store.importInstanceJSON(json) {
                    importMessage = AppLocalized("Imported provider \"\(label)\" successfully.")
                } else {
                    importMessage = AppLocalized("Invalid provider configuration file.")
                }
                showImportResult = true
            case .failure:
                break
            }
        }
        // [T-provider-group-swipe-actions] Swipe-Edit lands on the very screen
        // the row taps into, so there is one provider editor, not two.
        //
        // [T-swipe-edit-white-screen] The destination is built from the id
        // captured at push time, NOT re-read from `editingInstanceId` inside
        // the closure. The previous form guarded the destination with
        // `if let id = editingInstanceId, store.instances.contains(id)`, which
        // yielded NO content whenever that read came back empty during the
        // swipe's retraction — pushing an opaque blank screen the user was
        // stuck on. See SwipeEditDestination.swift for the full mechanism.
        //
        // The deleted-while-open case that guard was aiming at is handled by
        // ProviderInstanceDetailView itself, which is reached the same way by
        // the row tap and so must already tolerate a vanishing instance.
        .swipeEditDestination(item: $editingInstanceId) { id in
            ProviderInstanceDetailView(instanceId: id)
        }
        // Same wording and same call (`store.removeInstance`) as the Delete
        // button inside ProviderInstanceDetailView — the swipe is a shortcut to
        // the existing flow, not a second deletion path with its own semantics.
        .alert(
            AppLocalized("Delete Provider"),
            isPresented: Binding(
                get: { pendingDeleteInstance != nil },
                set: { if !$0 { pendingDeleteInstance = nil } }
            ),
            presenting: pendingDeleteInstance
        ) { instance in
            Button("Delete", role: .destructive) {
                store.removeInstance(instance.id)
                pendingDeleteInstance = nil
            }
            Button("Cancel", role: .cancel) { pendingDeleteInstance = nil }
        } message: { _ in
            Text("This will remove the provider and all its model entries. API keys will be deleted from the Keychain.")
        }
        .alert(AppLocalized("Import"), isPresented: $showImportResult) {
            Button("OK") {}
        } message: {
            if let msg = importMessage { Text(msg) }
        }
        .overlay(alignment: .top) {
            if let msg = forceSyncToast {
                Text(msg)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.accentColor, in: Capsule())
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3), value: forceSyncToast)
        .task(id: "\(store.authRevision)-\(store.instances.count)-\(store.modelEntries.count)-\(credentialCache.invalidationGeneration)") {
            ProviderRowCredentialCache.shared.prewarmAsync(
                instances: store.instances,
                revision: store.authRevision
            )
            let computedShadows = store.shadowVoiceProviders()
            shadowVoiceRows = computedShadows
            foldedShadowDuplicates = computedShadows.isEmpty ? false : store.hasFoldedShadowDuplicates()
        }
    }

    @available(iOS 17.0, *)
    private func forceSyncProviders() async {
        // [T-provider-forcesync-v3] markProvidersDirty now re-marks every v3
        // instance/entry/group/rule row (not just the v2 whole-file record that
        // v3 peers drop) and resets the pull-side full-history anchors.
        _ = await ForceSyncHelper.markProvidersDirty()
        await ForceSyncHelper.bidirectionalSync(recordTypes: [
            "ProviderConfig", "ProviderConfigV2",
            "ProviderInstanceV3", "ProviderModelEntryV3",
            "ProviderModelGroupV3", "ProviderThinkingRuleV3",
            "SubAgentV3",
        ])
        forceSyncToast = AppLocalized("Syncing providers via iCloud")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            forceSyncToast = nil
        }
    }

    // Section .onMove hands us section-relative indices. Map them back onto the
    // global store.instances order so the new order persists to disk and flows
    // through to SessionModelPicker.
    private func moveInstances(in type: ProviderType, from source: IndexSet, to destination: Int) {
        let all = store.instances
        // [T-ios-provider-reorder] The section's ForEach renders llmInstances
        // (voice-only providers filtered OUT into their own section), so the
        // section-relative indices from onMove address THAT list. The filter
        // here must match exactly — including voice-only instances of the same
        // providerType shifted every index and made drops land on the wrong
        // element (item jumps elsewhere / bounces back).
        // [T-mimo-shadow-voice] All instances of this type are section members
        // now (voice-only exclusion removed) — the section renders the full list.
        let isSectionMember: (ProviderInstance) -> Bool = {
            $0.providerType == type
        }
        let sectionIds = all.filter(isSectionMember).map(\.id)
        var reorderedSectionIds = sectionIds
        reorderedSectionIds.move(fromOffsets: source, toOffset: destination)

        // Rebuild global order: walk `all`, and whenever we hit a member of
        // this section, emit the next id from the reordered section list.
        var sectionIter = reorderedSectionIds.makeIterator()
        let newGlobalIds: [String] = all.map { inst in
            isSectionMember(inst) ? (sectionIter.next() ?? inst.id) : inst.id
        }
        store.reorderInstances(newGlobalIds)
    }
}

// MARK: - Instance Row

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
    private var inFlightIds: Set<String> = []

    private init() {}

    /// Drop everything. Called from the SAME places that clear
    /// `ProviderCredentialCache`, because those events (Keychain iCloud
    /// `view-change`, app foreground) change credentials WITHOUT bumping
    /// `authRevision` — so the revision key alone would not notice them.
    func invalidateAll() {
        lock.lock()
        entries.removeAll()
        inFlightIds.removeAll()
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
        for inst in instances {
            if let e = entries[inst.id], e.revision == revision,
               now.timeIntervalSince(e.at) < Self.ttl {
                continue
            }
            if inFlightIds.contains(inst.id) { continue }
            inFlightIds.insert(inst.id)
            pending.append(ProbeDescriptor(
                id: inst.id,
                credentialType: inst.credentialType,
                providerType: inst.providerType,
                allowsEmptyAPIKey: inst.allowsEmptyAPIKey
            ))
        }
        lock.unlock()
        guard !pending.isEmpty else { return }

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            var results: [(String, Display)] = []
            results.reserveCapacity(pending.count)
            for desc in pending {
                let display = await Self.probeDescriptor(desc)
                results.append((desc.id, display))
            }
            let stampedAt = Date()
            self.lock.lock()
            for (id, display) in results {
                self.entries[id] = (display, revision, stampedAt)
                self.inFlightIds.remove(id)
            }
            self.lock.unlock()
            await MainActor.run {
                self.cacheRevision &+= 1
            }
        }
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

private struct InstanceRow: View {
    let instance: ProviderInstance
    let modelCount: Int
    @ObservedObject private var store = ProviderConfigStore.shared
    @ObservedObject private var credentialCache = ProviderRowCredentialCache.shared

    /// Pure in-memory read — zero Keychain IPC on the main thread during push.
    /// Prewarmed asynchronously when Settings opens and on `ProviderInstancesView`
    /// `.task`; falls back to a neutral placeholder until the async probe lands.
    private var credentialDisplay: ProviderRowCredentialCache.Display {
        _ = credentialCache.cacheRevision
        if let cached = credentialCache.cachedValue(for: instance.id, revision: store.authRevision) {
            return cached
        }
        return .init(isConfigured: false, summary: "…", needsReauth: false)
    }

    private var isConfigured: Bool { credentialDisplay.isConfigured }

    private var credentialSummary: String { credentialDisplay.summary }

    var body: some View {
        let _ = store.authRevision  // subscribe to OAuth state changes
        HStack(spacing: 12) {
            Circle()
                .fill(credentialDisplay.needsReauth ? Color.red
                      : isConfigured && instance.isEnabled ? Color.green : Color(UIColor.quaternaryLabel))
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(instance.label)
                    .font(.body.weight(.medium))
                HStack(spacing: 6) {
                    Text(instance.credentialType == .apiKey ? "API Key" : "OAuth")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.quaternary)
                    Text(credentialSummary)
                        .font(.caption)
                        .foregroundStyle(credentialDisplay.needsReauth ? AnyShapeStyle(Color.red) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                }
                if modelCount > 0 {
                    Text(AppLocalized("\(modelCount) models"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()

            if !instance.isEnabled {
                Text("Disabled")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(UIColor.quaternarySystemFill))
                    .clipShape(Capsule())
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Shadow Voice Row [T-mimo-shadow-voice]

/// A Voice Services row backed by another instance's audio-modality models.
private struct ShadowVoiceRow: View {
    let shadow: ProviderConfigStore.ShadowVoiceProvider

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(shadow.displayName)
                    .font(.body)
                let asr = shadow.inputModels.count
                let tts = shadow.outputModels.count
                Text(voiceSummary(asr: asr, tts: tts))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }

    private func voiceSummary(asr: Int, tts: Int) -> String {
        var parts: [String] = []
        if asr > 0 { parts.append(AppLocalized("\(asr) speech-to-text", comment: "ASR model count")) }
        if tts > 0 { parts.append(AppLocalized("\(tts) text-to-speech", comment: "TTS model count")) }
        return parts.joined(separator: " · ")
    }
}
