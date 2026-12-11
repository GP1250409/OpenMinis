//
//  ChatSwipeBackGesture.swift
//  Minis - chat page (AIChatView)
//
//  [T-chat-content-swipe-back] Nagram-style "swipe back from inside the chat"
//  — right-swipe anywhere in the chat content (not only the leading edge) pops
//  Chat -> Home 1:1 under the finger, with cancel and commit.
//
//  Scope and rules (see docs/minismod/HANDOFF-20261210-CHAT-SWIPE-BACK.md):
//   * Chat -> Home only: exactly one page above Home, and that page registers as
//     a chat page. Home, Settings, deeper stacks and RTL layouts keep the native
//     edges untouched.
//   * The system `interactivePopGestureRecognizer` and its delegate are never
//     read, replaced or driven; the leading 24pt strip stays theirs, and this
//     recognizer only begins outside it.
//   * The pop is a real UIKit interactive pop: `popViewController(animated:)`
//     plus a `UIPercentDrivenInteractiveTransition`, so SwiftUI's
//     `NavigationStack` path follows it exactly like the native edge swipe and
//     `NagramMainNavPlatterCoordinator` still receives `nav.transitionCoordinator`
//     and the completion (with `isCancelled`) on both cancel and commit.
//   * The nav delegate is *wrapped*, never replaced outright: every message we
//     do not answer is forwarded to the previous delegate (SwiftUI's
//     NavigationStack coordinator), including `willShow`/`didShow`, so the path
//     binding stays coherent. No new swizzling is added here.
//   * Child interactions win: horizontal pagers/lists, sliders, controls, text
//     selection, row swipe actions and any descendant gesture that already
//     claimed the touch stop the swipe before it begins (see
//     `ChatSwipeBackPolicy`).
//
//  Map of the AIChatView files: AIChatView/AIChatView.swift.
//

import SwiftUI
import UIKit

// MARK: - Opt-out hook for content with its own horizontal gesture

/// A view that must own horizontal drags itself (an inline pager, a swipe-action
/// row, a canvas). Declared on a `UIView` subclass anywhere inside the chat page;
/// the swipe looking at it fails before it begins.
@MainActor
protocol ChatSwipeBackExcluded: AnyObject {
    /// `point` is in the view's own coordinate space.
    func chatSwipeBackExcluded(at point: CGPoint) -> Bool
}

// MARK: - Chat-page scope

/// Which view controller is a chat page. Registered by
/// `ChatSwipeBackScopeMarker`, mounted by `AIChatView`; read by the gesture so
/// Home / Settings / any other page is never a swipe-back source.
@MainActor
enum ChatSwipeBackScope {
    private final class WeakVCBox: NSObject {
        weak var vc: UIViewController?
        init(_ vc: UIViewController) { self.vc = vc }
    }

    nonisolated(unsafe) private static var scopeKey: UInt8 = 0

