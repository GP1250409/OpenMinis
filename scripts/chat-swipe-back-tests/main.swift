//
//  ChatSwipeBackPolicyTests.swift
//  Minis - chat page (AIChatView) - executable logic tests
//
//  [T-chat-content-swipe-back] Compiles `ChatSwipeBackPolicy.swift` (the real
//  shipped decision layer, UIKit-free) and executes it. Run with
//  `scripts/chat_swipe_back_regression.py`, or by hand:
//
//    swiftc src/ios/Views/Chat/AIChatView/Support/ChatSwipeBackPolicy.swift \
//           scripts/chat-swipe-back-tests/ChatSwipeBackPolicyTests.swift \
//           -o /tmp/chatswipe && /tmp/chatswipe
//
//  These are the decisions a device test cannot cheaply enumerate: the axis
//  arbitration that keeps vertical scrolling, drag-select and child horizontal
//  gestures alive, the commit/cancel thresholds, and the veto order that keeps
//  the gesture off Home, Settings and RTL layouts.
//

import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

private var failures = 0
private var checks = 0

private func expect(_ condition: Bool, _ label: String) {
    checks += 1
    if condition {
        print("  ok   \(label)")
    } else {
        failures += 1
        print("  FAIL \(label)")
    }
}

private let metrics = ChatSwipeBackMetrics.standard

private func intent(_ dx: CGFloat, _ dy: CGFloat) -> ChatSwipeBackIntent {
    ChatSwipeBackPolicy.intent(for: CGPoint(x: dx, y: dy), metrics: metrics)
}

private func context(
    chat: Bool = true,
    transition: Bool = false,
    modal: Bool = false,
    rtl: Bool = false,
    window: Bool = true,
    driving: Bool = false
) -> ChatSwipeBackContext {
    ChatSwipeBackContext(
        isChatDirectlyAboveHome: chat,
        stackTransitionActive: transition,
        modalPresented: modal,
        rightToLeft: rtl,
        hasWindow: window,
        alreadyDriving: driving
    )
}

print("ChatSwipeBackPolicy: axis arbitration")
expect(intent(4.1, 0) == .begin, "slight clear horizontal begins")
expect(intent(4, 0) == .undecided, "touch jitter is not navigation")
expect(intent(5, 3) == .undecided, "short diagonal remains undecided")
expect(intent(20, 30) == .fail, "vertical wins")
expect(intent(2, 3.5) == .fail, "vertical fails early")
expect(intent(-5, 0) == .fail, "leftward drag never pops")
expect(intent(-2, 0) == .undecided, "leftward jitter stays undecided")
expect(intent(15, 5) == .begin, "clear horizontal still wins if samples are sparse")
expect(intent(11, 6) == .fail, "diagonal deadline cannot promote to navigation")
expect(intent(9, 8) == .fail, "wide diagonal fails")
expect(intent(0.5, -6) == .fail, "upward drag fails")

print("ChatSwipeBackPolicy: progress and release")
func release(_ p: CGFloat, _ v: CGFloat, _ w: CGFloat = 400) -> ChatSwipeBackRelease {
    ChatSwipeBackPolicy.release(progress: p, velocityX: v, width: w, metrics: metrics)
}
print("Settings root: mirrored physical intent and release")
let settingsWidth: CGFloat = 400
let left = NagramSettingsDismissDirection.normalized(CGPoint(x: -80, y: 0))
let right = NagramSettingsDismissDirection.normalized(CGPoint(x: 80, y: 0))
let vertical = NagramSettingsDismissDirection.normalized(CGPoint(x: -2, y: 42))
expect(ChatSwipeBackPolicy.intent(for: left) == .begin, "Settings accepts physical leftward drag")
expect(ChatSwipeBackPolicy.intent(for: right) == .fail, "Settings rejects the old rightward swipe")
expect(ChatSwipeBackPolicy.intent(for: vertical) == .fail, "Settings still yields to vertical scrolling")
expect(ChatSwipeBackPolicy.intent(for: CGPoint(x: 80, y: 0)) == .begin, "unmirrored Home and chat still accept rightward drag")
expect(NagramSettingsDismissDirection.usesEdgePan(startX: 388, width: settingsWidth), "right edge belongs to settings edge pan")
expect(!NagramSettingsDismissDirection.usesEdgePan(startX: 376, width: settingsWidth), "edge boundary gives way to content pan")
expect(!NagramSettingsDismissDirection.usesEdgePan(startX: 12, width: settingsWidth), "left edge is no longer settings edge pan")
let settingsProgress = ChatSwipeBackPolicy.progress(translationX: left.x, width: settingsWidth)
expect(settingsProgress == 0.2, "physical -80pt moves Settings by one fifth")
expect(release(settingsProgress, NagramSettingsDismissDirection.offset(-900)) == .commit, "fast leftward flick commits")
expect(release(settingsProgress, NagramSettingsDismissDirection.offset(900)) == .cancel, "rightward reversal cancels")
expect(NagramSettingsDismissDirection.offset(settingsWidth) == -400, "Settings exits one width to the left")

