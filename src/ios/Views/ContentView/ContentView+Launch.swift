import SwiftUI

private let launchLog = AppLogger(category: "LaunchRoute")

// BEGIN LaunchSessionPolicy
/// Pure policy: same settings and 15-minute boundary as the old sidebar-first path.
enum LaunchSessionPolicy {
    typealias Candidate = (id: String, updatedAt: Date)

    enum Destination: Equatable {
        case home
        case newChat
        case session(String)
    }

    static func needsCandidate(setting: Int) -> Bool {
        setting != 2 && setting != 3
    }

    static func destination(setting: Int, latest: Candidate?, now: Date, isWide: Bool) -> Destination {
        switch setting {
        case 1:
            return latest.map { .session($0.id) } ?? .home
        case 2: return .newChat
        case 3: return .home
        default:
            guard let latest else { return .home }
            if now.timeIntervalSince(latest.updatedAt) > 15 * 60 { return .newChat }
            return isWide ? .session(latest.id) : .home
        }
    }
}
// END LaunchSessionPolicy

/// Initial sidebar hydration must not get onto ChatStore before the chosen chat's
/// repair and load hops. Once open, the regular refresh scheduler owns all reads.
enum LaunchSidebarGate {
    case routing
    case waitingForShare
    case waitingForChat
    case open
}

extension ContentView {
    var launchHasChat: Bool {
        if isWideLayout { return selectedSessionId != nil }
        return !navigationPath.isEmpty || pendingBackgroundNavigation != nil
    }

    @MainActor
    func resolveLaunchSession() async {
        guard launchSidebarGate == .routing else { return }
        let setting = launchScreen
        let routeStart = ProcessInfo.processInfo.systemUptime
        let sinceLaunch = Date().timeIntervalSince(MinisApp.processLaunchedAt) * 1000
        launchLog.info("[LaunchRoute] start setting=\(setting) T+\(Int(sinceLaunch))ms")
        defer {
            // A scene can go inactive during the candidate hop. Don't finalize or
            // push from a cancelled task; the next active turn can try again.
            if !Task.isCancelled {
                let routeMs = (ProcessInfo.processInfo.systemUptime - routeStart) * 1000
                let outcome = launchSidebarGate == .waitingForShare ? "share pending" : (launchHasChat ? "chat" : "home")
                launchLog.info("[LaunchRoute] decided \(outcome) in \(Int(routeMs))ms")
                if launchSidebarGate == .routing { finishLaunchRouting() }
            }
        }

        guard !handleLaunchOverride(), !launchSelectionAlreadyOwned else { return }
        var latest: LaunchSessionPolicy.Candidate?
        if LaunchSessionPolicy.needsCandidate(setting: setting) {
            let start = ProcessInfo.processInfo.systemUptime
            latest = await ChatStore.shared.latestSessionForLaunch()
            guard !Task.isCancelled else { return }
            launchLog.info("[LaunchRoute] candidate hop \(Int((ProcessInfo.processInfo.systemUptime - start) * 1000))ms found=\(latest != nil)")
            // A URL, notification, shortcut or user navigation can arrive while
            // awaiting ChatStore. Recheck immediately before choosing a default.
            guard !handleLaunchOverride(), !launchSelectionAlreadyOwned,
                  setting == launchScreen else { return }
        }

        switch LaunchSessionPolicy.destination(setting: setting, latest: latest, now: Date(), isWide: isWideLayout) {
        case .home: break
        case .newChat: openLaunchChat(Self.makeNewSessionId())
        case .session(let id): openLaunchChat(id)
        }
    }

    @MainActor
    private func openLaunchChat(_ id: String) {
        // Keep launch navigation nonanimated in the split view too. Compact
        // launches replace the path rather than stack behind an explicit intent.
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { switchToSession(id) }
    }

    private var launchSelectionAlreadyOwned: Bool {
        launchHasChat || selectedSessionId != nil || deepLink.pendingSessionId != nil
    }

    @MainActor
    private func handleLaunchOverride() -> Bool {
        // Keep the ordering of the existing launch overrides. Each of the warm
        // observers is still responsible for its own delivery and navigation.
        if let target = NotificationNavigationStore.shared.takePending() {
            switchToSession(target)
            return true
        }
        if NotificationNavigationStore.shared.handledRecently { return true }
        if quickActionRouter.newChatTrigger != consumedQuickActionTrigger { return true }
        if case .idle = QuickActionWorkflow.shared.state {} else { return true }
        if shareCoordinator.bufferVersion > 0 { return true }
        if shareCoordinator.hasPendingShare {
            // Stamp the share before presenting the draft, never inject into the
            // normal last-session destination by accident.
            let version = shareCoordinator.bufferVersion
            processPendingShare()
            if shareCoordinator.bufferVersion != version {
                let target = Self.makeNewSessionId()
                shareCoordinator.setBufferTarget(target)
                switchToSession(target)
            }
            return true
        }
        // The share flag is intentionally raised after cover dismissal. A fast
        // default route must not win during that gap, including disk recovery.
        if shareCoordinator.deferLaunchForPendingShare() {
            launchSidebarGate = .waitingForShare
            return true
        }
        if CrashReporter.shared.shouldBypassSessionRestore {
            CrashReporter.shared.clearCrashLoopFlag()
            launchLog.warning("[LaunchRoute] crash-loop bypass: home")
            return true
        }
        return false
    }

    @MainActor
    func finishLaunchRouting() {
        guard launchSidebarGate == .routing || launchSidebarGate == .waitingForShare else { return }
        if launchHasChat {
            launchSidebarGate = .waitingForChat
        } else {
            openLaunchSidebarGate()
        }
    }

    @MainActor
    func launchChatReadyHandler(for id: String) -> (@MainActor () -> Void)? {
        guard launchSidebarGate == .waitingForChat else { return nil }
        return { [self] in
            let current = isWideLayout ? selectedSessionId : (navigationPath.isEmpty ? nil : currentStackSessionId)
            guard launchSidebarGate == .waitingForChat, current == id else { return }
            launchLog.info("[LaunchRoute] chat ready T+\(Int(Date().timeIntervalSince(MinisApp.processLaunchedAt) * 1000))ms")
            openLaunchSidebarGate()
        }
    }

    @MainActor
    func openLaunchSidebarGate() {
        guard launchSidebarGate != .open else { return }
        launchSidebarGate = .open
        refreshSessionList()
    }
}
