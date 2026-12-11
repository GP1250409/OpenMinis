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
check(layout.count("ChatSwipeBackInstaller()") == 1, "installer mounted exactly once (stackLayout)")
stack_section = layout[layout.index("var stackLayout"):layout.index("MARK: - Detail View")]
check("ChatSwipeBackInstaller()" in stack_section,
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
check("ChatSwipeBackInstaller(allowSettingsStack: true)" in read(ROOT / "src/ios/Views/Settings/SettingsSheet.swift"),
      "Settings opts in through its own installer, not the Home stack")
check("allowSettingsStack && nav.viewControllers.count > 1" in gesture,
      "Settings subpages pop while the root keeps separate dismissal")

check("CodeBlockContainerView: UIView, ChatSwipeBackExcluded" in read(ROOT / "src/ios/Views/Chat/Markdown/Attachments/CodeBlockAttachment.swift"),
      "whole code card vetoes content swipe")
check("TableScrollView: UIScrollView, UIScrollViewDelegate, ChatSwipeBackExcluded" in read(ROOT / "src/ios/Views/Chat/Markdown/Attachments/Table/TableScrollView.swift"),
      "table vetoes content swipe even before content size is measured")
check("if recognizer.state == .ended, release == .commit" in gesture,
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
check("handleStackTransition" in chrome, "existing glass coordinator hook still present (unchanged file)")
check("nagramSettings_" not in gesture, "no dependency on the glass swizzle internals")

print("chat swipe back: gesture arbitration")
check("defersToHorizontalContent" in gesture and "defersToHorizontalContent" in policy,
      "horizontally scrollable children keep the drag")
check("rowDeclaresSwipeActions" in gesture, "row swipe actions are detected")
for path in (GESTURE, ROOT / "src/ios/Views/ContentView/Support/SettingsSwipeBackChrome.swift",
             ROOT / "src/ios/Views/ContentView/Support/HomeSettingsEdgeSwipe.swift"):
    check("SwipeActionsConfigurationForItemAt:" not in read(path),
          f"{path.name}: no non-existent collection delegate selectors")
check("responds(to: #selector(UITableViewDelegate.tableView(_:trailingSwipeActionsConfigurationForRowAt:))" in gesture,
      "table-view swipe actions are a declaration check only")
check("func collectionView(_ collectionView: UICollectionView, trailingSwipeActionsConfigurationForItemAt" not in gesture,
      "swipe-action configuration closures are never invoked (no side effects)")
check("hasCompetingGesture" in gesture and "yieldsToCompetingGesture" in policy,
      "a descendant gesture that already began wins")
check("isToleratedVerticalScrollerPan" in gesture, "only the message list's vertical pan may be overtaken")
check("scrollView.isScrollEnabled = false" in gesture and "scrollView.isScrollEnabled = true" in gesture,
      "the overtaken scroller is locked and restored")
check("isExcludedView" in gesture and "UITextField" in gesture and "UITextView" in gesture,
      "text fields / active text selections never start a pop")
check("view is UIControl" in gesture, "controls keep their drags")
check("UIDatePicker" in gesture and "UISlider" in gesture, "sliders/pickers keep their drags")
check("cancelsTouchesInView = false" in gesture, "touches are not cancelled under the content")
check("delaysTouchesBegan = false" in gesture, "the content is not delayed behind the pan")
check("maximumNumberOfTouches = 1" in gesture, "single-finger only")

print("chat swipe back: no side effects on sessions/folders/navigationPath")
policy_code = code_only(policy)
for token in ("ChatStore", "SessionBadgeStore", "navigationPath", "selectedSessionId", "Folders", "folder"):
    check(token not in gesture_code and token not in policy_code,
          f"feature code never touches `{token}` (comments may explain it)")

print("chat swipe back: unchanged neighbours")
porcelain = subprocess.run(
    ["git", "status", "--porcelain"], cwd=ROOT, capture_output=True, text=True
).stdout.splitlines()
changed_paths = {line[3:] for line in porcelain if len(line) > 3}
allowed = {
    "src/ios/Views/Chat/AIChatView/Support/ChatSwipeBackPolicy.swift",
    "src/ios/Views/Chat/AIChatView/Support/ChatSwipeBackGesture.swift",
    "src/ios/Views/Chat/AIChatView/AIChatView.swift",
    "src/ios/Views/Chat/Markdown/Attachments/CodeBlockAttachment.swift",
    "src/ios/Views/Chat/Markdown/Attachments/Table/TableScrollView.swift",
    "src/ios/Views/ContentView/ContentView+Layout.swift",
    "scripts/chat-swipe-back-tests/main.swift",
    "scripts/chat_swipe_back_regression.py",
    "scripts/settings_swipe_back_regression.py",
    "src/ios/MinisTests/Standalone/ComposerPlaceholderWrapTests.swift",
    "docs/minismod/HANDOFF-20261210-CHAT-SWIPE-BACK.md",
    "docs/minismod/MOD-CHANGELOG.md",
    "src/ios/Localizable.xcstrings",
    "src/ios/Views/Chat/AIChatView/AIChatView+ComposerControls.swift",
    "src/ios/Views/Chat/ChatInputBar.swift",
    "src/ios/Views/ContentView/Support/HomeSettingsEdgeSwipe.swift",
    "src/ios/Views/ContentView/Support/NagramSettingsChrome.swift",
    "src/ios/Views/ContentView/Support/SettingsSwipeBackChrome.swift",
    "src/ios/Views/ContentView/Support/SettingsSwipeBackPolicy.swift",
    "src/ios/Views/Settings/SettingsSheet.swift",
    "src/ios/Views/ContentView/Sidebar/NativeAccordionList.swift",
    "src/ios/WebApp/WebAppWebViewController.swift",
}
unexpected = {
    path for path in changed_paths
    if path not in allowed and not path.startswith("docs/") and not path.startswith(("scripts/chat-swipe-back-tests", "scripts/settings-swipe-back-tests"))
}
check(not unexpected, f"no unrelated file touched ({sorted(unexpected)})")
check("adoptSettingsContentDrag()" in chrome,
      "settings root attaches its dismissal drag via the cover delegate")

print("")
if failures:
    print(f"chat_swipe_back_regression: {len(failures)}/{checks} checks FAILED")
    for failure in failures:
        print(f"  - {failure}")
    sys.exit(1)

print(f"chat_swipe_back_regression: {checks} checks passed")