print("Settings root: release spring")
let resting = NagramSettingsReleaseSpring(progress: 0.4, velocityX: 0, width: 400, commit: true)
let flick = NagramSettingsReleaseSpring(progress: 0.4, velocityX: 800, width: 400, commit: true)
let rebound = NagramSettingsReleaseSpring(progress: 0.4, velocityX: -800, width: 400, commit: false)
let away = NagramSettingsReleaseSpring(progress: 0.4, velocityX: 800, width: 400, commit: false)
let dt: CGFloat = 0.00001
expect(flick.sample(elapsed: 0).progress == 0.4 && !flick.sample(elapsed: 0).finished, "no positional jump on release")
expect(abs((flick.sample(elapsed: dt).progress - 0.4) / dt - 2) < 0.01, "commit starts at the measured velocity")
expect(abs((rebound.sample(elapsed: dt).progress - 0.4) / dt + 2) < 0.01, "cancel preserves reversal velocity")
expect(away.sample(elapsed: dt).progress > 0.4, "cancel moving away does not instantaneously reverse")
expect(flick.sample(elapsed: 0.033).progress > resting.sample(elapsed: 0.033).progress, "flick advances farther than a slow release")
let rates = [30, 60, 120]
for fps in rates {
    let samples = (0...fps).map { flick.sample(elapsed: CGFloat($0) / CGFloat(fps)) }
    expect(samples.allSatisfy { (0...1).contains($0.progress) } && samples.last?.progress == 1 && samples.last?.finished == true, "commit bounded and settled at \(fps) Hz")
    let cancel = (0...fps).map { away.sample(elapsed: CGFloat($0) / CGFloat(fps)) }
    expect(cancel.allSatisfy { (0...1).contains($0.progress) } && cancel.last?.progress == 0 && cancel.last?.finished == true, "cancel bounded and settled at \(fps) Hz")
}
expect(flick.sample(elapsed: 0.55).finished && rebound.sample(elapsed: 0.55).finished, "finite upper bound on settling")
let invalid = NagramSettingsReleaseSpring(progress: .nan, velocityX: .infinity, width: .nan, commit: false)
expect(invalid.sample(elapsed: 0).finished && invalid.initialVelocity == 0, "invalid input fails safe")
let outlier = NagramSettingsReleaseSpring(progress: 0.2, velocityX: -100_000, width: 400, commit: false)
expect(outlier.initialVelocity == -12, "outlier clamped without changing sign")

expect(ChatSwipeBackPolicy.progress(translationX: 100, width: 400) == 0.25, "100/400 = 0.25 progress")
expect(ChatSwipeBackPolicy.progress(translationX: -20, width: 400) == 0, "negative clamps to zero")
expect(ChatSwipeBackPolicy.progress(translationX: 500, width: 400) == 1, "overshoot clamps")
expect(ChatSwipeBackPolicy.progress(translationX: 50, width: 0) == 1, "width floor")
expect(release(0.18, 800) == .commit, "fast short flick projects to finish")
expect(release(0.18, 350) == .cancel, "slower short drag snaps back")
expect(release(0.02, 2400) == .cancel, "sub-12pt twitch cannot commit")
expect(release(0.36, 0) == .commit, "resting release at threshold")
expect(release(0.35, 0) == .cancel, "resting release below threshold")
expect(release(0.7, -900) == .cancel, "reversal can cancel beyond half")
expect(release(0.23, 400, 600) == .cancel, "projection normalized to width")
func speed(_ commit: Bool, _ v: CGFloat) -> CGFloat {
    ChatSwipeBackPolicy.continuationSpeed(commit: commit, progress: 0.4, velocityX: v, width: 400, duration: 0.4)
}
expect(speed(true, 900) > speed(true, 0), "flick seeds a faster finish")
expect(speed(false, -500) > speed(false, 0), "reversal seeds a faster cancel")
expect(speed(false, 600) == speed(false, 0), "away from target never boosts")
expect(speed(true, 2400) <= 2.15, "settle speed capped")
var motion = ChatSwipeBackMotion()
expect(motion.velocity == 0, "no history is rest")
motion.add(x: 0, time: 1)
motion.add(x: 8, time: 1.02)
motion.add(x: 16, time: 1.04)
expect(abs(motion.velocity - 400) < 1, "sampled forward velocity")
motion.add(x: 8, time: 1.06)
expect(abs(motion.velocity + 400) < 1, "direction reversal takes latest interval")
motion.add(x: 8, time: 1.25)
expect(motion.velocity == 0, "pause before lifting erases fling")
motion.add(x: 1000, time: 1.25)
expect(motion.velocity == 0, "duplicate timestamp rejected")

