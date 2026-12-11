#!/usr/bin/env python3
"""Execute shipping pop/alpha methods with small UIKit boundary doubles.
The mandatory accordion fixture separately compiles the full sources on UIKit.
"""
from pathlib import Path
import subprocess
import tempfile
import sys

ROOT = Path(__file__).resolve().parents[2]
src = (ROOT / 'src/ios/Views/ContentView/Support/NagramSettingsChrome.swift').read_text()

def method(name):
    a = src.index('    private func ' + name + '(')
    start = src.index('{', a)
    depth = 1
    b = start + 1
    while depth:
        depth += (src[b] == '{') - (src[b] == '}')
        b += 1
    return src[a:b]

if len(sys.argv) == 3 and sys.argv[1] == '--emit-uikit':
    ui = '''import UIKit
@MainActor final class FixedPopUIKitHarness {
    var fixedChromePopBarOriginalAlpha: CGFloat?
''' + method('holdFixedChromePopBar') + '\n' + method('restoreFixedChromePopBar') + '''
    func exercise(_ nav: UINavigationController, child: UIView, check: (Bool, String) -> Void) {
        nav.navigationBar.alpha = 0.8
        child.alpha = 0.37
        holdFixedChromePopBar(in: nav)
        check(nav.navigationBar.alpha == 0, "fixed pop hides actual UIKit ancestor")
        nav.navigationBar.alpha = 1
        holdFixedChromePopBar(in: nav)
        restoreFixedChromePopBar(in: nav, showingHome: false)
        check(abs(nav.navigationBar.alpha - 0.8) < 0.001, "cancel restores first captured UIKit alpha")
        check(abs(child.alpha - 0.37) < 0.001, "pop never changes native child alpha")
        holdFixedChromePopBar(in: nav)
        restoreFixedChromePopBar(in: nav, showingHome: true)
        check(nav.navigationBar.alpha == 1 && fixedChromePopBarOriginalAlpha == nil,
              "committed pop restores actual parent and releases ownership")
        nav.navigationBar.alpha = 0.6
        restoreFixedChromePopBar(in: nav, showingHome: true)
        check(abs(nav.navigationBar.alpha - 0.6) < 0.001, "nil owner leaves native UIKit fallback untouched")
        nav.navigationBar.alpha = 1
    }
}
@MainActor func testFixedPopUIKitParent(check: (Bool, String) -> Void) {
    let nav = UINavigationController(rootViewController: UIViewController())
    nav.loadViewIfNeeded()
    let child = UIView(frame: CGRect(x: 100, y: 0, width: 80, height: 44))
    nav.navigationBar.addSubview(child)
    FixedPopUIKitHarness().exercise(nav, child: child, check: check)
}
'''
    Path(sys.argv[2]).write_text(ui)
    raise SystemExit(0)

methods = '\n'.join(method(n) for n in (
    'holdFixedChromePopBar', 'restoreFixedChromePopBar', 'commitFixedChromePop'))
