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

    final class Probe: UIView {
        var canOpen: (() -> Bool)?
        var open: (() -> Void)?
        private weak var navigation: UINavigationController?
        private var edgePan: MinisLeftEdgePan?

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
            let pan = MinisLeftEdgePan(
                canStart: { [weak self] in self?.isAtHome == true },
                onCommit: { [weak self] in self?.open?() }
            )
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
    }
}
