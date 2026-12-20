//
//  ChatSwipeBackGesture.swift
//  Minis - chat page (AIChatView)
//
//  [T-chat-content-swipe-back] Nagram-style "swipe back from inside the chat"
//  — right-swipe anywhere in the chat content (not only the leading edge) pops
//  Chat -> Home 1:1 under the finger, with cancel and commit.
//
//  Scope and rules (see docs/minismod/HANDOFF-20261210-CHAT-SWIPE-BACK.md):
//   * Scoped to compact iPhone: Home shortcut, Chat -> Home, and pushed
//     Settings pages. Root Settings and WebApp use the same recognizer but
//     own their presentation. Existing edge recognizers are not driven.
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
import OSLog
import QuartzCore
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
/// Keep the original touch origin. Do not use UIPan's recognition-relative
/// translation for driving or its first sample can disagree with intent.
@MainActor
final class ChatSwipeBackPanRecognizer: UIPanGestureRecognizer {
    private(set) var veto: ChatSwipeBackVeto = .none
    var vetoProvider: ((CGPoint) -> ChatSwipeBackVeto)?
    var competingGestureProvider: ((CGPoint) -> Bool)?
    var metrics: ChatSwipeBackMetrics = .standard
    // Only Settings root dismissal reverses intent; existing consumers keep physical rightward input.
    var followsLeftwardIntent = false

    private var startPoint: CGPoint = .zero
    private var originInWindow: CGPoint = .zero
    private weak var touchWindow: UIWindow?
    private(set) var rawTranslation: CGPoint = .zero
    private(set) var motion = ChatSwipeBackMotion()
    private(set) var touchDownTime: TimeInterval = 0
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
        touchWindow = nil
        rawTranslation = .zero
        motion = ChatSwipeBackMotion()
        touchDownTime = 0
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let view, let window = view.window else {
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
        startPoint = point
        touchWindow = window
        originInWindow = touch.location(in: window)
        touchDownTime = touch.timestamp
        sample(touch)
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        sample(touch)
        guard !validated else {
            super.touchesMoved(touches, with: event)
            return
        }
        let intentTranslation = followsLeftwardIntent
            ? NagramSettingsDismissDirection.normalized(rawTranslation) : rawTranslation
        switch ChatSwipeBackPolicy.intent(for: intentTranslation, metrics: metrics) {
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

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { sample(touch) }
        super.touchesEnded(touches, with: event)
    }

    private func sample(_ touch: UITouch) {
        guard let window = touchWindow else { return }
        let point = touch.location(in: window)
        rawTranslation = CGPoint(x: point.x - originInWindow.x, y: point.y - originInWindow.y)
        motion.add(x: rawTranslation.x, time: touch.timestamp)
    }
}

// MARK: - Pop transition

/// Percent-driven pop: 1:1 finger tracking, `finish()`/`cancel()` on release.
@MainActor
class ChatSwipeBackDriver: UIPercentDrivenInteractiveTransition {
    @MainActor private final class FrameTarget: NSObject {
        weak var driver: ChatSwipeBackDriver?
        @objc func step(_ link: CADisplayLink) {
            guard let driver else { link.invalidate(); return }
            driver.advancePageSpring(link)
        }
    }

    private var springLink: CADisplayLink?
    private var pageContinuation: (curve: NagramPageReleaseSpring, startedAt: CFTimeInterval)?
    private(set) var hasStarted = false
    private(set) var lastProgress: CGFloat = 0
    var isSpringSettling: Bool { springLink != nil }

    override func update(_ percentComplete: CGFloat) {
        lastProgress = percentComplete
        super.update(percentComplete)
    }

    // Shared by interactive chat pop and Home ↔ Settings. Never fire on cancellation.
    private let pageFeedback = UIImpactFeedbackGenerator(style: .light)
    private var didPlayFeedback = false

