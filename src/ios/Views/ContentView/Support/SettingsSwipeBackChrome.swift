//
//  SettingsSwipeBackChrome.swift
//  Minis - Settings (Nagram full-screen settings sheet)
//
//  [T-settings-content-swipe-back] The UIKit half of the Settings content
//  swipe:
//
//   * `SettingsSwipeBackPanRecognizer` — a pan that judges the drag itself
//     (public API only) before it hands one event to UIKit, so a rightward drag
//     anywhere in the page begins *before* the settings list's own pan can win
//     the race, while a vertical drag fails at once and the list keeps
//     scrolling untouched.
//   * `SettingsSwipeBackHitTest` — the veto walk: horizontal and editable
//     descendants (slider, switch, segmented control, text field/selection,
//     date/picker wheel, sideways scroller, row swipe actions) always keep the
//     drag; the vertical list is merely locked while the dismissal runs.
//   * `SettingsSwipeBackRootMarker` — a zero-size, non-interactive marker inside
//     `SettingsSheet`'s root. It finds the presented settings page and hands the
//     recognizer to the full-screen cover's transition delegate, so the root
//     dismissal is the *real* `dismiss(animated:)` driven 1:1 by
//     `UIPercentDrivenInteractiveTransition` — never a fake offset.
//
//  Nothing here touches the system `interactivePopGestureRecognizer`, and the
//  cover's delegate/animator stay the single owner of the transition.
//
//  Map of the Settings files: Settings/SettingsSheet.swift.
//

import SwiftUI
import UIKit

// MARK: - Recognizer

/// `UIPanGestureRecognizer` that validates the drag itself before it forwards a
/// single event to UIKit — the Nagram `InteractiveTransitionGestureRecognizer`
/// shape, on public API only.
///
/// Before validation nothing is forwarded to `super`, so the recognizer's
/// internal translation bookkeeping starts untouched while the content below
/// (the settings list, a row, a control) keeps its touches. The first forwarded
/// event carries the *full* translation, so the dismissal starts at the finger
/// with no dead zone.
@MainActor
final class SettingsSwipeBackPanRecognizer: UIPanGestureRecognizer {
    private(set) var veto: SettingsSwipeBackVeto = .none
    var vetoProvider: ((CGPoint) -> SettingsSwipeBackVeto)?
    var competingGestureProvider: ((CGPoint) -> Bool)?
    var metrics: SettingsSwipeBackMetrics = .standard

    private var startPoint: CGPoint = .zero
    private var validated = false

    /// True once this recognizer has decided the drag is its. The delegate
    /// consults it so UIKit's own `gestureRecognizerShouldBegin` pass cannot
    /// veto a decision already made here.
    var isFollowing: Bool { validated }

    override func reset() {
        super.reset()
        validated = false
        veto = .none
        startPoint = .zero
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let view else {
            state = .failed
            return
        }
        let point = touch.location(in: view)
        let resulted = vetoProvider?(point) ?? .noWindow
        if resulted != .none {
            veto = resulted
            state = .failed
            return
        }
        veto = .none
        super.touchesBegan(touches, with: event)
        startPoint = point
        validated = false
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let view else { return }
        guard !validated else {
            super.touchesMoved(touches, with: event)
            return
        }
        let point = touch.location(in: view)
        let translation = CGPoint(x: point.x - startPoint.x, y: point.y - startPoint.y)
        switch SettingsSwipeBackPolicy.intent(for: translation, metrics: metrics) {
        case .undecided:
            // Still ambiguous: keep the touch available to the content.
            if competingGestureProvider?(startPoint) == true {
                veto = .competingGesture
                state = .failed
            }
            return
        case .fail:
            state = .failed
            return
        case .begin:
            if competingGestureProvider?(startPoint) == true {
                veto = .competingGesture
                state = .failed
                return
            }
            validated = true
            super.touchesMoved(touches, with: event)
            if state == .possible {
                state = .began
            }
        }
    }
}

// MARK: - Hit-test vetoes

/// Which descendants keep the drag. Shared by the recognizer (at touch down,
/// from the start point) and the cover delegate (defense in depth).
@MainActor
enum SettingsSwipeBackHitTest {
    /// `true` when the touch at `hit` belongs to a horizontal or editable
    /// descendant. `lockTargets` receives every vertical scroller between the
    /// hit view and `root` — the list the dismissal must freeze while it runs.
    static func isExcluded(
        _ hit: UIView?,
        upTo root: UIView,
        lockTargets: inout [UIScrollView]
    ) -> Bool {
        var current = hit
        while let view = current, view !== root {
            if isExcludedView(view) { return true }
            if let scrollView = view as? UIScrollView,
               !lockTargets.contains(where: { $0 === scrollView }) {
                lockTargets.append(scrollView)
            }
            current = view.superview
        }
        return false
    }

