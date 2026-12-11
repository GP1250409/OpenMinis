import SwiftUI
import UIKit

/// One passive probe for the compact Home stack. Install on the navigation
/// container without covering the session list with an overlay. Starts in
/// ordinary content as well as at the edge.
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
        private var edgePan: ChatSwipeBackPanRecognizer?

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
            let pan = ChatSwipeBackPanRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delaysTouchesBegan = false
            pan.delegate = self
            pan.vetoProvider = { [weak self] point in
                guard let self, self.isAtHome, let view = self.navigation?.viewIfLoaded else { return .notChatStack }
                guard view.effectiveUserInterfaceLayoutDirection != .rightToLeft else { return .rightToLeft }
                return self.shouldYield(from: point, in: view) ? .excludedHit : .none
            }
            pan.competingGestureProvider = { [weak self] point in
                guard let self, let view = self.navigation?.viewIfLoaded else { return true }
                return self.shouldYield(from: point, in: view)
            }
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

        private func shouldYield(from point: CGPoint, in root: UIView) -> Bool {
            var hit = root.hitTest(point, with: nil)
            while let view = hit, view !== root {
                if view is UIControl || view is UITextView || view is UITextField { return true }
                if let scroll = view as? UIScrollView, scroll.isScrollEnabled,
                   scroll.isPagingEnabled || scroll.alwaysBounceHorizontal
                   || ChatSwipeBackPolicy.defersToHorizontalContent(contentSize: scroll.contentSize, boundsSize: scroll.bounds.size) { return true }
                if let collection = view as? UICollectionView,
                   let delegate = collection.delegate,
                   delegate.responds(to: #selector(UICollectionViewDelegate.collectionView(_:leadingSwipeActionsConfigurationForItemAt:))) { return true }
                if let table = view as? UITableView,
                   let delegate = table.delegate,
                   delegate.responds(to: #selector(UITableViewDelegate.tableView(_:leadingSwipeActionsConfigurationForRowAt:))) { return true }
                for gesture in view.gestureRecognizers ?? [] where gesture !== edgePan {
                    if gesture.state != .began && gesture.state != .changed { continue }
                    if let scroll = view as? UIScrollView, gesture === scroll.panGestureRecognizer { continue }
                    return true
                }
                hit = view.superview
            }
            return false
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer else { return false }
            return !scroll.isPagingEnabled && !scroll.alwaysBounceHorizontal
                && !ChatSwipeBackPolicy.defersToHorizontalContent(contentSize: scroll.contentSize, boundsSize: scroll.bounds.size)
        }

        @objc private func handlePan(_ pan: ChatSwipeBackPanRecognizer) {
            guard pan.state == .ended, isAtHome else { return }
            let movement = pan.translation(in: pan.view)
            let speed = pan.velocity(in: pan.view)
            guard movement.x > abs(movement.y) * 1.25,
                  movement.x >= 48 || (movement.x >= 18 && speed.x >= 420) else { return }
            open?()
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
