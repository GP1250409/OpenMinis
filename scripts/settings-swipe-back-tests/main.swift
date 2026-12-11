//
//  SettingsSwipeBackPolicyTests.swift
//  Minis - Settings - executable logic tests
//
//  [T-settings-content-swipe-back] Compiles `SettingsSwipeBackPolicy.swift`
//  (the real shipped decision layer, UIKit-free) and executes it. Run with
//  `scripts/settings_swipe_back_regression.py`, or by hand:
//
//    swiftc src/ios/Views/Settings/SettingsSwipeBackPolicy.swift \
//           scripts/settings-swipe-back-tests/main.swift \
//           -o /tmp/settingsswipe && /tmp/settingsswipe
//
//  These are the decisions a device test cannot cheaply enumerate: the axis
//  arbitration that keeps the settings list scrolling and the sliders/editable
//  controls alive, the commit/cancel thresholds, and the veto order that keeps
//  the root dismissal off pushed pages and RTL layouts.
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

private let metrics = SettingsSwipeBackMetrics.standard

private func intent(_ dx: CGFloat, _ dy: CGFloat) -> SettingsSwipeBackIntent {
    SettingsSwipeBackPolicy.intent(for: CGPoint(x: dx, y: dy), metrics: metrics)
}

private func context(
    root: Bool = true,
    window: Bool = true,
    driving: Bool = false,
    rtl: Bool = false
) -> SettingsSwipeBackContext {
    SettingsSwipeBackContext(
        isRootPage: root,
        hasWindow: window,
        alreadyDriving: driving,
        rightToLeft: rtl
    )
}

print("SettingsSwipeBackPolicy")

// MARK: - Direction

expect(intent(0, 0) == .undecided, "no travel is undecided")
expect(intent(3, 0) == .undecided, "3pt rightward is still undecided")
expect(intent(3, 2) == .undecided, "small diagonal is still undecided")
expect(intent(14, 2) == .begin, "clearly horizontal rightward begins")
expect(intent(40, 0) == .begin, "long horizontal rightward begins")
expect(intent(40, 6) == .begin, "shallow diagonal still begins")
expect(intent(2, 9) == .fail, "clearly vertical fails at once")
expect(intent(4, 30) == .fail, "long vertical fails")
expect(intent(-6, 0) == .fail, "leftward is never ours")
expect(intent(-40, 1) == .fail, "long leftward fails")
expect(intent(9, 4) == .undecided || intent(9, 4) == .begin, "ambiguous short drag stays open")
expect(intent(20, 18) == .fail, "a near-vertical diagonal fails before the deadline")
expect(intent(8, 18) == .fail, "past the ambiguity deadline a vertical drag fails")

// MARK: - Progress and release

expect(SettingsSwipeBackPolicy.progress(translationX: 0, width: 390) == 0, "progress starts at 0")
expect(abs(SettingsSwipeBackPolicy.progress(translationX: 195, width: 390) - 0.5) < 0.001, "half width is 0.5")
expect(SettingsSwipeBackPolicy.progress(translationX: 600, width: 390) == 1, "overshoot clamps at 1")
expect(SettingsSwipeBackPolicy.progress(translationX: -20, width: 390) == 0, "negative clamps at 0")
expect(SettingsSwipeBackPolicy.progress(translationX: 10, width: 0) <= 1, "zero width never divides by zero")

expect(SettingsSwipeBackPolicy.release(progress: 0.1, velocityX: 0) == .cancel, "small slow drag cancels")
expect(SettingsSwipeBackPolicy.release(progress: 0.5, velocityX: 0) == .commit, "past a third commits")
expect(SettingsSwipeBackPolicy.release(progress: 0.07, velocityX: 900) == .commit, "fast throw commits early")
expect(SettingsSwipeBackPolicy.release(progress: 0.03, velocityX: 900) == .cancel, "a throw under the minimum progress cancels")
expect(SettingsSwipeBackPolicy.release(progress: 0.9, velocityX: -900) == .cancel, "fast pull back cancels")
expect(SettingsSwipeBackPolicy.release(progress: 0.31, velocityX: 10) == .cancel, "just under the threshold cancels")
expect(SettingsSwipeBackPolicy.release(progress: 0.32, velocityX: 10) == .commit, "at the threshold commits")

// MARK: - Veto order

expect(SettingsSwipeBackPolicy.veto(context: context()) == .none, "root settings page allows the drag")
expect(SettingsSwipeBackPolicy.veto(context: context(root: false)) == .notRootPage, "pushed page never dismisses the root")
expect(SettingsSwipeBackPolicy.veto(context: context(rtl: true)) == .rightToLeft, "RTL keeps the native edges")
expect(SettingsSwipeBackPolicy.veto(context: context(window: false)) == .noWindow, "no window vetoes")
expect(SettingsSwipeBackPolicy.veto(context: context(driving: true)) == .alreadyDriving, "one dismissal at a time")
expect(
    SettingsSwipeBackPolicy.veto(context: context(root: false, rtl: true)) == .rightToLeft,
    "RTL is reported before the stack shape"
)
expect(
    SettingsSwipeBackPolicy.veto(context: context(root: false, driving: true)) == .alreadyDriving,
    "an in-flight dismissal is reported before the stack shape"
)

// MARK: - Child interactions

expect(SettingsSwipeBackPolicy.defersToHorizontalContent(contentWidth: 500, boundsWidth: 390), "sideways content keeps the drag")
expect(!SettingsSwipeBackPolicy.defersToHorizontalContent(contentWidth: 390, boundsWidth: 390), "exact fit does not defer")
expect(!SettingsSwipeBackPolicy.defersToHorizontalContent(contentWidth: 389, boundsWidth: 390), "narrower content does not defer")
expect(
    SettingsSwipeBackPolicy.defersToHorizontalContent(
        contentSize: CGSize(width: 1200, height: 400),
        boundsSize: CGSize(width: 390, height: 400)
    ),
    "a wide code block defers"
)
expect(!SettingsSwipeBackPolicy.yieldsToCompetingGesture(isToleratedVerticalScrollerPan: true, competingHasBegan: true),
       "the vertical settings list is overtaken and locked")
expect(SettingsSwipeBackPolicy.yieldsToCompetingGesture(isToleratedVerticalScrollerPan: false, competingHasBegan: true),
       "any other claimed gesture wins")
expect(!SettingsSwipeBackPolicy.yieldsToCompetingGesture(isToleratedVerticalScrollerPan: false, competingHasBegan: false),
       "an idle recognizer does not veto")

print("")
if failures == 0 {
    print("PASS \(checks) checks")
    exit(0)
} else {
    print("FAIL \(failures)/\(checks) checks")
    exit(1)
}
