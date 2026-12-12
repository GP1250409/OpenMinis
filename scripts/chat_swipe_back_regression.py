#!/usr/bin/env python3
"""Compile-check and logic-test the chat-only Nagram-style swipe back.

[T-chat-content-swipe-back] Runs on any machine with a Swift toolchain (no
Xcode, no simulator, no device):

  1. `swiftc -parse` on every file the feature touches (syntax of the real
     shipped sources).
  2. Executes `ChatSwipeBackPolicy` for real: axis arbitration, commit/cancel,
     veto order, child-interaction deferral (the decisions a device test cannot
     cheaply enumerate).
  3. Static wiring assertions: chat-only mount point, no private API, the nav
     delegate is *wrapped* not replaced, the pop is a real interactive
     `popViewController` (so the existing glass coordinator still receives
     `transitionCoordinator` + completion), and the file set cannot touch
     sessions/folders/navigationPath by accident.

Exit code 0 = everything passed.
"""
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
POLICY = ROOT / "src/ios/Views/Chat/AIChatView/Support/ChatSwipeBackPolicy.swift"
GESTURE = ROOT / "src/ios/Views/Chat/AIChatView/Support/ChatSwipeBackGesture.swift"
TESTS = ROOT / "scripts/chat-swipe-back-tests/main.swift"
CHAT_VIEW = ROOT / "src/ios/Views/Chat/AIChatView/AIChatView.swift"
LAYOUT = ROOT / "src/ios/Views/ContentView/ContentView+Layout.swift"
CHROME = ROOT / "src/ios/Views/ContentView/Support/NagramSettingsChrome.swift"

failures = []
checks = 0


def check(condition, label):
    global checks
    checks += 1
    if condition:
        print(f"  ok   {label}")
    else:
        failures.append(label)
        print(f"  FAIL {label}")


def read(path):
    return path.read_text(encoding="utf-8")


def code_only(text):
    """Strip // and /* */ comments so prose about an API is not read as usage."""
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def parse_only(path):
    result = subprocess.run(
        ["swiftc", "-parse", str(path)],
        capture_output=True,
        text=True,
    )
    return result


print("chat swipe back: syntax")
for path in (POLICY, GESTURE, LAYOUT, CHAT_VIEW):
    result = parse_only(path)
    check(result.returncode == 0, f"{path.name} parses" if not result.stderr else
          f"{path.name} parses ({result.stderr.strip().splitlines()[:2]})")

print("chat swipe back: executable logic")
with tempfile.TemporaryDirectory() as tmp:
    binary = pathlib.Path(tmp) / "chatSwipeBackPolicyTests"
    build = subprocess.run(
        ["swiftc", str(POLICY), str(TESTS), "-o", str(binary)],
        capture_output=True,
        text=True,
    )
    check(build.returncode == 0, "ChatSwipeBackPolicy + tests compile "
          + ("(ok)" if build.returncode == 0 else build.stderr.strip().splitlines()[:3].__str__()))
    if build.returncode == 0:
        run = subprocess.run([str(binary)], capture_output=True, text=True)
        for line in run.stdout.strip().splitlines():
            if "checks passed" in line or "assertions passed" in line:
                print(line)
            if line.startswith("  FAIL"):
                checks += 1
                failures.append(line.strip())
                print(line)
        check(run.returncode == 0, "ChatSwipeBackPolicyTests exit 0")

policy = read(POLICY)
gesture = read(GESTURE)
gesture_code = code_only(gesture)
layout = read(LAYOUT)
chat_view = read(CHAT_VIEW)
chrome = read(CHROME)

print("chat swipe back: chat-only mount")
check(layout.count("ChatSwipeBackInstaller(") == 1, "installer mounted exactly once (stackLayout)")
stack_section = layout[layout.index("var stackLayout"):layout.index("MARK: - Detail View")]
check("ChatSwipeBackInstaller(" in stack_section,
      "installer sits in stackLayout, not in splitLayout / detailView")
check("ChatSwipeBackInstaller" not in layout[layout.index("var splitLayout"):layout.index("var stackLayout")],
      "iPad split layout never mounts it")
check(chat_view.count("ChatSwipeBackScopeMarker()") == 1, "chat page registers the scope marker exactly once")
check("isChatDirectlyAboveHome" in gesture and "isChatDirectlyAboveHome" in policy,
      "gating requires a chat page directly above Home")
check("ChatSwipeBackScope.isChat(fromVC)" in gesture, "animator only for a chat -> non-chat pop")
check(".notChatStack" in policy, "non-chat stacks are an explicit veto")
check(".rightToLeft" in policy, "RTL keeps the native edges (explicit veto)")

check("ChatSwipeBackInstaller" not in read(ROOT / "src/ios/Views/ContentView/ContentView+EmptyState.swift"),
      "other NavigationStacks (empty state) do not mount the swipe")
