#!/usr/bin/env python3
"""Execute the production ComposerFocusSyncGate and verify focus/morph contracts without UIKit."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
chat_dir = root / "src/ios/Views/Chat"
bar = (chat_dir / "ChatInputBar.swift").read_text()
controls = (chat_dir / "AIChatView/AIChatView+ComposerControls.swift").read_text()
input_bar = (chat_dir / "AIChatView/AIChatView+InputBar.swift").read_text()
ai_chat = (chat_dir / "AIChatView/AIChatView.swift").read_text()
compact_layout = (chat_dir / "AIChatView/Composer/ComposerCompactLayout.swift").read_text()

assert "// BEGIN ComposerFocusSyncGate\n" in bar and "// END ComposerFocusSyncGate" in bar
gate_src = bar.split("// BEGIN ComposerFocusSyncGate\n", 1)[1].split("// END ComposerFocusSyncGate", 1)[0]

swift_driver = """
import Foundation

""" + gate_src + """

func runAll() -> Int {
var checks = 0
func expect(_ name: String, _ cond: Bool) {
    precondition(cond, "FAILED: " + name)
    checks += 1
}

// 1. Exact WeChat Keyboard (UIInputViewController.dismissKeyboard) two-tap bug scenario:
//    Before tap #1: focused = true, binding = true, lastRequested = true.
//    Tap #1 triggers external resign -> textViewDidEndEditing writes binding = false (async in SwiftUI)
//    and sets lastRequested = false immediately.
//    Before SwiftUI delivers binding = false, keyboard safe-area layout calls updateUIView with stale binding = true.
do {
    var gate = ComposerFocusSyncGate()
    var lastRequested: Bool? = true
    var hasFocus = true

    // External resign fires:
    hasFocus = false
    gate.noteExternalResign(hadBindingTrue: true)
    lastRequested = false
    expect("external resign arms awaitingResignEcho", gate.awaitingResignEcho)

    // Stale updateUIView(wantsFocus: true) runs during safe-area pass:
    let staleWants = true
    let staleChanged = lastRequested != staleWants
    lastRequested = staleWants
    let staleTicket = gate.evaluateUpdate(wantsFocus: staleWants, hasFocus: hasFocus, requestChanged: staleChanged)
    expect("stale updateUIView(true) after external resign is absorbed (no becomeFirstResponder)", staleTicket == nil)
    expect("still awaiting SwiftUI false echo", gate.awaitingResignEcho)

    // SwiftUI finally delivers binding = false:
    let echoWants = false
    let echoChanged = lastRequested != echoWants
    lastRequested = echoWants
    let echoTicket = gate.evaluateUpdate(wantsFocus: echoWants, hasFocus: hasFocus, requestChanged: echoChanged)
    expect("SwiftUI false echo clears awaitingResignEcho without redundant resign", echoTicket == nil && !gate.awaitingResignEcho)

    // Later user tap sets binding = true:
    let nextWants = true
    let nextChanged = lastRequested != nextWants
    lastRequested = nextWants
    let nextTicket = gate.evaluateUpdate(wantsFocus: nextWants, hasFocus: hasFocus, requestChanged: nextChanged)
    expect("later real focus request succeeds", nextTicket != nil)
    expect("async become validates for fresh ticket",
           gate.shouldExecuteAsyncBecome(ticket: nextTicket!, currentBinding: true, hasFocus: false))
}

// 2. Queued async becomeFirstResponder invalidated by subsequent false update or external resign:
do {
    var gate = ComposerFocusSyncGate()
    let t1 = gate.evaluateUpdate(wantsFocus: true, hasFocus: false, requestChanged: true)
    expect("initial focus yields ticket", t1 != nil)
    // Before async runs, binding flips false:
    let t2 = gate.evaluateUpdate(wantsFocus: false, hasFocus: false, requestChanged: true)
    expect("false while unfocused emits no resign ticket", t2 == nil)
    expect("earlier become ticket is rejected even if binding were stale",
           !gate.shouldExecuteAsyncBecome(ticket: t1!, currentBinding: true, hasFocus: false))
    expect("earlier become ticket is rejected when binding is false",
           !gate.shouldExecuteAsyncBecome(ticket: t1!, currentBinding: false, hasFocus: false))
}

// 3. Queued async become invalidated by external resign right before it executes:
do {
    var gate = ComposerFocusSyncGate()
    let t1 = gate.evaluateUpdate(wantsFocus: true, hasFocus: false, requestChanged: true)!
    gate.noteExternalResign(hadBindingTrue: true)
    expect("external resign invalidates in-flight become ticket",
           !gate.shouldExecuteAsyncBecome(ticket: t1, currentBinding: true, hasFocus: false))
}

// 4. Direct user tap on UITextView while awaitingResignEcho clears the echo immediately:
do {
    var gate = ComposerFocusSyncGate()
    gate.noteExternalResign(hadBindingTrue: true)
    expect("armed", gate.awaitingResignEcho)
    gate.noteFocusAcquired()
    expect("direct tap clears awaitingResignEcho", !gate.awaitingResignEcho)
}

// 5. Cancelled back-swipe programmatic restore clears awaitingResignEcho and bumps generation:
do {
    var gate = ComposerFocusSyncGate()
    let old = gate.evaluateUpdate(wantsFocus: true, hasFocus: false, requestChanged: true)!
    gate.noteExternalResign(hadBindingTrue: true)
    gate.noteProgrammaticRestore()
    expect("restore clears awaitingResignEcho and supersedes old ticket",
           !gate.awaitingResignEcho && !gate.shouldExecuteAsyncBecome(ticket: old, currentBinding: true, hasFocus: false))
}

// 6. Async resign validation rejects stale resign after re-focus:
do {
    var gate = ComposerFocusSyncGate()
    let r = gate.evaluateUpdate(wantsFocus: false, hasFocus: true, requestChanged: true)!
    expect("resign ticket valid while binding false and focused",
           gate.shouldExecuteAsyncResign(ticket: r, currentBinding: false, hasFocus: true))
    let b = gate.evaluateUpdate(wantsFocus: true, hasFocus: true, requestChanged: true)
    expect("same-state refocus emits no ticket", b == nil)
    expect("resign ticket invalid once binding flipped back true",
           !gate.shouldExecuteAsyncResign(ticket: r, currentBinding: true, hasFocus: true))
}

return checks
}
let totalChecks = runAll()
print("COMPOSER_FOCUS_GATE_PASS checks=\\(totalChecks)")
"""

with tempfile.TemporaryDirectory(prefix="composer-focus-gate-") as work:
    src = Path(work) / "main.swift"
    bin_path = Path(work) / "gate"
    src.write_text(swift_driver)
    for ver in ("5", "6"):
        subprocess.run(["swiftc", "-swift-version", ver, str(src), "-o", str(bin_path)], cwd=work, check=True)
        out = subprocess.run([str(bin_path)], cwd=work, check=True, capture_output=True, text=True)
        assert "COMPOSER_FOCUS_GATE_PASS" in out.stdout, out.stdout

# Wiring assertions across ChatInputBar + compact morph layout:
wiring = {
    "updateUIView cancels pending focus work on false/awaiting echo":
        "coordinator.cancelPendingFocusSync()" in bar,
    "updateUIView validates async become ticket and current binding":
        "coordinator.focusGate.shouldExecuteAsyncBecome(" in bar,
    "updateUIView validates async resign ticket and current binding":
        "coordinator.focusGate.shouldExecuteAsyncResign(" in bar,
    "textViewDidEndEditing notifies focusGate and includes symmetric async binding fallback":
        "focusGate.noteExternalResign(hadBindingTrue: hadBindingTrue)" in bar
        and "guard let self, let textView, !textView.isFirstResponder," in bar,
    "textViewDidBeginEditing clears awaitingResignEcho and cancels pending focus work":
        "focusGate.noteFocusAcquired()" in bar,
    "cancelled swipe restore notifies focusGate":
        bar.count("focusGate.noteProgrammaticRestore()") >= 2,
    "single-identity compact body uses bottom-anchored ZStack with persistent controls":
        "ZStack(alignment: .bottom)" in controls
        and ".allowsHitTesting(showMiddle)" in controls
        and ".frame(minHeight: state.minHeight, alignment: .bottom)" in controls,
    "inner card morph uses critically damped spring (1.0) on card container, not outer dock":
        "static let morphSpringDamping: Double = 1.0" in compact_layout
        and ".animation(composerCompactEnabled ? composerCompactMorphAnimation : nil," in input_bar
        and "value: composerCompactState.isEditingLayout" not in ai_chat.split("// [UI-261025-06] verticalBarComposerOffset:", 1)[1].split(".sheet(item: $helperSheetTarget)", 1)[0],
}

failed = [k for k, v in wiring.items() if not v]
assert not failed, "WIRING FAILED:\n" + "\n".join(failed)
print(f"COMPOSER_FOCUS_HANDOFF_PASS swift=5,6 wiring={len(wiring)}")
