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
gesture = (root / 'src/ios/Views/Chat/AIChatView/Support/ChatSwipeBackGesture.swift').read_text()
x = gesture.index('@MainActor\nclass ChatSwipeBackDriver:')
y = gesture.index('/// The pop animator used', x)
driver = gesture[x:y].replace('@objc func step', 'func step').replace(
    'CADisplayLink(target: target, selector: #selector(FrameTarget.step(_:)))',
    'CADisplayLink(callback: { target.step($0) })')
root_driver = chrome[chrome.index('@MainActor\nprivate final class NagramSettingsDismissInteraction:'):
                     chrome.index('/// Manages `NagramHorizontalSlideAnimator`')]
source = '''import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
typealias CFTimeInterval = Double
protocol UIViewControllerContextTransitioning {}
struct TransitionContext: UIViewControllerContextTransitioning {}
@MainActor class UIPercentDrivenInteractiveTransition {
    enum Curve { case easeOut }
    var completionCurve: Curve? = nil
    var completionSpeed: CGFloat = 0
    var updates: [CGFloat] = []
    var endings: [Bool] = []
    func update(_ progress: CGFloat) { updates.append(progress) }
    func finish() { endings.append(true) }
    func cancel() { endings.append(false) }
    func startInteractiveTransition(_ context: UIViewControllerContextTransitioning) {}
    func simulateStart() { startInteractiveTransition(TransitionContext()) }
}
@MainActor enum UIAccessibility { static var isReduceMotionEnabled = false }
@MainActor final class UIImpactFeedbackGenerator {
    enum Style { case light }
    static var impacts = 0
    private var prepared = false
    init(style: Style) {}
    func prepare() { prepared = true }
    func impactOccurred() { precondition(prepared); Self.impacts += 1 }
}
@MainActor func CACurrentMediaTime() -> CFTimeInterval { 10 }
struct CAFrameRateRange: Equatable {
    var minimum: Float
    var maximum: Float
    var preferred: Float?
}
@MainActor final class CADisplayLink {
    static var last: CADisplayLink?
    private var tick: ((CADisplayLink) -> Void)?
    var targetTimestamp: CFTimeInterval = 10
    var preferredFrameRateRange = CAFrameRateRange(minimum: 0, maximum: 0, preferred: nil)
    init(callback: @escaping (CADisplayLink) -> Void) { tick = callback; Self.last = self }
    func invalidate() { tick = nil }
    func add(to: RunLoop, forMode: RunLoop.Mode) {}
    func fire(elapsed: CFTimeInterval) { targetTimestamp = 10 + elapsed; tick?(self) }
}
''' + driver + '''\nstruct NagramHorizontalSlideAnimator { static let presentDuration: TimeInterval = 0.36 }
''' + chrome[a:b] + root_driver + '''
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
    precondition(drag.driver.updates.last == 0.10 && drag.driver.endings.isEmpty)
    let homeLink = CADisplayLink.last!
    homeLink.fire(elapsed: 0.02)
    precondition(drag.driver.updates.last! < 0.10 && drag.driver.endings.isEmpty)
    homeLink.fire(elapsed: 0.6)
    homeLink.fire(elapsed: 0.7)
    precondition(drag.driver.updates.last == 0 && drag.driver.endings == [false])
    let late = request.startSettings(width: 400, translation: 8)!
    late.update(translation: 160)
    late.settle(commit: true, velocity: 900)
    precondition(late.driver.endings.isEmpty)
    precondition(UIImpactFeedbackGenerator.impacts == 0)
    late.driver.simulateStart()
    precondition(UIImpactFeedbackGenerator.impacts == 1)
    precondition(late.driver.updates == [0.4] && late.driver.endings.isEmpty)
    CADisplayLink.last!.fire(elapsed: 0.6)
    precondition(late.driver.updates.last == 1 && late.driver.endings == [true])
    let interrupted = request.startSettings(width: 400, translation: 8)!
    interrupted.settle(commit: false, velocity: 0)
    interrupted.driver.simulateStart()
    CADisplayLink.last!.fire(elapsed: 0.6)
    precondition(interrupted.driver.endings == [false])
    let root = NagramSettingsDismissInteraction()
    root.track(0.35)
    root.settle(progress: 0.4, velocityX: -400, width: 400, commit: false)
    precondition(root.updates.isEmpty && root.endings.isEmpty)
    root.simulateStart()
    precondition(root.updates == [0.4] && root.isSpringSettling)
    let rootLink = CADisplayLink.last!
    rootLink.fire(elapsed: 0.02)
    precondition(root.updates.last! < 0.4 && root.endings.isEmpty)
    root.invalidate(cancelIfActive: true)
    rootLink.fire(elapsed: 0.6)
    precondition(root.endings == [false] && !root.isSpringSettling)
    let direct = ChatSwipeBackDriver()
    direct.simulateStart()
    direct.update(0.42)
    UIAccessibility.isReduceMotionEnabled = true
    direct.settlePage(commit: true, velocityX: 300, width: 400, fallbackSpeed: 1.2)
    precondition(direct.endings == [true] && direct.completionSpeed == 1.2 && !direct.isSpringSettling)
    precondition(UIImpactFeedbackGenerator.impacts == 2)
    print("HOME_SETTINGS_DRAG_LIFECYCLE_PASS checks=20")
}
MainActor.assumeIsolated { run() }
'''
with TemporaryDirectory(prefix='home-settings-swipe-') as tmp:
    test = Path(tmp) / 'main.swift'
    exe = Path(tmp) / 'run'
    test.write_text(source)
    subprocess.run(['swiftc', '-swift-version', '6', str(policy), str(test), '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