settings = read(ROOT / "src/ios/Views/Settings/SettingsSheet.swift")
web = read(ROOT / "src/ios/WebApp/WebAppWebViewController.swift")
markdown = read(ROOT / "src/ios/Views/Chat/Markdown/TextKit/SelectableMarkdownTextView.swift")
check("ChatSwipeBackInstaller(settingsStack: true)" in settings, "pushed Settings has a scoped installer")
check("private func contentVeto" in chrome and "Self.canBeginRootDismiss(in: vc)" in chrome,
      "Settings root cover has its own gated interactive driver")
check("canOpenHome: { canOpenHomeFromContentSwipe }" in layout and "homeSwipe: homeSettingsSwipe" in layout,
      "Home gesture is routed to its own existing Settings cover")
check("homeDrag = homeSwipe?.startSettings" in gesture and "drag.update(translation: pan.rawTranslation.x)" in gesture,
      "Home starts on began and feeds raw progress while dragging")
check("interactionControllerForPresentation" in chrome and "presentationDrag?.driver" in chrome,
      "only the gesture supplies an interactive presentation driver")
root_settle = chrome[chrome.index('private final class NagramSettingsDismissInteraction:'):
                     chrome.index('/// A per-ContentView route to the existing cover host')]
check('let interaction = NagramSettingsDismissInteraction()' in root_settle
      and 'activeInteraction?.track(progress)' in root_settle
      and 'activeInteraction?.settle(progress: progress, velocityX: vx, width: width, commit: commit)' in root_settle,
      'Settings root edge and content feed the same velocity-aware release driver')
check('update(sample.progress)' in gesture and 'guard sample.finished, springLink === link' in gesture
      and 'if continuation.curve.target == 1 { finish() } else { cancel() }' in gesture,
      'UIKit retains the same interactive timeline until the spring reaches its endpoint')
check('!UIAccessibility.isReduceMotionEnabled' in gesture
      and 'activeInteraction?.settle(progress: progress, velocityX: 0, width: width, commit: false)' in root_settle
      and 'self.activeInteraction === interaction' in root_settle,
      'reduced motion falls back, cancelled touches never commit, and old completions cannot clear the new driver')
check('private final class NagramSettingsDismissInteraction: ChatSwipeBackDriver' in root_settle
      and 'driver.settlePage(commit: release.commit' in chrome
      and 'driver.settlePage(commit: commit' in gesture,
      'Settings root, Home presentation, Chat and pushed Settings use the same spring driver')
check('chatContentSpringWillCommit(in: nav)' in gesture
      and 'if commit, springEnabled, !settingsStack' in gesture
      and 'if !context.isCancelled, self.fixedChromeReleaseMorphView == nil' in chrome,
      'only committed content pops may start the fixed Chat morph before UIKit finishes')
check(".curveLinear" in chrome and "if transitionContext.isInteractive" in chrome,
      "interactive entry scrubs linear animation; gear route retains its spring")
check("if self.itemBinding.wrappedValue == nil, self.canClaimInteractiveCover()" in chrome
      and "if finished, let hc, self.presentedHC === hc" in chrome,
      "only successful and still-current presentation claims the sheet binding")
check("isPassiveChatSwipeObserver(recognizer) { continue }" in gesture
      and "recognizer === selectionDragTracker" in markdown
      and "(selectedTextRange?.isEmpty ?? true) && selectedRange.length == 0" in markdown,
      "only the exact inactive Markdown selection observer is ignored")
check("webSwipeVeto" in web and "!scroll.isZooming" in web and "webSwipeHasCompetition" in web
      and "pan.state == .ended" in web and "UIScreenEdgePanGestureRecognizer" in web,
      "WebApp commits on release, protects native competing content and retains edge path")

check("CodeBlockContainerView: UIView, ChatSwipeBackExcluded" in read(ROOT / "src/ios/Views/Chat/Markdown/Attachments/CodeBlockAttachment.swift"),
      "whole code card vetoes content swipe")
check("TableScrollView: UIScrollView, UIScrollViewDelegate, ChatSwipeBackExcluded" in read(ROOT / "src/ios/Views/Chat/Markdown/Attachments/Table/TableScrollView.swift"),
      "table vetoes content swipe even before content size is measured")
check("pan.state == .ended && release == .commit" in gesture,
      "cancelled touch cannot commit even at high progress")
check("VoiceModePreference.shared.isCapturing" in gesture, "active recording vetoes content swipe")

print("chat swipe back: public API only")
forbidden = [
    "interactivePopGestureRecognizer",
    "value(forKey:",
    "perform(",
    "objc_msgSend",
    "method_exchangeImplementations",
    "class_replaceMethod",
    "class_addMethod",
    "swizzle",
    "_UINavigation",
    "UIScreenEdgePanGestureRecognizer",
    "sendActions(for:",
    "UIEvent(",
    "UITouch(",
]
for token in forbidden:
    check(token not in gesture_code, f"gesture file does not use `{token}`")
private_selectors = re.findall(r'Selector\("(_[A-Za-z]+)', gesture_code)
check(not private_selectors, f"no private selectors ({private_selectors})")
check("objc_setAssociatedObject" in gesture, "uses public associated objects for registry only")

