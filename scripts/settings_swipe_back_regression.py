#!/usr/bin/env python3
"""Compile-check and logic-test the Settings content swipe back.

[T-settings-content-swipe-back] Runs on any machine with a Swift toolchain (no
Xcode, no simulator, no device):

  1. `swiftc -parse` on every file the feature touches (syntax of the real
     shipped sources).
  2. Executes `SettingsSwipeBackPolicy` for real: axis arbitration, commit /
     cancel, veto order and child-interaction deferral.
  3. Static wiring assertions: root dismissal is the *real* interactive
     `dismiss(animated:)` owned by the existing `NagramHorizontalSlideCover`,
     the content drag is adopted only by the Settings root marker, the pushed
     pages use `ChatSwipeBackInstaller(allowSettingsStack: true)`, the root and
     the pushed gesture can never run together, and no private API is used.

Exit code 0 = everything passed.
"""
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
POLICY = ROOT / "src/ios/Views/ContentView/Support/SettingsSwipeBackPolicy.swift"
CHROME = ROOT / "src/ios/Views/ContentView/Support/SettingsSwipeBackChrome.swift"
SHEET = ROOT / "src/ios/Views/Settings/SettingsSheet.swift"
NAGRAM = ROOT / "src/ios/Views/ContentView/Support/NagramSettingsChrome.swift"
CHAT_SWIPE = ROOT / "src/ios/Views/Chat/AIChatView/Support/ChatSwipeBackGesture.swift"
TESTS = ROOT / "scripts/settings-swipe-back-tests/main.swift"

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
    return result.returncode == 0, (result.stderr or "").strip()


print("1. Swift parse")
for path in (POLICY, CHROME, SHEET, NAGRAM):
    ok, err = parse_only(path)
    check(ok, f"swiftc -parse {path.relative_to(ROOT)}")
    if not ok:
        print(err)

print("2. SettingsSwipeBackPolicy logic")
with tempfile.TemporaryDirectory() as tmp:
    binary = pathlib.Path(tmp) / "settings-swipe"
    build = subprocess.run(
        ["swiftc", str(POLICY), str(TESTS), "-o", str(binary)],
        capture_output=True,
        text=True,
    )
    if build.returncode != 0:
        print(build.stderr)
        check(False, "policy tests compile")
    else:
        check(True, "policy tests compile")
        run = subprocess.run([str(binary)], capture_output=True, text=True)
        tail = [line for line in run.stdout.splitlines() if line.startswith(("PASS", "FAIL"))]
        check(run.returncode == 0, f"policy tests run ({tail[-1] if tail else 'no summary'})")

print("3. Wiring")
policy = code_only(read(POLICY))
chrome = code_only(read(CHROME))
sheet = code_only(read(SHEET))
nagram = code_only(read(NAGRAM))
chat = code_only(read(CHAT_SWIPE))

# Root: the existing full-screen cover keeps owning the transition.
check("vc.dismiss(animated: true)" in nagram, "root dismissal is a real dismiss(animated:)")
check("UIPercentDrivenInteractiveTransition()" in nagram, "root dismissal is percent-driven (follows the finger)")
check("func adoptSettingsContentDrag()" in nagram, "the cover delegate exposes the Settings content drag")
check("contentPan = pan" in nagram, "the content drag replaces the pan on the presented page only")
check("Self.canBeginRootDismiss(in: vc)" in nagram, "content drag requires the settings root page")
check("viewControllers.count > 1" in nagram, "pushed pages are never dismissed by the root gesture")
check("SettingsSwipeBackHitTest.isExcluded" in nagram, "the delegate consults the horizontal/editable veto")
check("SettingsSwipeBackPolicy.release" in nagram, "commit/cancel comes from the policy layer")
check("lockScrollViews(pendingLockTargets)" in nagram, "the settings list is frozen while the page follows the finger")

# Adoption is Settings-only: `attach(to:)` must not install the content drag.
attach_body = nagram.split("func attach(to viewController: UIViewController) {", 1)
check(len(attach_body) == 2, "cover delegate still attaches normally")
if len(attach_body) == 2:
    body = attach_body[1].split("func detach()", 1)[0]
    check("SettingsSwipeBackPanRecognizer" not in body, "browser full-screen route keeps its existing pan")

