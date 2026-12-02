import Foundation
import Dispatch

// The production ContentView+Launch.swift is appended by the runner.  These
// stubs model only its scene/UI/DB boundaries; the router under test is real.
struct AppLogger {
    init(category: String) {}
    func info(_ msg: String) {}
    func warning(_ msg: String) {}
}

enum MinisApp { static let processLaunchedAt = Date() }
struct Transaction { var disablesAnimations = false }
@MainActor func withTransaction(_ tx: Transaction, _ work: () -> Void) {
    precondition(tx.disablesAnimations)
    work()
}

actor ChatStore {
    static let shared = ChatStore()
    private(set) var reads = 0
    var latest: LaunchSessionPolicy.Candidate?
    var shouldWait = false
    var waiter: CheckedContinuation<Void, Never>?

    func configure(_ latest: LaunchSessionPolicy.Candidate?, pause: Bool = false) {
        precondition(waiter == nil)
        self.latest = latest
        shouldWait = pause
        reads = 0
    }
    func latestSessionForLaunch() async -> LaunchSessionPolicy.Candidate? {
        reads += 1
        if shouldWait {
            await withCheckedContinuation { waiter = $0 }
        }
        return latest
    }
    func release() { waiter?.resume(); waiter = nil; shouldWait = false }
}

@MainActor final class NotificationNavigationStore {
    static let shared = NotificationNavigationStore()
    var pending: String?
    var handledRecently = false
    func takePending() -> String? { defer { pending = nil }; return pending }
}
@MainActor final class QuickActionWorkflow {
    enum State { case idle, running }
    static let shared = QuickActionWorkflow()
    var state = State.idle
}
@MainActor final class CrashReporter {
    static let shared = CrashReporter()
    var shouldBypassSessionRestore = false
    var clears = 0
    func clearCrashLoopFlag() { clears += 1; shouldBypassSessionRestore = false }
}

@MainActor final class ContentView {
    final class DeepLink { var pendingSessionId: String? }
    final class QuickRouter { var newChatTrigger = 0 }
    final class Share {
        var bufferVersion = 0
        var hasPendingShare = false
        var awaitingShare = false
        var target: String?
        func deferLaunchForPendingShare() -> Bool { awaitingShare }
        func setBufferTarget(_ value: String) { target = value }
    }
    let deepLink = DeepLink()
    let quickActionRouter = QuickRouter()
    let shareCoordinator = Share()
    var consumedQuickActionTrigger = 0
    var shareRecordExists = true
    var launchSidebarGate = LaunchSidebarGate.routing
    var launchScreen: Int
    var isWideLayout: Bool
    var navigationPath: [String] = []
    var pendingBackgroundNavigation: [String]?
    var currentStackSessionId: String?
    var selectedSessionId: String?
    var chosen: [String] = []
    var refreshes = 0

    init(_ setting: Int, wide: Bool = false) { launchScreen = setting; isWideLayout = wide }
    static func makeNewSessionId() -> String { "__draft__" }
    func switchToSession(_ id: String) {
        chosen.append(id)
        if isWideLayout { selectedSessionId = id }
        else { currentStackSessionId = id; navigationPath = [id] }
    }
    func processPendingShare() {
        shareCoordinator.hasPendingShare = false
        if shareRecordExists { shareCoordinator.bufferVersion += 1 }
    }
    func refreshSessionList() { precondition(launchSidebarGate == .open); refreshes += 1 }
}

@MainActor var checks = 0
@MainActor func expect(_ value: Bool, _ label: String) {
    checks += 1
    if !value { print("FAILED: \(label)"); exit(1) }
}

