import SwiftUI
import UIKit
import WebKit

private let webAppWebLogger = AppLogger(category: "WebAppWeb")

/// Fullscreen, immersive WKWebView host that renders one WebAppShortcut.
/// Hides the status bar and the host nav bar to give the HTML the entire
/// screen. Intentionally minimal — no tab strip, no URL bar, no JS bridge.
///
/// Security posture:
///   - Loads only via `loadFileURL(_:allowingReadAccessTo:)`. The supplied
///     scope root from `WebAppPathResolver` bounds what the page can pull in.
///   - Navigation policy rejects every non-`file:` / non-`about:` URL.
///     `http://`, `https://`, `data:`, and any custom scheme (including our
///     own `minis://`) are blocked so a hostile HTML can't escape into the
///     real browser or the host app.
///   - Persistent website data store, isolated per shortcut by its UUID
///     (iOS 17+ `WKWebsiteDataStore(forIdentifier:)`; `.default()` on older
///     OSes). Cookies / localStorage / sessionStorage carry over between
///     launches so logged-in shortcuts stay logged in, and each shortcut's
///     session is walled off from every other shortcut's.
///   - No `WKScriptMessageHandler` registered. `window.webkit` is unset.
final class WebAppWebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate,
                                    UIGestureRecognizerDelegate {
    private let shortcut: WebAppShortcut
    private let resolved: WebAppPathResolver.Resolved
    private var webView: WKWebView!

    // MARK: Content swipe-back state
    //
    // [T-webapp-content-swipe-back] Nagram-style full-page right swipe. The
    // page follows the finger 1:1 and the release decides commit / cancel; the
    // *removal* of the cover is commit-only (see `installContentSwipeBack`),
    // because a SwiftUI `fullScreenCover` cannot be driven by a
    // `UIPercentDrivenInteractiveTransition` from inside its own content.
    private var swipePan: ChatSwipeBackPanRecognizer?
    /// Slightly stricter than the chat page: a WebApp can host its own
    /// horizontal content (code blocks, carousels, tables), so the drag has to
    /// be clearly sideways before the page is taken away from the HTML.
    private let swipeMetrics: ChatSwipeBackMetrics = {
        var metrics = ChatSwipeBackMetrics.standard
        metrics.horizontalBeginDistance = 12
        metrics.verticalFailDistance = 6
        metrics.maxAmbiguousTravel = 16
        metrics.commitProgress = 0.32
        return metrics
    }()
    /// 0...1 of the swipe distance, mirrored into the page transform.
    private var swipeProgress: CGFloat = 0
    /// A drag currently owns the page (transform applied, scroll locked).
    private var swipeTracking = false
    /// A commit / cancel settle animation is in flight; no new drag may start.
    private var swipeSettling = false
    /// Reduce-motion users get no drag tracking: release decides, commit closes.
    private var swipeReduceMotionArmed = false
    /// The cover has been handed back to the host; never dismiss twice.
    private var swipeDidCommitDismissal = false
    private var lockedWebScrollEnabled: Bool?
    private var lockedWebScrollOffset: CGPoint = .zero
    private weak var menuHost: UIView?

    init(shortcut: WebAppShortcut, resolved: WebAppPathResolver.Resolved) {
        self.shortcut = shortcut
        self.resolved = resolved
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { [.bottom] }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let cfg = WKWebViewConfiguration()
        // Persistent, per-shortcut-isolated storage so cookies / localStorage /
        // sessionStorage survive across launches (no repeated logins). iOS 17+
        // gives each shortcut its own on-disk store keyed by its UUID, so two
        // shortcuts never share a session; older OSes fall back to the shared
        // default store (still persistent, but not isolated).
        if #available(iOS 17.0, *) {
            cfg.websiteDataStore = WKWebsiteDataStore(forIdentifier: UUID(uuidString: shortcut.id) ?? UUID())
        } else {
            cfg.websiteDataStore = .default()
        }
        cfg.suppressesIncrementalRendering = false
        cfg.allowsInlineMediaPlayback = true
        // No JS bridge: leave userContentController bare. Don't register
        // any WKScriptMessageHandler, don't inject a WKUserScript that
        // exposes native APIs.
        if #available(iOS 14.0, *) {
            cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        }

        let wv = WKWebView(frame: view.bounds, configuration: cfg)
        wv.translatesAutoresizingMaskIntoConstraints = false
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.backgroundColor = .black
        wv.allowsBackForwardNavigationGestures = false
        // Don't let UIKit add safe-area insets on top of the WebView's
        // own viewport-fit=cover handling. Otherwise the status-bar slot
        // shows as a black bar at the top and the home-indicator slot
        // doubles up at the bottom (page already uses env(safe-area-…)).
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.automaticallyAdjustsScrollIndicatorInsets = false
        view.addSubview(wv)
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: view.topAnchor),
            wv.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            wv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        webView = wv

        // Left-edge swipe — iOS-canonical "go back" gesture. Kept as a
        // belt-and-braces escape hatch in case the user dismisses the
        // floating menu without picking Close.
        let edgePan = MinisLeftEdgePan(
            canStart: { [weak self] in
                guard let self else { return false }
                return self.presentedViewController == nil && !self.isBeingDismissed
                    && self.transitionCoordinator == nil
                    && !self.swipeTracking && !self.swipeSettling
                    && !self.swipeDidCommitDismissal && !self.webContentConsumesRightwardDrag()
            },
            onCommit: { [weak self] in self?.dismiss(animated: true) }
        )
        view.addGestureRecognizer(edgePan)

        installContentSwipeBack()

        // Always-on "…" floating menu in the bottom-right. Mirrors
        // MinisSafariView's bottom-right dot menu so the two immersive
        // paths feel the same. Without this the user has no visible
        // way out of a Home-Screen-launched WebApp.
        installMenuButton()

        webAppWebLogger.info("loading shortcut id=\(shortcut.id.prefix(8)) scope=\(shortcut.pathScope.rawValue) htmlURL=\(resolved.htmlURL.lastPathComponent) readRoot=\(resolved.readAccessRoot.lastPathComponent)")
        webView.loadFileURL(resolved.htmlURL, allowingReadAccessTo: resolved.readAccessRoot)
    }

    // MARK: - Content swipe back

    /// [T-webapp-content-swipe-back] Full-page right swipe, Nagram
    /// `InteractiveTransitionGestureRecognizer` shaped: the drag has to prove a
    /// dominant leading -> trailing intent before it takes the page away from
    /// the HTML, and everything the WebApp can do horizontally (page scroll,
    /// zoom, text selection, its own controls) keeps the touch.
    ///
    /// Interactivity: the page follows the finger 1:1 through a plain
    /// `transform` (never a touch-blocking overlay, never a scroll hijack), and
    /// the release decides commit / cancel, mirroring the chat swipe-back
    /// metrics. The *dismissal itself* is commit-only: the cover belongs to a
    /// SwiftUI `fullScreenCover`, whose removal is driven by the host's binding
    /// and cannot be attached to a `UIPercentDrivenInteractiveTransition` from
    /// inside the presented content. A widened presentation mechanism would be
    /// needed for a true interactive dismissal; see the report.
    private func installContentSwipeBack() {
        let pan = ChatSwipeBackPanRecognizer(target: self, action: #selector(handleContentSwipe(_:)))
        pan.metrics = swipeMetrics
        pan.maximumNumberOfTouches = 1
        pan.delaysTouchesBegan = false
        pan.cancelsTouchesInView = false
        pan.allowedScrollTypesMask = .continuous
        pan.vetoProvider = { [weak self] point in
            guard let self else { return .noWindow }
            return self.contentSwipeVeto(atStartPoint: point)
        }
        pan.competingGestureProvider = { [weak self] point in
            self?.contentSwipeCompetingGesture(at: point) ?? true
        }
        pan.delegate = self
        view.addGestureRecognizer(pan)
        swipePan = pan
    }

    // MARK: Gating

    private func contentSwipeVeto(atStartPoint point: CGPoint) -> ChatSwipeBackVeto {
        guard let window = view.window, window.bounds.width > 0 else { return .noWindow }
        if view.effectiveUserInterfaceLayoutDirection == .rightToLeft { return .rightToLeft }
        if swipeTracking || swipeSettling || swipeDidCommitDismissal { return .alreadyDriving }
        if presentedViewController != nil { return .modalPresented }
        if isBeingPresented || isBeingDismissed || transitionCoordinator != nil {
            return .stackTransitionActive
        }
        // The leading strip belongs to `MinisLeftEdgePan`; the two gestures
        // never share a touch.
        if ChatSwipeBackPolicy.beginsInSystemEdgeZone(
            x: point.x,
            width: view.bounds.width,
            metrics: swipeMetrics
        ) {
            return .systemEdgeZone
        }
        // The HTML keeps every drag it can consume itself.
        if webContentConsumesRightwardDrag() { return .excludedHit }
        if contentSwipeHitIsExcluded(point) { return .excludedHit }
        return .none
    }

    /// Whether the page can move rightwards on its own: zoomed in (the zoomed
    /// doc pans), mid zoom, or already horizontally scrolled. A page that is
    /// wide but parked at its leading edge cannot consume the drag, so the
    /// swipe is allowed there — that is the natural "the page is at its start,
    /// going further back leaves the page" rule.
    private func webContentConsumesRightwardDrag() -> Bool {
        guard let scrollView = webView?.scrollView else { return true }
        if scrollView.isZooming || scrollView.isZoomBouncing { return true }
        if scrollView.zoomScale > scrollView.minimumZoomScale + 0.01 { return true }
        let overflowsHorizontally = ChatSwipeBackPolicy.defersToHorizontalContent(
            contentSize: scrollView.contentSize,
            boundsSize: scrollView.bounds.size
        )
        return overflowsHorizontally
    }

    /// App chrome (the "…" menu) and UIKit controls keep their own drags.
    private func contentSwipeHitIsExcluded(_ point: CGPoint) -> Bool {
        guard let hit = view.hitTest(point, with: nil) else { return true }
        var current: UIView? = hit
        while let candidate = current, candidate !== view {
            if candidate is UIControl || candidate is UISlider || candidate is UISwitch
                || candidate is UISegmentedControl || candidate is UIStepper
                || candidate is UIPageControl || candidate is UIDatePicker
                || candidate is UITextField
                || ((candidate as? UITextView).map { $0.isEditable || $0.isFirstResponder || $0.selectedRange.length > 0 } ?? false) {
                return true
            }
            if let menuHost, candidate === menuHost { return true }
            if let scroll = candidate as? UIScrollView, scroll !== webView?.scrollView,
               scroll.isScrollEnabled,
               scroll.isPagingEnabled || scroll.alwaysBounceHorizontal
               || ChatSwipeBackPolicy.defersToHorizontalContent(contentSize: scroll.contentSize, boundsSize: scroll.bounds.size) { return true }
            current = candidate.superview
        }
        return false
    }

    /// A recognizer that already claimed the touch keeps it — with the WebView's
    /// own recognizers treated the way the chat page treats a tolerated vertical
    /// scroller: the page may keep scrolling/paging while the swipe observes, and
    /// the swipe only takes over once its own intent check passes (then it locks
    /// the scroll view). Text-selection long presses and pinch-zoom always win.
    private func contentSwipeCompetingGesture(at point: CGPoint) -> Bool {
        guard let hit = view.hitTest(point, with: nil) else { return true }
        var current: UIView? = hit
        while let candidate = current, candidate !== view {
            for recognizer in candidate.gestureRecognizers ?? [] where recognizer !== swipePan {
                guard recognizer.state == .began || recognizer.state == .changed else { continue }
                if recognizer === webView?.scrollView.panGestureRecognizer { continue }
                return true
            }
            current = candidate.superview
        }
        return false
    }

    // MARK: Gesture driver

    @objc private func handleContentSwipe(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer === swipePan else { return }
        switch recognizer.state {
        case .began:
            contentSwipeBegan(recognizer)
        case .changed:
            guard swipeTracking else { return }
            applyContentSwipe(translationX: recognizer.translation(in: view).x)
        case .ended, .cancelled, .failed:
            contentSwipeFinished(recognizer)
        default:
            break
        }
    }

    private func contentSwipeBegan(_ recognizer: UIPanGestureRecognizer) {
        guard !swipeTracking, !swipeSettling, !swipeDidCommitDismissal else { return }
        // Second chance: the page state may have changed between the veto and
        // the validated begin (a pinch that started on another finger, a zoom
        // that just landed).
        if webContentConsumesRightwardDrag() || recognizer.numberOfTouches > 1 {
            abandonContentSwipe()
            return
        }
        if UIAccessibility.isReduceMotionEnabled {
            // No finger-tracked transform: the release still decides, the
            // commit path just closes without the slide.
            swipeReduceMotionArmed = true
            return
        }
        swipeTracking = true
        lockWebScroll()
        applyContentSwipe(translationX: recognizer.translation(in: view).x)
    }

    private func applyContentSwipe(translationX: CGFloat) {
        let width = max(1, view.bounds.width)
        let clamped = min(max(0, translationX), width)
        swipeProgress = ChatSwipeBackPolicy.progress(translationX: clamped, width: width)
        webView?.transform = CGAffineTransform(translationX: clamped, y: 0)
        menuHost?.alpha = max(0, 1 - swipeProgress * 2)
    }

    private func contentSwipeFinished(_ recognizer: UIPanGestureRecognizer) {
        if swipeReduceMotionArmed {
            swipeReduceMotionArmed = false
            if recognizer.state == .ended,
               contentSwipeRelease(recognizer) == .commit {
                commitContentSwipeWithoutTracking()
            }
            return
        }
        guard swipeTracking else {
            unlockWebScroll()
            return
        }
        // A cancelled / failed touch can never commit, whatever the progress.
        let release = recognizer.state == .ended
            ? contentSwipeRelease(recognizer)
            : .cancel
        settleContentSwipe(release: release, translationX: recognizer.translation(in: view).x)
    }

    private func contentSwipeRelease(_ recognizer: UIPanGestureRecognizer) -> ChatSwipeBackRelease {
        let width = max(1, view.bounds.width)
        let progress = ChatSwipeBackPolicy.progress(
            translationX: recognizer.translation(in: view).x,
            width: width
        )
        return ChatSwipeBackPolicy.release(
            progress: progress,
            velocityX: recognizer.velocity(in: view).x,
            metrics: swipeMetrics
        )
    }

    // MARK: Settle

    private func settleContentSwipe(release: ChatSwipeBackRelease, translationX: CGFloat) {
        let width = max(1, view.bounds.width)
        let remaining = max(0, width - min(max(0, translationX), width)) / width
        swipeSettling = true
        switch release {
        case .commit:
            // Slide the page the rest of the way out, then hand the cover back
            // to the host with no animation: the page is already off-screen, so
            // the swap is invisible.
            let duration = min(0.26, max(0.12, Double(remaining) * 0.30))
            UIView.animate(
                withDuration: duration,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState],
                animations: {
                    self.webView?.transform = CGAffineTransform(translationX: width, y: 0)
                    self.menuHost?.alpha = 0
                },
                completion: { [weak self] _ in
                    self?.completeContentSwipeDismissal()
                }
            )
            // Belt and braces: if the completion never lands (animation
            // removed, view torn down mid-flight) the cover must still close.
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.6) { [weak self] in
                self?.completeContentSwipeDismissal()
            }
        case .cancel:
            UIView.animate(
                withDuration: 0.28,
                delay: 0,
                usingSpringWithDamping: 0.88,
                initialSpringVelocity: 0.6,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: {
                    self.webView?.transform = .identity
                    self.menuHost?.alpha = 1
                },
                completion: { [weak self] _ in
                    self?.resetContentSwipe()
                }
            )
        }
    }

    private func completeContentSwipeDismissal() {
        guard !swipeDidCommitDismissal else { return }
        swipeDidCommitDismissal = true
        swipeSettling = false
        swipeTracking = false
        unlockWebScroll()
        webAppWebLogger.info("content swipe committed — closing cover")
        dismiss(animated: false)
    }

    private func commitContentSwipeWithoutTracking() {
        guard !swipeDidCommitDismissal else { return }
        swipeDidCommitDismissal = true
        webAppWebLogger.info("content swipe committed (reduce motion) — closing cover")
        dismiss(animated: true)
    }

    /// Drop an in-flight candidate without touching the page (used when the
    /// second-chance check refuses the takeover).
    private func abandonContentSwipe() {
        swipeReduceMotionArmed = false
        unlockWebScroll()
    }

    private func resetContentSwipe() {
        webView?.transform = .identity
        menuHost?.alpha = 1
        swipeProgress = 0
        swipeTracking = false
        swipeSettling = false
        swipeReduceMotionArmed = false
        unlockWebScroll()
    }

    // MARK: Scroll lock

    /// The swipe never mutates the HTML: while it owns the page the WebView's
    /// own scrolling is parked (offset preserved), then handed back untouched.
    private func lockWebScroll() {
        guard let scrollView = webView?.scrollView else { return }
        unlockWebScroll()
        lockedWebScrollEnabled = scrollView.isScrollEnabled
        lockedWebScrollOffset = scrollView.contentOffset
        scrollView.isScrollEnabled = false
    }

    private func unlockWebScroll() {
        guard let enabled = lockedWebScrollEnabled else { return }
        lockedWebScrollEnabled = nil
        guard let scrollView = webView?.scrollView else { return }
        scrollView.isScrollEnabled = enabled
        let offset = scrollView.contentOffset
        if abs(offset.x - lockedWebScrollOffset.x) > 0.5 || abs(offset.y - lockedWebScrollOffset.y) > 0.5 {
            scrollView.setContentOffset(lockedWebScrollOffset, animated: false)
        }
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === swipePan else { return true }
        // Decided in `touchesMoved` by `ChatSwipeBackPolicy.intent`; never let
        // UIKit's own begin pass start it unarbitrated.
        guard let recognizer = gestureRecognizer as? ChatSwipeBackPanRecognizer else { return false }
        return recognizer.isFollowing && recognizer.veto == .none
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === swipePan else { return true }
        // Our own chrome (the floating "…" menu) never starts a swipe.
        return !contentSwipeHitIsExcluded(touch.location(in: view))
    }

    /// Simultaneous recognition is deliberate: the swipe may never force a
    /// WebApp gesture (page scroll, JS touch handlers, selection) to fail. It
    /// only observes while the content keeps working, and takes over solely
    /// after its own intent arbitration — at which point the scroll view is
    /// locked. Arbitration, not UIKit's exclusivity, decides who owns the drag.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === swipePan
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if !swipeDidCommitDismissal {
            resetContentSwipe()
        }
    }

    // MARK: - Floating menu

    private func installMenuButton() {
        // The button itself is just the menu host + hit target. The
        // visible "pill" is a separate UIVisualEffectView placed BEHIND
        // the button in the view hierarchy — putting the effect view
        // inside a UIButton's subviews turned out to render the glyph
        // beneath the blur on some iOS versions, leaving an empty grey
        // circle. Sibling layout instead.
        let usesLegacyGlass = LiquidGlassLegacySettings.isEnabledNow

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let bg: UIView
        if usesLegacyGlass {
            let disc = LiquidGlassUIKitDiscView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
            disc.translatesAutoresizingMaskIntoConstraints = false
            bg = disc
        } else {
            // Container itself owns the shadow so the blur view's
            // cornerRadius+masksToBounds doesn't clip it.
            container.layer.shadowColor = UIColor.black.cgColor
            container.layer.shadowOpacity = 0.3
            container.layer.shadowRadius = 12
            container.layer.shadowOffset = CGSize(width: 0, height: 4)

            let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
            blur.translatesAutoresizingMaskIntoConstraints = false
            blur.isUserInteractionEnabled = false
            blur.layer.cornerRadius = 22
            blur.layer.masksToBounds = true
            blur.layer.borderWidth = 0.5
            blur.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
            bg = blur
        }

        let button = UIButton(type: .custom)
        button.translatesAutoresizingMaskIntoConstraints = false
        let cfg = UIImage.SymbolConfiguration(pointSize: 20, weight: .bold)
        let glyph = UIImage(systemName: "ellipsis", withConfiguration: cfg)?
            .withRenderingMode(.alwaysTemplate)
        button.setImage(glyph, for: .normal)
        button.tintColor = usesLegacyGlass ? .label : .white
        button.imageView?.contentMode = .scaleAspectFit
        button.adjustsImageWhenHighlighted = false
        button.accessibilityLabel = NSLocalizedString("More", comment: "")
        button.backgroundColor = .clear
        if usesLegacyGlass {
            button.addTarget(self, action: #selector(presentLegacyGlassMenu(_:)), for: .touchUpInside)
        } else {
            button.menu = makeMenu()
            button.showsMenuAsPrimaryAction = true
        }

        container.addSubview(bg)
        container.addSubview(button)
        view.addSubview(container)
        menuHost = container

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 44),
            container.heightAnchor.constraint(equalToConstant: 44),
            container.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -18),
            container.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -18),

            bg.topAnchor.constraint(equalTo: container.topAnchor),
            bg.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            bg.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            bg.trailingAnchor.constraint(equalTo: container.trailingAnchor),

            button.topAnchor.constraint(equalTo: container.topAnchor),
            button.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            button.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
    }

    @objc private func presentLegacyGlassMenu(_ sender: UIButton) {
        let anchorRect: CGRect? = sender.window.map { sender.convert(sender.bounds, to: $0) }
        let sections: [LiquidGlassMenuSection] = [
            LiquidGlassMenuSection(items: [
                LiquidGlassMenuItem(
                    title: NSLocalizedString("Reload", comment: ""),
                    systemImage: "arrow.clockwise"
                ) { [weak self] in
                    self?.reload()
                },
                LiquidGlassMenuItem(
                    title: NSLocalizedString("Share", comment: ""),
                    systemImage: "square.and.arrow.up"
                ) { [weak self] in
                    self?.share()
                },
            ]),
            LiquidGlassMenuSection(items: [
                LiquidGlassMenuItem(
                    title: NSLocalizedString("Close", comment: ""),
                    systemImage: "xmark",
                    isDestructive: true
                ) { [weak self] in
                    self?.dismiss(animated: true)
                },
            ]),
        ]
        LiquidGlassPopoverMenu.present(sections: sections, anchorRect: anchorRect)
    }

    private func makeMenu() -> UIMenu {
        let reload = UIAction(title: NSLocalizedString("Reload", comment: ""),
                              image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in
            self?.reload()
        }
        let share = UIAction(title: NSLocalizedString("Share", comment: ""),
                             image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
            self?.share()
        }
        let close = UIAction(title: NSLocalizedString("Close", comment: ""),
                             image: UIImage(systemName: "xmark"),
                             attributes: .destructive) { [weak self] _ in
            self?.dismiss(animated: true)
        }
        return UIMenu(children: [reload, share, close])
    }

    private func reload() {
        // Local file — re-grant read access via loadFileURL so the
        // in-place reload survives resource regeneration. Web URLs
        // (theoretically reachable here if a future entry point lets
        // them in) get plain reload().
        if resolved.htmlURL.isFileURL {
            webView.loadFileURL(resolved.htmlURL,
                                allowingReadAccessTo: resolved.readAccessRoot)
        } else {
            webView.reload()
        }
    }

    private func share() {
        let sheet = UIActivityViewController(activityItems: [resolved.htmlURL],
                                             applicationActivities: nil)
        // iPad popover anchor
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.maxX - 40,
                                    y: view.bounds.maxY - 40,
                                    width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        // Allow file: navigations only when they remain inside our read-access
        // root. about:blank is allowed for iframes and anchor jumps.
        if scheme == "about" {
            decisionHandler(.allow)
            return
        }
        if scheme == "file" {
            let target = url.standardizedFileURL.path
            let root = resolved.readAccessRoot.standardizedFileURL.path
            if target.hasPrefix(root + "/") || target == root || target.hasPrefix(root) {
                decisionHandler(.allow)
                return
            }
            webAppWebLogger.warning("blocking file:// nav outside scope target=\(target) root=\(root)")
            decisionHandler(.cancel)
            return
        }
        // Block everything else — http(s), data:, custom schemes (incl.
        // minis://), tel:, mailto:, etc. The HTML stays sandboxed to its
        // own assets. A future enhancement could open external links in
        // SFSafariViewController on user confirmation.
        webAppWebLogger.info("blocking external nav scheme=\(scheme) url=\(url.absoluteString.prefix(120))")
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        webAppWebLogger.error("didFail: \(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        webAppWebLogger.error("didFailProvisional: \(error.localizedDescription)")
    }

    // MARK: - WKUIDelegate

    /// Block window.open / target="_blank" — they would route to the host
    /// browser. The WebApp stays single-frame.
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        return nil
    }
}

// MARK: - SwiftUI Bridge

/// SwiftUI wrapper presented full-screen. Hosts the WebView VC inside a
/// plain (no-nav) navigation container so the immersive look is preserved
/// regardless of how the surrounding app chrome is configured.
struct WebAppWebViewScreen: UIViewControllerRepresentable {
    let shortcut: WebAppShortcut
    let resolved: WebAppPathResolver.Resolved

    func makeUIViewController(context: Context) -> WebAppWebViewController {
        WebAppWebViewController(shortcut: shortcut, resolved: resolved)
    }

    func updateUIViewController(_ uiViewController: WebAppWebViewController, context: Context) {
        // No-op — the controller manages its own state.
    }
}
