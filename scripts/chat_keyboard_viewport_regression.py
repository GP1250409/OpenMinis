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
'''
with tempfile.TemporaryDirectory(prefix='chat-keyboard-') as work:
    main = Path(work) / 'main.swift'
    main.write_text('import Foundation\nenum KeyboardViewportGeometry {' + geometry + scenario)
    binary = Path(work) / 'geometry'
    subprocess.run(['swiftc', '-swift-version', '5', str(main), '-o', str(binary)], cwd=work, check=True)
    subprocess.run([str(binary)], cwd=work, check=True)

assert 'keyboardDidShowNotification' not in scroll
assert 'keyboardDidHideNotification' not in scroll
assert 'handleKeyboardDidSettle' not in scroll
assert 'if hasKeyboardBottomPin { return false }' in scroll
print('CHAT_KEYBOARD_VIEWPORT_PASS cases=8 wiring=4')