@MainActor func run() async {
    let now = Date()
    let recent = (id: "recent", updatedAt: now.addingTimeInterval(-10))
    let old = (id: "old", updatedAt: now.addingTimeInterval(-901))
    let atBoundary = (id: "edge", updatedAt: now.addingTimeInterval(-900))
    let policy = LaunchSessionPolicy.destination
    for wide in [false, true] {
        expect(policy(0, nil, now, wide) == .home, "auto empty")
        expect(policy(0, old, now, wide) == .newChat, "auto older than 15m")
        expect(policy(0, recent, now, wide) == (wide ? .session("recent") : .home), "auto recent wide vs compact")
        expect(policy(0, atBoundary, now, wide) == (wide ? .session("edge") : .home), "auto exact inclusive boundary")
        expect(policy(99, old, now, wide) == .newChat, "unrecognized setting is auto")
        expect(policy(1, recent, now, wide) == .session("recent"), "last opens existing")
        expect(policy(1, nil, now, wide) == .home, "last empty")
        expect(policy(2, nil, now, wide) == .newChat, "new even when store empty")
        expect(policy(3, recent, now, wide) == .home, "home with historical sessions")
    }
    let store = ChatStore.shared
    for (setting, wide, candidate, target, expectedReads) in [
        (1, false, recent, "recent", 1), (1, true, recent, "recent", 1),
        (0, true, recent, "recent", 1), (0, false, old, "__draft__", 1),
        (2, false, recent, "__draft__", 0), (2, true, recent, "__draft__", 0),
    ] {
        await store.configure(candidate)
        let view = ContentView(setting, wide: wide)
        await view.resolveLaunchSession()
        expect(await store.reads == expectedReads && view.chosen == [target], "only required data for setting \(setting)")
        expect(view.refreshes == 0 && view.launchSidebarGate == .waitingForChat, "avoid actor race while loading chat")
        view.launchChatReadyHandler(for: "wrong-id")?()
        expect(view.refreshes == 0, "ignore stale destination")
        let ready = view.launchChatReadyHandler(for: target)
        ready?(); ready?()
        await view.resolveLaunchSession()
        expect(view.refreshes == 1 && view.chosen == [target], "one-shot handoff, no duplicate push on foreground")
    }
    await store.configure(recent)
    let home = ContentView(3)
    await home.resolveLaunchSession()
    expect(await store.reads == 0 && home.chosen.isEmpty && home.refreshes == 1, "home skips candidate but loads sidebar")
    let compact = ContentView(0)
    await compact.resolveLaunchSession()
    expect(await store.reads == 1 && compact.chosen.isEmpty && compact.refreshes == 1, "recent auto on iPhone still shows home")

    let n = NotificationNavigationStore.shared
    let crash = CrashReporter.shared
    await store.configure(recent)
    n.pending = "notification"
    let notified = ContentView(1)
    notified.quickActionRouter.newChatTrigger = 1
    notified.shareCoordinator.hasPendingShare = true
    crash.shouldBypassSessionRestore = true
    await notified.resolveLaunchSession()
    expect(await store.reads == 0 && notified.chosen == ["notification"] && crash.clears == 0, "notification outranks others")
    let quick = ContentView(1)
    quick.quickActionRouter.newChatTrigger = 1
    quick.shareCoordinator.hasPendingShare = true
    await quick.resolveLaunchSession()
    expect(await store.reads == 0 && quick.chosen.isEmpty && crash.clears == 0, "quick action owns navigation before share and bypass")
    let sharing = ContentView(1)
    sharing.shareCoordinator.hasPendingShare = true
    await sharing.resolveLaunchSession()
    expect(await store.reads == 0 && sharing.chosen == ["__draft__"] && sharing.shareCoordinator.target == "__draft__", "share stamped on new draft")
    let deferredShare = ContentView(1)
    deferredShare.shareCoordinator.awaitingShare = true
    await deferredShare.resolveLaunchSession()
    expect(await store.reads == 0 && deferredShare.chosen.isEmpty && crash.clears == 0
        && deferredShare.launchSidebarGate == .waitingForShare && deferredShare.refreshes == 0, "cover-dismissal window wins")
    deferredShare.switchToSession("__draft__")  // The already-shipping flag observer.
    deferredShare.finishLaunchRouting()
    expect(deferredShare.launchSidebarGate == .waitingForChat && deferredShare.refreshes == 0, "do not hydrate during share entry")
    deferredShare.launchChatReadyHandler(for: "__draft__")?()
    expect(deferredShare.refreshes == 1, "deferred share hydrates after chat ready")
    let duplicateShare = ContentView(1)
    duplicateShare.shareCoordinator.awaitingShare = true
    await duplicateShare.resolveLaunchSession()
    duplicateShare.finishLaunchRouting()  // The duplicate raise found no record.
    expect(duplicateShare.refreshes == 1 && duplicateShare.chosen.isEmpty, "duplicate share returns to home, not stuck in launch")
    let safe = ContentView(1)
    await safe.resolveLaunchSession()
    expect(await store.reads == 0 && safe.chosen.isEmpty && safe.refreshes == 1 && crash.clears == 1, "crash bypass consumes once and displays home")

    // Explicit navigation arrives after the candidate query starts.
    await store.configure(recent, pause: true)
    let late = ContentView(1)
    let inFlight = Task { await late.resolveLaunchSession() }
    while await store.waiter == nil { await Task.yield() }
    n.pending = "late-notification"
    await store.release()
    await inFlight.value
    expect(late.chosen == ["late-notification"], "re-evaluate intent after suspension")

    await store.configure(recent, pause: true)
    let cancelled = ContentView(1)
    let oldTask = Task { await cancelled.resolveLaunchSession() }
    while await store.waiter == nil { await Task.yield() }
    oldTask.cancel()
    await store.release()
    await oldTask.value
    expect(cancelled.chosen.isEmpty && cancelled.launchSidebarGate == .routing, "inactive task must not push")
    await cancelled.resolveLaunchSession()
    expect(cancelled.chosen == ["recent"], "foreground can retry after cancellation")
    print("SWIFT_OK \(checks) launch policy/intent/gate assertions")
}

Task { @MainActor in await run(); exit(0) }
dispatchMain()