    static func isExcludedView(_ view: UIView) -> Bool {
        // Every UIControl keeps its own drag: sliders, switches, segmented
        // controls, steppers, page controls, buttons that track a drag.
        if view is UIControl { return true }
        if view is UIPickerView || view is UIDatePicker { return true }
        if view is UITextField { return true }
        if let textView = view as? UITextView {
            // Caret, selection and editing belong to the text view.
            if textView.isFirstResponder || textView.isEditable { return true }
            if textView.isSelectable, textView.selectedRange.length > 0 { return true }
        }
        if let scrollView = view as? UIScrollView, scrollView.isScrollEnabled,
           (scrollView.alwaysBounceHorizontal || scrollView.isPagingEnabled
            || SettingsSwipeBackPolicy.defersToHorizontalContent(
                contentSize: scrollView.contentSize,
                boundsSize: scrollView.bounds.size
            )) {
            // Horizontal pager / sideways list / code block keeps the drag.
            return true
        }
        if let tableView = view as? UITableView,
           rowDeclaresSwipeActions(tableView) {
            return true
        }
        if let collectionView = view as? UICollectionView,
           rowDeclaresSwipeActions(collectionView) {
            return true
        }
        return false
    }

    /// Row swipe actions (delete & friends) are the row's own horizontal
    /// gesture; where a list declares them the dismissal never starts.
    /// `responds(to:)` is only a declaration check — no configuration runs.
    private static func rowDeclaresSwipeActions(_ tableView: UITableView) -> Bool {
        guard let delegate = tableView.delegate else { return false }
        return delegate.responds(to: #selector(UITableViewDelegate.tableView(_:trailingSwipeActionsConfigurationForRowAt:)))
            || delegate.responds(to: #selector(UITableViewDelegate.tableView(_:leadingSwipeActionsConfigurationForRowAt:)))
    }

    private static func rowDeclaresSwipeActions(_ collectionView: UICollectionView) -> Bool {
        guard let delegate = collectionView.delegate else { return false }
        return delegate.responds(to: #selector(UICollectionViewDelegate.collectionView(_:trailingSwipeActionsConfigurationForItemAt:)))
            || delegate.responds(to: #selector(UICollectionViewDelegate.collectionView(_:leadingSwipeActionsConfigurationForItemAt:)))
    }

    /// A descendant recognizer that already claimed the touch wins, except for
    /// the pan of a purely vertical scroller (the settings list), which the
    /// dismissal is allowed to overtake and lock.
    static func hasCompetingGesture(at point: CGPoint, in root: UIView, ignoring own: UIGestureRecognizer?) -> Bool {
        var current: UIView? = root.hitTest(point, with: nil)
        while let view = current, view !== root {
            for recognizer in view.gestureRecognizers ?? [] where recognizer !== own {
                guard recognizer.state == .began || recognizer.state == .changed else { continue }
                if isToleratedVerticalScrollerPan(recognizer) { continue }
                return true
            }
            current = view.superview
        }
        return false
    }

    static func isToleratedVerticalScrollerPan(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let scrollView = recognizer.view as? UIScrollView,
              recognizer === scrollView.panGestureRecognizer else {
            return false
        }
        guard scrollView.contentSize.height > scrollView.bounds.height + 1 else { return false }
        return !SettingsSwipeBackPolicy.defersToHorizontalContent(
            contentSize: scrollView.contentSize,
            boundsSize: scrollView.bounds.size
        )
    }
}

// MARK: - Root marker

/// Mounted (zero-size, non-interactive) inside `SettingsSheet`'s root. On
/// appear it locates the presented settings page and upgrades the full-screen
/// cover's dismissal pan to `SettingsSwipeBackPanRecognizer`, so the root
/// content swipe follows the finger across the whole page. On disappear it puts
/// the cover back exactly as it was (browser-aware presentation unchanged).
///
/// If the settings page is not presented by `NagramHorizontalSlideCover`
/// (`transitioningDelegate` is something else) this is a no-op and the root
/// keeps the cover's built-in edge-weighted pan — nothing is faked.
struct SettingsSwipeBackRootMarker: UIViewRepresentable {
    final class Marker: UIView {
        private weak var adopted: NagramHorizontalSlideTransitionDelegate?

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isOpaque = false
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            accessibilityElementsHidden = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { adopt() } else { releaseAdoption() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if window != nil, adopted == nil { adopt() }
        }

        private func adopt() {
            guard UIDevice.current.userInterfaceIdiom == .phone else { return }
            guard let host = presentedHostViewController(),
                  let delegate = host.transitioningDelegate as? NagramHorizontalSlideTransitionDelegate else {
                return
            }
            if adopted === delegate { return }
            adopted = delegate
            delegate.adoptSettingsContentDrag()
        }

        func releaseAdoption() {
            adopted?.releaseSettingsContentDrag()
            adopted = nil
        }

        /// The presented view controller the slide cover drives. Walks the
        /// whole presented chain (top-down) and picks the one whose transition
        /// delegate is the cover's — so a child sheet/dialog sitting above
        /// Settings (feedback, an editor) can never hide the settings page, and
        /// adoption happens again after it goes away.
        private func presentedHostViewController() -> UIViewController? {
            guard let window else { return nil }
            var chain: [UIViewController] = []
            var current = window.rootViewController
            while let vc = current {
                chain.append(vc)
                guard let next = vc.presentedViewController, !next.isBeingDismissed else { break }
                current = next
            }
            for vc in chain.reversed() {
                if vc.transitioningDelegate is NagramHorizontalSlideTransitionDelegate { return vc }
            }
            return nil
        }
    }

    func makeUIView(context: Context) -> Marker { Marker() }

    func updateUIView(_ uiView: Marker, context: Context) {
        if uiView.window != nil { uiView.setNeedsLayout() }
    }

    static func dismantleUIView(_ uiView: Marker, coordinator: ()) {
        uiView.releaseAdoption()
    }
}
