#!/usr/bin/env python3
"""Execute the production fixed-row handoff and stack pop against deterministic doubles.

UIKit timing and physical edge gestures still require device validation.
"""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
ios = root / 'src/ios/Views'
fixed = (ios / 'Chat/AIChatView/Toolbar/ChatFixedChromeHost.swift').read_text()
nav = (ios / 'ContentView/ContentView+Navigation.swift').read_text()
layout = (ios / 'ContentView/ContentView+Layout.swift').read_text()
assert layout.count('onStackBack: { popChatFromFixedBack(expectedID: id) }') == 2
swipe = (ios / 'Chat/AIChatView/Support/ChatSwipeBackGesture.swift').read_text()
assert 'self.nav?.transitionCoordinator == nil else { return }' in swipe
assert 'context.isCancelled ? "UIKit cancelled" : "UIKit committed"' in swipe
assert 'transitionDidComplete(reason: "pop rejected")' in swipe
handoff = fixed[fixed.index('        var onBack: (() -> Void)?'):fixed.index('        func configure(rootBuilder:')]
pop = nav[nav.index('    func popChatFromFixedBack('):nav.index('    private func commitNavigationPath(')]

swift = r'''
import Foundation
struct Logger { init(subsystem: String, category: String) {}; func info(_ message: String) {} }
struct AppLogger { let category: String; func info(_ message: String) {} }
@MainActor enum Haptics {
    enum Impact { case light }
    static var count = 0
    static func impact(_ style: Impact) { count += 1 }
}
@MainActor enum DispatchQueue {
    static let main = Self.stub
    case stub
    static var queue: [() -> Void] = []
    func async(_ work: @escaping () -> Void) { Self.queue.append(work) }
    static func flush() {
        let next = queue
        queue.removeAll()
        next.forEach { $0() }
    }
}
class UIViewController { var presentedViewController: UIViewController? }
final class UINavigationController: UIViewController {
    var viewControllers: [UIViewController] = []
    var topViewController: UIViewController? { viewControllers.last }
    var transitionCoordinator: Transition?
}
final class Transition {
    var accept = true
    var completion: ((Bool) -> Void)?
    var count = 0
    func animate(alongsideTransition: (() -> Void)?, completion: @escaping (Bool) -> Void) -> Bool {
        count += 1
        self.completion = completion
        return accept
    }
}
final class NagramChatFixedChromeHost {}
@MainActor enum NagramChatFixedChromeRegistry {
    static var rows: [ObjectIdentifier: NagramChatFixedChromeHost] = [:]
    static func host(for owner: UIViewController) -> NagramChatFixedChromeHost? { rows[ObjectIdentifier(owner)] }
}
@MainActor final class Probe {
    weak var attachedNav: UINavigationController?
    weak var ownerVC: UIViewController?
    weak var host: NagramChatFixedChromeHost?
    var window: Bool? = true
    /*HANDOFF*/
}
struct NavigationPath {
    var ids: [String]?
    var isEmpty: Bool { count == 0 }
    var count: Int { ids?.count ?? 1 }
    mutating func removeLast() { _ = ids!.removeLast() }
}
enum NavDiag { static func ids(_ path: NavigationPath) -> [String]? { path.ids } }
@MainActor final class UIApplication {
    enum State { case active, background }
    static let shared = UIApplication()
    var applicationState: State = .active
}
@MainActor struct Content {
    var navigationPath = NavigationPath(ids: [])
    var isWideLayout = false
    var animations: [Bool] = []
    mutating func commitNavigationPath(_ next: NavigationPath, animated: Bool) {
        navigationPath = next
        animations.append(animated)
    }
    /*POP*/
}
@MainActor @main struct Test {
    static func main() {
        var count = 0
        func check(_ value: Bool, _ label: String) {
            precondition(value, label)
            count += 1
        }
        let home = UIViewController(), chat = UIViewController(), replacement = UIViewController()
        let nav = UINavigationController(), probe = Probe(), row = NagramChatFixedChromeHost()
        nav.viewControllers = [home, chat]
        probe.attachedNav = nav
        probe.ownerVC = chat
        probe.host = row
        NagramChatFixedChromeRegistry.rows[ObjectIdentifier(chat)] = row
        var events: [String] = []
        probe.onBack = { events.append("initial") }
        probe.requestBack()
        check(events == ["initial"], "settled current page returns")
        let slow = Transition()
        nav.transitionCoordinator = slow
        probe.requestBack()
        probe.requestBack()
        check(slow.count == 1 && events.count == 1, "rapid taps queue at most one")
        probe.onBack = { events.append("latest") }
        slow.completion?(true)
        check(events.count == 1, "no synchronous pop inside UIKit callback")
        nav.transitionCoordinator = nil
        DispatchQueue.flush()
        check(events == ["initial", "latest"], "cancel returning to same owner consumes latest callback")
        slow.completion?(true)
        DispatchQueue.flush()
        check(events.count == 2, "duplicate completion cannot consume")

        nav.transitionCoordinator = slow
        probe.requestBack()
        nav.transitionCoordinator = nil
        nav.viewControllers = [home, replacement]
        slow.completion?(false)
        DispatchQueue.flush()
        check(events.count == 2, "replacement destination is never popped")
        nav.viewControllers = [home, chat]
        nav.presentedViewController = UIViewController()
        probe.requestBack()
        check(events.count == 2, "modal blocks underlying pop")
        nav.presentedViewController = nil
        NagramChatFixedChromeRegistry.rows[ObjectIdentifier(chat)] = NagramChatFixedChromeHost()
        probe.requestBack()
        check(events.count == 2, "retired row cannot pop the remounted destination")
        NagramChatFixedChromeRegistry.rows[ObjectIdentifier(chat)] = row
        slow.accept = false
        nav.transitionCoordinator = slow
        probe.requestBack()
        slow.completion?(true)
        nav.transitionCoordinator = nil
        DispatchQueue.flush()
        check(events.count == 3, "registration refusal plus UIKit callback still consumes once")
        probe.window = nil
        probe.requestBack()
        check(events.count == 3, "detached probe is ignored")
        precondition(Haptics.count == events.count, "only delivered back taps produce feedback")

        var content = Content(navigationPath: NavigationPath(ids: ["under", "top"]))
        content.popChatFromFixedBack(expectedID: "other")
        check(content.navigationPath.ids == ["under", "top"], "stale route does not pop")
        UIApplication.shared.applicationState = .background
        content.popChatFromFixedBack(expectedID: "top")
        check(content.animations.isEmpty, "back is never deferred while backgrounded")
        UIApplication.shared.applicationState = .active
        content.popChatFromFixedBack(expectedID: "top")
        content.popChatFromFixedBack(expectedID: "top")
        check(content.navigationPath.ids == ["under"] && content.animations == [true], "pop exactly one with animation")
        content.isWideLayout = true
        content.popChatFromFixedBack(expectedID: "under")
        check(content.navigationPath.ids == ["under"], "wide layout is not handled by compact stack")
        content.isWideLayout = false
        content.navigationPath.ids = nil
        content.popChatFromFixedBack(expectedID: "under")
        check(content.animations.count == 1, "unknown top identity fails closed")
        print("PASS: \(count) fixed-chat return checks")
    }
}
'''.replace('/*HANDOFF*/', handoff).replace('/*POP*/', pop.replace('    func popChatFromFixedBack(', '    mutating func popChatFromFixedBack('))
with tempfile.TemporaryDirectory(dir='/tmp') as temp:
    location = Path(temp)
    (location / 'Test.swift').write_text(swift)
    subprocess.run(['swiftc', '-swift-version', '6', '-parse-as-library', 'Test.swift', '-o', 'test'], cwd=temp, check=True)
    subprocess.run([str(location / 'test')], check=True)