print("chat swipe back: navigation semantics")
check("nav.popViewController(animated: true)" in gesture, "pop goes through the public popViewController(animated: true)")
check("animated: false" not in gesture.split("nav.popViewController")[-1][:40] if "nav.popViewController" in gesture else True,
      "pop is never animated: false (the glass handoff needs a real transition)")
check("UIPercentDrivenInteractiveTransition" in gesture, "percent-driven interactive transition")
check("setViewControllers" not in gesture, "never rewrites the stack wholesale")
check("UINavigationControllerDelegate" in gesture, "wraps the nav delegate")
check("override func responds(to" not in gesture_code and "forwardingTarget(for:" not in gesture_code,
      "no non-isolated NSObject override (Swift 6 strict concurrency)")
check(gesture.count("wrapDelegateIfNeeded()") == 2 and "restoreDelegate()" in gesture,
      "proxy is scoped to the actual custom pop, not idle or native navigation")
check("willShow viewController: UIViewController" in gesture_code
      and "previous?.navigationController?(navigationController, willShow:" in gesture_code,
      "willShow is forwarded to the previous delegate (SwiftUI path stays coherent)")
check("didShow viewController: UIViewController" in gesture_code
      and "previous?.navigationController?(navigationController, didShow:" in gesture_code,
      "didShow is forwarded to the previous delegate (path truncation after a swipe pop)")
check("navigationControllerSupportedInterfaceOrientations?(navigationController)" in gesture_code,
      "supported orientations are forwarded, not reset")
check(gesture_code.count("func navigationController(") == 4,
      "proxy implements willShow, didShow and the two transition questions")
check("previous?.navigationController?" in gesture, "previous delegate is consulted first for other operations")
check("handleStackTransition" in chrome, "existing glass coordinator stack hook still present")
check("nagramSettings_" not in gesture, "no dependency on the glass swizzle internals")

print("chat swipe back: gesture arbitration")
check("defersToHorizontalContent" in gesture and "defersToHorizontalContent" in policy,
      "horizontally scrollable children keep the drag")
check("rowDeclaresSwipeActions" in gesture, "row swipe actions are detected")
check("UICollectionViewDelegate.collectionView(_:trailingSwipeActionsConfigurationForItemAt:)" not in gesture,
      "no unavailable UIKit collection delegate selector")
check("responds(to: #selector(UITableViewDelegate.tableView(_:trailingSwipeActionsConfigurationForRowAt:))" in gesture,
      "table-view swipe actions are a declaration check only")
check("func collectionView(_ collectionView: UICollectionView, trailingSwipeActionsConfigurationForItemAt" not in gesture,
      "swipe-action configuration closures are never invoked (no side effects)")
check("hasCompetingGesture" in gesture and "guard recognizer.state == .began || recognizer.state == .changed" in gesture,
      "a descendant gesture that already began wins")
check("isVerticalScrollerPan" in gesture and "shouldBeRequiredToFailBy" in gesture,
      "vertical pans wait for intent instead of running simultaneously")
check("shouldRecognizeSimultaneouslyWith" not in gesture_code and "setContentOffset" not in gesture_code
      and not re.search(r"\.isScrollEnabled\s*=\s*(true|false)", gesture_code),
      "no scroll mutation or simultaneous-scrolling escape hatch")
check("pan.rawTranslation.x" in gesture and "recognizer.translation(in:" not in gesture_code,
      "exact same touch origin drives intent and first update")
check("onStarted" in gesture and "self.updateProgress(driver)" in gesture,
      "the accepted driver receives the initial progress from its start callback")
check("feedChrome(.began)\n        let popped = nav.popViewController" in gesture
      and "chatContentSwipe" in chrome and "fixedChromePopGesture(changed: state" in chrome,
      "custom pan feeds the same fixed chrome lifecycle before UIKit pop")
check(".curveLinear" in gesture and "completionSpeed = fallbackSpeed" in gesture
      and "let curve = NagramPageReleaseSpring(" in gesture,
      "drag stays linear; release uses the spring or the accessibility UIKit fallback")
check("isExcludedView" in gesture and "UITextField" in gesture and "UITextView" in gesture,
      "text fields / active text selections never start a pop")
check("view is UIControl" in gesture, "controls keep their drags")
check("UIDatePicker" in gesture and "UISlider" in gesture, "sliders/pickers keep their drags")
check("cancelsTouchesInView = true" in gesture, "a recognized swipe cancels pending content touches")
check("delaysTouchesBegan = false" in gesture, "the content is not delayed behind the pan")
check("maximumNumberOfTouches = 1" in gesture, "single-finger only")

print("chat swipe back: no side effects on sessions/folders/navigationPath")
policy_code = code_only(policy)
for token in ("ChatStore", "SessionBadgeStore", "navigationPath", "selectedSessionId", "Folders", "folder"):
    check(token not in gesture_code and token not in policy_code,
          f"feature code never touches `{token}` (comments may explain it)")

print("")
if failures:
    print(f"chat_swipe_back_regression: {len(failures)}/{checks} checks FAILED")
    for failure in failures:
        print(f"  - {failure}")
    sys.exit(1)

print(f"chat_swipe_back_regression: {checks} checks passed")