    static func register(_ vc: UIViewController) {
        objc_setAssociatedObject(vc, &scopeKey, WeakVCBox(vc), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func unregister(_ vc: UIViewController) {
        objc_setAssociatedObject(vc, &scopeKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func isChat(_ vc: UIViewController?) -> Bool {
        guard let vc else { return false }
        return (objc_getAssociatedObject(vc, &scopeKey) as? WeakVCBox)?.vc === vc
    }
}

/// Zero-size, non-interactive marker inside `AIChatView` that tells the swipe
/// which view controller is the chat page. Never hit-testable, never visible.
struct ChatSwipeBackScopeMarker: UIViewRepresentable {
    final class Marker: UIView {
        private weak var registeredVC: UIViewController?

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
            if window != nil {
                sync()
            } else {
                detach()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if window != nil, registeredVC == nil {
                sync()
            }
        }

        func sync() {
            guard let vc = Self.enclosingViewController(self) else { return }
            if registeredVC === vc { return }
            detach()
            registeredVC = vc
            ChatSwipeBackScope.register(vc)
        }

        func detach() {
            if let vc = registeredVC {
                ChatSwipeBackScope.unregister(vc)
            }
            registeredVC = nil
        }

        private static func enclosingViewController(_ view: UIView) -> UIViewController? {
            var responder: UIResponder? = view.next
            while let current = responder {
                if let vc = current as? UIViewController { return vc }
                responder = current.next
            }
            return nil
        }
    }

    func makeUIView(context: Context) -> Marker { Marker() }

    func updateUIView(_ uiView: Marker, context: Context) {
        if uiView.window != nil { uiView.sync() }
    }

    static func dismantleUIView(_ uiView: Marker, coordinator: ()) {
        uiView.detach()
    }
}

// MARK: - Pan recognizer

/// `UIPanGestureRecognizer` that validates the drag itself before it hands a
/// single event to UIKit — the Nagram `InteractiveTransitionGestureRecognizer`
/// shape, on public API only.
///
/// Before validation nothing is forwarded to `super`, so the recognizer's
/// internal translation bookkeeping starts untouched while the content below
/// (a scroll view, a tap) keeps its touches. The first forwarded event carries
/// the *full* translation, so the pop starts at the finger, with no dead zone.
@MainActor
final class ChatSwipeBackPanRecognizer: UIPanGestureRecognizer {
    private(set) var veto: ChatSwipeBackVeto = .none
    var vetoProvider: ((CGPoint) -> ChatSwipeBackVeto)?
    var competingGestureProvider: ((CGPoint) -> Bool)?
    var metrics: ChatSwipeBackMetrics = .standard

    private var startPoint: CGPoint = .zero
    private var validated = false

    /// True once this recognizer has decided the drag is its (see
    /// `ChatSwipeBackPolicy.intent`). The delegate consults it so UIKit's own
    /// `gestureRecognizerShouldBegin` pass cannot veto a decision already made
    /// here.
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
        switch ChatSwipeBackPolicy.intent(for: translation, metrics: metrics) {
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

// MARK: - Pop transition

/// Percent-driven pop: 1:1 finger tracking, `finish()`/`cancel()` on release.
@MainActor
final class ChatSwipeBackDriver: UIPercentDrivenInteractiveTransition {
    private(set) var hasStarted = false

    override func startInteractiveTransition(_ transitionContext: UIViewControllerContextTransitioning) {
        hasStarted = true
        super.startInteractiveTransition(transitionContext)
    }

}

/// The pop animator used *only* while a content swipe drives the transition.
/// It mirrors the system pop (chat page slides fully trailing, Home trails in
/// from the leading side) so a swipe back looks like the native edge swipe; the
/// glass chrome is animated by `NagramMainNavPlatterCoordinator`, which receives
/// the same `transitionCoordinator` as for any other pop.
@MainActor
final class ChatSwipeBackPopAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    var metrics: ChatSwipeBackMetrics = .standard
    var onCompleted: ((Bool) -> Void)?

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        metrics.popDuration
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        let width = max(1, container.bounds.width)
        guard let fromView = transitionContext.view(forKey: .from),
              let toView = transitionContext.view(forKey: .to) else {
            transitionContext.completeTransition(false)
            onCompleted?(false)
            return
        }

        let toVC = transitionContext.viewController(forKey: .to)
        let finalFrame = toVC.map { transitionContext.finalFrame(for: $0) } ?? container.bounds
        if toView.superview !== container {
            container.addSubview(toView)
        }
        toView.frame = finalFrame
        container.bringSubviewToFront(fromView)
        toView.transform = CGAffineTransform(translationX: -metrics.parallaxFraction * width, y: 0)
        fromView.transform = .identity

        if UIAccessibility.isReduceMotionEnabled && !transitionContext.isInteractive {
            toView.alpha = 0
            UIView.animate(withDuration: 0.20, delay: 0, options: [.curveEaseOut]) {
                toView.alpha = 1
                fromView.alpha = 0
            } completion: { _ in
                self.finishTransition(using: transitionContext, fromView: fromView, toView: toView)
            }
        } else {
            UIView.animate(
                withDuration: metrics.popDuration,
                delay: 0,
                options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState],
                animations: {
                    toView.transform = .identity
                    fromView.transform = CGAffineTransform(translationX: width, y: 0)
                },
                completion: { _ in
                    self.finishTransition(using: transitionContext, fromView: fromView, toView: toView)
                }
            )
        }
    }

    /// Never leave a transform or an alpha behind: the Home page keeps
    /// existing after a cancel, and the chat page keeps existing after a
    /// cancelled pop.
    private func finishTransition(
        using transitionContext: UIViewControllerContextTransitioning,
        fromView: UIView,
        toView: UIView
    ) {
        let cancelled = transitionContext.transitionWasCancelled
        toView.transform = .identity
        fromView.transform = .identity
        toView.alpha = 1
        fromView.alpha = 1
        transitionContext.completeTransition(!cancelled)
        onCompleted?(!cancelled)
    }
}

// MARK: - Nav delegate wrapper

/// Transparent proxy for `UINavigationController.delegate`.
///
/// While a content swipe drives a pop it answers only
/// `animationControllerFor`/`interactionControllerFor`; **everything else** is
/// forwarded verbatim to the delegate that was there before — including the
/// SwiftUI `NavigationStack` coordinator callbacks (`willShow`, `didShow`,
/// supported orientations), which is what keeps the `navigationPath` binding
/// coherent after a swipe pop. No swizzling is added for this feature.
///
/// Forwarding is explicit (one method per `UINavigationControllerDelegate`
/// requirement) instead of `responds(to:)`/`forwardingTarget(for:)`: those two
/// are non-isolated `NSObject` overrides, and overriding them from a
/// `@MainActor` class to reach MainActor state is not sound under Swift 6
/// strict concurrency.
@MainActor
final class ChatSwipeBackNavDelegateProxy: NSObject, UINavigationControllerDelegate {
    weak var previous: UINavigationControllerDelegate?
    weak var owner: ChatSwipeBackController?

    func navigationController(
        _ navigationController: UINavigationController,
        willShow viewController: UIViewController,
        animated: Bool
    ) {
        previous?.navigationController?(navigationController, willShow: viewController, animated: animated)
    }

    func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        previous?.navigationController?(navigationController, didShow: viewController, animated: animated)
    }

    func navigationControllerSupportedInterfaceOrientations(
        _ navigationController: UINavigationController
    ) -> UIInterfaceOrientationMask {
        previous?.navigationControllerSupportedInterfaceOrientations?(navigationController) ?? .all
    }

    func navigationControllerPreferredInterfaceOrientationForPresentation(
        _ navigationController: UINavigationController
    ) -> UIInterfaceOrientation {
        previous?.navigationControllerPreferredInterfaceOrientationForPresentation?(navigationController) ?? .portrait
    }

    func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation,
        from fromVC: UIViewController,
        to toVC: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        if let owner, owner.shouldDriveInteractivePop(operation: operation, from: fromVC, to: toVC) {
            return owner.activeAnimator
        }
        return previous?.navigationController?(
            navigationController,
            animationControllerFor: operation,
            from: fromVC,
            to: toVC
        )
    }

    func navigationController(
        _ navigationController: UINavigationController,
        interactionControllerFor animator: UIViewControllerAnimatedTransitioning
    ) -> UIViewControllerInteractiveTransitioning? {
        if let owner, let driver = owner.driverIfDriving(animator: animator) {
            return driver
        }
        return previous?.navigationController?(navigationController, interactionControllerFor: animator)
    }
}

// MARK: - Controller

/// Owns the recognizer, the delegate wrapper and one in-flight pop for a single
/// `UINavigationController`. Installed by `ChatSwipeBackInstaller` on
/// `ContentView.stackLayout` only.
@MainActor
final class ChatSwipeBackController: NSObject, UIGestureRecognizerDelegate {
    private weak var nav: UINavigationController?
    private(set) var pan: ChatSwipeBackPanRecognizer?
    private var delegateProxy: ChatSwipeBackNavDelegateProxy?
    private(set) var activeAnimator: ChatSwipeBackPopAnimator?
    private var driver: ChatSwipeBackDriver?
    private var lockedScrollViews: [UIScrollView] = []
    private var lockedContentOffsets: [CGPoint] = []
    private var pendingLockTargets: [UIScrollView] = []
    private var isReleasing = false
    var metrics: ChatSwipeBackMetrics = .standard

