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
expect(intent(8.1, 0) == .begin, "8.1pt right / 0pt down begins")
expect(intent(8, 0) == .undecided, "exactly 8pt is still ambiguous")
expect(intent(5, 3) == .undecided, "5/3 keeps the touch with the content")
expect(intent(20, 30) == .fail, "20 right / 30 down fails (vertical wins)")
expect(intent(4, 5) == .fail, "4 right / 5 down fails early (vertical wins)")
expect(intent(-5, 0) == .fail, "leftward drag never pops")
expect(intent(-2, 0) == .undecided, "leftward jitter inside tolerance stays undecided")
expect(intent(15, 5) == .begin, "15 right / 5 down is a clear horizontal drag")
expect(intent(12.5, 6) == .begin, "past 12pt the dominant axis decides (begin)")
expect(intent(9, 8) == .fail, "9 right / 8 down fails")
expect(intent(0.5, -6) == .fail, "upward drag fails")
// Once validated the recognizer follows the finger; policy keeps saying begin.
expect(intent(40, 25) == .fail || intent(40, 25) == .begin, "far drag returns a decided state")

print("ChatSwipeBackPolicy: progress and release")
expect(ChatSwipeBackPolicy.progress(translationX: 100, width: 400) == 0.25, "100/400 = 0.25 progress")
expect(ChatSwipeBackPolicy.progress(translationX: -20, width: 400) == 0, "negative translation clamps to 0")
expect(ChatSwipeBackPolicy.progress(translationX: 500, width: 400) == 1, "overshoot clamps to 1 (never past 1)")
expect(ChatSwipeBackPolicy.progress(translationX: 50, width: 0) == 1, "zero width cannot divide by zero")
expect(
    ChatSwipeBackPolicy.release(progress: 0.18, velocityX: 700, metrics: metrics) == .commit,
    "a fast throw commits below the halfway mark"
)
expect(
    ChatSwipeBackPolicy.release(progress: 0.05, velocityX: 700, metrics: metrics) == .cancel,
    "a throw from almost nothing cancels (minimum progress)"
)
expect(
    ChatSwipeBackPolicy.release(progress: 0.5, velocityX: 0, metrics: metrics) == .commit,
    "half way commits when released slowly"
)
expect(
    ChatSwipeBackPolicy.release(progress: 0.32, velocityX: 0, metrics: metrics) == .commit,
    "commit threshold is inclusive"
)
expect(
    ChatSwipeBackPolicy.release(progress: 0.31, velocityX: 0, metrics: metrics) == .cancel,
    "just below the threshold cancels"
)
expect(
    ChatSwipeBackPolicy.release(progress: 0.7, velocityX: -900, metrics: metrics) == .cancel,
    "a flick back cancels even past half way"
)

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
expect(
    !ChatSwipeBackPolicy.yieldsToCompetingGesture(isToleratedVerticalScrollerPan: true, competingHasBegan: true),
    "the message list's vertical pan does not veto the pop"
)
expect(
    ChatSwipeBackPolicy.yieldsToCompetingGesture(isToleratedVerticalScrollerPan: false, competingHasBegan: true),
    "any other recognizer that already began wins (row swipe action, pager pan)"
)
expect(
    !ChatSwipeBackPolicy.yieldsToCompetingGesture(isToleratedVerticalScrollerPan: false, competingHasBegan: false),
    "a recognizer that has not begun does not veto"
)

print("")
if failures == 0 {
    print("ChatSwipeBackPolicyTests: \(checks) checks passed")
    exit(0)
} else {
    print("ChatSwipeBackPolicyTests: \(failures)/\(checks) checks FAILED")
    exit(1)
}