print("ChatSwipeBackPolicy: vetoes")
expect(
    ChatSwipeBackPolicy.veto(context: context(), startX: 200, width: 390, metrics: metrics) == .none,
    "chat above Home, mid-screen, nothing else: allowed"
)
expect(
    ChatSwipeBackPolicy.veto(context: context(rtl: true), startX: 200, width: 390, metrics: metrics) == .rightToLeft,
    "RTL keeps the native edges (RTL wins over everything)"
)
expect(
    ChatSwipeBackPolicy.veto(context: context(window: false), startX: 200, width: 390, metrics: metrics) == .noWindow,
    "off-window nav never starts"
)
expect(
    ChatSwipeBackPolicy.veto(context: context(driving: true), startX: 200, width: 390, metrics: metrics) == .alreadyDriving,
    "second swipe while driving is refused"
)
expect(
    ChatSwipeBackPolicy.veto(context: context(modal: true), startX: 200, width: 390, metrics: metrics) == .modalPresented,
    "a presented sheet owns the screen"
)
expect(
    ChatSwipeBackPolicy.veto(context: context(transition: true), startX: 200, width: 390, metrics: metrics) == .stackTransitionActive,
    "an active stack transition is never overtaken"
)
expect(
    ChatSwipeBackPolicy.veto(context: context(chat: false), startX: 200, width: 390, metrics: metrics) == .notChatStack,
    "Home / Settings / deeper stacks are out of scope"
)
expect(
    ChatSwipeBackPolicy.veto(context: context(), startX: 10, width: 390, metrics: metrics) == .systemEdgeZone,
    "the leading 24pt strip stays the system edge gesture's"
)
expect(
    ChatSwipeBackPolicy.beginsInSystemEdgeZone(x: 23.9, width: 390, metrics: metrics),
    "23.9pt is still the system edge zone"
)
expect(
    !ChatSwipeBackPolicy.beginsInSystemEdgeZone(x: 24, width: 390, metrics: metrics),
    "24pt is the first point the content swipe may take"
)
// Order matters: a modal wins over the edge strip, which wins over nothing.
expect(
    ChatSwipeBackPolicy.veto(context: context(modal: true), startX: 5, width: 390, metrics: metrics) == .modalPresented,
    "modal veto precedes the edge-zone veto"
)
expect(
    ChatSwipeBackPolicy.veto(context: context(chat: false), startX: 5, width: 390, metrics: metrics) == .notChatStack,
    "scope veto precedes the edge-zone veto"
)

print("ChatSwipeBackPolicy: child interactions")
expect(
    !ChatSwipeBackPolicy.defersToHorizontalContent(contentWidth: 390, boundsWidth: 390),
    "a vertically scrolling list does not defer (the pop may lock it)"
)
expect(
    ChatSwipeBackPolicy.defersToHorizontalContent(contentWidth: 400, boundsWidth: 390),
    "a horizontally scrollable child keeps the drag"
)
expect(
    ChatSwipeBackPolicy.defersToHorizontalContent(contentWidth: 1200, boundsWidth: 390),
    "a pager keeps the drag"
)
expect(
    ChatSwipeBackPolicy.defersToHorizontalContent(
        contentSize: CGSize(width: 1200, height: 400),
        boundsSize: CGSize(width: 390, height: 800)
    ),
    "a pager (wider than tall) keeps the drag"
)
expect(
    ChatSwipeBackPolicy.defersToHorizontalContent(
        contentSize: CGSize(width: 800, height: 1600),
        boundsSize: CGSize(width: 390, height: 800)
    ),
    "a tall surface with real horizontal overflow still keeps its drag"
)
expect(
    !ChatSwipeBackPolicy.defersToHorizontalContent(
        contentSize: CGSize(width: 391, height: 4000),
        boundsSize: CGSize(width: 390, height: 800)
    ),
    "a tall message list 1pt wider than its bounds does not disable the swipe"
)
expect(!ChatSwipeBackPolicy.commitsShortcut(translation: CGPoint(x: 10, y: 0), velocity: 2000), "tiny flick cannot open or dismiss")
expect(ChatSwipeBackPolicy.commitsShortcut(translation: CGPoint(x: 18, y: 0), velocity: 420), "short fast horizontal commits")
expect(ChatSwipeBackPolicy.commitsShortcut(translation: CGPoint(x: 55, y: 0), velocity: 0), "slow long drag commits")
expect(!ChatSwipeBackPolicy.commitsShortcut(translation: CGPoint(x: 55, y: 50), velocity: 1200), "diagonal cannot commit shortcut")
var home = context()
home.reservesSystemEdge = false
expect(ChatSwipeBackPolicy.veto(context: home, startX: 6, width: 390) == .none, "home without a native pop can use the leading strip")

print("")
if failures == 0 {
    print("ChatSwipeBackPolicyTests: \(checks) checks passed")
    exit(0)
} else {
    print("ChatSwipeBackPolicyTests: \(failures)/\(checks) checks FAILED")
    exit(1)
}