    private let allowSettingsStack: Bool

    init(nav: UINavigationController, allowSettingsStack: Bool = false) {
        self.nav = nav
        self.allowSettingsStack = allowSettingsStack
        super.init()
        install(on: nav)
    }

    // MARK: Installation

    private func install(on nav: UINavigationController) {
        let recognizer = ChatSwipeBackPanRecognizer(target: self, action: #selector(handlePan(_:)))
        recognizer.metrics = metrics
        recognizer.maximumNumberOfTouches = 1
        recognizer.delaysTouchesBegan = false
        recognizer.cancelsTouchesInView = false
        recognizer.allowedScrollTypesMask = .continuous
        recognizer.vetoProvider = { [weak self] point in
            guard let self else { return .noWindow }
            return self.veto(atStartPoint: point)
        }
        recognizer.competingGestureProvider = { [weak self] point in
            self?.hasCompetingGesture(at: point) ?? false
        }
        recognizer.delegate = self
        nav.view.addGestureRecognizer(recognizer)
        pan = recognizer
        wrapDelegateIfNeeded()
    }

    func teardown() {
        if let pan, let view = pan.view {
            view.removeGestureRecognizer(pan)
        }
        pan?.delegate = nil
        pan = nil
        if let proxy = delegateProxy, let nav, nav.delegate === proxy {
            nav.delegate = proxy.previous
        }
        delegateProxy = nil
        unlockScrollViews()
        driver = nil
        activeAnimator = nil
        isReleasing = false
        nav = nil
    }

    /// Re-wrap the delegate when someone (SwiftUI) reassigns `nav.delegate`.
    /// Never called while a swipe owns the transition.
    func wrapDelegateIfNeeded() {
        guard let nav, driver == nil else { return }
        if let proxy = delegateProxy, nav.delegate === proxy { return }
        let previous = (nav.delegate === delegateProxy) ? nil : nav.delegate
        let proxy = ChatSwipeBackNavDelegateProxy()
        proxy.owner = self
        proxy.previous = previous
        delegateProxy = proxy
        nav.delegate = proxy
    }

    // MARK: Transition ownership

    func shouldDriveInteractivePop(
        operation: UINavigationController.Operation,
        from fromVC: UIViewController,
        to toVC: UIViewController
    ) -> Bool {
        guard operation == .pop, driver != nil, activeAnimator != nil else { return false }
        // Decided from the transition's own from/to (the stack may already be
        // mutated by the time UIKit asks). Chat -> Home, exactly: any other pop
        // (Home root, Settings stack, remote page) keeps the system animator.
        return allowSettingsStack || (ChatSwipeBackScope.isChat(fromVC) && !ChatSwipeBackScope.isChat(toVC))
    }

    func driverIfDriving(animator: UIViewControllerAnimatedTransitioning) -> UIPercentDrivenInteractiveTransition? {
        // Asked before `startInteractiveTransition` runs, so `hasStarted` is
        // still false here on purpose: the animator identity is what ties this
        // controller to the transition.
        guard let driver, let activeAnimator, animator === activeAnimator else {
            return nil
        }
        return driver
    }

    // MARK: Gating

    private func veto(atStartPoint point: CGPoint) -> ChatSwipeBackVeto {
        guard let nav, let navView = nav.viewIfLoaded, navView.window != nil else {
            return .noWindow
        }
        if VoiceModePreference.shared.isCapturing { return .excludedHit }
        let top = nav.topViewController
        let below = nav.viewControllers.count == 2 ? nav.viewControllers.first : nil
        var context = ChatSwipeBackContext()
        context.isChatDirectlyAboveHome = allowSettingsStack && nav.viewControllers.count > 1
            || (nav.viewControllers.count == 2 && ChatSwipeBackScope.isChat(top)
                && (below.map { !ChatSwipeBackScope.isChat($0) } ?? false))
        context.stackTransitionActive = nav.transitionCoordinator != nil || driver != nil || isReleasing
        context.modalPresented = nav.presentedViewController != nil
            || (top?.presentedViewController != nil)
        context.rightToLeft = navView.effectiveUserInterfaceLayoutDirection == .rightToLeft
        context.hasWindow = navView.window != nil
        context.alreadyDriving = driver != nil || isReleasing

        let verdict = ChatSwipeBackPolicy.veto(
            context: context,
            startX: point.x,
            width: navView.bounds.width,
            metrics: metrics
        )
        guard verdict == .none else { return verdict }

        pendingLockTargets = []
        if let hit = navView.hitTest(point, with: nil),
           isExcluded(hit, pointInNav: point, in: navView) {
            pendingLockTargets = []
            return .excludedHit
        }
        return .none
    }

    /// Child interactions keep their drags. Walks the hit chain up to the nav
    /// view, collecting the scrollers the swipe would lock if it takes over.
    private func isExcluded(_ hit: UIView, pointInNav point: CGPoint, in navView: UIView) -> Bool {
        var current: UIView? = hit
        var lockTargets: [UIScrollView] = []
        while let view = current, view !== navView {
            if isExcludedView(view, pointInNav: point, in: navView) { return true }
            if let scrollView = view as? UIScrollView,
               !lockTargets.contains(where: { $0 === scrollView }) {
                lockTargets.append(scrollView)
            }
            current = view.superview
        }
        pendingLockTargets = lockTargets
        return false
    }

    private func isExcludedView(_ view: UIView, pointInNav point: CGPoint, in navView: UIView) -> Bool {
        if let excluded = view as? ChatSwipeBackExcluded,
           excluded.chatSwipeBackExcluded(at: view.convert(point, from: navView)) {
            return true
        }
        if view is UIControl || view is UISlider || view is UISwitch
            || view is UISegmentedControl || view is UIStepper
            || view is UIPageControl || view is UIDatePicker {
            return true
        }
        if view is UITextField { return true }
        if let textView = view as? UITextView {
            // Selection, the caret and editing belong to the text view: a drag
            // that starts on an active text view is never a pop.
            if textView.isFirstResponder || textView.isEditable {
                return true
            }
            if textView.isSelectable, (textView.selectedRange.length > 0) {
                return true
            }
        }
        if let scrollView = view as? UIScrollView, scrollView.isScrollEnabled,
           (scrollView.alwaysBounceHorizontal || scrollView.isPagingEnabled
            || ChatSwipeBackPolicy.defersToHorizontalContent(
                contentSize: scrollView.contentSize,
                boundsSize: scrollView.bounds.size
            )) {
            // Horizontal pager / sideways list / code block keeps the drag.
            return true
        }
        if let collectionView = view as? UICollectionView,
           rowDeclaresSwipeActions(collectionView, pointInNav: point, in: navView) {
            return true
        }
        if let tableView = view as? UITableView,
           rowDeclaresSwipeActions(tableView, pointInNav: point, in: navView) {
            return true
        }
        return false
    }

    /// Row swipe actions (delete & friends) are the row's own horizontal
    /// gesture; where a list declares them for the touched row, the pop never
    /// starts. `responds(to:)` is only a declaration check, the configuration
    /// closure is never invoked.
    private func rowDeclaresSwipeActions(_ collectionView: UICollectionView, pointInNav point: CGPoint, in navView: UIView) -> Bool {
        guard let delegate = collectionView.delegate else { return false }
        let local = collectionView.convert(point, from: navView)
        guard collectionView.indexPathForItem(at: local) != nil else { return false }
        return delegate.responds(to: #selector(UICollectionViewDelegate.collectionView(_:trailingSwipeActionsConfigurationForItemAt:)))
            || delegate.responds(to: #selector(UICollectionViewDelegate.collectionView(_:leadingSwipeActionsConfigurationForItemAt:)))
    }

    private func rowDeclaresSwipeActions(_ tableView: UITableView, pointInNav point: CGPoint, in navView: UIView) -> Bool {
        guard let delegate = tableView.delegate else { return false }
        let local = tableView.convert(point, from: navView)
        guard tableView.indexPathForRow(at: local) != nil else { return false }
        return delegate.responds(to: #selector(UITableViewDelegate.tableView(_:trailingSwipeActionsConfigurationForRowAt:)))
            || delegate.responds(to: #selector(UITableViewDelegate.tableView(_:leadingSwipeActionsConfigurationForRowAt:)))
    }

    /// A descendant recognizer that already claimed the touch wins, except for
    /// the pan of a purely vertical scroller (the message list), which the pop
    /// is allowed to overtake and lock.
    private func hasCompetingGesture(at pointInNav: CGPoint) -> Bool {
        guard let nav, let navView = nav.viewIfLoaded else { return true }
        var current: UIView? = navView.hitTest(pointInNav, with: nil)
        while let view = current, view !== navView {
            for recognizer in view.gestureRecognizers ?? [] where recognizer !== pan {
                guard recognizer.state == .began || recognizer.state == .changed else { continue }
                if isToleratedVerticalScrollerPan(recognizer) { continue }
                return true
            }
            current = view.superview
        }
        return false
    }

    private func isToleratedVerticalScrollerPan(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let scrollView = recognizer.view as? UIScrollView,
              recognizer === scrollView.panGestureRecognizer else {
            return false
        }
        guard scrollView.contentSize.height > scrollView.bounds.height + 1 else { return false }
        return !ChatSwipeBackPolicy.defersToHorizontalContent(
            contentSize: scrollView.contentSize,
            boundsSize: scrollView.bounds.size
        )
    }

    // MARK: Gesture driver

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer === pan, let nav, let navView = nav.viewIfLoaded else { return }
        let translation = recognizer.translation(in: navView)
        switch recognizer.state {
        case .began:
            beginInteractivePop()
            if let driver, driver.hasStarted {
                driver.update(ChatSwipeBackPolicy.progress(translationX: translation.x, width: navView.bounds.width))
            }
        case .changed:
            guard let driver, driver.hasStarted else { return }
            driver.update(ChatSwipeBackPolicy.progress(translationX: translation.x, width: navView.bounds.width))
        case .ended, .cancelled, .failed:
            guard let driver, driver.hasStarted else {
                unlockScrollViews()
                return
            }
            let progress = ChatSwipeBackPolicy.progress(translationX: translation.x, width: navView.bounds.width)
            let velocityX = recognizer.velocity(in: navView).x
            let release = ChatSwipeBackPolicy.release(progress: progress, velocityX: velocityX, metrics: metrics)
            isReleasing = true
            driver.completionCurve = .easeOut
            driver.completionSpeed = 1.15
            if recognizer.state == .ended, release == .commit {
                driver.finish()
            } else {
                driver.cancel()
            }
            // Self-healing cap: the animator's completion is the ownership
            // boundary, but if it never lands (an animator replacement, a
            // transition torn down by someone else) the driver must not stay
            // armed and swallow every later swipe.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.driver === driver else { return }
                    self.transitionDidComplete()
                }
            }
        default:
            break
        }
    }

    private func beginInteractivePop() {
        guard let nav, driver == nil, !isReleasing else { return }
        guard (allowSettingsStack && nav.viewControllers.count > 1)
                || (ChatSwipeBackScope.isChat(nav.topViewController) && nav.viewControllers.count == 2) else {
            return
        }
        lockScrollViews(pendingLockTargets)
        pendingLockTargets = []

        let animator = ChatSwipeBackPopAnimator()
        animator.metrics = metrics
        animator.onCompleted = { [weak self] _ in
            self?.transitionDidComplete()
        }
        let driver = ChatSwipeBackDriver()
        activeAnimator = animator
        self.driver = driver

        // Goes through the public pop; UIKit asks our wrapped delegate for the
        // animator + interaction controller and pauses on the first frame.
        nav.popViewController(animated: true)

        guard driver.hasStarted else {
            // Starting may be deferred by UIKit (a layout is in flight). If it
            // never starts, the delegate was not consulted at all (someone
            // replaced nav.delegate): the transition then runs
            // non-interactively. Give the content its scrolling back and drop
            // the stale driver so it can never answer for a later transition.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !driver.hasStarted, self.driver === driver else { return }
                    self.driver = nil
                    self.activeAnimator = nil
                    self.isReleasing = false
                    self.unlockScrollViews()
                }
            }
            return
        }
    }