    func settlePage(commit: Bool, velocityX: CGFloat, width: CGFloat, fallbackSpeed: CGFloat,
                    springEnabled: Bool? = nil) {
        guard hasStarted, !isSpringSettling else { return }
        if commit && !didPlayFeedback {
            didPlayFeedback = true
            pageFeedback.impactOccurred()
        }
        completionCurve = .easeOut
        guard springEnabled ?? !UIAccessibility.isReduceMotionEnabled else {
            completionSpeed = fallbackSpeed
            if commit { finish() } else { cancel() }
            return
        }
        let curve = NagramPageReleaseSpring(progress: lastProgress, velocityX: velocityX, width: width, commit: commit)
        if curve.start == curve.target {
            if commit { finish() } else { cancel() }
            return
        }
        let target = FrameTarget()
        target.driver = self
        let link = CADisplayLink(target: target, selector: #selector(FrameTarget.step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        springLink = link
        pageContinuation = (curve, CACurrentMediaTime())
        link.add(to: .main, forMode: .common)
    }

    private func advancePageSpring(_ link: CADisplayLink) {
        guard springLink === link, let continuation = pageContinuation else { return }
        let sample = continuation.curve.sample(elapsed: CGFloat(link.targetTimestamp - continuation.startedAt))
        update(sample.progress)
        guard sample.finished, springLink === link else { return }
        stopPageSpring()
        if continuation.curve.target == 1 { finish() } else { cancel() }
    }

    func stopPageSpring() {
        springLink?.invalidate()
        springLink = nil
        pageContinuation = nil
    }

    var onStarted: (() -> Void)?

    override func startInteractiveTransition(_ transitionContext: UIViewControllerContextTransitioning) {
        didPlayFeedback = false
        pageFeedback.prepare()
        hasStarted = true
        super.startInteractiveTransition(transitionContext)
        let callback = onStarted
        onStarted = nil
        callback?()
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
                options: [.curveLinear, .allowUserInteraction],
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
    private var chromeFed = false
    private var latestProgress: CGFloat = 0
    private var beginTime: TimeInterval = 0
    private var firstUpdateTime: TimeInterval?
    private var firstProgress: CGFloat = 0
    private let log = Logger(subsystem: "com.minismod", category: "ChatSwipeAB")
    private var isReleasing = false
    var metrics: ChatSwipeBackMetrics = .standard

    private let settingsStack: Bool
    var homeSwipe: NagramCoverSwipeRequest?
    private var homeDrag: NagramCoverSwipeDrag?
    var canOpenHome: (() -> Bool)?

    init(nav: UINavigationController, settingsStack: Bool) {
        self.settingsStack = settingsStack
        self.nav = nav
        super.init()
        install(on: nav)
    }

    // MARK: Installation

    private func install(on nav: UINavigationController) {
        let recognizer = ChatSwipeBackPanRecognizer(target: self, action: #selector(handlePan(_:)))
        recognizer.metrics = metrics
        recognizer.maximumNumberOfTouches = 1
        recognizer.delaysTouchesBegan = false
        recognizer.cancelsTouchesInView = true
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
    }

    func teardown() {
        if let pan, let view = pan.view {
            view.removeGestureRecognizer(pan)
        }
        pan?.delegate = nil
        pan = nil
        restoreDelegate()
        homeDrag?.settle(commit: false, velocity: 0)
        homeDrag = nil
        if let driver {
            let shouldCancel = driver.hasStarted && (!isReleasing || driver.isSpringSettling)
            driver.stopPageSpring()
            if shouldCancel { driver.cancel() }
        }
        feedChrome(.cancelled)
        driver = nil
        activeAnimator = nil
        isReleasing = false
        nav = nil
    }

    private func restoreDelegate() {
        if let proxy = delegateProxy, let nav, nav.delegate === proxy {
            nav.delegate = proxy.previous
        }
        delegateProxy = nil
    }

    /// Install only when the scoped gesture starts an actual transition. Native
    /// edges and ordinary navigation otherwise keep the original delegate.
    private func wrapDelegateIfNeeded() {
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
        return settingsStack || (ChatSwipeBackScope.isChat(fromVC) && !ChatSwipeBackScope.isChat(toVC))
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
        if UIAccessibility.isReduceMotionEnabled || VoiceModePreference.shared.isCapturing { return .excludedHit }
        let top = nav.topViewController
        let below = nav.viewControllers.count == 2 ? nav.viewControllers.first : nil
        var context = ChatSwipeBackContext()
        context.isChatDirectlyAboveHome = (settingsStack && nav.viewControllers.count > 1)
            || canOpenFromHome(in: nav)
            || (nav.viewControllers.count == 2 && ChatSwipeBackScope.isChat(top)
                && (below.map { !ChatSwipeBackScope.isChat($0) } ?? false))
        context.stackTransitionActive = nav.transitionCoordinator != nil || driver != nil || isReleasing
        context.modalPresented = nav.presentedViewController != nil
            || (top?.presentedViewController != nil)
        context.rightToLeft = navView.effectiveUserInterfaceLayoutDirection == .rightToLeft
        context.hasWindow = navView.window != nil
        context.alreadyDriving = driver != nil || isReleasing
        context.reservesSystemEdge = !canOpenFromHome(in: nav)
        if settingsStack, top?.navigationItem.searchController?.isActive == true { return .excludedHit }

        let verdict = ChatSwipeBackPolicy.veto(
            context: context,
            startX: point.x,
            width: navView.bounds.width,
            metrics: metrics
        )
        guard verdict == .none else { return verdict }

        if let hit = navView.hitTest(point, with: nil),
           isExcluded(hit, pointInNav: point, in: navView) {
            return .excludedHit
        }
        return .none
    }

    /// Inspect the hit ancestry without writing to a child view or its scroll state.
    private func isExcluded(_ hit: UIView, pointInNav point: CGPoint, in navView: UIView) -> Bool {
        var current: UIView? = hit
        while let view = current, view !== navView {
            if isExcludedView(view, pointInNav: point, in: navView) { return true }
            current = view.superview
        }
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
    private func rowDeclaresSwipeActions(_ tableView: UITableView, pointInNav point: CGPoint, in navView: UIView) -> Bool {
        guard let delegate = tableView.delegate else { return false }
        let local = tableView.convert(point, from: navView)
        guard tableView.indexPathForRow(at: local) != nil else { return false }
        return delegate.responds(to: #selector(UITableViewDelegate.tableView(_:trailingSwipeActionsConfigurationForRowAt:)))
            || delegate.responds(to: #selector(UITableViewDelegate.tableView(_:leadingSwipeActionsConfigurationForRowAt:)))
    }

    /// Genuine competitors win. A passive selection observer is not one.
    private func hasCompetingGesture(at pointInNav: CGPoint) -> Bool {
        guard let nav, let navView = nav.viewIfLoaded else { return true }
        var current: UIView? = navView.hitTest(pointInNav, with: nil)
        while let view = current, view !== navView {
            for recognizer in view.gestureRecognizers ?? [] where recognizer !== pan {
                guard recognizer.state == .began || recognizer.state == .changed else { continue }
                if let markdown = view as? SelectableMarkdownTextView,
                   markdown.isPassiveChatSwipeObserver(recognizer) { continue }
                return true
            }
            current = view.superview
        }
        return false
    }

    static func isVerticalScrollerPan(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let scrollView = recognizer.view as? UIScrollView, scrollView.isScrollEnabled,
              !scrollView.isPagingEnabled, !scrollView.alwaysBounceHorizontal,
              recognizer === scrollView.panGestureRecognizer else {
            return false
        }
        guard scrollView.alwaysBounceVertical || scrollView.contentSize.height > scrollView.bounds.height + 1 else { return false }
        return !ChatSwipeBackPolicy.defersToHorizontalContent(
            contentSize: scrollView.contentSize,
            boundsSize: scrollView.bounds.size
        )
    }

    // MARK: Gesture driver

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard let pan, recognizer === pan, let navView = nav?.viewIfLoaded else { return }
        latestProgress = ChatSwipeBackPolicy.progress(translationX: pan.rawTranslation.x, width: navView.bounds.width)
        if let drag = homeDrag {
            switch pan.state {
            case .changed:
                drag.update(translation: pan.rawTranslation.x)
            case .ended:
                homeDrag = nil
                drag.update(translation: pan.rawTranslation.x)
                let velocity = pan.motion.velocity
                drag.settle(commit: ChatSwipeBackPolicy.release(progress: drag.progress,
                    velocityX: velocity, width: drag.width, metrics: metrics) == .commit, velocity: velocity)
            case .cancelled, .failed:
                homeDrag = nil
                drag.settle(commit: false, velocity: 0)
            default: break
            }
            return
        }
        if let nav, canOpenFromHome(in: nav) {
            guard pan.state == .began else { return }
            homeDrag = homeSwipe?.startSettings(width: navView.bounds.width, translation: pan.rawTranslation.x)
            return
        }
        switch pan.state {
        case .began:
            beginTime = CACurrentMediaTime()
            firstUpdateTime = nil
            beginInteractivePop()
        case .changed:
            guard let driver, driver.hasStarted, !isReleasing else { return }
            feedChrome(.changed)
            updateProgress(driver)
        case .ended, .cancelled, .failed:
            guard let driver, !isReleasing else { return }
            feedChrome(pan.state)
            let width = max(1, navView.bounds.width)
            let velocityX = pan.motion.velocity
            let release = ChatSwipeBackPolicy.release(progress: latestProgress, velocityX: velocityX, width: width, metrics: metrics)
            let commit = pan.state == .ended && release == .commit
            let speed = ChatSwipeBackPolicy.continuationSpeed(commit: commit, progress: latestProgress,
                velocityX: pan.state == .ended ? velocityX : 0, width: width, duration: metrics.popDuration)
            let shouldUpdateTerminalPosition = pan.state == .ended
            let releaseVelocity = shouldUpdateTerminalPosition ? velocityX : 0
            isReleasing = true
            if let firstUpdateTime {
                let startMs = max(0, (beginTime - pan.touchDownTime) * 1000)
                let updateMs = (firstUpdateTime - beginTime) * 1000
                log.debug("content swipe intent_ms=\(startMs) driver_ms=\(updateMs) first_p=\(Double(self.firstProgress)) release_p=\(Double(self.latestProgress)) vx=\(Double(velocityX)) speed=\(Double(speed)) commit=\(commit)")
            }
            // A quick release may beat UIKit's start callback. Replay it only for
            // this exact driver and keep the final position in the same coordinates.
            if driver.hasStarted {
                settle(driver, commit: commit, speed: speed, velocityX: releaseVelocity, width: width, updateTerminalPosition: shouldUpdateTerminalPosition)
            } else {
                driver.onStarted = { [weak self, weak driver] in
                    guard let self, let driver, self.driver === driver else { return }
                    self.settle(driver, commit: commit, speed: speed, velocityX: releaseVelocity, width: width, updateTerminalPosition: shouldUpdateTerminalPosition)
                }
            }
        default:
            break
        }
    }

    private func updateProgress(_ driver: ChatSwipeBackDriver) {
        if firstUpdateTime == nil {
            firstUpdateTime = CACurrentMediaTime()
            firstProgress = latestProgress
        }
        driver.update(latestProgress)
    }

    private func settle(_ driver: ChatSwipeBackDriver, commit: Bool, speed: CGFloat,
                        velocityX: CGFloat, width: CGFloat, updateTerminalPosition: Bool) {
        if updateTerminalPosition { updateProgress(driver) }
        let springEnabled = !UIAccessibility.isReduceMotionEnabled
        if commit, springEnabled, !settingsStack, let nav, driver.lastProgress < 1 {
            // The percent driver finishes at the endpoint; give the fixed row
            // its release cue now, not after the page has already slid away.
            NagramSettingsChromeBridge.chatContentSpringWillCommit(in: nav)
        }
        driver.settlePage(commit: commit, velocityX: velocityX, width: width,
                          fallbackSpeed: speed, springEnabled: springEnabled)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak driver] in
            guard let self, let driver, self.driver === driver,
                  self.nav?.transitionCoordinator == nil else { return }
            self.transitionDidComplete(reason: "settled without callback")
        }
    }

    private func canOpenFromHome(in nav: UINavigationController) -> Bool {
        !settingsStack && nav.viewControllers.count == 1 && nav.presentedViewController == nil
            && nav.topViewController?.presentedViewController == nil && nav.transitionCoordinator == nil
            && homeSwipe?.isReady == true && canOpenHome?() == true
    }

    private func beginInteractivePop() {
        guard let nav, driver == nil, !isReleasing, nav.transitionCoordinator == nil,
              settingsStack ? nav.viewControllers.count > 1
                : (ChatSwipeBackScope.isChat(nav.topViewController) && nav.viewControllers.count == 2) else { return }
        wrapDelegateIfNeeded()
        guard let proxy = delegateProxy, nav.delegate === proxy else { return }

        let animator = ChatSwipeBackPopAnimator()
        animator.metrics = metrics
        let driver = ChatSwipeBackDriver()
        animator.onCompleted = { [weak self, weak driver] committed in
            guard let self, let driver, self.driver === driver else { return }
            self.transitionDidComplete(reason: committed ? "animator committed" : "animator cancelled")
        }
        driver.onStarted = { [weak self, weak driver] in
            guard let self, let driver, self.driver === driver else { return }
            self.feedChrome(.changed)
            self.updateProgress(driver)
        }
        activeAnimator = animator
        self.driver = driver
        feedChrome(.began)
        let popped = nav.popViewController(animated: true)
        guard self.driver === driver else { return }
        if popped == nil, !driver.hasStarted {
            transitionDidComplete(reason: "pop rejected")
            return
        }
        // A UIKit completion is also authoritative if the custom animator was
        // bypassed. Tie it to this driver so it cannot clear a newer swipe.
        nav.transitionCoordinator?.animate(alongsideTransition: nil) { [weak self, weak driver] context in
            guard let self, let driver, self.driver === driver else { return }
            self.transitionDidComplete(reason: context.isCancelled ? "UIKit cancelled" : "UIKit committed")
        }
        // Retry the shared chrome adoption after UIKit has published the coordinator.
        if driver.hasStarted, self.driver === driver, !isReleasing { feedChrome(.changed) }
        if !driver.hasStarted {
            DispatchQueue.main.async { [weak self, weak driver, weak nav] in
                guard let self, let driver, self.driver === driver, !driver.hasStarted,
                      nav?.transitionCoordinator == nil else { return }
                self.transitionDidComplete(reason: "pop never started")
            }
        }
    }

    private func feedChrome(_ state: UIGestureRecognizer.State) {
        guard !settingsStack else { return }
        if state == .began { chromeFed = true }
        guard chromeFed else { return }
        if state == .ended || state == .cancelled || state == .failed { chromeFed = false }
        if let nav { NagramSettingsChromeBridge.chatContentSwipe(state, in: nav) }
    }

    private func transitionDidComplete(reason: String) {
        // Invalidate the session before handing control back. A reentrant or
        // late animator/driver callback no longer owns the current transition.
        driver?.stopPageSpring()
        driver = nil
        activeAnimator = nil
        isReleasing = false
        feedChrome(.cancelled)
        restoreDelegate()
        log.info("content pop cleanup: \(reason, privacy: .public)")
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

    // Let the content pan decide first for *vertical scroll pans only*. An
    // early vertical failure releases them; a horizontal win prevents a scroll
    // without toggling isScrollEnabled, freezing offset, or simulating touches.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === pan && Self.isVerticalScrollerPan(otherGestureRecognizer)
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
    static func ensureInstalled(on nav: UINavigationController, settingsStack: Bool) -> ChatSwipeBackController {
        if let existing = controller(for: nav) { return existing }
        let controller = ChatSwipeBackController(nav: nav, settingsStack: settingsStack)
        objc_setAssociatedObject(nav, &controllerKey, Box(controller), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return controller
    }

    static func controller(for nav: UINavigationController) -> ChatSwipeBackController? {
        (objc_getAssociatedObject(nav, &controllerKey) as? Box)?.controller
    }

    static func uninstall(from nav: UINavigationController) {
        let existing = controller(for: nav)
        existing?.teardown()
        objc_setAssociatedObject(nav, &controllerKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
}

// MARK: - Installer

/// Mounted on the compact Home/Chat or Settings NavigationStack. Nothing is
/// attached to the split view or unrelated navigation controllers.
struct ChatSwipeBackInstaller: UIViewRepresentable {
    var settingsStack = false
    var canOpenHome: (() -> Bool)? = nil
    var homeSwipe: NagramCoverSwipeRequest? = nil

    final class ProbeView: UIView {
        var settingsStack = false
        var canOpenHome: (() -> Bool)?
        var homeSwipe: NagramCoverSwipeRequest?
        private weak var attachedNav: UINavigationController?
        private var retryToken: Int = 0
        private var installedController: ChatSwipeBackController?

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
                installedController = ChatSwipeBackInstallation.ensureInstalled(on: nav, settingsStack: settingsStack)
            }
            installedController?.canOpenHome = canOpenHome
            installedController?.homeSwipe = homeSwipe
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
        let probe = ProbeView()
        configure(probe)
        return probe
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        configure(uiView)
        if uiView.window != nil { uiView.syncAttachment() }
    }

    private func configure(_ probe: ProbeView) {
        probe.settingsStack = settingsStack
        probe.canOpenHome = canOpenHome
        probe.homeSwipe = homeSwipe
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.detach()
    }
}
