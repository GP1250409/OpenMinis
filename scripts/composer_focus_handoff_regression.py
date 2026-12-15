#!/usr/bin/env python3
"""Execute production ComposerFocusSyncGate + ComposerCompactMorphGeometry and verify contracts without UIKit."""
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
assert "// BEGIN ComposerCompactMorphGeometry\n" in compact_layout and "// END ComposerCompactMorphGeometry" in compact_layout

# ComposerCompactLayout.swift is Foundation-only, so compile it directly alongside the gate.
compact_src = compact_layout.replace("import Foundation", "")

swift_driver = """
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

""" + compact_src + "\n" + gate_src + """

func runAll() -> Int {
var checks = 0
func expect(_ name: String, _ cond: Bool) {
    precondition(cond, "FAILED: " + name)
    checks += 1
}

// 1. Exact WeChat Keyboard (UIInputViewController.dismissKeyboard) two-tap bug scenario:
do {
    var gate = ComposerFocusSyncGate()
    var lastRequested: Bool? = true
    var hasFocus = true

    hasFocus = false
    gate.noteExternalResign(hadBindingTrue: true)
    lastRequested = false
    expect("external resign arms awaitingResignEcho", gate.awaitingResignEcho)

    let staleWants = true
    let staleChanged = lastRequested != staleWants
    lastRequested = staleWants
    let staleTicket = gate.evaluateUpdate(wantsFocus: staleWants, hasFocus: hasFocus, requestChanged: staleChanged)
    expect("stale updateUIView(true) after external resign is absorbed", staleTicket == nil)
    expect("still awaiting SwiftUI false echo", gate.awaitingResignEcho)

    let echoWants = false
    let echoChanged = lastRequested != echoWants
    lastRequested = echoWants
    let echoTicket = gate.evaluateUpdate(wantsFocus: echoWants, hasFocus: hasFocus, requestChanged: echoChanged)
    expect("SwiftUI false echo clears awaitingResignEcho without redundant resign", echoTicket == nil && !gate.awaitingResignEcho)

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
    let t2 = gate.evaluateUpdate(wantsFocus: false, hasFocus: false, requestChanged: true)
    expect("false while unfocused emits no resign ticket", t2 == nil)
    expect("earlier become ticket rejected with stale binding",
           !gate.shouldExecuteAsyncBecome(ticket: t1!, currentBinding: true, hasFocus: false))
    expect("earlier become ticket rejected when binding false",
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

// 7. Bottom-anchored compact morph geometry: 0.0pt bottom drift, C0 continuity on
//    mid-flight reversal across shell height, floating tool preview, and single-line text.
do {
    expect("collapse finishes well ahead of 250ms keyboard drop",
           ComposerCompactMorphGeometry.collapseDuration > 0 && ComposerCompactMorphGeometry.collapseDuration <= 0.18)
    expect("expand matches keyboard rise cleanly",
           ComposerCompactMorphGeometry.expandDuration >= 0.20 && ComposerCompactMorphGeometry.expandDuration <= 0.25)

    let dockBottom: CGFloat = 832
    let idleH = ComposerCompactLayout.idleMinHeight       // 54
    let editH = ComposerCompactLayout.editingMinHeight    // 92

    for step in 0...100 {
        let p = CGFloat(step) / 100.0
        let hEdit = ComposerCompactMorphGeometry.shellHeight(boundsHeight: editH, progress: p, isEditing: true, enabled: true)
        let hIdle = ComposerCompactMorphGeometry.shellHeight(boundsHeight: idleH, progress: p, isEditing: false, enabled: true)
        let expectedH = idleH + (editH - idleH) * p
        expect("shell height C0 continuous at step \\(step)",
               abs(hEdit - expectedH) < 0.0001 && abs(hIdle - expectedH) < 0.0001)

        // Bottom edge must be pinned identically to dockBottom on every frame (0.0pt drift).
        let yEdit = ComposerCompactMorphGeometry.shellOriginY(boundsMaxY: dockBottom, shellHeight: hEdit)
        let yIdle = ComposerCompactMorphGeometry.shellOriginY(boundsMaxY: dockBottom, shellHeight: hIdle)
        expect("shell bottom pinned at dockBottom at step \\(step)",
               abs((yEdit + hEdit) - dockBottom) < 0.0001 && abs((yIdle + hIdle) - dockBottom) < 0.0001)

        // Floating tool preview sits on the live card top edge with C0 continuity.
        let previewBaseEdit = dockBottom - editH
        let previewBaseIdle = dockBottom - idleH
        let previewEdit = previewBaseEdit + ComposerCompactMorphGeometry.floatingPreviewOffsetY(progress: p, isEditing: true, enabled: true)
        let previewIdle = previewBaseIdle + ComposerCompactMorphGeometry.floatingPreviewOffsetY(progress: p, isEditing: false, enabled: true)
        expect("floating preview tracks live shell top at step \\(step)",
               abs(previewEdit - yEdit) < 0.0001 && abs(previewIdle - yIdle) < 0.0001)

        // Single-line text center from bottom is C0 continuous across mid-flight reversal.
        let textCenterEdit = (71.5) - ComposerCompactMorphGeometry.editorVerticalOffset(progress: p, isEditing: true, enabled: true, isSingleLine: true)
        let textCenterIdle = (27.0) - ComposerCompactMorphGeometry.editorVerticalOffset(progress: p, isEditing: false, enabled: true, isSingleLine: true)
        expect("single-line editor center C0 continuous at step \\(step)",
               abs(textCenterEdit - textCenterIdle) < 0.0001)
    }

    // Middle controls disappear early during collapse (p <= 0.35 => opacity == 0) and reach 1 at p == 1.
    expect("middle controls invisible at p=0.35", ComposerCompactMorphGeometry.middleControlsOpacity(progress: 0.35, enabled: true) == 0)
    expect("middle controls full at p=1", ComposerCompactMorphGeometry.middleControlsOpacity(progress: 1.0, enabled: true) == 1)
    // Multiline text and disabled (iPad/Mac) modes emit zero offset/extraTop.
    expect("multiline editor offset is 0",
           ComposerCompactMorphGeometry.editorVerticalOffset(progress: 0.5, isEditing: false, enabled: true, isSingleLine: false) == 0)
    expect("disabled compact mode emits 0 extraTop",
           ComposerCompactMorphGeometry.shellExtraTop(progress: 0.5, isEditing: false, enabled: false) == 0)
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

# Wiring assertions across ChatInputBar + bottom-anchored compact morph layout:
dock_slice = ai_chat.split("// [UI-261025-06] verticalBarComposerOffset:", 1)[1].split(".sheet(item: $helperSheetTarget)", 1)[0]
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
    "bottom-anchored shell layout pins shell originY to bounds.maxY - shellH and disables child implicit animations":
        "struct ComposerBottomAnchoredShellLayout: Layout" in controls
        and "ComposerCompactMorphGeometry.shellOriginY(boundsMaxY: bounds.maxY, shellHeight: shellH)" in controls
        and "if enabled { txn.animation = nil }" in controls,
    "compact card uses ComposerBottomAnchoredMorphContainer with finite collapse/expand animation (no center-scaled spring)":
        "ComposerBottomAnchoredMorphContainer(" in input_bar
        and "composerCompactMorphAnimation(expanding: state.isEditingLayout)" in input_bar
        and "morphSpringResponse" not in compact_layout
        and "value: composerCompactState.isEditingLayout" not in dock_slice,
    "floatingToolPreview stays aligned with live card top edge via ComposerFloatingPreviewLiftModifier":
        "ComposerFloatingPreviewLiftModifier(" in ai_chat,
}

failed = [k for k, v in wiring.items() if not v]
assert not failed, "WIRING FAILED:\n" + "\n".join(failed)
print(f"COMPOSER_FOCUS_HANDOFF_PASS swift=5,6 wiring={len(wiring)}")
