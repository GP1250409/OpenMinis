import SwiftUI
import UIKit

/// One passive probe for the compact Home stack. Install on the navigation
/// container so UIKit's screen-edge recognizer sees the physical left edge
/// without covering a strip of the list with a tappable transparent view.
struct HomeSettingsEdgeSwipe: UIViewRepresentable {
    var canOpen: () -> Bool
    var open: () -> Void

    func makeUIView(context: Context) -> Probe {
        let probe = Probe(frame: .zero)
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ view: Probe, context: Context) {
        view.canOpen = canOpen
        view.open = open
        view.attachIfNeeded()
    }

    static func dismantleUIView(_ view: Probe, coordinator: ()) {
        view.detach()
        view.canOpen = nil
        view.open = nil
    }

    final class Probe: UIView, UIGestureRecognizerDelegate {
        var canOpen: (() -> Bool)?
        var open: (() -> Void)?
        private weak var navigation: UINavigationController?
        private var edgePan: UIScreenEdgePanGestureRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { detach() } else { attachIfNeeded() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            attachIfNeeded()
        }

        func attachIfNeeded() {
            guard edgePan == nil, window != nil, let nav = findNavigation(),
                  let container = nav.viewIfLoaded, container.window === window else { return }
            let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgePan(_:)))
            pan.edges = .left
            pan.delegate = self
            container.addGestureRecognizer(pan)
            navigation = nav
            edgePan = pan
        }

        func detach() {
            if let edgePan {
                edgePan.view?.removeGestureRecognizer(edgePan)
            }
            edgePan = nil
            navigation = nil
        }

        private func findNavigation() -> UINavigationController? {
            var host: UIViewController?
            var responder = next
            while let current = responder {
                if let nav = current as? UINavigationController { return nav }
                if let vc = current as? UIViewController {
                    if let nav = vc.navigationController { return nav }
                    if host == nil { host = vc }
                    // Never resolve the stack behind a presented controller.
                    if vc.presentingViewController != nil { break }
                }
                responder = current.next
            }
            return host.flatMap { nagramFindFirstNavigationController(in: $0) }
        }

        private var isAtHome: Bool {
            guard let navigation, navigation.viewControllers.count == 1,
                  navigation.transitionCoordinator == nil, window != nil,
                  canOpen?() == true else { return false }
            var controller: UIViewController? = navigation.topViewController
            while let current = controller {
                if current.presentedViewController != nil { return false }
                controller = current.parent
            }
            return true
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIScreenEdgePanGestureRecognizer,
                  isAtHome else { return false }
            let velocity = pan.velocity(in: pan.view)
            return velocity.x > 0 && velocity.x > abs(velocity.y) * 1.25
        }

        @objc private func handleEdgePan(_ pan: UIScreenEdgePanGestureRecognizer) {
            guard pan.state == .ended, isAtHome else { return }
            let movement = pan.translation(in: pan.view)
            guard movement.x >= 48, movement.x > abs(movement.y) * 1.25 else { return }
            open?()
        }
    }
}