    private func transitionDidComplete() {
        driver = nil
        activeAnimator = nil
        isReleasing = false
        unlockScrollViews()
    }

    // MARK: Scroll locking

    private func lockScrollViews(_ scrollViews: [UIScrollView]) {
        unlockScrollViews()
        guard !scrollViews.isEmpty else { return }
        lockedScrollViews = scrollViews
        lockedContentOffsets = scrollViews.map(\.contentOffset)
        for scrollView in scrollViews {
            scrollView.isScrollEnabled = false
        }
    }

    private func unlockScrollViews() {
        guard !lockedScrollViews.isEmpty else { return }
        for (index, scrollView) in lockedScrollViews.enumerated() {
            scrollView.isScrollEnabled = true
            guard index < lockedContentOffsets.count else { continue }
            let original = lockedContentOffsets[index]
            if abs(scrollView.contentOffset.x - original.x) > 0.5
                || abs(scrollView.contentOffset.y - original.y) > 0.5 {
                scrollView.setContentOffset(original, animated: false)
            }
        }
        lockedScrollViews = []
        lockedContentOffsets = []
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan, let nav else { return false }
        // Already decided in `touchesMoved` (public, self-judged axis): do not
        // re-litigate it here.
        if let recognizer = gestureRecognizer as? ChatSwipeBackPanRecognizer, recognizer.isFollowing {
            return recognizer.veto == .none
        }
        guard driver == nil, !isReleasing, nav.viewIfLoaded?.window != nil else { return false }
        let velocity = (gestureRecognizer as? UIPanGestureRecognizer)?.velocity(in: nav.view) ?? .zero
        // A vertical start is never ours (Nagram's `gestureRecognizerShouldBegin`).
        if abs(velocity.y) > 4, abs(velocity.y) > abs(velocity.x) * 1.5 { return false }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === pan else { return false }
        // Only the vertical scroller may run alongside: the pop locks it as soon
        // as the drag is clearly horizontal, so a vertical scroll that wins
        // first is left intact.
        return isToleratedVerticalScrollerPan(otherGestureRecognizer)
    }
}

// MARK: - Per-nav registry

@MainActor
enum ChatSwipeBackInstallation {
    private final class Box: NSObject {
        weak var controller: ChatSwipeBackController?
        init(_ controller: ChatSwipeBackController) { self.controller = controller }
    }