# Boundary doubles, not a mirrored implementation: every state-changing method
# under test above is extracted byte-for-byte from the production coordinator.
swift = r'''
import Foundation
// Darwin Foundation can expose only opaque CoreGraphics declarations.
#if canImport(CoreGraphics)
import CoreGraphics
#endif
final class Layer {
    var opacityAnimation = false
    func animation(forKey: String) -> Bool? { opacityAnimation ? true : nil }
    func removeAnimation(forKey: String) { opacityAnimation = false }
}
class UIView {
    var alpha: CGFloat = 1
    var bounds = CGRect(x: 0, y: 0, width: 390, height: 800)
    let layer = Layer()
}
final class UINavigationController {
    var view: UIView! = UIView()
    var navigationBar = UIView()
}
enum CATransaction {
    nonisolated(unsafe) static var depth = 0
    static func begin() { depth += 1 }
    static func commit() { depth -= 1 }
    static func setDisableActions(_ value: Bool) {}
}
final class Reveal: UIView {
    let restingTitleRect = CGRect(x: 150, y: 47, width: 90, height: 44)
    var applied: CGRect?
    func apply(clip: CGRect, titleRect: CGRect) { applied = titleRect }
}
final class Harness {
    var fixedChromePopBarOriginalAlpha: CGFloat?
    var fixedChromeHomeTitleReveal: Reveal?
    var fixedChromeHomeTitleChatView: UIView?
    var fixedChromeReleaseChatWidth: CGFloat?
    var fixedChromeReleaseMorphView: UIView?
    var canRender = true
    var sampledWidth: CGFloat = 130
    var renderStarts = 0
    var refreshes = 0
    func startFixedChromeReleaseMorph(in nav: UINavigationController) -> Bool {
        guard canRender else { return false }
        renderStarts += 1
        fixedChromeReleaseMorphView = UIView()
        return true
    }
    func stopFixedChromeHomeTitleReveal() {
        fixedChromeHomeTitleReveal = nil
        fixedChromeHomeTitleChatView = nil
        fixedChromeReleaseChatWidth = nil
    }
    func refreshFixedChromeSuppression(in nav: UINavigationController) { refreshes += 1 }
    func presentationRect(of view: UIView, in container: UIView) -> CGRect {
        CGRect(x: 390 - sampledWidth, y: 0, width: 390, height: 800)
    }
    func visibleFixedChromeChatWidth(_ chat: CGRect, in container: CGRect) -> CGFloat {
        max(0, min(chat.maxX, container.maxX) - max(chat.minX, container.minX))
    }
''' + methods + r'''
    func runHold(_ nav: UINavigationController) { holdFixedChromePopBar(in: nav) }
    func runRestore(_ nav: UINavigationController, home: Bool) { restoreFixedChromePopBar(in: nav, showingHome: home) }
    func runCommit(_ nav: UINavigationController, drag: Bool) { commitFixedChromePop(in: nav, fromDrag: drag) }
}
@main struct Tests {
    static func main() {
        var count = 0
        func check(_ ok: Bool, _ name: String) {
            precondition(ok, name)
            count += 1
        }
        for initial: CGFloat in [0, 0.25, 0.8, 1] {
            let nav = UINavigationController(), h = Harness()
            nav.navigationBar.alpha = initial
            nav.navigationBar.layer.opacityAnimation = true
            h.runHold(nav)
            check(nav.navigationBar.alpha == 0, "ancestor suppressed")
            check(!nav.navigationBar.layer.opacityAnimation, "UIKit opacity animation cancelled")
            nav.navigationBar.alpha = 0.9 // UIKit re-shows the same parent
            h.runHold(nav)
            check(h.fixedChromePopBarOriginalAlpha == initial, "first capture retained across layout")
            h.runRestore(nav, home: false)
            check(nav.navigationBar.alpha == initial, "cancel restores original alpha")
            check(h.fixedChromePopBarOriginalAlpha == nil, "ownership cleared")
            nav.navigationBar.alpha = 0.7
            h.runRestore(nav, home: true)
            check(nav.navigationBar.alpha == 0.7, "native fallback is not overwritten")
            h.runHold(nav)
            h.runRestore(nav, home: true)
            check(nav.navigationBar.alpha == 1, "Home restored including parent")
        }
        for drag in [false, true] {
            let nav = UINavigationController(), h = Harness(), title = Reveal()
            h.fixedChromeHomeTitleReveal = title
            h.fixedChromeHomeTitleChatView = UIView()
            h.runCommit(nav, drag: drag)
            check(h.renderStarts == 1, "one shared renderer for accepted pop")
            check(h.fixedChromeReleaseChatWidth == (drag ? 130 : 390), "correct release distance")
            check(title.applied == title.restingTitleRect, "incoming title starts at native resting rect")
            check(title.alpha == 0, "title starts transparent, not a one-frame duplicate")
            check(nav.navigationBar.alpha == 0, "real parent covered while rendering")
            check(h.refreshes == 1 && CATransaction.depth == 0, "transaction balanced")
        }
        for missing in 0..<3 {
            let nav = UINavigationController(), h = Harness()
            h.fixedChromeHomeTitleReveal = missing == 0 ? nil : Reveal()
            h.fixedChromeHomeTitleChatView = missing == 1 ? nil : UIView()
            h.canRender = missing != 2
            h.runHold(nav)
            h.runCommit(nav, drag: true)
            check(h.fixedChromeHomeTitleReveal == nil, "failed setup retires title")
            check(h.fixedChromePopBarOriginalAlpha == nil && nav.navigationBar.alpha == 1, "failed setup restores parent")
            check(h.renderStarts == 0, "no half renderer on failure")
            check(CATransaction.depth == 0, "fallback transaction balanced")
        }
        print("FIXED_POP_PRODUCTION_METHODS_OK checks=\(count)")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='fixed-pop-', dir='/tmp') as d:
    p = Path(d) / 'Tests.swift'
    p.write_text(swift)
    exe = Path(d) / 'tests'
    subprocess.run(['swiftc', '-swift-version', '6', '-parse-as-library', str(p), '-o', str(exe)], cwd='/tmp', check=True)
    subprocess.run([str(exe)], cwd='/tmp', check=True)