# Root marker.
check("NagramHorizontalSlideTransitionDelegate" in chrome, "marker finds the slide cover's delegate")
check("delegate.adoptSettingsContentDrag()" in chrome, "marker adopts the content drag")
check("releaseSettingsContentDrag()" in chrome, "marker restores the cover when it goes away")
check("transitioningDelegate as? NagramHorizontalSlideTransitionDelegate" in chrome,
      "adoption is opt-in and a no-op for other presenters")
check("userInterfaceIdiom == .phone" in chrome, "content drag is phone-only")

# Horizontal / editable precedence.
for token, label in (
    ("view is UIControl", "every UIControl keeps its drag"),
    ("view is UITextField", "text fields keep their drag"),
    ("UIPickerView", "picker wheels keep their drag"),
    ("UIDatePicker", "date wheels keep their drag"),
    ("isPagingEnabled", "horizontal pagers keep their drag"),
    ("defersToHorizontalContent", "sideways scrollers keep their drag"),
    ("rowDeclaresSwipeActions", "row swipe actions keep their drag"),
):
    check(token in chrome, label)

# Direction arbitration lives in the pure policy, and the recognizer uses it.
check("SettingsSwipeBackPolicy.intent" in chrome, "recognizer uses the shared axis arbitration")
check("state = .failed" in chrome, "a vertical drag fails at once (the list keeps scrolling)")
check("super.touchesBegan" in chrome, "nothing is forwarded to UIKit before validation")
check("competingGestureProvider" in chrome, "a claimed descendant gesture wins")

# Pushed pages: chat-style pop, settings stack only.
check("ChatSwipeBackInstaller(allowSettingsStack: true)" in sheet,
      "pushed settings pages mount the chat-style content pop")
check("SettingsSwipeBackRootMarker()" in sheet, "the settings root mounts the content-drag marker")
check("userInterfaceIdiom == .phone" in sheet, "both mounts are phone-only")
browser = code_only(read(ROOT / "src/ios/Agent/BrowserUse/BrowserSheetView.swift"))
check("isFullScreen: { $0 == .settings }" in code_only(read(ROOT / "src/ios/Views/ContentView/ContentView.swift")),
      "Settings is the full-screen route")
check("isFullScreen(item) && !usesRaisedPanel(for: item)" in browser,
      "the horizontal cover serves every non-browser full-screen route")
check("isBrowser(item)" in browser.split("private func usesRaisedPanel", 1)[-1].split("private func usesHorizontalFullScreen", 1)[0],
      "glass-off / iOS 26 raised panel applies to the browser only")
check("var allowSettingsStack" in chat and "allowSettingsStack: allowSettingsStack" in chat,
      "the installer supports the settings stack")

# The sheet keeps everything else it owned before.
check("applyPendingDeepLink()" in sheet, "deep links still push settings destinations")
check("pendingSettingsTarget" in sheet, "the deep-link target is still consumed by the sheet")
check("navPath" in sheet, "the navigation path is untouched")
check("dismiss()" in sheet, "the Done button still dismisses for real")

# No private API anywhere in the new or touched files.
private_markers = (
    "interactivePopGestureRecognizer",
    "value(forKey: \"_",
    "_UIPercentDriven",
    "_UINavigationBar",
    "swizzl",
)
for name, text in (("policy", policy), ("chrome", chrome), ("sheet", sheet)):
    for marker in private_markers:
        check(marker not in text, f"{name}: no {marker}")

# The pure policy must stay UIKit-free so it keeps compiling on Linux.
check("import UIKit" not in policy, "policy layer stays UIKit-free")
check("import SwiftUI" not in policy, "policy layer stays SwiftUI-free")

print("")
if failures:
    print(f"FAIL {len(failures)}/{checks} checks")
    for item in failures:
        print(f"  - {item}")
    sys.exit(1)
print(f"PASS {checks} checks")