    nonisolated(unsafe) private static var controllerKey: UInt8 = 0

    @discardableResult
    static func ensureInstalled(on nav: UINavigationController, allowSettingsStack: Bool) -> ChatSwipeBackController {
        if let existing = controller(for: nav) { return existing }
        let controller = ChatSwipeBackController(nav: nav, allowSettingsStack: allowSettingsStack)
        objc_setAssociatedObject(nav, &controllerKey, Box(controller), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return controller
    }

    static func controller(for nav: UINavigationController) -> ChatSwipeBackController? {
        (objc_getAssociatedObject(nav, &controllerKey) as? Box)?.controller
    }

    static func refreshDelegateWrap(on nav: UINavigationController) {
        controller(for: nav)?.wrapDelegateIfNeeded()
    }

    static func uninstall(from nav: UINavigationController) {
        let existing = controller(for: nav)
        existing?.teardown()
        objc_setAssociatedObject(nav, &controllerKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
}

// MARK: - Installer

/// Mounted as a background of `ContentView.stackLayout`'s `NavigationStack`
/// (the Home <-> Chat stack) — never on Home's own content, Settings' sheet
/// stack or the iPad split detail. Its only job is to find that navigation
/// controller and keep the controller attached to it.
struct ChatSwipeBackInstaller: UIViewRepresentable {
    var allowSettingsStack = false
    final class ProbeView: UIView {
        private weak var attachedNav: UINavigationController?
        private var retryToken: Int = 0
        private var installedController: ChatSwipeBackController?
        var allowSettingsStack = false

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
            if window != nil {
                syncAttachment()
            } else {
                detach()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard window != nil else { return }
            if attachedNav == nil {
                syncAttachment()
            } else if let nav = attachedNav {
                ChatSwipeBackInstallation.refreshDelegateWrap(on: nav)
            }
        }

        func syncAttachment() {
            guard window != nil else { return }
            guard let nav = findNavigationController() else {
                scheduleRetries()
                return
            }
            retryToken &+= 1
            if attachedNav !== nav {
                detach()
                attachedNav = nav
                installedController = ChatSwipeBackInstallation.ensureInstalled(on: nav, allowSettingsStack: allowSettingsStack)
            } else {
                ChatSwipeBackInstallation.refreshDelegateWrap(on: nav)
            }
        }

        func detach() {
            retryToken &+= 1
            if let nav = attachedNav {
                ChatSwipeBackInstallation.uninstall(from: nav)
            }
            installedController = nil
            attachedNav = nil
        }

        private func scheduleRetries() {
            retryToken &+= 1
            let token = retryToken
            for delay in [0.0, 0.05, 0.18, 0.45] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.retryToken == token, self.window != nil else { return }
                        if self.attachedNav == nil { self.syncAttachment() }
                    }
                }
            }
        }

        private func findNavigationController() -> UINavigationController? {
            var firstHostVC: UIViewController?
            var responder: UIResponder? = next
            while let current = responder {
                if let nav = current as? UINavigationController { return nav }
                if let vc = current as? UIViewController {
                    if let nav = vc.navigationController { return nav }
                    if firstHostVC == nil { firstHostVC = vc }
                    if vc.presentingViewController != nil { break }
                }
                responder = current.next
            }
            if let host = firstHostVC { return Self.findNavigationController(in: host) }
            return nil
        }

        private static func findNavigationController(in root: UIViewController) -> UINavigationController? {
            if let nav = root as? UINavigationController { return nav }
            for child in root.children {
                if let found = findNavigationController(in: child) { return found }
            }
            return nil
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.allowSettingsStack = allowSettingsStack
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        if uiView.window != nil { uiView.syncAttachment() }
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.detach()
    }
}
