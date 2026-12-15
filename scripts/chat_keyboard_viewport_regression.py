#!/usr/bin/env python3
"""Run the production keyboard geometry on Linux or macOS (no UIKit)."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
scroll = (root / 'src/ios/Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Scroll.swift').read_text()
geometry = scroll.split('enum KeyboardViewportGeometry {', 1)[1].split('\n@MainActor\n', 1)[0]
scenario = '''
func check(_ name: String, model: CGFloat, visible: CGFloat, content: CGFloat = 1200,
           base: CGFloat = 80, safe: CGFloat = 0, offset: CGFloat, reserve: CGFloat) {
    let result = KeyboardViewportGeometry.follow(content: content, modelHeight: model,
        visibleHeight: visible, base: base, safeBottom: safe, top: -10)
    precondition(result.offset == offset && result.reserve == reserve, name)
    print("PASS: " + name)
}
check("show: old visible height despite new model height", model: 500, visible: 800, offset: 480, reserve: 0)
check("show: intermediate visible height", model: 500, visible: 650, offset: 630, reserve: 0)
check("show: final height", model: 500, visible: 500, offset: 780, reserve: 0)
check("hide: no early clamp to the grown model viewport", model: 800, visible: 500, offset: 780, reserve: 300)
check("hide: reserve drains with the viewport", model: 800, visible: 650, offset: 630, reserve: 150)
check("hide: home-indicator inset counted once", model: 800, visible: 800, base: 46, safe: 34, offset: 480, reserve: 0)
check("short list: preserve the top limit", model: 800, visible: 650, content: 120, offset: -10, reserve: 150)
check("real composer resize is reflected in the same calculation", model: 800, visible: 650, base: 42, offset: 592, reserve: 150)
for bits in 0..<8 {
    let pin = KeyboardViewportGeometry.mayPin(auto: bits & 1 != 0, interacting: bits & 2 != 0, otherOwner: bits & 4 != 0)
    precondition(pin == (bits == 1))
}
for take in [CGFloat(0), 10, 38] {
    let height = KeyboardViewportGeometry.heightOverride(live: 74, committed: 112, absorbed: take)
    for preview in [CGFloat(0), 70] {
        let padBeforeCommit = (height ?? 112) + preview + 8 - take
        let padAfterCommit = 74 + preview + 8
        precondition(padBeforeCommit == padAfterCommit, "debounce must not replay shrink")
    }
}
precondition(KeyboardViewportGeometry.heightOverride(live: 112, committed: 112, absorbed: 0) == nil)
precondition(KeyboardViewportGeometry.heightOverride(live: 0, committed: 112, absorbed: 0) == nil)
precondition(KeyboardViewportGeometry.heightOverride(live: 112, committed: 74, absorbed: 0) == 112)
print("KEYBOARD_OWNER_PASS truthTable=8 liveLedger=9")
'''
with tempfile.TemporaryDirectory(prefix='chat-keyboard-') as work:
    main = Path(work) / 'main.swift'
    main.write_text('import Foundation\n#if canImport(CoreGraphics)\nimport CoreGraphics\n#endif\nenum KeyboardViewportGeometry {' + geometry + scenario)
    binary = Path(work) / 'geometry'
    subprocess.run(['swiftc', '-swift-version', '5', str(main), '-o', str(binary)], cwd=work, check=True)
    subprocess.run([str(binary)], cwd=work, check=True)

assert 'keyboardDidShowNotification' not in scroll
assert 'keyboardDidHideNotification' not in scroll
assert 'handleKeyboardDidSettle' not in scroll
assert 'if hasComposerKeyboardTransition { return false }' in scroll
# Integration contracts: these are the production callers, not a separately
# maintained reproduction of the keyboard logic. The Swift cases above check
# geometry; these also cover who may write an offset and which layer animates.
a = root / 'src/ios/Views/Chat/AIChatView'
p = root / 'src/ios/Agent/MessageList/CollectionViewMessageListV3'
chat = (a / 'AIChatView.swift').read_text()
body = chat.split('// [UI-261025-06] verticalBarComposerOffset:', 1)[1].split('.sheet(item: $helperSheetTarget)', 1)[0]
keyboard_callbacks = chat.split('.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification))', 1)[1].split('.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification))', 1)[0]
list_view = (p / 'CollectionViewMessageListV3.swift').read_text()
preview = (p / 'Coordinator/MessageListV3Coordinator+PreviewTuck.swift').read_text()
delegate = (p / 'Coordinator/MessageListV3Coordinator+ScrollViewDelegate.swift').read_text()
checks = {
    'composer dock must not animate its changing whole-stack layout with a spring': 'value: composerCompactState.isEditingLayout' not in body,
    'keyboard callbacks must not launch another positional animation': 'withAnimation' not in keyboard_callbacks,
    'composer inset resize may not reacquire scrolling during drag or keyboard ownership': 'canRepinAfterComposerResize(cv' in list_view,
    'drag settle must not re-acquire from an intermediate keyboard viewport': 'if atBottom, !hasComposerKeyboardTransition' in delegate,
    'preview must arbitrate with the same keyboard owner': 'if hasComposerKeyboardTransition' in preview,
    'keyboard still accounts for live inset when it does not own the offset': 'if hasComposerKeyboardTransition {' in scroll and 'if keyboardFollowsBottom, abs(frame.offset' in scroll,
}
failures = [name for name, passed in checks.items() if not passed]
assert not failures, '\n'.join(failures)
print(f'CHAT_KEYBOARD_VIEWPORT_PASS cases=8 wiring={4+len(checks)}')
