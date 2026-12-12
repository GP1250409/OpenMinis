#!/usr/bin/env python3
"""Execute the shipping drag lifecycle with a small UIKit-driver test double."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess

root = Path(__file__).resolve().parents[1]
chrome = (root / 'src/ios/Views/ContentView/Support/NagramSettingsChrome.swift').read_text()
a = chrome.index('@MainActor\nfinal class NagramCoverSwipeRequest')
b = chrome.index('\nextension View {', a)
policy = root / 'src/ios/Views/Chat/AIChatView/Support/ChatSwipeBackPolicy.swift'
source = '''import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@MainActor final class ChatSwipeBackDriver {
    enum Curve { case easeOut }
    var onStarted: (() -> Void)?
    var hasStarted = false
    var completionCurve: Curve? = nil
    var completionSpeed: CGFloat = 0
    var updates: [CGFloat] = []
    var endings: [Bool] = []
    func update(_ progress: CGFloat) { updates.append(progress) }
    func finish() { endings.append(true) }
    func cancel() { endings.append(false) }
    func simulateStart() {
        hasStarted = true
        let callback = onStarted
        onStarted = nil
        callback?()
    }
}
struct NagramHorizontalSlideAnimator { static let presentDuration: TimeInterval = 0.36 }
''' + chrome[a:b] + '''
@MainActor func run() {
    let request = NagramCoverSwipeRequest()
    precondition(!request.isReady && request.startSettings(width: 400, translation: 8) == nil)
    request.begin = { _ in false }
    precondition(request.startSettings(width: 400, translation: 8) == nil)
    request.begin = { _ in true }
    let drag = request.startSettings(width: 400, translation: 8)!
    precondition(drag.progress == 0.02 && drag.driver.updates.isEmpty)
    drag.driver.simulateStart()
    precondition(drag.driver.updates == [0.02])
    drag.update(translation: 120)
    drag.update(translation: 40)
    precondition(drag.driver.updates.suffix(2).elementsEqual([0.30, 0.10]))
    drag.settle(commit: false, velocity: -400)
    drag.settle(commit: true, velocity: 800)
    drag.update(translation: 400)
    precondition(drag.driver.updates.last == 0.10 && drag.driver.endings == [false])
    precondition(drag.driver.completionSpeed > 0.85)
    let late = request.startSettings(width: 400, translation: 8)!
    late.update(translation: 160)
    late.settle(commit: true, velocity: 900)
    precondition(late.driver.endings.isEmpty)
    late.driver.simulateStart()
    precondition(late.driver.updates == [0.4] && late.driver.endings == [true])
    let interrupted = request.startSettings(width: 400, translation: 8)!
    interrupted.settle(commit: false, velocity: 0)
    interrupted.driver.simulateStart()
    precondition(interrupted.driver.endings == [false])
    print("HOME_SETTINGS_DRAG_LIFECYCLE_PASS checks=10")
}
MainActor.assumeIsolated { run() }
'''
with TemporaryDirectory(prefix='home-settings-swipe-') as tmp:
    test = Path(tmp) / 'main.swift'
    exe = Path(tmp) / 'run'
    test.write_text(source)
    subprocess.run(['swiftc', '-swift-version', '6', str(policy), str(test), '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
