//
//  LiquidGlassPopoverMenu.swift
//  Minis-mod — Pure UIKit Nagram Context Menu & Global NavBar Appearance
//
//  Replaces the old SwiftUI modal-hosting popover with a 100% UIKit window
//  overlay (`NagramContextMenuOverlayView`) modeled on Nagram-iOS's
//  `ContextActionsContainerNode` & `ContextControllerActionsStackNode`:
//    1. Mounts directly in `UIWindow` (never presents a modal VC, so composer
//       focus and software keyboard stay rock-steady when opening `+`).
//    2. Real `NagramGlassUIView` (`cornerRadius: 22`) with continuous finger
//       glide row selection (`UISelectionFeedbackGenerator`).
//    3. In-place glass submenu push/pop stack (with `‹` back header & swipe-right
//       to pop) so secondary menus (`Keep Awake`, `Fast Mode`) keep 100% glass.
//    4. Collision-free long-press preview lift: shifts the lifted row snapshot
//       upward whenever needed so the menu NEVER overlaps the pressed row.
//

import SwiftUI
import UIKit

// MARK: - Menu Data Model

struct LiquidGlassMenuItem: Identifiable {
    let id = UUID()
    let title: String
    var subtitle: String? = nil
    var systemImage: String? = nil
    var uiImage: UIImage? = nil
    var isDestructive: Bool = false
    var isSelected: Bool = false
    var isDisabled: Bool = false
    var children: [LiquidGlassMenuItem]? = nil
    var action: (() -> Void)? = nil
}

struct LiquidGlassMenuSection: Identifiable {
    let id = UUID()
    var headerTitle: String? = nil
    let items: [LiquidGlassMenuItem]
}

// MARK: - Persistent Keyboard Geometry Tracker

/// Tracks software keyboard visibility and top edge reliably across iOS 16–26
/// (including 3rd-party Chinese/custom keyboards whose host windows are wrapped
/// inside `UITextEffectsWindow` / `UIRemoteKeyboardWindow` / `UIInputSetHostView`).
@MainActor
final class NagramKeyboardTracker {
    static let shared = NagramKeyboardTracker()

    private var started = false
    private(set) var currentScreenFrame: CGRect?

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        let nc = NotificationCenter.default
        let updateNames: [NSNotification.Name] = [
            UIResponder.keyboardWillShowNotification,
            UIResponder.keyboardDidShowNotification,
            UIResponder.keyboardWillChangeFrameNotification,
            UIResponder.keyboardDidChangeFrameNotification,
        ]
        for name in updateNames {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    self?.handleFrameNotification(note)
                }
            }
        }
        let hideNames: [NSNotification.Name] = [
            UIResponder.keyboardWillHideNotification,
            UIResponder.keyboardDidHideNotification,
        ]
        for name in hideNames {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.currentScreenFrame = nil
                }
            }
        }
    }

    private func handleFrameNotification(_ note: Notification) {
        guard let endFrame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            return
        }
        let screenHeight = UIScreen.main.bounds.height
        if endFrame.height > 40 && endFrame.minY < screenHeight - 20 {
            currentScreenFrame = endFrame
        } else {
            currentScreenFrame = nil
        }
    }

    /// Returns the keyboard's top Y in `window` coordinates when visible, or `nil` when hidden.
    func keyboardTop(in window: UIWindow) -> CGFloat? {
        if let screenFrame = currentScreenFrame {
            let winFrame = window.convert(screenFrame, from: nil)
            if winFrame.height > 40 && winFrame.minY < window.bounds.height - 20 && winFrame.minY > 80 {
                return winFrame.minY
            }
        }
        return Self.fallbackDetectKeyboardTop(in: window)
    }

    /// Fallback window-tree inspection if the keyboard was already open before `start()` ran.
    private static func fallbackDetectKeyboardTop(in targetWindow: UIWindow) -> CGFloat? {
        let windows = targetWindow.windowScene?.windows ?? []
        var bestMinY: CGFloat?
        for win in windows where !win.isHidden && win.alpha > 0.01 {
            let cls = String(describing: type(of: win))
            guard cls.contains("Keyboard") || cls.contains("TextEffects") else { continue }
            scanForKeyboardHost(in: win, targetWindow: targetWindow, bestMinY: &bestMinY, depth: 0)
        }
        return bestMinY
    }

    private static func scanForKeyboardHost(
        in view: UIView,
        targetWindow: UIWindow,
        bestMinY: inout CGFloat?,
        depth: Int
    ) {
        guard depth <= 5, !view.isHidden, view.alpha > 0.01 else { return }
        let cls = String(describing: type(of: view))
        if cls.contains("UIInputSetHostView") || cls.contains("Keyboard") {
            let r = view.convert(view.bounds, to: targetWindow)
            if r.height > 60 && r.height < targetWindow.bounds.height - 80
                && r.minY > 80 && r.minY < targetWindow.bounds.height - 20 {
                bestMinY = min(bestMinY ?? r.minY, r.minY)
                return
            }
        }
        for sub in view.subviews {
            scanForKeyboardHost(in: sub, targetWindow: targetWindow, bestMinY: &bestMinY, depth: depth + 1)
        }
    }
}

// MARK: - Presenter

@MainActor
enum LiquidGlassPopoverMenu {
    private static weak var activeOverlay: NagramContextMenuOverlayView?
    private(set) static var lastPresentedAt: CFTimeInterval = 0

    static var wasJustPresented: Bool {
        CACurrentMediaTime() - lastPresentedAt < 0.35
    }

    static func present(
        sections: [LiquidGlassMenuSection],
        alignment: Alignment = .topTrailing,
        anchorRect: CGRect? = nil,
        anchorView: UIView? = nil,
        verticalAnchorOffset: CGFloat = 0,
        horizontalAnchor: NagramContextMenuPlacement.HorizontalAnchor = .auto,
        preferAboveAnchor: Bool = false,
        sourceWindow: UIWindow? = nil,
        previewSnapshot: UIImage? = nil,
        previewCornerRadius: CGFloat = 16,
        hiddenSourceView: UIView? = nil,
        hapticStyle: UIImpactFeedbackGenerator.FeedbackStyle = .light
    ) {
        guard !sections.isEmpty else { return }
        NagramKeyboardTracker.shared.start()
        dismiss(animated: false)

        guard let window = sourceWindow ?? anchorView?.window ?? resolveActiveWindow() else { return }
        lastPresentedAt = CACurrentMediaTime()
        let haptic = UIImpactFeedbackGenerator(style: hapticStyle)
        haptic.impactOccurred()

        let overlay = NagramContextMenuOverlayView(
            hostWindow: window,
            sections: sections,
            alignment: alignment,
            anchorRect: anchorRect,
            anchorView: anchorView,
            verticalAnchorOffset: verticalAnchorOffset,
            horizontalAnchor: horizontalAnchor,
            preferAboveAnchor: preferAboveAnchor,
            previewSnapshot: previewSnapshot,
            previewCornerRadius: previewCornerRadius,
            hiddenSourceView: hiddenSourceView
        )
        overlay.onRemoved = { [weak overlay] in
            if activeOverlay === overlay {
                activeOverlay = nil
            }
        }
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(overlay)
        activeOverlay = overlay
        overlay.animateIn()
    }

    static var activeMenuFrameInWindow: CGRect? {
        activeOverlay?.currentMenuFrameInWindow
    }

    static func updateContinuousLongPressGlide(windowPoint: CGPoint) {
        activeOverlay?.handleContinuousLongPressChanged(windowPoint: windowPoint)
    }

    static func finishContinuousLongPressGlide(windowPoint: CGPoint) {
        activeOverlay?.handleContinuousLongPressEnded(windowPoint: windowPoint)
    }

    static func dismiss(animated: Bool = false) {
        guard let overlay = activeOverlay else { return }
        activeOverlay = nil
        if animated {
            overlay.animateOut(completion: nil)
        } else {
            overlay.restoreHiddenSourceIfNeeded()
            overlay.removeFromSuperview()
        }
    }

    /// Dismisses the active long-press context menu immediately for an in-flight
    /// session drag, returning the lifted preview card's current window frame so
    /// the drag overlay takes over seamlessly without a snap-back jump.
    @discardableResult
    static func dismissForDrag() -> CGRect? {
        guard let overlay = activeOverlay else { return nil }
        activeOverlay = nil
        return overlay.animateOutForDrag()
    }

    private static func resolveActiveWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
        let windows = scenes.flatMap(\.windows)
        return windows.first(where: { $0.isKeyWindow && !$0.isHidden })
            ?? windows.first(where: { !$0.isHidden && $0.windowLevel == .normal })
            ?? windows.first
    }
}

// MARK: - Pure UIKit Context Menu Overlay

@MainActor
private final class NagramContextMenuOverlayView: UIView {
    private final class DismissScrimView: UIView {
        var onActivate: (() -> Void)?

        override func accessibilityActivate() -> Bool {
            onActivate?()
            return true
        }
    }

    private final class DisplayLinkProxy: NSObject {
        weak var target: NagramContextMenuOverlayView?
        init(target: NagramContextMenuOverlayView) { self.target = target }
        @objc func tick() {
            MainActor.assumeIsolated {
                target?.handleAnchorTrackingTick()
            }
        }
    }

    var onRemoved: (() -> Void)?

    private let alignment: Alignment
    private let initialAnchorRect: CGRect?
    private var currentAnchorRect: CGRect?
    private weak var liveAnchorView: UIView?
    private weak var hiddenSourceView: UIView?
    private var handedOffSourceToDrag = false
    private let verticalAnchorOffset: CGFloat
    private let horizontalAnchor: NagramContextMenuPlacement.HorizontalAnchor
    private let preferAboveAnchor: Bool
    private let previewSnapshot: UIImage?
    private let previewCornerRadius: CGFloat

    private var blurScrimView: UIVisualEffectView?
    private let dimScrimView = DismissScrimView()
    private var previewContainer: UIView?
    private var previewImageView: UIImageView?

    private let menuShadowHost = UIView()
    private let glassView = NagramGlassUIView()
    private let pageClipView = UIView()
    private var pageView: NagramMenuPageView?

    private let selectionHaptic = UISelectionFeedbackGenerator()
    private var isDismissing = false
    private var opensAbove = false
    private var alignsTrailing = true
    private var settledPreviewFrame: CGRect = .zero
    private var settledMenuFrame: CGRect = .zero
    private var visibleKeyboardTop: CGFloat?

    private var anchorDisplayLink: CADisplayLink?
    private var keyboardObservers: [NSObjectProtocol] = []
    private var lastLayoutBoundsSize: CGSize = .zero

    init(
        hostWindow: UIWindow,
        sections: [LiquidGlassMenuSection],
        alignment: Alignment,
        anchorRect: CGRect?,
        anchorView: UIView?,
        verticalAnchorOffset: CGFloat,
        horizontalAnchor: NagramContextMenuPlacement.HorizontalAnchor,
        preferAboveAnchor: Bool,
        previewSnapshot: UIImage?,
        previewCornerRadius: CGFloat,
        hiddenSourceView: UIView? = nil
    ) {
        self.alignment = alignment
        self.initialAnchorRect = anchorRect
        self.currentAnchorRect = anchorRect
        self.liveAnchorView = anchorView
        self.hiddenSourceView = hiddenSourceView
        self.verticalAnchorOffset = verticalAnchorOffset
        self.horizontalAnchor = horizontalAnchor
        self.preferAboveAnchor = preferAboveAnchor
        self.previewSnapshot = previewSnapshot
        self.previewCornerRadius = previewCornerRadius

        super.init(frame: hostWindow.bounds)
        backgroundColor = .clear
        lastLayoutBoundsSize = hostWindow.bounds.size

        self.visibleKeyboardTop = NagramKeyboardTracker.shared.keyboardTop(in: hostWindow)

        // 1. Scrim (frosted blur for long-press context menus; light dim for tap popovers)
        if previewSnapshot != nil {
            let blur = UIVisualEffectView(effect: nil)
            blur.frame = bounds
            blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            blur.isUserInteractionEnabled = false
            addSubview(blur)
            blurScrimView = blur
        }

        dimScrimView.frame = bounds
        dimScrimView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // Resolve appearance from `hostWindow` because `self` has not been
        // attached to the window yet during `init` (reading `self.traitCollection`
        // returned `.light` even when the app window overrode to `.dark`,
        // painting a black 10% border on dark long-press preview cards).
        let isDark = hostWindow.traitCollection.userInterfaceStyle == .dark
        if previewSnapshot != nil {
            dimScrimView.backgroundColor = UIColor.black.withAlphaComponent(isDark ? 0.24 : 0.08)
        } else {
            dimScrimView.backgroundColor = UIColor.black.withAlphaComponent(isDark ? 0.14 : 0.04)
        }
        dimScrimView.alpha = 0
        dimScrimView.isAccessibilityElement = true
        dimScrimView.accessibilityLabel = NSLocalizedString("Cancel", comment: "")
        dimScrimView.accessibilityTraits = .button
        dimScrimView.onActivate = { [weak self] in
            self?.handleScrimTap()
        }
        let tapScrim = UITapGestureRecognizer(target: self, action: #selector(handleScrimTap))
        dimScrimView.addGestureRecognizer(tapScrim)
        addSubview(dimScrimView)

        // 2. Lifted preview card (for long-press menus)
        if let snapshot = previewSnapshot, let rect = anchorRect {
            hiddenSourceView?.alpha = 0.0
            let container = UIView(frame: rect)
            container.isUserInteractionEnabled = false
            container.accessibilityElementsHidden = true
            container.layer.shadowColor = UIColor.black.cgColor
            container.layer.shadowOpacity = isDark ? 0.42 : 0.18
            container.layer.shadowRadius = 18
            container.layer.shadowOffset = CGSize(width: 0, height: 8)

            let iv = UIImageView(image: snapshot)
            iv.frame = container.bounds
            iv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            iv.clipsToBounds = true
            iv.layer.cornerCurve = .continuous
            iv.layer.cornerRadius = previewCornerRadius
            iv.layer.borderWidth = 1.0
            iv.layer.borderColor = (isDark ? UIColor.white.withAlphaComponent(0.28) : UIColor.black.withAlphaComponent(0.10)).cgColor
            container.addSubview(iv)
            addSubview(container)
            previewContainer = container
            previewImageView = iv
        }

        // 3. Glass menu host (unified 20pt continuous corner radius)
        // Disable offscreen group opacity so fade-in/out never isolates
        // `glassView`'s live `CABackdropLayer` into an opaque gray fill.
        menuShadowHost.backgroundColor = .clear
        menuShadowHost.layer.allowsGroupOpacity = false
        glassView.cornerMode = .fixed(20)
        glassView.showsShadow = true
        glassView.layer.allowsGroupOpacity = false
        glassView.highlightClipContainer.layer.allowsGroupOpacity = false
        glassView.accessibilityElementsHidden = true
        if hostWindow.traitCollection.userInterfaceStyle != .unspecified {
            glassView.overrideUserInterfaceStyle = hostWindow.traitCollection.userInterfaceStyle
        }
        glassView.usesWallpaperTint = NagramOpticsThemeBridge.isChatWallpaperVisibleInWindow(hostWindow)
        menuShadowHost.addSubview(glassView)

        pageClipView.clipsToBounds = true
        pageClipView.layer.cornerCurve = .continuous
        pageClipView.layer.cornerRadius = 20
        menuShadowHost.addSubview(pageClipView)
        addSubview(menuShadowHost)

        accessibilityViewIsModal = true
        accessibilityElements = [menuShadowHost, dimScrimView]

        selectionHaptic.prepare()
        installRootPage(sections: sections, safeInsets: hostWindow.safeAreaInsets)
        installLiveTracking()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window else { return }
        syncAppearance(for: window)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle,
           let window {
            syncAppearance(for: window)
        }
    }

    override func accessibilityPerformEscape() -> Bool {
        animateOut(completion: nil)
        return true
    }

    private func syncAppearance(for window: UIWindow) {
        let style = window.traitCollection.userInterfaceStyle
        let isDark = style == .dark
        if previewSnapshot != nil {
            dimScrimView.backgroundColor = UIColor.black.withAlphaComponent(isDark ? 0.24 : 0.08)
        } else {
            dimScrimView.backgroundColor = UIColor.black.withAlphaComponent(isDark ? 0.14 : 0.04)
        }
        previewImageView?.layer.borderColor = (isDark
            ? UIColor.white.withAlphaComponent(0.28)
            : UIColor.black.withAlphaComponent(0.10)).cgColor
        if style != .unspecified, glassView.overrideUserInterfaceStyle != style {
            glassView.overrideUserInterfaceStyle = style
        }
        glassView.usesWallpaperTint = NagramOpticsThemeBridge.isChatWallpaperVisibleInWindow(window)
        glassView.refreshTheme()
        glassView.layoutIfNeeded()
    }

    override func willMove(toSuperview newSuperview: UIView?) {
        super.willMove(toSuperview: newSuperview)
        if newSuperview == nil {
            stopLiveTracking()
            restoreHiddenSourceIfNeeded()
        }
    }

    func restoreHiddenSourceIfNeeded() {
        guard !handedOffSourceToDrag else { return }
        if let src = hiddenSourceView, src.alpha < 0.99 {
            src.alpha = 1.0
        }
        hiddenSourceView = nil
    }

    var currentMenuFrameInWindow: CGRect {
        settledMenuFrame.isEmpty ? menuShadowHost.frame : settledMenuFrame
    }

    func handleContinuousLongPressChanged(windowPoint: CGPoint) {
        guard !isDismissing, let page = pageView else { return }
        let ptInPage = convert(windowPoint, to: page)
        page.updateExternalGlide(at: ptInPage)
    }

    func handleContinuousLongPressEnded(windowPoint: CGPoint) {
        guard !isDismissing, let page = pageView else { return }
        let ptInPage = convert(windowPoint, to: page)
        page.commitExternalGlide(at: ptInPage)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !isDismissing, bounds.size != lastLayoutBoundsSize, let page = pageView else { return }
        lastLayoutBoundsSize = bounds.size
        if let window, let anchor = liveAnchorView, anchor.window === window {
            let liveRect = Self.liveWindowFrame(of: anchor, in: window)
                .offsetBy(dx: 0, dy: verticalAnchorOffset)
            if !liveRect.isEmpty {
                currentAnchorRect = liveRect
            }
        }
        let safeInsets = window?.safeAreaInsets ?? .zero
        let (previewTarget, menuTarget) = computePlacement(for: page.naturalSize, safeInsets: safeInsets)
        settledPreviewFrame = previewTarget
        settledMenuFrame = menuTarget
        applyMenuFrame(menuTarget, page: page)
        if let pc = previewContainer {
            pc.frame = previewTarget
        }
    }

    private func installLiveTracking() {
        let nc = NotificationCenter.default
        let kbChange = nc.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                self?.handleKeyboardNotification(note, hiding: false)
            }
        }
        let kbHide = nc.addObserver(
            forName: UIResponder.keyboardWillHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                self?.handleKeyboardNotification(note, hiding: true)
            }
        }
        let reduceTransparencyObs = nc.addObserver(
            forName: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let window = self.window else { return }
                self.syncAppearance(for: window)
            }
        }
        keyboardObservers = [kbChange, kbHide, reduceTransparencyObs]

        if liveAnchorView != nil && previewSnapshot == nil {
            let proxy = DisplayLinkProxy(target: self)
            let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            anchorDisplayLink = link
        }
    }

    private func stopLiveTracking() {
        anchorDisplayLink?.invalidate()
        anchorDisplayLink = nil
        for obs in keyboardObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        keyboardObservers.removeAll()
    }

    private func handleKeyboardNotification(_ note: Notification, hiding: Bool) {
        guard !isDismissing, let window = self.window, let page = pageView else { return }
        let newKbTop: CGFloat?
        if hiding {
            newKbTop = nil
        } else if let endFrame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
            let winFrame = window.convert(endFrame, from: nil)
            if winFrame.height > 40 && winFrame.minY < window.bounds.height - 20 && winFrame.minY > 80 {
                newKbTop = winFrame.minY
            } else {
                newKbTop = nil
            }
        } else {
            newKbTop = NagramKeyboardTracker.shared.keyboardTop(in: window)
        }

        visibleKeyboardTop = newKbTop

        // Anchored menus with a live view (`+` composer menu) track frame-by-frame via CADisplayLink.
        guard liveAnchorView == nil else { return }

        let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let rawCurve = (note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7
        let options = UIView.AnimationOptions(rawValue: (rawCurve << 16) | UIView.AnimationOptions.beginFromCurrentState.rawValue)

        let (previewTarget, menuTarget) = computePlacement(for: page.naturalSize, safeInsets: window.safeAreaInsets)
        settledPreviewFrame = previewTarget
        settledMenuFrame = menuTarget

        UIView.animate(withDuration: max(0.18, duration), delay: 0, options: options) {
            self.applyMenuFrame(menuTarget, page: page)
        }
    }

    private func handleAnchorTrackingTick() {
        guard !isDismissing,
              let anchor = liveAnchorView,
              let window = self.window,
              anchor.window === window,
              let page = pageView else {
            return
        }
        let rawRect = Self.liveWindowFrame(of: anchor, in: window)
        guard !rawRect.isEmpty else { return }
        let liveRect = rawRect.offsetBy(dx: 0, dy: verticalAnchorOffset)
        if let prev = currentAnchorRect,
           abs(prev.origin.x - liveRect.origin.x) < 0.4,
           abs(prev.origin.y - liveRect.origin.y) < 0.4,
           abs(prev.size.width - liveRect.size.width) < 0.4,
           abs(prev.size.height - liveRect.size.height) < 0.4 {
            return
        }
        currentAnchorRect = liveRect
        let (_, menuTarget) = computePlacement(for: page.naturalSize, safeInsets: window.safeAreaInsets)
        settledMenuFrame = menuTarget
        applyMenuFrame(menuTarget, page: page)
    }

    /// Reads `view`'s current frame in `window`, following Core Animation presentation
    /// layers on ancestors so SwiftUI keyboard transitions track smoothly at display refresh.
    private static func liveWindowFrame(of view: UIView, in window: UIWindow) -> CGRect {
        var rect = (view.layer.presentation() ?? view.layer).bounds
        var current: CALayer? = view.layer
        let winLayer = window.layer
        var hasPresentation = false
        var reachedWindow = false

        while let layer = current {
            if layer === winLayer {
                reachedWindow = true
                break
            }
            let pres = layer.presentation()
            if pres != nil { hasPresentation = true }
            let active = pres ?? layer
            if !CATransform3DIsIdentity(active.transform) {
                return view.convert(view.bounds, to: window)
            }
            rect.origin.x += active.frame.origin.x - active.bounds.origin.x
            rect.origin.y += active.frame.origin.y - active.bounds.origin.y
            current = layer.superlayer
        }

        if reachedWindow && hasPresentation && !rect.isEmpty
            && rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.size.width.isFinite && rect.size.height.isFinite {
            return rect
        }
        return view.convert(view.bounds, to: window)
    }

    @objc private func handleScrimTap() {
        animateOut(completion: nil)
    }

    private func computePlacement(for naturalMenuSize: CGSize, safeInsets: UIEdgeInsets) -> (previewRect: CGRect, menuRect: CGRect) {
        let solved = NagramContextMenuPlacement.solve(
            containerSize: bounds.size,
            safeTop: safeInsets.top,
            safeBottom: safeInsets.bottom,
            naturalMenuSize: naturalMenuSize,
            anchorRect: currentAnchorRect,
            hasPreview: previewSnapshot != nil,
            preferAboveAnchor: preferAboveAnchor,
            cornerLeadsLeading: alignment == .topLeading,
            visibleKeyboardTop: visibleKeyboardTop,
            horizontalAnchor: horizontalAnchor
        )
        alignsTrailing = solved.alignsTrailing
        opensAbove = solved.opensAbove
        return (solved.previewRect, solved.menuRect)
    }

    /// Updates `menuShadowHost` bounds & center safely even when `layer.anchorPoint != (0.5, 0.5)`
    /// or `transform != .identity` during `animateIn()`.
    private func applyMenuFrame(_ target: CGRect, page: NagramMenuPageView) {
        let ap = menuShadowHost.layer.anchorPoint
        menuShadowHost.bounds = CGRect(origin: .zero, size: target.size)
        menuShadowHost.center = CGPoint(
            x: target.minX + target.width * ap.x,
            y: target.minY + target.height * ap.y
        )
        glassView.frame = CGRect(origin: .zero, size: target.size)
        pageClipView.frame = CGRect(origin: .zero, size: target.size)
        page.frame = CGRect(origin: .zero, size: target.size)
        page.layoutForFrame(size: target.size)
    }

    private func installRootPage(sections: [LiquidGlassMenuSection], safeInsets: UIEdgeInsets) {
        let maxW = min(268, bounds.width - 24)
        let page = NagramMenuPageView(
            sections: sections,
            maxWidth: maxW,
            selectionHaptic: selectionHaptic,
            onSelectItem: { [weak self] item in self?.handleItemChosen(item) },
            onNaturalSizeChanged: { [weak self] newSize, revealRect in
                self?.handleInlineSizeChange(newSize, revealRect: revealRect)
            }
        )
        let (previewTarget, menuTarget) = computePlacement(for: page.naturalSize, safeInsets: safeInsets)
        settledPreviewFrame = previewTarget
        settledMenuFrame = menuTarget

        pageClipView.addSubview(page)
        pageView = page
        applyMenuFrame(menuTarget, page: page)
    }

    private func handleInlineSizeChange(_ newNaturalSize: CGSize, revealRect: CGRect?) {
        guard !isDismissing, let page = pageView else { return }
        let safeInsets = window?.safeAreaInsets ?? .zero
        let (previewTarget, menuTarget) = computePlacement(for: newNaturalSize, safeInsets: safeInsets)
        settledPreviewFrame = previewTarget
        settledMenuFrame = menuTarget

        applyMenuFrame(menuTarget, page: page)
        if let pc = previewContainer {
            pc.frame = previewTarget
        }
        if let revealRect {
            page.scrollToReveal(revealRect, animated: false)
        }
    }

    private func handleItemChosen(_ item: LiquidGlassMenuItem) {
        guard !item.isDisabled else { return }
        let action = item.action
        animateOut {
            action?()
        }
    }

    func animateIn() {
        let ax: CGFloat = alignsTrailing ? 0.86 : 0.14
        let ay: CGFloat = opensAbove ? 1.0 : 0.0
        setAnchorPoint(CGPoint(x: ax, y: ay), for: menuShadowHost)

        menuShadowHost.alpha = 0
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let hasPreview = previewContainer != nil
        let initialScale: CGFloat = hasPreview ? 0.62 : 0.84
        menuShadowHost.transform = reduceMotion ? .identity : CGAffineTransform(scaleX: initialScale, y: initialScale)

        let animator = UIViewPropertyAnimator(
            duration: reduceMotion ? 0.16 : (hasPreview ? 0.34 : 0.28),
            dampingRatio: hasPreview ? 0.78 : 0.88
        ) {
            self.dimScrimView.alpha = 1.0
            self.blurScrimView?.effect = UIBlurEffect(style: .systemUltraThinMaterial)
            self.menuShadowHost.alpha = 1.0
            self.menuShadowHost.transform = .identity
            if let pc = self.previewContainer {
                pc.frame = self.settledPreviewFrame
                pc.transform = reduceMotion ? .identity : CGAffineTransform(scaleX: 1.02, y: 1.02)
            }
        }
        animator.addCompletion { [weak self] _ in
            guard let self, !self.isDismissing else { return }
            self.pageView?.flashScrollIndicatorIfScrollable()
            UIAccessibility.post(notification: .layoutChanged, argument: self.menuShadowHost)
        }
        animator.startAnimation()
    }

    func animateOut(completion: (() -> Void)?) {
        guard !isDismissing else { return }
        isDismissing = true
        isUserInteractionEnabled = false
        stopLiveTracking()
        let restoreAnchor = self.liveAnchorView
        let liveReturnRect: CGRect? = {
            if let src = hiddenSourceView, let win = window, src.window === win {
                let r = src.convert(src.bounds, to: win)
                if !r.isEmpty, let initial = initialAnchorRect {
                    return CGRect(
                        x: r.midX - initial.width * 0.5,
                        y: r.midY - initial.height * 0.5,
                        width: initial.width,
                        height: initial.height
                    )
                }
            }
            return initialAnchorRect
        }()

        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let hasPreview = previewContainer != nil
        let animator = UIViewPropertyAnimator(
            duration: reduceMotion ? 0.12 : (hasPreview ? 0.24 : 0.19),
            dampingRatio: hasPreview ? 0.88 : 0.96
        ) {
            self.dimScrimView.alpha = 0.0
            self.blurScrimView?.effect = nil
            self.menuShadowHost.alpha = 0.0
            self.menuShadowHost.transform = reduceMotion ? .identity : CGAffineTransform(scaleX: 0.72, y: 0.72)
            if let pc = self.previewContainer, let orig = liveReturnRect {
                pc.transform = .identity
                pc.frame = orig
                pc.layer.shadowOpacity = 0.0
                if self.hiddenSourceView == nil {
                    pc.alpha = 0.0
                }
            }
        }
        animator.addCompletion { _ in
            self.restoreHiddenSourceIfNeeded()
            self.removeFromSuperview()
            self.onRemoved?()
            if let restoreAnchor, restoreAnchor.window != nil {
                UIAccessibility.post(notification: .layoutChanged, argument: restoreAnchor)
            }
            completion?()
        }
        animator.startAnimation()
    }

    /// Hands off the lifted preview card to an active session drag: hides our
    /// own preview immediately and fades only the menu/scrim away while keeping
    /// the underlying source row hidden for the drag bridge to own.
    func animateOutForDrag() -> CGRect? {
        let liveFrame: CGRect? = {
            if let pc = previewContainer {
                if let pres = pc.layer.presentation(), !pres.frame.isEmpty {
                    return pres.frame
                }
                if !pc.frame.isEmpty {
                    return pc.frame
                }
            }
            if !settledPreviewFrame.isEmpty { return settledPreviewFrame }
            return initialAnchorRect
        }()
        guard !isDismissing else { return liveFrame }
        isDismissing = true
        handedOffSourceToDrag = true
        isUserInteractionEnabled = false
        stopLiveTracking()
        previewContainer?.isHidden = true

        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let animator = UIViewPropertyAnimator(duration: reduceMotion ? 0.08 : 0.14, curve: .easeOut) {
            self.dimScrimView.alpha = 0.0
            self.blurScrimView?.effect = nil
            self.menuShadowHost.alpha = 0.0
            self.menuShadowHost.transform = reduceMotion ? .identity : CGAffineTransform(scaleX: 0.82, y: 0.82)
        }
        animator.addCompletion { _ in
            self.removeFromSuperview()
            self.onRemoved?()
        }
        animator.startAnimation()
        return liveFrame
    }

    private func setAnchorPoint(_ point: CGPoint, for view: UIView) {
        let oldOrigin = view.frame.origin
        view.layer.anchorPoint = point
        let newOrigin = view.frame.origin
        let delta = CGPoint(x: newOrigin.x - oldOrigin.x, y: newOrigin.y - oldOrigin.y)
        view.center = CGPoint(x: view.center.x - delta.x, y: view.center.y - delta.y)
    }
}

// MARK: - Pure UIKit Menu Page (Nagram ContextActionsContainerNode + iOS Inline Submenu style)

@MainActor
private final class NagramMenuPageView: UIView, UIGestureRecognizerDelegate {
    private final class AccessibleMenuRowView: UIView {
        var onAccessibilityActivate: (() -> Void)?

        override func accessibilityActivate() -> Bool {
            guard !accessibilityTraits.contains(.notEnabled),
                  let onAccessibilityActivate else {
                return false
            }
            onAccessibilityActivate()
            return true
        }
    }

    private struct BuiltRow {
        let view: AccessibleMenuRowView
        let titleLabel: UILabel
        let leadingIndicator: UIImageView?
    }

    private struct ChildRowEntry {
        let item: LiquidGlassMenuItem
        let view: AccessibleMenuRowView
        let height: CGFloat
        let dividerAbove: UIView?
    }

    private struct TopRowEntry {
        let item: LiquidGlassMenuItem
        let view: AccessibleMenuRowView
        let titleLabel: UILabel
        let leadingIndicator: UIImageView?
        let height: CGFloat
        let dividerBelow: UIView?
        let childrenContainer: UIView?
        let childEntries: [ChildRowEntry]
        let childrenTotalHeight: CGFloat
    }

    private struct SectionEntry {
        let headerLabel: UILabel?
        let rows: [TopRowEntry]
        let trailingBand: UIView?
    }

    private struct HitTarget {
        let frameInContent: CGRect
        let isEnabled: Bool
        let isDimmedSibling: Bool
        let onTrigger: () -> Void
    }

    private(set) var naturalSize: CGSize = .zero

    private let scrollView = UIScrollView()
    private let contentHost = UIView()
    private let highlightPill = UIView()
    private var sectionEntries: [SectionEntry] = []
    private var hitTargets: [HitTarget] = []
    private var expandedItemID: UUID?
    private var highlightedIndex: Int?
    private var touchStartPoint: CGPoint?
    private var touchStartContentOffset: CGPoint = .zero
    private var didScrollDuringTouch = false
    private let selectionHaptic: UISelectionFeedbackGenerator
    private let onSelectItem: (LiquidGlassMenuItem) -> Void
    private let onNaturalSizeChanged: (CGSize, CGRect?) -> Void
    private let pixel: CGFloat
    private let panelWidth: CGFloat

    init(
        sections: [LiquidGlassMenuSection],
        maxWidth: CGFloat,
        selectionHaptic: UISelectionFeedbackGenerator,
        onSelectItem: @escaping (LiquidGlassMenuItem) -> Void,
        onNaturalSizeChanged: @escaping (CGSize, CGRect?) -> Void
    ) {
        self.selectionHaptic = selectionHaptic
        self.onSelectItem = onSelectItem
        self.onNaturalSizeChanged = onNaturalSizeChanged
        let px = 1.0 / max(UIScreen.main.scale, 2.0)
        self.pixel = px

        let minWidth: CGFloat = 232
        var measuredWidth = minWidth

        // Match stock iOS UIMenu typography: whenever ANY row has a leading
        // checkmark or submenu disclosure chevron, reserve the leading indicator
        // gutter across the ENTIRE menu so every row's title text left-aligns on
        // the exact same vertical column.
        let hasLeadingGutter = sections.contains { sec in
            sec.items.contains { item in
                item.isSelected
                    || !(item.children?.isEmpty ?? true)
                    || (item.children?.contains(where: \.isSelected) ?? false)
            }
        }

        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = true
        scrollView.bounces = true
        scrollView.contentInsetAdjustmentBehavior = .never

        highlightPill.layer.cornerCurve = .continuous
        highlightPill.layer.cornerRadius = 12
        highlightPill.alpha = 0
        highlightPill.isUserInteractionEnabled = false
        contentHost.addSubview(highlightPill)

        var builtSections: [SectionEntry] = []
        let nonEmptySections = sections.filter { !$0.items.isEmpty }
        let leadX: CGFloat = hasLeadingGutter ? 38 : 16

        for (secIdx, section) in nonEmptySections.enumerated() {
            var headerLabel: UILabel? = nil
            if let header = section.headerTitle, !header.isEmpty {
                let lbl = UILabel()
                lbl.text = header
                lbl.font = .systemFont(ofSize: 12, weight: .medium)
                lbl.textColor = NagramOpticsThemeBridge.secondaryTextColor()
                lbl.accessibilityTraits = .header
                lbl.frame = CGRect(x: leadX, y: 0, width: maxWidth - leadX - 16, height: 18)
                lbl.autoresizingMask = [.flexibleWidth]
                contentHost.addSubview(lbl)
                headerLabel = lbl
            }

            var topRows: [TopRowEntry] = []
            for (itemIdx, item) in section.items.enumerated() {
                let hasSub = (item.subtitle != nil && !(item.subtitle?.isEmpty ?? true))
                let rowH: CGFloat = hasSub ? 50 : 42
                let built = Self.makeItemRow(
                    item: item,
                    reserveLeadingGutter: hasLeadingGutter,
                    maxWidth: maxWidth,
                    height: rowH,
                    widthOut: &measuredWidth
                )
                contentHost.addSubview(built.view)

                var childrenContainer: UIView? = nil
                var childEntries: [ChildRowEntry] = []
                var childrenTotalH: CGFloat = 0

                if let children = item.children, !children.isEmpty {
                    let container = UIView()
                    container.clipsToBounds = true
                    container.alpha = 0
                    container.isUserInteractionEnabled = false
                    container.backgroundColor = UIColor { trait in
                        let ink = NagramOpticsThemeBridge.primaryTextColor().resolvedColor(with: trait)
                        return ink.withAlphaComponent(trait.userInterfaceStyle == .dark ? 0.045 : 0.028)
                    }

                    var cy: CGFloat = 0
                    for (childIdx, child) in children.enumerated() {
                        let sep = Self.makeHairline(
                            x: childIdx == 0 ? 0 : leadX,
                            width: childIdx == 0 ? maxWidth : (maxWidth - leadX),
                            height: px
                        )
                        sep.frame.origin.y = cy
                        container.addSubview(sep)
                        cy += px

                        let childHasSub = (child.subtitle != nil && !(child.subtitle?.isEmpty ?? true))
                        let childH: CGFloat = childHasSub ? 50 : 42
                        let childBuilt = Self.makeItemRow(
                            item: child,
                            reserveLeadingGutter: hasLeadingGutter,
                            maxWidth: maxWidth,
                            height: childH,
                            widthOut: &measuredWidth
                        )
                        childBuilt.view.frame = CGRect(x: 0, y: cy, width: maxWidth, height: childH)
                        container.addSubview(childBuilt.view)
                        childEntries.append(ChildRowEntry(
                            item: child,
                            view: childBuilt.view,
                            height: childH,
                            dividerAbove: sep
                        ))
                        cy += childH
                    }

                    childrenTotalH = cy
                    contentHost.addSubview(container)
                    childrenContainer = container
                }

                var dividerBelow: UIView? = nil
                if itemIdx < section.items.count - 1 {
                    let line = Self.makeHairline(x: 16, width: maxWidth - 32, height: px)
                    contentHost.addSubview(line)
                    dividerBelow = line
                }

                topRows.append(TopRowEntry(
                    item: item,
                    view: built.view,
                    titleLabel: built.titleLabel,
                    leadingIndicator: built.leadingIndicator,
                    height: rowH,
                    dividerBelow: dividerBelow,
                    childrenContainer: childrenContainer,
                    childEntries: childEntries,
                    childrenTotalHeight: childrenTotalH
                ))
            }

            var trailingBand: UIView? = nil
            if secIdx < nonEmptySections.count - 1 {
                let band = Self.makeSectionBand(y: 0)
                contentHost.addSubview(band)
                trailingBand = band
            }

            builtSections.append(SectionEntry(
                headerLabel: headerLabel,
                rows: topRows,
                trailingBand: trailingBand
            ))
        }

        let finalW = min(maxWidth, max(minWidth, ceil(measuredWidth)))
        self.panelWidth = finalW
        self.sectionEntries = builtSections

        super.init(frame: .zero)
        backgroundColor = .clear

        highlightPill.backgroundColor = UIColor { trait in
            let ink = NagramOpticsThemeBridge.primaryTextColor().resolvedColor(with: trait)
            return ink.withAlphaComponent(trait.userInterfaceStyle == .dark ? 0.11 : 0.065)
        }

        applyLayout(width: finalW)

        scrollView.addSubview(contentHost)
        addSubview(scrollView)

        let tracker = UILongPressGestureRecognizer(target: self, action: #selector(handleTouchGlide(_:)))
        tracker.minimumPressDuration = 0
        tracker.allowableMovement = 1000
        tracker.cancelsTouchesInView = false
        tracker.delegate = self
        scrollView.addGestureRecognizer(tracker)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @discardableResult
    private func applyLayout(width: CGFloat) -> CGRect? {
        var y: CGFloat = 6
        var targets: [HitTarget] = []
        var expandedGroupRect: CGRect? = nil
        let hasExpanded = (expandedItemID != nil)

        for section in sectionEntries {
            if let header = section.headerLabel {
                header.frame = CGRect(x: header.frame.origin.x, y: y + 4, width: width - header.frame.origin.x - 16, height: 18)
                header.alpha = hasExpanded ? 0.34 : 1.0
                y += 24
            }

            for entry in section.rows {
                let isExpanded = (expandedItemID == entry.item.id) && !entry.childEntries.isEmpty
                let isDimmed = hasExpanded && !isExpanded

                entry.view.frame = CGRect(x: 0, y: y, width: width, height: entry.height)
                if entry.item.isDisabled {
                    entry.view.alpha = isDimmed ? 0.22 : 0.42
                } else {
                    entry.view.alpha = isDimmed ? 0.34 : 1.0
                }
                entry.titleLabel.font = .systemFont(ofSize: 16, weight: isExpanded ? .semibold : .regular)
                if !entry.childEntries.isEmpty {
                    entry.leadingIndicator?.transform = isExpanded
                        ? CGAffineTransform(rotationAngle: .pi / 2)
                        : .identity
                }

                let rowRect = entry.view.frame
                let rowItem = entry.item
                let hasChildren = !entry.childEntries.isEmpty
                let triggerRow: () -> Void = { [weak self] in
                    guard let self else { return }
                    if isDimmed {
                        self.toggleSubmenu(for: nil)
                    } else if hasChildren {
                        self.toggleSubmenu(for: isExpanded ? nil : rowItem.id)
                    } else {
                        self.onSelectItem(rowItem)
                    }
                }
                entry.view.onAccessibilityActivate = rowItem.isDisabled ? nil : triggerRow
                targets.append(HitTarget(
                    frameInContent: rowRect,
                    isEnabled: !rowItem.isDisabled,
                    isDimmedSibling: isDimmed,
                    onTrigger: triggerRow
                ))
                y += entry.height

                if let container = entry.childrenContainer {
                    let ch = isExpanded ? entry.childrenTotalHeight : 0
                    container.frame = CGRect(x: 0, y: y, width: width, height: ch)
                    container.alpha = isExpanded ? 1.0 : 0.0
                    container.isUserInteractionEnabled = isExpanded
                    container.accessibilityElementsHidden = !isExpanded

                    var cy: CGFloat = 0
                    for child in entry.childEntries {
                        if let sep = child.dividerAbove {
                            let sx = sep.frame.origin.x
                            sep.frame = CGRect(x: sx, y: cy, width: width - sx, height: pixel)
                            cy += pixel
                        }
                        child.view.frame = CGRect(x: 0, y: cy, width: width, height: child.height)
                        if isExpanded {
                            let childItem = child.item
                            let triggerChild: () -> Void = { [weak self] in
                                self?.onSelectItem(childItem)
                            }
                            child.view.onAccessibilityActivate = childItem.isDisabled ? nil : triggerChild
                            let rectInContent = CGRect(x: 0, y: y + cy, width: width, height: child.height)
                            targets.append(HitTarget(
                                frameInContent: rectInContent,
                                isEnabled: !childItem.isDisabled,
                                isDimmedSibling: false,
                                onTrigger: triggerChild
                            ))
                        } else {
                            child.view.onAccessibilityActivate = nil
                        }
                        cy += child.height
                    }

                    if isExpanded {
                        expandedGroupRect = CGRect(
                            x: 0,
                            y: rowRect.minY,
                            width: width,
                            height: entry.height + ch
                        )
                    }
                    y += ch
                }

                if let line = entry.dividerBelow {
                    line.frame = CGRect(x: 16, y: y, width: width - 32, height: pixel)
                    line.alpha = isDimmed ? 0.5 : 1.0
                    y += pixel
                }
            }

            if let band = section.trailingBand {
                band.frame = CGRect(x: 0, y: y, width: width, height: 7)
                band.alpha = hasExpanded ? 0.55 : 1.0
                y += 7
            }
        }

        y += 6
        self.hitTargets = targets
        self.naturalSize = CGSize(width: width, height: ceil(y))
        contentHost.frame = CGRect(origin: .zero, size: self.naturalSize)
        return expandedGroupRect
    }

    private func toggleSubmenu(for itemID: UUID?) {
        guard expandedItemID != itemID else { return }
        expandedItemID = itemID
        clearHighlight(animated: false)

        let impact = UIImpactFeedbackGenerator(style: .light)
        impact.impactOccurred()

        let animator = UIViewPropertyAnimator(duration: 0.30, dampingRatio: 0.86) {
            let revealRect = self.applyLayout(width: self.panelWidth)
            self.onNaturalSizeChanged(self.naturalSize, revealRect)
        }
        animator.startAnimation()
    }

    func layoutForFrame(size: CGSize) {
        scrollView.frame = CGRect(origin: .zero, size: size)
        contentHost.frame = CGRect(x: 0, y: 0, width: size.width, height: naturalSize.height)
        scrollView.contentSize = CGSize(width: size.width, height: naturalSize.height)
        let scrollable = naturalSize.height > size.height + 1
        scrollView.isScrollEnabled = scrollable
        scrollView.alwaysBounceVertical = scrollable
        scrollView.showsVerticalScrollIndicator = scrollable
        if !scrollable && scrollView.contentOffset != .zero {
            scrollView.contentOffset = .zero
        } else if scrollable {
            let maxY = max(0, naturalSize.height - size.height)
            if scrollView.contentOffset.y > maxY {
                scrollView.contentOffset.y = maxY
            }
        }
    }

    func scrollToReveal(_ rect: CGRect, animated: Bool) {
        let visibleHeight = scrollView.bounds.height
        guard visibleHeight > 0, naturalSize.height > visibleHeight + 1 else { return }
        let currentTop = scrollView.contentOffset.y
        let currentBottom = currentTop + visibleHeight
        var targetY = currentTop
        if rect.maxY + 8 > currentBottom {
            targetY = rect.maxY + 8 - visibleHeight
        } else if rect.minY - 8 < currentTop {
            targetY = rect.minY - 8
        }
        let maxOffset = max(0, naturalSize.height - visibleHeight)
        targetY = min(max(0, targetY), maxOffset)
        if abs(targetY - currentTop) > 1 {
            scrollView.setContentOffset(CGPoint(x: 0, y: targetY), animated: animated)
        }
    }

    func flashScrollIndicatorIfScrollable() {
        if scrollView.isScrollEnabled {
            scrollView.flashScrollIndicators()
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    @objc private func handleTouchGlide(_ gr: UILongPressGestureRecognizer) {
        let ptInScroll = gr.location(in: scrollView)
        let pt = gr.location(in: contentHost)

        switch gr.state {
        case .began:
            touchStartPoint = ptInScroll
            touchStartContentOffset = scrollView.contentOffset
            didScrollDuringTouch = false
            updateHighlight(at: pt, moved: false)
        case .changed:
            if scrollView.isDragging || scrollView.isDecelerating {
                didScrollDuringTouch = true
                clearHighlight(animated: true)
                return
            }
            if let start = touchStartPoint, scrollView.isScrollEnabled {
                let dragDelta = abs(ptInScroll.y - start.y)
                let offsetDelta = abs(scrollView.contentOffset.y - touchStartContentOffset.y)
                if dragDelta > 8 || offsetDelta > 2 {
                    didScrollDuringTouch = true
                    clearHighlight(animated: true)
                    return
                }
            }
            if !didScrollDuringTouch {
                updateHighlight(at: pt, moved: true)
            }
        case .ended:
            if !didScrollDuringTouch, !scrollView.isDragging, !scrollView.isDecelerating,
               bounds.contains(gr.location(in: self)) {
                if let idx = highlightedIndex, idx < hitTargets.count {
                    let target = hitTargets[idx]
                    clearHighlight(animated: true)
                    if target.isEnabled {
                        target.onTrigger()
                    }
                } else if let idx = hitTargets.firstIndex(where: { $0.frameInContent.contains(pt) }),
                          hitTargets[idx].isDimmedSibling {
                    // Tapping a dimmed sibling row while a submenu is expanded collapses the submenu.
                    clearHighlight(animated: true)
                    hitTargets[idx].onTrigger()
                } else {
                    clearHighlight(animated: true)
                }
            } else {
                clearHighlight(animated: true)
            }
        default:
            clearHighlight(animated: true)
        }
    }

    private func updateHighlight(at point: CGPoint, moved: Bool) {
        guard contentHost.bounds.contains(point) else {
            clearHighlight(animated: true)
            return
        }
        let hit = hitTargets.firstIndex { $0.isEnabled && !$0.isDimmedSibling && $0.frameInContent.contains(point) }
        guard hit != highlightedIndex else { return }
        highlightedIndex = hit

        guard let idx = hit else {
            clearHighlight(animated: true)
            return
        }
        if moved {
            selectionHaptic.selectionChanged()
        }
        let r = hitTargets[idx].frameInContent.insetBy(dx: 6, dy: 2)
        if highlightPill.alpha < 0.01 {
            highlightPill.frame = r
            UIView.animate(withDuration: 0.10) {
                self.highlightPill.alpha = 1.0
            }
        } else {
            UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
                self.highlightPill.frame = r
                self.highlightPill.alpha = 1.0
            }
        }
    }

    func updateExternalGlide(at pointInPage: CGPoint) {
        guard bounds.contains(pointInPage) else {
            clearHighlight(animated: true)
            return
        }
        let ptInContent = convert(pointInPage, to: contentHost)
        updateHighlight(at: ptInContent, moved: true)
    }

    func commitExternalGlide(at pointInPage: CGPoint) {
        guard bounds.contains(pointInPage) else {
            clearHighlight(animated: true)
            return
        }
        let ptInContent = convert(pointInPage, to: contentHost)
        if let idx = highlightedIndex, idx < hitTargets.count, hitTargets[idx].isEnabled {
            let target = hitTargets[idx]
            clearHighlight(animated: true)
            target.onTrigger()
        } else if let idx = hitTargets.firstIndex(where: { $0.isEnabled && !$0.isDimmedSibling && $0.frameInContent.contains(ptInContent) }) {
            let target = hitTargets[idx]
            clearHighlight(animated: true)
            target.onTrigger()
        } else {
            clearHighlight(animated: true)
        }
    }

    private func clearHighlight(animated: Bool) {
        highlightedIndex = nil
        if animated {
            UIView.animate(withDuration: 0.15) {
                self.highlightPill.alpha = 0
            }
        } else {
            highlightPill.alpha = 0
        }
    }

    private static func makeHairline(x: CGFloat, width: CGFloat, height: CGFloat) -> UIView {
        let line = UIView(frame: CGRect(x: x, y: 0, width: width, height: height))
        line.backgroundColor = UIColor { trait in
            let ink = NagramOpticsThemeBridge.primaryTextColor().resolvedColor(with: trait)
            return ink.withAlphaComponent(trait.userInterfaceStyle == .dark ? 0.08 : 0.07)
        }
        line.isUserInteractionEnabled = false
        return line
    }

    private static func makeSectionBand(y: CGFloat) -> UIView {
        let band = UIView(frame: CGRect(x: 0, y: y, width: 240, height: 7))
        band.backgroundColor = UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(white: 0.0, alpha: 0.22)
                : NagramOpticsThemeBridge.primaryTextColor().resolvedColor(with: trait).withAlphaComponent(0.045)
        }
        band.isUserInteractionEnabled = false
        return band
    }

    private static func makeItemRow(
        item: LiquidGlassMenuItem,
        reserveLeadingGutter: Bool,
        maxWidth: CGFloat,
        height: CGFloat,
        widthOut: inout CGFloat
    ) -> BuiltRow {
        let row = AccessibleMenuRowView(frame: CGRect(x: 0, y: 0, width: maxWidth, height: height))
        row.isUserInteractionEnabled = false
        row.alpha = item.isDisabled ? 0.42 : 1.0
        row.isAccessibilityElement = true
        if let sub = item.subtitle, !sub.isEmpty {
            row.accessibilityLabel = "\(item.title), \(sub)"
        } else {
            row.accessibilityLabel = item.title
        }
        var rowTraits: UIAccessibilityTraits = [.button]
        if item.isSelected {
            rowTraits.insert(.selected)
        }
        if item.isDisabled {
            rowTraits.insert(.notEnabled)
        }
        row.accessibilityTraits = rowTraits

        let primaryColor: UIColor = item.isDestructive
            ? NagramOpticsThemeBridge.dangerColor()
            : NagramOpticsThemeBridge.primaryTextColor()
        let leadX: CGFloat = reserveLeadingGutter ? 38 : 16
        let hasChildren = (item.children != nil && !(item.children?.isEmpty ?? true))

        var leadingIndicator: UIImageView? = nil
        if hasChildren {
            // Leading disclosure chevron in the left gutter (rotates 90° to `v`
            // when expanded inline), leaving the title text strictly left-aligned
            // with sibling rows above and below — matching stock iOS UIMenu.
            let chevCfg = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            let chev = UIImageView(image: UIImage.minisSymbol("chevron.right", withConfiguration: chevCfg))
            chev.tintColor = primaryColor
            chev.contentMode = .scaleAspectFit
            chev.frame = CGRect(x: 14, y: (height - 16) * 0.5, width: 16, height: 16)
            row.addSubview(chev)
            leadingIndicator = chev
        } else if item.isSelected {
            let checkCfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            let check = UIImageView(image: UIImage.minisSymbol("checkmark", withConfiguration: checkCfg))
            check.tintColor = primaryColor
            check.contentMode = .scaleAspectFit
            check.frame = CGRect(x: 14, y: (height - 16) * 0.5, width: 16, height: 16)
            row.addSubview(check)
            leadingIndicator = check
        }

        let hasIcon = (item.systemImage != nil || item.uiImage != nil)
        let trailReserved: CGFloat = hasIcon ? 42 : 16

        let titleLabel = UILabel()
        titleLabel.text = item.title
        titleLabel.font = .systemFont(ofSize: 16, weight: .regular)
        titleLabel.textColor = primaryColor
        let titleIdeal = titleLabel.sizeThatFits(CGSize(width: maxWidth - leadX - trailReserved, height: height))

        if let sub = item.subtitle, !sub.isEmpty {
            titleLabel.frame = CGRect(x: leadX, y: 7, width: maxWidth - leadX - trailReserved, height: 20)
            titleLabel.autoresizingMask = [.flexibleWidth]
            row.addSubview(titleLabel)

            let subLabel = UILabel()
            subLabel.text = sub
            subLabel.font = .systemFont(ofSize: 12, weight: .regular)
            subLabel.textColor = NagramOpticsThemeBridge.secondaryTextColor()
            let subIdeal = subLabel.sizeThatFits(CGSize(width: maxWidth - leadX - trailReserved, height: 16))
            subLabel.frame = CGRect(x: leadX, y: 27, width: maxWidth - leadX - trailReserved, height: 16)
            subLabel.autoresizingMask = [.flexibleWidth]
            row.addSubview(subLabel)
            widthOut = max(widthOut, leadX + max(titleIdeal.width, subIdeal.width) + trailReserved + 8)
        } else {
            titleLabel.frame = CGRect(x: leadX, y: 0, width: maxWidth - leadX - trailReserved, height: height)
            titleLabel.autoresizingMask = [.flexibleWidth]
            row.addSubview(titleLabel)
            widthOut = max(widthOut, leadX + titleIdeal.width + trailReserved + 8)
        }

        if let sym = item.systemImage {
            let iconCfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)
            let iv = UIImageView(image: UIImage.minisSymbol(sym, withConfiguration: iconCfg))
            iv.tintColor = primaryColor
            iv.contentMode = .scaleAspectFit
            iv.frame = CGRect(x: maxWidth - 36, y: (height - 20) * 0.5, width: 20, height: 20)
            iv.autoresizingMask = [.flexibleLeftMargin]
            row.addSubview(iv)
        } else if let rawImage = item.uiImage {
            let rendered = (rawImage.renderingMode == .alwaysOriginal)
                ? rawImage
                : rawImage.withRenderingMode(.alwaysTemplate)
            let iv = UIImageView(image: rendered)
            iv.tintColor = primaryColor
            iv.contentMode = .scaleAspectFit
            iv.frame = CGRect(x: maxWidth - 36, y: (height - 20) * 0.5, width: 20, height: 20)
            iv.autoresizingMask = [.flexibleLeftMargin]
            row.addSubview(iv)
        }

        return BuiltRow(view: row, titleLabel: titleLabel, leadingIndicator: leadingIndicator)
    }
}

// MARK: - Global UINavigationBar Appearance Manager (Settings & Secondary Pages on iOS 16–18)

@MainActor
final class LiquidGlassNavBarAppearanceManager {
    static let shared = LiquidGlassNavBarAppearanceManager()
    private var installed = false

    private init() {}

    func install() {
        NagramKeyboardTracker.shared.start()
        if #available(iOS 26.0, *) { return }
        guard !installed else { return }
        installed = true
        NagramSystemMenuInterceptor.installIfNeeded()
        NagramGlassActionSheetInterceptor.installIfNeeded()
        applyAppearance()
        NotificationCenter.default.addObserver(
            forName: LiquidGlassLegacySettings.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyAppearance()
            }
        }
    }

    func applyAppearance() {
        if #available(iOS 26.0, *) { return }
        let enabled = LiquidGlassLegacySettings.isEnabledNow

        let standard = UINavigationBarAppearance()
        let scrollEdge = UINavigationBarAppearance()

        if enabled {
            standard.configureWithTransparentBackground()
            standard.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterial)
            standard.shadowColor = .clear

            scrollEdge.configureWithTransparentBackground()
            scrollEdge.shadowColor = .clear
        } else {
            standard.configureWithDefaultBackground()
            scrollEdge.configureWithDefaultBackground()
        }

        let proxy = UINavigationBar.appearance()
        proxy.standardAppearance = standard
        proxy.scrollEdgeAppearance = scrollEdge
        proxy.compactAppearance = standard

        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                refreshNavBars(in: window, standard: standard, scrollEdge: scrollEdge)
            }
        }
    }

    private func refreshNavBars(
        in view: UIView,
        standard: UINavigationBarAppearance,
        scrollEdge: UINavigationBarAppearance
    ) {
        if let bar = view as? UINavigationBar {
            bar.standardAppearance = standard
            bar.scrollEdgeAppearance = scrollEdge
            bar.compactAppearance = standard
        }
        for sub in view.subviews {
            refreshNavBars(in: sub, standard: standard, scrollEdge: scrollEdge)
        }
    }
}

// MARK: - In-App Session Drag Coordinator (iOS 16–25 Liquid Glass)

struct LiquidGlassLongPressDragPayload: Equatable {
    let sessionId: String
    let sourceFolderId: String?
}

struct LiquidGlassSessionDropTarget: Equatable {
    let key: String
    let folderId: String?
    let frameInWindow: CGRect
}

// BEGIN LiquidGlassSessionDragMath
enum LiquidGlassSessionDragMath {
    /// Short press threshold before a draggable session row begins its gentle
    /// in-place charge lift (matches native iOS press responsiveness).
    static let liftDuration: TimeInterval = 0.14
    /// Additional stillness after lift begins before the context menu opens
    /// (`0.14 + 0.22 = 0.36s`, matching iOS native `UIContextMenuInteraction`).
    static let menuHoldDelayAfterLift: TimeInterval = 0.22
    /// Movement threshold while charging (before the menu opens) to commit
    /// immediately to dragging the session into a folder without flashing the menu.
    static let preMenuDragThreshold: CGFloat = 8
    /// Distance in window points the finger must travel away from the menu
    /// after the context menu has opened before transitioning into a drag.
    static let engageThreshold: CGFloat = 14
    /// Height of the top and bottom auto-scroll bands inside the visible scroll viewport.
    static let edgeBandHeight: CGFloat = 76
    /// Maximum auto-scroll speed in points per second.
    static let maxAutoScrollSpeed: CGFloat = 560

    static func shouldPromoteLiftToDrag(from start: CGPoint, to current: CGPoint) -> Bool {
        hypot(current.x - start.x, current.y - start.y) >= preMenuDragThreshold
    }

    static func shouldEngageDrag(from start: CGPoint, to current: CGPoint) -> Bool {
        hypot(current.x - start.x, current.y - start.y) >= engageThreshold
    }

    /// After the context menu is presented, gliding into or straight toward
    /// the menu highlights and selects menu items (matching native iOS
    /// `UIContextMenuInteraction`), whereas dragging away from the menu hands
    /// off into folder drag-and-drop.
    static func shouldRoutePresentedLongPressToDrag(
        from start: CGPoint,
        to current: CGPoint,
        menuFrame: CGRect?
    ) -> Bool {
        guard shouldEngageDrag(from: start, to: current) else { return false }
        guard let menuFrame, !menuFrame.isEmpty else { return true }
        let expandedMenu = menuFrame.insetBy(dx: -16, dy: -16)
        if expandedMenu.contains(current) { return false }
        let dx = current.x - start.x
        let dy = current.y - start.y
        let withinMenuColumns = current.x >= menuFrame.minX - 16 && current.x <= menuFrame.maxX + 16
        let menuIsBelow = menuFrame.midY > start.y
        let movingTowardMenu = menuIsBelow ? (dy > 0) : (dy < 0)
        if withinMenuColumns && movingTowardMenu && abs(dy) >= abs(dx) {
            return false
        }
        return true
    }

    /// Computes vertical auto-scroll velocity (points/sec; negative scrolls up,
    /// positive scrolls down) for a finger at `fingerY` relative to the visible
    /// scroll viewport `[visibleMinY, visibleMaxY]`.
    static func edgeScrollVelocity(
        fingerY: CGFloat,
        visibleMinY: CGFloat,
        visibleMaxY: CGFloat,
        band: CGFloat = edgeBandHeight,
        maxSpeed: CGFloat = maxAutoScrollSpeed
    ) -> CGFloat {
        let usableBand = min(band, max(0, (visibleMaxY - visibleMinY) * 0.35))
        guard usableBand > 1 else { return 0 }
        let topLimit = visibleMinY + usableBand
        if fingerY < topLimit {
            let ratio = min(1, max(0, (topLimit - fingerY) / usableBand))
            return -maxSpeed * ratio * ratio
        }
        let bottomLimit = visibleMaxY - usableBand
        if fingerY > bottomLimit {
            let ratio = min(1, max(0, (fingerY - bottomLimit) / usableBand))
            return maxSpeed * ratio * ratio
        }
        return 0
    }

    /// Computes the clamped grab offset from the finger to the floating card
    /// center so a preview shifted away by menu placement glides smoothly under
    /// the user's finger instead of staying far away.
    static func clampedGrabOffset(
        previewCenter: CGPoint,
        fingerPoint: CGPoint,
        cardSize: CGSize
    ) -> CGPoint {
        let maxX = max(24, cardSize.width * 0.32)
        let maxY: CGFloat = 24
        let dx = min(maxX, max(-maxX, previewCenter.x - fingerPoint.x))
        let dy = min(maxY, max(-maxY, previewCenter.y - fingerPoint.y))
        return CGPoint(x: dx, y: dy)
    }
}
// END LiquidGlassSessionDragMath

/// Drives pure-UIKit session row drag-and-drop on iOS 16–25 when legacy Liquid
/// Glass is enabled, so long-press context menus open immediately without
/// `UIDragInteraction` delay AND dragging while still holding transitions
/// directly into a floating card that drops onto folder cards or date headers.
@MainActor
final class LiquidGlassSessionDragBridge {
    static let shared = LiquidGlassSessionDragBridge()

    private final class DisplayLinkProxy: NSObject {
        weak var owner: LiquidGlassSessionDragBridge?
        init(owner: LiquidGlassSessionDragBridge) { self.owner = owner }
        @objc func tick(_ link: CADisplayLink) {
            MainActor.assumeIsolated {
                owner?.handleAutoScrollTick(link)
            }
        }
    }

    private final class ActiveDragSession {
        let payload: LiquidGlassLongPressDragPayload
        let window: UIWindow
        weak var scrollView: UIScrollView?
        weak var sourceView: UIView?
        let sourceOriginRect: CGRect
        let overlayView: UIView
        let cardContainer: UIView
        let badgeView: UIView
        let badgeImageView: UIImageView
        let grabOffset: CGPoint
        let initialCenterOffset: CGPoint
        var dragStartTime: CFTimeInterval
        var isCommittedDrag: Bool
        var lastFingerPoint: CGPoint
        var hoveredTarget: LiquidGlassSessionDropTarget?
        let selectionHaptic = UISelectionFeedbackGenerator()
        var autoScrollLink: CADisplayLink?
        var autoScrollProxy: DisplayLinkProxy?
        var lastAutoScrollTimestamp: CFTimeInterval = 0
        var resignObserver: NSObjectProtocol?
        var retainedRecognizer: UIGestureRecognizer?
        var retainedCoordinator: AnyObject?

        init(
            payload: LiquidGlassLongPressDragPayload,
            window: UIWindow,
            scrollView: UIScrollView?,
            sourceView: UIView?,
            sourceOriginRect: CGRect,
            overlayView: UIView,
            cardContainer: UIView,
            badgeView: UIView,
            badgeImageView: UIImageView,
            grabOffset: CGPoint,
            initialCenterOffset: CGPoint,
            dragStartTime: CFTimeInterval,
            isCommittedDrag: Bool,
            fingerPoint: CGPoint
        ) {
            self.payload = payload
            self.window = window
            self.scrollView = scrollView
            self.sourceView = sourceView
            self.sourceOriginRect = sourceOriginRect
            self.overlayView = overlayView
            self.cardContainer = cardContainer
            self.badgeView = badgeView
            self.badgeImageView = badgeImageView
            self.grabOffset = grabOffset
            self.initialCenterOffset = initialCenterOffset
            self.dragStartTime = dragStartTime
            self.isCommittedDrag = isCommittedDrag
            self.lastFingerPoint = fingerPoint
        }

        func resolvedCardCenter(at now: CFTimeInterval) -> CGPoint {
            let progress = min(1, max(0, (now - dragStartTime) / 0.16))
            let rem = CGFloat(1 - progress)
            let decay = rem * rem
            return CGPoint(
                x: lastFingerPoint.x + grabOffset.x + initialCenterOffset.x * decay,
                y: lastFingerPoint.y + grabOffset.y + initialCenterOffset.y * decay
            )
        }
    }

    /// Wired by `FolderDropRouter.bindInAppSessionDrag()` so this file stays
    /// zero-dependency in standalone UIKit/SwiftUI regression harnesses.
    var resolveTarget: ((_ windowPoint: CGPoint, _ window: UIWindow, _ sourceFolderId: String?) -> LiquidGlassSessionDropTarget?)?
    var onHoverChanged: ((_ key: String?) -> Void)?
    var onPerformDrop: ((_ sessionId: String, _ targetFolderId: String?) -> Void)?

    private var active: ActiveDragSession?

    var isDragging: Bool { active != nil }

    private init() {}

    /// Lifts the session card in place (without opening the context menu yet)
    /// so dragging immediately takes priority with zero menu flash.
    func beginLiftPreview(
        payload: LiquidGlassLongPressDragPayload,
        snapshot: UIImage,
        originRect: CGRect,
        previewCornerRadius: CGFloat,
        fingerPoint: CGPoint,
        window: UIWindow,
        scrollView: UIScrollView?,
        sourceView: UIView?
    ) {
        startSession(
            payload: payload,
            snapshot: snapshot,
            initialPreviewFrame: originRect,
            sourceOriginRect: originRect,
            previewCornerRadius: previewCornerRadius,
            fingerPoint: fingerPoint,
            window: window,
            scrollView: scrollView,
            sourceView: sourceView,
            commitImmediately: false
        )
    }

    /// Promotes an active lift preview directly into a live session drag once
    /// the finger moves past `preMenuDragThreshold`.
    func promoteLiftToDrag(fingerPoint: CGPoint) {
        guard let session = active else { return }
        session.lastFingerPoint = fingerPoint
        if !session.isCommittedDrag {
            session.isCommittedDrag = true
            session.dragStartTime = CACurrentMediaTime()
            if session.payload.sourceFolderId != nil {
                session.sourceView?.alpha = 0.45
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            let isDark = session.window.traitCollection.userInterfaceStyle == .dark
            let reduceMotion = UIAccessibility.isReduceMotionEnabled
            UIView.animate(
                withDuration: reduceMotion ? 0.10 : 0.20,
                delay: 0,
                usingSpringWithDamping: 0.82,
                initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                session.cardContainer.transform = reduceMotion ? .identity : CGAffineTransform(scaleX: 0.97, y: 0.97)
                session.cardContainer.alpha = 0.96
                session.cardContainer.layer.shadowOpacity = isDark ? 0.44 : 0.20
                session.cardContainer.layer.shadowRadius = 20
                session.cardContainer.layer.shadowOffset = CGSize(width: 0, height: 10)
            }
            startAutoScrollIfNeeded(for: session)
        }
        session.cardContainer.center = session.resolvedCardCenter(at: CACurrentMediaTime())
        updateTarget(at: fingerPoint)
    }

    /// Gently settles a pre-menu charge preview back into place when the user
    /// releases early (before menu trigger and without dragging).
    func cancelLiftPreview() {
        guard let session = active else { return }
        active = nil
        session.autoScrollLink?.invalidate()
        session.autoScrollLink = nil
        session.autoScrollProxy = nil
        if let obs = session.resignObserver {
            NotificationCenter.default.removeObserver(obs)
            session.resignObserver = nil
        }
        if let retained = session.retainedRecognizer {
            retained.view?.removeGestureRecognizer(retained)
            session.retainedRecognizer = nil
        }
        session.retainedCoordinator = nil
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        UIView.animate(
            withDuration: reduceMotion ? 0.08 : 0.14,
            delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState]
        ) {
            session.cardContainer.transform = .identity
            session.cardContainer.layer.shadowOpacity = 0.0
        } completion: { _ in
            session.sourceView?.alpha = 1.0
            session.overlayView.removeFromSuperview()
        }
    }

    /// Dismisses a pending lift preview cleanly (no flash, no snap-back) so
    /// `LiquidGlassPopoverMenu` takes ownership of the already-hidden source
    /// row seamlessly on the exact same frame.
    @discardableResult
    func handoffLiftToMenu() -> (frame: CGRect, sourceView: UIView?)? {
        guard let session = active else { return nil }
        active = nil
        session.autoScrollLink?.invalidate()
        session.autoScrollLink = nil
        session.autoScrollProxy = nil
        if let obs = session.resignObserver {
            NotificationCenter.default.removeObserver(obs)
            session.resignObserver = nil
        }
        let liveFrame: CGRect = {
            if let pres = session.cardContainer.layer.presentation(), !pres.frame.isEmpty {
                return pres.frame
            }
            return session.sourceOriginRect
        }()
        let sourceView: UIView? = session.payload.sourceFolderId == nil ? session.sourceView : nil
        if session.payload.sourceFolderId != nil {
            session.sourceView?.alpha = 1.0
        }
        session.overlayView.removeFromSuperview()
        return (liveFrame, sourceView)
    }

    func beginDrag(
        payload: LiquidGlassLongPressDragPayload,
        snapshot: UIImage,
        initialPreviewFrame: CGRect,
        sourceOriginRect: CGRect,
        previewCornerRadius: CGFloat,
        fingerPoint: CGPoint,
        window: UIWindow,
        scrollView: UIScrollView?,
        sourceView: UIView?
    ) {
        startSession(
            payload: payload,
            snapshot: snapshot,
            initialPreviewFrame: initialPreviewFrame,
            sourceOriginRect: sourceOriginRect,
            previewCornerRadius: previewCornerRadius,
            fingerPoint: fingerPoint,
            window: window,
            scrollView: scrollView,
            sourceView: sourceView,
            commitImmediately: true
        )
    }

    private func startSession(
        payload: LiquidGlassLongPressDragPayload,
        snapshot: UIImage,
        initialPreviewFrame: CGRect,
        sourceOriginRect: CGRect,
        previewCornerRadius: CGFloat,
        fingerPoint: CGPoint,
        window: UIWindow,
        scrollView: UIScrollView?,
        sourceView: UIView?,
        commitImmediately: Bool
    ) {
        if active != nil {
            endDrag(commit: false)
        }

        let isDark = window.traitCollection.userInterfaceStyle == .dark
        let startFrame = initialPreviewFrame.isEmpty ? sourceOriginRect : initialPreviewFrame
        guard !startFrame.isEmpty else { return }

        let overlay = UIView(frame: window.bounds)
        overlay.backgroundColor = .clear
        overlay.isUserInteractionEnabled = false
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        let card = UIView(frame: startFrame)
        card.isUserInteractionEnabled = false
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = commitImmediately ? (isDark ? 0.44 : 0.20) : 0.0
        card.layer.shadowRadius = commitImmediately ? 20 : 12
        card.layer.shadowOffset = commitImmediately ? CGSize(width: 0, height: 10) : CGSize(width: 0, height: 4)

        let imageView = UIImageView(image: snapshot)
        imageView.frame = card.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.clipsToBounds = true
        imageView.layer.cornerCurve = .continuous
        imageView.layer.cornerRadius = previewCornerRadius
        if NagramOpticsThemeBridge.hasActiveHomeWallpaper() {
            let wpBase = NagramOpticsThemeBridge.activeWallpaperCardColor(isDark)
                ?? (isDark ? UIColor(white: 0.14, alpha: 1) : UIColor.white)
            imageView.backgroundColor = wpBase.withAlphaComponent(isDark ? 0.86 : 0.88)
        }
        imageView.layer.borderWidth = 1.0
        imageView.layer.borderColor = (isDark
            ? UIColor.white.withAlphaComponent(0.30)
            : UIColor.black.withAlphaComponent(0.10)).cgColor
        card.addSubview(imageView)

        let badgeSize: CGFloat = 24
        let badge = UIView(frame: CGRect(x: card.bounds.width - badgeSize + 6, y: -6, width: badgeSize, height: badgeSize))
        badge.autoresizingMask = [.flexibleLeftMargin, .flexibleBottomMargin]
        badge.backgroundColor = .systemGreen
        badge.layer.cornerRadius = badgeSize * 0.5
        badge.layer.shadowColor = UIColor.black.cgColor
        badge.layer.shadowOpacity = 0.22
        badge.layer.shadowRadius = 4
        badge.layer.shadowOffset = CGSize(width: 0, height: 2)
        badge.alpha = 0
        badge.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)

        let badgeIcon = UIImageView()
        badgeIcon.tintColor = .white
        badgeIcon.contentMode = .center
        badgeIcon.frame = badge.bounds
        badgeIcon.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        badge.addSubview(badgeIcon)
        card.addSubview(badge)

        overlay.addSubview(card)
        window.addSubview(overlay)

        let grabOffset = LiquidGlassSessionDragMath.clampedGrabOffset(
            previewCenter: CGPoint(x: startFrame.midX, y: startFrame.midY),
            fingerPoint: fingerPoint,
            cardSize: startFrame.size
        )
        let targetCenter = CGPoint(x: fingerPoint.x + grabOffset.x, y: fingerPoint.y + grabOffset.y)
        let initialCenterOffset = CGPoint(
            x: startFrame.midX - targetCenter.x,
            y: startFrame.midY - targetCenter.y
        )

        let session = ActiveDragSession(
            payload: payload,
            window: window,
            scrollView: scrollView,
            sourceView: sourceView,
            sourceOriginRect: sourceOriginRect,
            overlayView: overlay,
            cardContainer: card,
            badgeView: badge,
            badgeImageView: badgeIcon,
            grabOffset: grabOffset,
            initialCenterOffset: initialCenterOffset,
            dragStartTime: CACurrentMediaTime(),
            isCommittedDrag: commitImmediately,
            fingerPoint: fingerPoint
        )
        session.selectionHaptic.prepare()
        session.resignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.endDrag(commit: false)
            }
        }
        active = session

        // Only hide the full source view to 0 for loose (non-folder) rows;
        // folder member cells paint their welded group segment on the same
        // hosting view, so hiding it to 0 would carve a hole in the folder.
        let hidesSourceCompletely = payload.sourceFolderId == nil
        if hidesSourceCompletely {
            sourceView?.alpha = 0.0
        } else if commitImmediately {
            sourceView?.alpha = 0.45
        }
        if commitImmediately {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        UIView.animate(
            withDuration: reduceMotion ? 0.10 : 0.18,
            delay: 0,
            usingSpringWithDamping: 0.86,
            initialSpringVelocity: 0,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            if commitImmediately {
                card.transform = reduceMotion ? .identity : CGAffineTransform(scaleX: 0.97, y: 0.97)
                card.alpha = 0.96
            } else {
                card.transform = reduceMotion ? .identity : CGAffineTransform(scaleX: 1.018, y: 1.018)
                card.alpha = 1.0
                card.layer.shadowOpacity = isDark ? 0.28 : 0.12
            }
        }

        if commitImmediately {
            startAutoScrollIfNeeded(for: session)
            updateTarget(at: fingerPoint)
        }
    }

    private func startAutoScrollIfNeeded(for session: ActiveDragSession) {
        guard session.autoScrollLink == nil, session.scrollView != nil else { return }
        let proxy = DisplayLinkProxy(owner: self)
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        session.autoScrollProxy = proxy
        session.autoScrollLink = link
    }

    func updateDrag(fingerPoint: CGPoint) {
        guard let session = active else { return }
        session.lastFingerPoint = fingerPoint
        session.cardContainer.center = session.resolvedCardCenter(at: CACurrentMediaTime())
        updateTarget(at: fingerPoint)
    }

    /// Keeps an active gesture recognizer alive on its enclosing `UIScrollView`
    /// even when the source cell scrolls offscreen and unmounts during auto-scroll.
    func adoptOrphanedGesture(recognizer: UIGestureRecognizer, coordinator: AnyObject, sourceView: UIView?) {
        guard let session = active else {
            recognizer.view?.removeGestureRecognizer(recognizer)
            return
        }
        if let sourceView, sourceView === session.sourceView {
            sourceView.alpha = 1.0
            session.sourceView = nil
        }
        session.retainedRecognizer = recognizer
        session.retainedCoordinator = coordinator
    }

    func endDrag(commit: Bool) {
        guard let session = active else { return }
        active = nil

        session.autoScrollLink?.invalidate()
        session.autoScrollLink = nil
        session.autoScrollProxy = nil
        if let obs = session.resignObserver {
            NotificationCenter.default.removeObserver(obs)
            session.resignObserver = nil
        }

        let finalTarget: LiquidGlassSessionDropTarget? = commit
            ? (resolveTarget?(session.lastFingerPoint, session.window, session.payload.sourceFolderId) ?? session.hoveredTarget)
            : nil

        onHoverChanged?(nil)
        if let retained = session.retainedRecognizer {
            retained.view?.removeGestureRecognizer(retained)
            session.retainedRecognizer = nil
        }
        session.retainedCoordinator = nil

        if let target = finalTarget {
            session.sourceView?.alpha = 1.0
            onPerformDrop?(session.payload.sessionId, target.folderId)
            let targetCenter = CGPoint(x: target.frameInWindow.midX, y: target.frameInWindow.midY)
            let reduceMotion = UIAccessibility.isReduceMotionEnabled
            UIView.animate(
                withDuration: reduceMotion ? 0.12 : 0.22,
                delay: 0,
                options: [.curveEaseIn, .beginFromCurrentState]
            ) {
                session.cardContainer.center = targetCenter
                session.cardContainer.transform = CGAffineTransform(scaleX: 0.38, y: 0.38)
                session.cardContainer.alpha = 0.0
            } completion: { _ in
                session.overlayView.removeFromSuperview()
            }
        } else {
            let returnCenter: CGPoint? = {
                if let src = session.sourceView, src.window === session.window, !src.isHidden {
                    let r = src.convert(src.bounds, to: session.window)
                    if !r.isEmpty, session.window.bounds.intersects(r) {
                        return CGPoint(x: r.midX, y: r.midY)
                    }
                }
                if !session.sourceOriginRect.isEmpty, session.window.bounds.intersects(session.sourceOriginRect) {
                    return CGPoint(x: session.sourceOriginRect.midX, y: session.sourceOriginRect.midY)
                }
                return nil
            }()
            let reduceMotion = UIAccessibility.isReduceMotionEnabled
            UIView.animate(
                withDuration: reduceMotion ? 0.12 : 0.24,
                delay: 0,
                usingSpringWithDamping: 0.86,
                initialSpringVelocity: 0,
                options: [.beginFromCurrentState]
            ) {
                if let returnCenter {
                    session.cardContainer.center = returnCenter
                    session.cardContainer.layer.shadowOpacity = 0.0
                } else {
                    session.cardContainer.alpha = 0.0
                }
                session.cardContainer.transform = .identity
            } completion: { _ in
                session.sourceView?.alpha = 1.0
                session.overlayView.removeFromSuperview()
            }
        }
    }

    private func updateTarget(at fingerPoint: CGPoint) {
        guard let session = active else { return }
        let next = resolveTarget?(fingerPoint, session.window, session.payload.sourceFolderId)
        guard next?.key != session.hoveredTarget?.key else { return }
        session.hoveredTarget = next
        onHoverChanged?(next?.key)
        if next != nil {
            session.selectionHaptic.selectionChanged()
        }
        updateBadge(for: next, in: session)
    }

    private func updateBadge(for target: LiquidGlassSessionDropTarget?, in session: ActiveDragSession) {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        if let target {
            let isIntoFolder = target.folderId != nil
            session.badgeView.backgroundColor = isIntoFolder
                ? .systemGreen
                : NagramOpticsThemeBridge.controlTintColor()
            let config = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
            let symbolName = isIntoFolder ? "plus" : "arrow.up.right"
            session.badgeImageView.image = UIImage.minisSymbol(symbolName, withConfiguration: config)
            UIView.animate(
                withDuration: reduceMotion ? 0.08 : 0.18,
                delay: 0,
                usingSpringWithDamping: 0.72,
                initialSpringVelocity: 0,
                options: [.beginFromCurrentState]
            ) {
                session.badgeView.alpha = 1.0
                session.badgeView.transform = .identity
            }
        } else {
            UIView.animate(
                withDuration: reduceMotion ? 0.08 : 0.14,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState]
            ) {
                session.badgeView.alpha = 0.0
                session.badgeView.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
            }
        }
    }

    private func handleAutoScrollTick(_ link: CADisplayLink) {
        guard let session = active, let scrollView = session.scrollView, scrollView.window === session.window else {
            return
        }
        session.cardContainer.center = session.resolvedCardCenter(at: CACurrentMediaTime())
        let now = link.timestamp
        let dt: CGFloat
        if session.lastAutoScrollTimestamp == 0 {
            dt = CGFloat(min(1.0 / 30.0, max(1.0 / 120.0, link.targetTimestamp - link.timestamp)))
        } else {
            dt = CGFloat(min(1.0 / 24.0, max(1.0 / 240.0, now - session.lastAutoScrollTimestamp)))
        }
        session.lastAutoScrollTimestamp = now

        let scrollFrame = scrollView.convert(scrollView.bounds, to: session.window)
        let topInset = max(scrollView.verticalScrollIndicatorInsets.top, session.window.safeAreaInsets.top)
        let bottomInset = max(scrollView.verticalScrollIndicatorInsets.bottom, session.window.safeAreaInsets.bottom)
        let visibleMinY = scrollFrame.minY + topInset
        let visibleMaxY = scrollFrame.maxY - min(bottomInset, max(0, scrollFrame.height * 0.25))

        let velocity = LiquidGlassSessionDragMath.edgeScrollVelocity(
            fingerY: session.lastFingerPoint.y,
            visibleMinY: visibleMinY,
            visibleMaxY: visibleMaxY
        )
        guard abs(velocity) > 1 else { return }

        let restMinY = -scrollView.verticalScrollIndicatorInsets.top
        let fullMinY = -scrollView.adjustedContentInset.top
        let minOffsetY = (scrollView.contentOffset.y >= restMinY - 1) ? max(fullMinY, restMinY) : fullMinY
        let maxOffsetY = max(minOffsetY, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
        let nextY = min(maxOffsetY, max(minOffsetY, scrollView.contentOffset.y + velocity * dt))
        guard abs(nextY - scrollView.contentOffset.y) > 0.25 else { return }

        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: nextY), animated: false)
        updateTarget(at: session.lastFingerPoint)
    }
}

// MARK: - Long-Press Liquid Glass Context Menu Helper (iOS 16–25)

private struct LiquidGlassLongPressBridge: UIViewRepresentable {
    let previewInsets: UIEdgeInsets
    let previewCornerRadius: CGFloat
    let dragPayload: LiquidGlassLongPressDragPayload?
    let onLongPress: @MainActor (CGRect?, UIImage?, UIWindow?, UIView?) -> Void

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var previewInsets: UIEdgeInsets
        var previewCornerRadius: CGFloat
        var dragPayload: LiquidGlassLongPressDragPayload?
        var onLongPress: @MainActor (CGRect?, UIImage?, UIWindow?, UIView?) -> Void
        weak var probeView: UIView?
        weak var attachedHostView: UIView?
        weak var gestureTargetView: UIView?
        var recognizer: UILongPressGestureRecognizer?

        enum PressPhase {
            case idle
            case liftedPendingDecision
            case dragging
            case menuPresented
        }

        private var pressStartInWindow: CGPoint = .zero
        private var lastSnapshot: UIImage?
        private var lastPreviewRect: CGRect = .zero
        private weak var lastWindow: UIWindow?
        private var menuHoldWork: DispatchWorkItem?
        private(set) var phase: PressPhase = .idle

        var isTrackingActivePress: Bool {
            phase == .liftedPendingDecision || phase == .dragging
        }

        init(
            previewInsets: UIEdgeInsets,
            previewCornerRadius: CGFloat,
            dragPayload: LiquidGlassLongPressDragPayload?,
            onLongPress: @escaping @MainActor (CGRect?, UIImage?, UIWindow?, UIView?) -> Void
        ) {
            self.previewInsets = previewInsets
            self.previewCornerRadius = previewCornerRadius
            self.dragPayload = dragPayload
            self.onLongPress = onLongPress
        }

        private func findHostingControllerView(from probe: UIView) -> UIView? {
            var responder: UIResponder? = probe.next
            while let r = responder {
                if let vc = r as? UIViewController, let hostView = vc.view {
                    return hostView
                }
                // `UIHostingConfiguration` cells (e.g. CollectionViewMessageListV3)
                // have no per-cell UIHostingController: scope the recognizer and
                // transparent snapshot strictly to the enclosing cell's contentView
                // rather than the entire MessageListViewController.view.
                if let cell = r as? UICollectionViewCell {
                    return cell.contentView
                }
                if let cell = r as? UITableViewCell {
                    return cell.contentView
                }
                responder = r.next
            }
            return probe.window
        }

        private func enclosingScrollView(from view: UIView?) -> UIScrollView? {
            var current = view?.superview
            while let v = current {
                if let scroll = v as? UIScrollView { return scroll }
                current = v.superview
            }
            return nil
        }

        private func enclosingCollectionCell(from view: UIView?) -> UICollectionViewCell? {
            var current = view?.superview
            while let v = current {
                if let cell = v as? UICollectionViewCell { return cell }
                current = v.superview
            }
            return nil
        }

        func attach(to probe: UIView) {
            guard !isTrackingActivePress else { return }
            probeView = probe
            guard let host = findHostingControllerView(from: probe) else { return }
            let targetView: UIView = (dragPayload != nil ? enclosingScrollView(from: probe) : nil) ?? host
            let desiredDuration = dragPayload != nil ? LiquidGlassSessionDragMath.liftDuration : 0.36
            if attachedHostView === host, gestureTargetView === targetView, let gr = recognizer {
                if abs(gr.minimumPressDuration - desiredDuration) > 0.01 {
                    gr.minimumPressDuration = desiredDuration
                }
                return
            }
            detach()

            let gr = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            gr.minimumPressDuration = desiredDuration
            gr.allowableMovement = 10
            gr.cancelsTouchesInView = false
            gr.delaysTouchesBegan = false
            gr.delaysTouchesEnded = false
            gr.delegate = self
            targetView.addGestureRecognizer(gr)
            attachedHostView = host
            gestureTargetView = targetView
            recognizer = gr
        }

        func detach() {
            menuHoldWork?.cancel()
            menuHoldWork = nil
            if isTrackingActivePress, let gr = recognizer {
                LiquidGlassSessionDragBridge.shared.adoptOrphanedGesture(
                    recognizer: gr,
                    coordinator: self,
                    sourceView: attachedHostView
                )
                recognizer = nil
                attachedHostView = nil
                gestureTargetView = nil
                return
            }
            if let gr = recognizer, let target = gestureTargetView {
                target.removeGestureRecognizer(gr)
            }
            recognizer = nil
            attachedHostView = nil
            gestureTargetView = nil
        }

        private func cancelCompetingGestures(in view: UIView, except active: UIGestureRecognizer, includePan: Bool = false) {
            if let recognizers = view.gestureRecognizers {
                for other in recognizers where other !== active {
                    if !includePan && other is UIPanGestureRecognizer { continue }
                    if other.isEnabled {
                        other.isEnabled = false
                        other.isEnabled = true
                    }
                }
            }
            for sub in view.subviews {
                cancelCompetingGestures(in: sub, except: active, includePan: includePan)
            }
        }

        private func cancelScrollAndCellPans(except active: UIGestureRecognizer) {
            if let cell = enclosingCollectionCell(from: probeView) {
                cancelCompetingGestures(in: cell.contentView, except: active, includePan: true)
            }
            if let scroll = enclosingScrollView(from: probeView), scroll.panGestureRecognizer !== active {
                let pan = scroll.panGestureRecognizer
                if pan.isEnabled {
                    pan.isEnabled = false
                    pan.isEnabled = true
                }
            }
        }

        @objc private func handleLongPress(_ gr: UILongPressGestureRecognizer) {
            switch gr.state {
            case .began:
                menuHoldWork?.cancel()
                menuHoldWork = nil
                phase = .idle
                if let host = attachedHostView {
                    cancelCompetingGestures(in: host, except: gr, includePan: dragPayload != nil)
                }
                if dragPayload != nil {
                    cancelScrollAndCellPans(except: gr)
                }
                var rect: CGRect?
                var snapshot: UIImage?
                let win = probeView?.window
                if let v = probeView, let window = win {
                    let raw = v.convert(v.bounds, to: window)
                    let cropped = raw.inset(by: previewInsets)
                    let finalRect = (cropped.width > 8 && cropped.height > 8) ? cropped : raw
                    if !finalRect.isEmpty {
                        rect = finalRect
                        let sourceView = attachedHostView ?? window
                        let cropInSource = window.convert(finalRect, to: sourceView)
                        let format = UIGraphicsImageRendererFormat()
                        format.scale = window.screen.scale
                        format.opaque = false
                        let renderer = UIGraphicsImageRenderer(size: finalRect.size, format: format)
                        snapshot = renderer.image { ctx in
                            ctx.cgContext.translateBy(x: -cropInSource.origin.x, y: -cropInSource.origin.y)
                            sourceView.layer.render(in: ctx.cgContext)
                        }
                    }
                }
                if let win {
                    pressStartInWindow = gr.location(in: win)
                }
                lastSnapshot = snapshot
                lastPreviewRect = rect ?? .zero
                lastWindow = win

                if let payload = dragPayload, let win, let snapshot, let rect, !rect.isEmpty {
                    // Single-stage charge lift: starts gently at 0.14s (no haptic
                    // yet). Moving >= 8pt promotes directly to folder drag;
                    // releasing early settles quietly without popping the menu;
                    // holding still to 0.36s hands off the already-hidden source
                    // row seamlessly into the spring glass menu.
                    phase = .liftedPendingDecision
                    LiquidGlassSessionDragBridge.shared.beginLiftPreview(
                        payload: payload,
                        snapshot: snapshot,
                        originRect: rect,
                        previewCornerRadius: previewCornerRadius,
                        fingerPoint: pressStartInWindow,
                        window: win,
                        scrollView: enclosingScrollView(from: probeView),
                        sourceView: attachedHostView
                    )
                    let work = DispatchWorkItem { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self, self.phase == .liftedPendingDecision else { return }
                            self.phase = .menuPresented
                            self.menuHoldWork = nil
                            let handoff = LiquidGlassSessionDragBridge.shared.handoffLiftToMenu()
                            let liveRect = handoff?.frame ?? self.lastPreviewRect
                            let sourceView = handoff?.sourceView
                            self.onLongPress(liveRect, self.lastSnapshot, self.lastWindow, sourceView)
                        }
                    }
                    menuHoldWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + LiquidGlassSessionDragMath.menuHoldDelayAfterLift, execute: work)
                } else {
                    phase = .menuPresented
                    onLongPress(rect, snapshot, win, nil)
                }

            case .changed:
                guard let win = lastWindow ?? probeView?.window else { return }
                let pt = gr.location(in: win)
                switch phase {
                case .liftedPendingDecision:
                    guard dragPayload != nil,
                          LiquidGlassSessionDragMath.shouldPromoteLiftToDrag(from: pressStartInWindow, to: pt) else {
                        return
                    }
                    menuHoldWork?.cancel()
                    menuHoldWork = nil
                    phase = .dragging
                    cancelScrollAndCellPans(except: gr)
                    LiquidGlassSessionDragBridge.shared.promoteLiftToDrag(fingerPoint: pt)

                case .dragging:
                    LiquidGlassSessionDragBridge.shared.updateDrag(fingerPoint: pt)

                case .menuPresented:
                    let menuFrame = LiquidGlassPopoverMenu.activeMenuFrameInWindow
                    if let payload = dragPayload,
                       LiquidGlassSessionDragMath.shouldRoutePresentedLongPressToDrag(
                           from: pressStartInWindow,
                           to: pt,
                           menuFrame: menuFrame
                       ),
                       let snapshot = lastSnapshot,
                       !lastPreviewRect.isEmpty {
                        phase = .dragging
                        cancelScrollAndCellPans(except: gr)
                        let livePreviewFrame = LiquidGlassPopoverMenu.dismissForDrag() ?? lastPreviewRect
                        LiquidGlassSessionDragBridge.shared.beginDrag(
                            payload: payload,
                            snapshot: snapshot,
                            initialPreviewFrame: livePreviewFrame,
                            sourceOriginRect: lastPreviewRect,
                            previewCornerRadius: previewCornerRadius,
                            fingerPoint: pt,
                            window: win,
                            scrollView: enclosingScrollView(from: probeView),
                            sourceView: attachedHostView
                        )
                    } else {
                        LiquidGlassPopoverMenu.updateContinuousLongPressGlide(windowPoint: pt)
                    }

                case .idle:
                    break
                }

            case .ended:
                menuHoldWork?.cancel()
                menuHoldWork = nil
                switch phase {
                case .liftedPendingDecision:
                    phase = .idle
                    LiquidGlassSessionDragBridge.shared.cancelLiftPreview()
                case .dragging:
                    phase = .idle
                    LiquidGlassSessionDragBridge.shared.endDrag(commit: true)
                case .menuPresented:
                    phase = .idle
                    if let win = lastWindow ?? probeView?.window {
                        LiquidGlassPopoverMenu.finishContinuousLongPressGlide(windowPoint: gr.location(in: win))
                    }
                case .idle:
                    phase = .idle
                }
                lastSnapshot = nil
                lastWindow = nil

            case .cancelled, .failed:
                menuHoldWork?.cancel()
                menuHoldWork = nil
                if phase == .liftedPendingDecision {
                    LiquidGlassSessionDragBridge.shared.cancelLiftPreview()
                } else if phase == .dragging {
                    LiquidGlassSessionDragBridge.shared.endDrag(commit: false)
                }
                phase = .idle
                lastSnapshot = nil
                lastWindow = nil

            default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if dragPayload != nil, LiquidGlassSessionDragBridge.shared.isDragging {
                return false
            }
            guard let probe = probeView, !probe.isHidden, probe.window != nil else { return false }
            if dragPayload != nil {
                if let host = attachedHostView, (host.isHidden || host.alpha < 0.01) {
                    return false
                }
                if let touched = touch.view {
                    if touched is UIButton || touched.superview is UIButton { return false }
                    if let host = attachedHostView, !touched.isDescendant(of: host) {
                        return false
                    }
                }
            }
            let pt = touch.location(in: probe)
            return probe.bounds.contains(pt)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            var current = probeView?.superview
            while let v = current {
                if let scrollView = v as? UIScrollView,
                   scrollView.isDragging || scrollView.isDecelerating {
                    return false
                }
                current = v.superview
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if isTrackingActivePress { return false }
            return true
        }
    }

    final class ProbeView: UIView {
        var onAttach: ((UIView) -> Void)?
        var onDetach: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { onAttach?(self) } else { onDetach?() }
        }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            if window != nil && superview != nil { onAttach?(self) }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            previewInsets: previewInsets,
            previewCornerRadius: previewCornerRadius,
            dragPayload: dragPayload,
            onLongPress: onLongPress
        )
    }

    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.onAttach = { [weak coordinator = context.coordinator] probe in
            coordinator?.attach(to: probe)
        }
        v.onDetach = { [weak coordinator = context.coordinator] in
            coordinator?.detach()
        }
        return v
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        guard !context.coordinator.isTrackingActivePress else { return }
        context.coordinator.previewInsets = previewInsets
        context.coordinator.previewCornerRadius = previewCornerRadius
        context.coordinator.dragPayload = dragPayload
        context.coordinator.onLongPress = onLongPress
        if uiView.window != nil {
            context.coordinator.attach(to: uiView)
        }
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: Coordinator) {
        coordinator.detach()
    }
}

struct LiquidGlassLongPressMenuModifier: ViewModifier {
    var previewInsets: EdgeInsets = EdgeInsets()
    var previewCornerRadius: CGFloat = 16
    var dragPayload: LiquidGlassLongPressDragPayload? = nil
    let buildSections: () -> [LiquidGlassMenuSection]

    func body(content: Content) -> some View {
        let uiInsets = UIEdgeInsets(
            top: previewInsets.top,
            left: previewInsets.leading,
            bottom: previewInsets.bottom,
            right: previewInsets.trailing
        )
        content
            .background(
                LiquidGlassLongPressBridge(
                    previewInsets: uiInsets,
                    previewCornerRadius: previewCornerRadius,
                    dragPayload: dragPayload
                ) { anchorRect, snapshot, win, sourceView in
                    let sections = buildSections()
                    guard !sections.isEmpty else {
                        sourceView?.alpha = 1.0
                        return
                    }
                    LiquidGlassPopoverMenu.present(
                        sections: sections,
                        anchorRect: anchorRect,
                        sourceWindow: win,
                        previewSnapshot: snapshot,
                        previewCornerRadius: previewCornerRadius,
                        hiddenSourceView: sourceView,
                        hapticStyle: .medium
                    )
                }
                .allowsHitTesting(false)
            )
    }
}

// MARK: - Tap-Triggered Anchored Liquid Glass Menu Button

/// Lightweight reference box capturing a SwiftUI view's backing `UIView` so
/// `LiquidGlassPopoverMenu` can align to a container (e.g. the composer card)
/// and track it live across keyboard animations without re-rendering SwiftUI.
final class LiquidGlassAnchorProbe {
    weak var view: UIView?

    @MainActor
    func windowInfo() -> (rect: CGRect?, view: UIView?, window: UIWindow?) {
        guard let v = view, let window = v.window else { return (nil, nil, nil) }
        let r = v.convert(v.bounds, to: window)
        return (r.isEmpty ? nil : r, v, window)
    }
}

struct LiquidGlassAnchorProbeView: UIViewRepresentable {
    let probe: LiquidGlassAnchorProbe

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        probe.view = v
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        probe.view = uiView
    }
}

struct LiquidGlassAnchorMenuButton<Label: View>: View {
    var preferAboveAnchor: Bool = false
    var verticalAnchorOffset: CGFloat = 0
    var horizontalAnchor: NagramContextMenuPlacement.HorizontalAnchor = .auto
    var anchorProbe: LiquidGlassAnchorProbe? = nil
    let buildSections: () -> [LiquidGlassMenuSection]
    @ViewBuilder let label: () -> Label
    @State private var selfProbe = LiquidGlassAnchorProbe()

    var body: some View {
        Button {
            let sections = buildSections()
            guard !sections.isEmpty else { return }
            let external = anchorProbe?.windowInfo()
            let fallback = selfProbe.windowInfo()
            let baseRect = external?.rect ?? fallback.rect
            let liveView = external?.view ?? fallback.view
            let targetWindow = external?.window ?? fallback.window
            let adjusted = baseRect.map { r in
                r.offsetBy(dx: 0, dy: verticalAnchorOffset)
            }
            LiquidGlassPopoverMenu.present(
                sections: sections,
                anchorRect: adjusted,
                anchorView: liveView,
                verticalAnchorOffset: verticalAnchorOffset,
                horizontalAnchor: horizontalAnchor,
                preferAboveAnchor: preferAboveAnchor,
                sourceWindow: targetWindow,
                hapticStyle: .light
            )
        } label: {
            label()
                .background(
                    LiquidGlassAnchorProbeView(probe: selfProbe)
                        .allowsHitTesting(false)
                )
        }
    }
}

/// Build the glass menu at tap time, without depending on UIKit materializing
/// SwiftUI Menu's deferred children on its first presentation.
struct DirectGlassToolbarMenu<Items: View, Label: View>: View {
    var horizontalAnchor: NagramContextMenuPlacement.HorizontalAnchor = .trailing
    var preferAboveAnchor = false
    let buildSections: () -> [LiquidGlassMenuSection]
    @ViewBuilder let content: () -> Items
    @ViewBuilder let label: () -> Label
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var enabled = true

    var body: some View {
        if #available(iOS 26.0, *) {
            Menu(content: content, label: label)
        } else if enabled {
            LiquidGlassAnchorMenuButton(preferAboveAnchor: preferAboveAnchor, horizontalAnchor: horizontalAnchor, buildSections: buildSections, label: label)
        } else {
            Menu(content: content, label: label)
        }
    }
}

// MARK: - Global System UIMenu Interceptor (SwiftUI Picker & UIControl Menus, iOS 16–25)

/// Intercepts primary-action system `UIMenu` presentations (SwiftUI `Picker(.menu)`
/// with `⌃⌄` chevrons, `UIButton` / `_UIButtonBarButton` menus, and native `Menu`
/// controls) on iOS 16–25 when Liquid Glass is enabled, routing them into
/// `LiquidGlassPopoverMenu` (Nagram glass overlay) while executing the exact
/// original `UIMenuLeaf` (`UIAction` / `UICommand`) via public
/// `performWithSender(_:target:)`. Gracefully falls back to native UIKit if any
/// menu contains deferred elements, custom preview providers, or date pickers.
@MainActor
enum NagramSystemMenuInterceptor {
    private static var didInstall = false
    private static var isIntercepting = false

    nonisolated(unsafe) private static var capturedConfigKey: UInt8 = 0

    @MainActor
    private final class CapturedConfigBox: NSObject {
        let hasPreviewProvider: Bool
        let actionProvider: UIContextMenuActionProvider?

        init(hasPreviewProvider: Bool, actionProvider: UIContextMenuActionProvider?) {
            self.hasPreviewProvider = hasPreviewProvider
            self.actionProvider = actionProvider
        }
    }

    static func installIfNeeded() {
        if #available(iOS 26.0, *) { return }
        guard !didInstall else { return }
        didInstall = true

        // 1. Capture actionProvider & previewProvider on UIContextMenuConfiguration creation.
        let configOrigSel = NSSelectorFromString("configurationWithIdentifier:previewProvider:actionProvider:")
        let configSwizSel = #selector(
            UIContextMenuConfiguration.nagramMenu_configuration(identifier:previewProvider:actionProvider:)
        )
        if let orig = class_getClassMethod(UIContextMenuConfiguration.self, configOrigSel),
           let swiz = class_getClassMethod(UIContextMenuConfiguration.self, configSwizSel) {
            method_exchangeImplementations(orig, swiz)
        }

        // 2. Intercept primary-action context menu configurations on UIControl and UIButton.
        let menuOrigSel = #selector(UIControl.contextMenuInteraction(_:configurationForMenuAtLocation:))
        let controlMethod = class_getInstanceMethod(UIControl.self, menuOrigSel)
        let buttonMethod = class_getInstanceMethod(UIButton.self, menuOrigSel)
        let buttonOverridesControl = (controlMethod != nil && buttonMethod != nil && controlMethod != buttonMethod)

        if let orig = controlMethod,
           let swiz = class_getInstanceMethod(
               UIControl.self,
               #selector(UIControl.nagramMenu_controlContextMenuInteraction(_:configurationForMenuAtLocation:))
           ) {
            method_exchangeImplementations(orig, swiz)
        }

        if buttonOverridesControl,
           let orig = class_getInstanceMethod(UIButton.self, menuOrigSel),
           let swiz = class_getInstanceMethod(
               UIButton.self,
               #selector(UIButton.nagramMenu_buttonContextMenuInteraction(_:configurationForMenuAtLocation:))
           ) {
            method_exchangeImplementations(orig, swiz)
        }
    }

    static func recordConfiguration(
        _ config: UIContextMenuConfiguration,
        hasPreviewProvider: Bool,
        actionProvider: UIContextMenuActionProvider?
    ) {
        let box = CapturedConfigBox(
            hasPreviewProvider: hasPreviewProvider,
            actionProvider: actionProvider
        )
        objc_setAssociatedObject(
            config,
            &capturedConfigKey,
            box,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
    }

    static func handleControlMenuRequest(
        control: UIControl,
        originalCall: () -> UIContextMenuConfiguration?
    ) -> UIContextMenuConfiguration? {
        if #available(iOS 26.0, *) { return originalCall() }
        guard LiquidGlassLegacySettings.isEnabledNow else { return originalCall() }
        guard !isIntercepting else { return originalCall() }
        guard control.showsMenuAsPrimaryAction, control.isEnabled else { return originalCall() }
        guard !isInsideDatePicker(control) else { return originalCall() }
        guard let window = control.window else { return originalCall() }

        isIntercepting = true
        defer { isIntercepting = false }

        guard let config = originalCall() else { return nil }

        let resolvedMenu: UIMenu?
        if let box = objc_getAssociatedObject(config, &capturedConfigKey) as? CapturedConfigBox {
            if box.hasPreviewProvider {
                return config
            }
            resolvedMenu = box.actionProvider?([]) ?? (control as? UIButton)?.menu
        } else {
            resolvedMenu = (control as? UIButton)?.menu
        }

        guard let menu = resolvedMenu,
              let sections = convertMenuToSections(menu, sender: control),
              !sections.isEmpty else {
            return config
        }

        let anchorRect = control.convert(control.bounds, to: window)
        LiquidGlassPopoverMenu.present(
            sections: sections,
            anchorRect: anchorRect,
            anchorView: control,
            horizontalAnchor: .auto,
            preferAboveAnchor: false,
            sourceWindow: window,
            hapticStyle: .light
        )
        return nil
    }

    private static func isInsideDatePicker(_ view: UIView) -> Bool {
        var cursor: UIView? = view
        var depth = 0
        while let current = cursor, depth < 8 {
            if current is UIDatePicker {
                return true
            }
            let name = NSStringFromClass(type(of: current))
            if name.contains("DatePicker") || name.contains("ColorWell") {
                return true
            }
            cursor = current.superview
            depth += 1
        }
        return false
    }

    private static func convertMenuToSections(
        _ menu: UIMenu,
        sender: UIControl
    ) -> [LiquidGlassMenuSection]? {
        var sections: [LiquidGlassMenuSection] = []
        var pendingItems: [LiquidGlassMenuItem] = []

        func flushPending(header: String? = nil) {
            if !pendingItems.isEmpty {
                sections.append(LiquidGlassMenuSection(headerTitle: header, items: pendingItems))
                pendingItems.removeAll()
            }
        }

        for child in menu.children {
            if child is UIDeferredMenuElement {
                return nil
            }
            if let submenu = child as? UIMenu {
                if submenu.options.contains(.displayInline) {
                    flushPending()
                    guard let subItems = convertElementsToItems(submenu.children, sender: sender) else {
                        return nil
                    }
                    if !subItems.isEmpty {
                        let header = submenu.title.isEmpty ? nil : submenu.title
                        sections.append(LiquidGlassMenuSection(headerTitle: header, items: subItems))
                    }
                } else {
                    guard let subItems = convertElementsToItems(submenu.children, sender: sender) else {
                        return nil
                    }
                    if !subItems.isEmpty {
                        pendingItems.append(LiquidGlassMenuItem(
                            title: submenu.title,
                            uiImage: submenu.image,
                            isDestructive: submenu.options.contains(.destructive),
                            children: subItems
                        ))
                    }
                }
            } else if let leaf = child as? UIMenuLeaf {
                if leaf.attributes.contains(.hidden) { continue }
                pendingItems.append(makeItem(from: leaf, sender: sender))
            }
        }

        let rootHeader = (sections.isEmpty && !menu.title.isEmpty) ? menu.title : nil
        flushPending(header: rootHeader)
        return sections
    }

    private static func convertElementsToItems(
        _ elements: [UIMenuElement],
        sender: UIControl
    ) -> [LiquidGlassMenuItem]? {
        var result: [LiquidGlassMenuItem] = []
        for element in elements {
            if element is UIDeferredMenuElement {
                return nil
            }
            if let submenu = element as? UIMenu {
                guard let nested = convertElementsToItems(submenu.children, sender: sender) else {
                    return nil
                }
                if submenu.options.contains(.displayInline) {
                    result.append(contentsOf: nested)
                } else if !nested.isEmpty {
                    result.append(LiquidGlassMenuItem(
                        title: submenu.title,
                        uiImage: submenu.image,
                        isDestructive: submenu.options.contains(.destructive),
                        children: nested
                    ))
                }
            } else if let leaf = element as? UIMenuLeaf {
                if leaf.attributes.contains(.hidden) { continue }
                result.append(makeItem(from: leaf, sender: sender))
            }
        }
        return result
    }

    private static func makeItem(from leaf: UIMenuLeaf, sender: UIControl) -> LiquidGlassMenuItem {
        let subtitle: String?
        if let disc = leaf.discoverabilityTitle, !disc.isEmpty, disc != leaf.title {
            subtitle = disc
        } else {
            subtitle = nil
        }
        return LiquidGlassMenuItem(
            title: leaf.title,
            subtitle: subtitle,
            uiImage: leaf.image,
            isDestructive: leaf.attributes.contains(.destructive),
            isSelected: leaf.state == .on,
            isDisabled: leaf.attributes.contains(.disabled),
            action: { [sender] in
                leaf.performWithSender(sender, target: nil)
            }
        )
    }
}

private extension UIContextMenuConfiguration {
    @objc class func nagramMenu_configuration(
        identifier: NSCopying?,
        previewProvider: UIContextMenuContentPreviewProvider?,
        actionProvider: UIContextMenuActionProvider?
    ) -> UIContextMenuConfiguration {
        let config = self.nagramMenu_configuration(
            identifier: identifier,
            previewProvider: previewProvider,
            actionProvider: actionProvider
        )
        NagramSystemMenuInterceptor.recordConfiguration(
            config,
            hasPreviewProvider: previewProvider != nil,
            actionProvider: actionProvider
        )
        return config
    }
}

private extension UIControl {
    @objc func nagramMenu_controlContextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        NagramSystemMenuInterceptor.handleControlMenuRequest(control: self) {
            self.nagramMenu_controlContextMenuInteraction(interaction, configurationForMenuAtLocation: location)
        }
    }
}

private extension UIButton {
    @objc func nagramMenu_buttonContextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        NagramSystemMenuInterceptor.handleControlMenuRequest(control: self) {
            self.nagramMenu_buttonContextMenuInteraction(interaction, configurationForMenuAtLocation: location)
        }
    }
}

// MARK: - Global Liquid Glass ActionSheet Interceptor (`.confirmationDialog` & `.actionSheet`, iOS 16–25)

/// Replaces opaque UIKit `.actionSheet` / SwiftUI `.confirmationDialog` chrome
/// on iOS 16–25 (when Liquid Glass is enabled) with a Nagram-inspired Liquid
/// Glass bottom action sheet (`26pt` continuous glass cards, `54pt` rows,
/// separated glass Cancel pill, smooth spring entrance) while keeping the real
/// `UIAlertController` lifecycle intact so SwiftUI `isPresented` bindings and
/// `AlwaysOnController` alert detection continue working identically.
@MainActor
enum NagramGlassActionSheetInterceptor {
    private static var didInstall = false

    nonisolated(unsafe) private static var capturedActionKey: UInt8 = 0
    nonisolated(unsafe) private static var hostViewKey: UInt8 = 0

    @MainActor
    private final class CapturedActionBox: NSObject {
        let handler: ((UIAlertAction) -> Void)?
        init(handler: ((UIAlertAction) -> Void)?) {
            self.handler = handler
        }
    }

    static func installIfNeeded() {
        if #available(iOS 26.0, *) { return }
        guard !didInstall else { return }
        didInstall = true

        // 1. Capture UIAlertAction handlers cleanly at construction time (zero private KVC).
        let actionOrigSel = NSSelectorFromString("actionWithTitle:style:handler:")
        let actionSwizSel = #selector(UIAlertAction.nagramActionSheet_action(title:style:handler:))
        if let orig = class_getClassMethod(UIAlertAction.self, actionOrigSel),
           let swiz = class_getClassMethod(UIAlertAction.self, actionSwizSel) {
            method_exchangeImplementations(orig, swiz)
        }

        // 2. Suppress native 1-frame slide-up flash for styled action sheets.
        if let orig = class_getInstanceMethod(
            UIViewController.self,
            #selector(UIViewController.present(_:animated:completion:))
        ),
           let swiz = class_getInstanceMethod(
               UIViewController.self,
               #selector(UIViewController.nagramActionSheet_present(_:animated:completion:))
           ) {
            method_exchangeImplementations(orig, swiz)
        }

        // 3. Mount Nagram glass sheet overlay inside UIAlertController's presentation container.
        // Use class_addMethod + class_replaceMethod so inherited UIViewController methods are never swapped globally.
        swizzleSubclassInstanceMethod(
            on: UIAlertController.self,
            original: #selector(UIViewController.viewWillAppear(_:)),
            swizzled: #selector(UIAlertController.nagramActionSheet_viewWillAppear(_:))
        )
        swizzleSubclassInstanceMethod(
            on: UIAlertController.self,
            original: #selector(UIViewController.viewDidLayoutSubviews),
            swizzled: #selector(UIAlertController.nagramActionSheet_viewDidLayoutSubviews)
        )
    }

    private static func swizzleSubclassInstanceMethod(
        on cls: AnyClass,
        original: Selector,
        swizzled: Selector
    ) {
        guard let origMethod = class_getInstanceMethod(cls, original),
              let swizMethod = class_getInstanceMethod(cls, swizzled) else {
            return
        }
        let didAdd = class_addMethod(
            cls,
            original,
            method_getImplementation(swizMethod),
            method_getTypeEncoding(swizMethod)
        )
        if didAdd {
            class_replaceMethod(
                cls,
                swizzled,
                method_getImplementation(origMethod),
                method_getTypeEncoding(origMethod)
            )
        } else {
            method_exchangeImplementations(origMethod, swizMethod)
        }
    }

    static func recordAction(_ action: UIAlertAction, handler: ((UIAlertAction) -> Void)?) {
        objc_setAssociatedObject(
            action,
            &capturedActionKey,
            CapturedActionBox(handler: handler),
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
    }

    static func capturedHandler(for action: UIAlertAction) -> ((UIAlertAction) -> Void)? {
        (objc_getAssociatedObject(action, &capturedActionKey) as? CapturedActionBox)?.handler
    }

    static func shouldStyle(_ alert: UIAlertController) -> Bool {
        if #available(iOS 26.0, *) { return false }
        guard LiquidGlassLegacySettings.isEnabledNow else { return false }
        guard alert.preferredStyle == .actionSheet || alert.preferredStyle == .alert else { return false }
        if alert.preferredStyle == .actionSheet {
            guard (alert.textFields ?? []).isEmpty else { return false }
        }
        guard !alert.actions.isEmpty else { return false }
        // Safety gate: only take over if every action was captured through our factory hook.
        return alert.actions.allSatisfy {
            objc_getAssociatedObject($0, &capturedActionKey) is CapturedActionBox
        }
    }

    static func attachOrUpdateHost(for alert: UIAlertController) {
        guard shouldStyle(alert) else { return }
        alert.view.alpha = 0.0
        alert.view.isUserInteractionEnabled = false

        guard let containerView = alert.presentationController?.containerView else { return }

        let host: UIView & NagramGlassAlertPresentable
        if let existing = objc_getAssociatedObject(alert, &hostViewKey) as? (UIView & NagramGlassAlertPresentable) {
            host = existing
        } else {
            let created: UIView & NagramGlassAlertPresentable = (alert.preferredStyle == .alert)
                ? NagramGlassAlertHostView(alertController: alert)
                : NagramGlassActionSheetHostView(alertController: alert)
            objc_setAssociatedObject(alert, &hostViewKey, created, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            host = created
        }

        // Hide UIKit's stock dimming view so only our animated backdrop renders.
        for subview in containerView.subviews where subview !== host && subview !== alert.view {
            if subview.alpha > 0.01 {
                subview.alpha = 0.0
            }
            subview.isUserInteractionEnabled = false
        }

        if host.superview !== containerView {
            host.frame = containerView.bounds
            host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            containerView.addSubview(host)
            host.presentAnimated()
        } else {
            if host.frame != containerView.bounds {
                host.frame = containerView.bounds
            }
            if containerView.subviews.last !== host {
                containerView.bringSubviewToFront(host)
            }
        }
    }
}

@MainActor
private protocol NagramGlassAlertPresentable: AnyObject {
    func presentAnimated()
}

@MainActor
private final class NagramGlassActionSheetHostView: UIView, NagramGlassAlertPresentable {
    private weak var alertController: UIAlertController?
    private let backdropButton = UIButton(type: .custom)
    private let stackContainer = UIView()
    private let primaryContainer = UIView()
    private let primaryCard = NagramGlassUIView()
    private let primaryClipView = UIView()
    private let primaryScrollView = UIScrollView()
    private let primaryContentView = UIView()
    private var cancelContainer: UIView?
    private var cancelCard: NagramGlassUIView?
    private var cancelClipView: UIView?
    private var cancelButton: ActionSheetRowButton?
    private var cancelAction: UIAlertAction?
    private var primaryActions: [UIAlertAction] = []
    private var headerTitle: String?
    private var headerMessage: String?
    private var didPresent = false
    private var didDismiss = false

    private let cardRadius: CGFloat = 20.0
    private let rowHeight: CGFloat = 54.0
    private let cardGap: CGFloat = 8.0

    init(alertController: UIAlertController) {
        self.alertController = alertController
        super.init(frame: .zero)
        backgroundColor = .clear

        let title = alertController.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let message = alertController.message?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.headerTitle = (title?.isEmpty == false) ? title : nil
        self.headerMessage = (message?.isEmpty == false) ? message : nil

        let allActions = alertController.actions
        if let lastCancelIdx = allActions.lastIndex(where: { $0.style == .cancel }),
           allActions.count > 1 {
            self.cancelAction = allActions[lastCancelIdx]
            self.primaryActions = allActions.enumerated().compactMap { $0.offset == lastCancelIdx ? nil : $0.element }
        } else {
            self.cancelAction = nil
            self.primaryActions = allActions
        }

        setupViews()
        syncColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupViews() {
        backdropButton.backgroundColor = .clear
        backdropButton.alpha = 0.0
        backdropButton.addTarget(self, action: #selector(handleBackdropTap), for: .touchUpInside)
        backdropButton.accessibilityLabel = NSLocalizedString("Cancel", comment: "")
        addSubview(backdropButton)

        stackContainer.backgroundColor = .clear
        stackContainer.alpha = 0.0
        addSubview(stackContainer)

        primaryContainer.backgroundColor = .clear
        primaryContainer.clipsToBounds = false
        stackContainer.addSubview(primaryContainer)

        primaryCard.cornerMode = .fixed(cardRadius)
        primaryCard.isClearStyle = false
        primaryCard.showsShadow = true
        primaryCard.isUserInteractionEnabled = false
        primaryContainer.addSubview(primaryCard)

        primaryClipView.backgroundColor = .clear
        primaryClipView.clipsToBounds = true
        primaryClipView.layer.cornerRadius = cardRadius
        primaryClipView.layer.cornerCurve = .continuous
        primaryContainer.addSubview(primaryClipView)

        primaryScrollView.showsVerticalScrollIndicator = true
        primaryScrollView.showsHorizontalScrollIndicator = false
        primaryScrollView.alwaysBounceVertical = false
        primaryScrollView.backgroundColor = .clear
        primaryClipView.addSubview(primaryScrollView)
        primaryScrollView.addSubview(primaryContentView)

        if let cancel = cancelAction {
            let container = UIView()
            container.backgroundColor = .clear
            container.clipsToBounds = false

            let card = NagramGlassUIView()
            card.cornerMode = .fixed(cardRadius)
            card.isClearStyle = false
            card.showsShadow = true
            card.isUserInteractionEnabled = false
            container.addSubview(card)

            let clip = UIView()
            clip.backgroundColor = .clear
            clip.clipsToBounds = true
            clip.layer.cornerRadius = cardRadius
            clip.layer.cornerCurve = .continuous
            container.addSubview(clip)

            let btn = ActionSheetRowButton(
                title: cancel.title ?? NSLocalizedString("Cancel", comment: ""),
                isDestructive: false,
                isCancel: true,
                isEnabled: cancel.isEnabled
            ) { [weak self] in
                self?.dismissAndInvoke(cancel)
            }
            clip.addSubview(btn)
            stackContainer.addSubview(container)

            self.cancelContainer = container
            self.cancelCard = card
            self.cancelClipView = clip
            self.cancelButton = btn
        }

        rebuildPrimaryRows()
    }

    private func rebuildPrimaryRows() {
        for sub in primaryContentView.subviews {
            sub.removeFromSuperview()
        }
        // Rows are laid out dynamically in `layoutSubviews` to respect current sheet width.
        if headerTitle != nil || headerMessage != nil {
            let header = UIView()
            header.tag = 1001
            if let t = headerTitle {
                let lbl = UILabel()
                lbl.tag = 1002
                lbl.text = t
                lbl.font = .systemFont(ofSize: 13.0, weight: .semibold)
                lbl.textAlignment = .center
                lbl.numberOfLines = 0
                header.addSubview(lbl)
            }
            if let m = headerMessage {
                let lbl = UILabel()
                lbl.tag = 1003
                lbl.text = m
                lbl.font = .systemFont(ofSize: 13.0, weight: .regular)
                lbl.textAlignment = .center
                lbl.numberOfLines = 0
                header.addSubview(lbl)
            }
            let sep = UIView()
            sep.tag = 1004
            header.addSubview(sep)
            primaryContentView.addSubview(header)
        }

        for (index, action) in primaryActions.enumerated() {
            let btn = ActionSheetRowButton(
                title: action.title ?? "",
                isDestructive: action.style == .destructive,
                isCancel: action.style == .cancel,
                isEnabled: action.isEnabled
            ) { [weak self] in
                self?.dismissAndInvoke(action)
            }
            btn.tag = 2000 + index
            primaryContentView.addSubview(btn)

            if index < primaryActions.count - 1 {
                let sep = UIView()
                sep.tag = 3000 + index
                primaryContentView.addSubview(sep)
            }
        }
    }

    private func syncColors() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        backdropButton.backgroundColor = UIColor.black.withAlphaComponent(isDark ? 0.42 : 0.28)
        let secondaryColor = NagramOpticsThemeBridge.secondaryTextColor().resolvedColor(with: traitCollection)
        let sepColor = isDark
            ? UIColor.white.withAlphaComponent(0.11)
            : UIColor.black.withAlphaComponent(0.08)

        if let header = primaryContentView.viewWithTag(1001) {
            (header.viewWithTag(1002) as? UILabel)?.textColor = secondaryColor
            (header.viewWithTag(1003) as? UILabel)?.textColor = secondaryColor
            header.viewWithTag(1004)?.backgroundColor = sepColor
        }
        for sub in primaryContentView.subviews {
            if sub.tag >= 3000 {
                sub.backgroundColor = sepColor
            } else if let btn = sub as? ActionSheetRowButton {
                btn.syncColors(traitCollection: traitCollection)
            }
        }
        cancelButton?.syncColors(traitCollection: traitCollection)
        primaryCard.applyColors()
        cancelCard?.applyColors()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window {
            let usesWallpaper = NagramOpticsThemeBridge.isChatWallpaperVisibleInWindow(window)
            primaryCard.usesWallpaperTint = usesWallpaper
            cancelCard?.usesWallpaperTint = usesWallpaper
            syncColors()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            syncColors()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backdropButton.frame = bounds

        let sideMargin: CGFloat = 12.0
        let sheetWidth = min(max(260.0, bounds.width - sideMargin * 2.0), 414.0)
        let safeBottom = max(safeAreaInsets.bottom, 12.0)
        let safeTop = max(safeAreaInsets.top + 16.0, 48.0)
        let hairline = 1.0 / max(UIScreen.main.scale, 2.0)

        var y: CGFloat = 0.0
        if let header = primaryContentView.viewWithTag(1001) {
            let textPadX: CGFloat = 18.0
            let textW = sheetWidth - textPadX * 2.0
            var hy: CGFloat = 14.0
            if let tLbl = header.viewWithTag(1002) as? UILabel {
                let sz = tLbl.sizeThatFits(CGSize(width: textW, height: 180.0))
                tLbl.frame = CGRect(x: textPadX, y: hy, width: textW, height: ceil(sz.height))
                hy = tLbl.frame.maxY + (headerMessage != nil ? 4.0 : 0.0)
            }
            if let mLbl = header.viewWithTag(1003) as? UILabel {
                let sz = mLbl.sizeThatFits(CGSize(width: textW, height: 220.0))
                mLbl.frame = CGRect(x: textPadX, y: hy, width: textW, height: ceil(sz.height))
                hy = mLbl.frame.maxY
            }
            hy += 14.0
            if let sep = header.viewWithTag(1004) {
                sep.frame = CGRect(x: 0, y: hy - hairline, width: sheetWidth, height: hairline)
            }
            header.frame = CGRect(x: 0, y: 0, width: sheetWidth, height: hy)
            y = hy
        }

        for index in 0..<primaryActions.count {
            if let btn = primaryContentView.viewWithTag(2000 + index) {
                btn.frame = CGRect(x: 0, y: y, width: sheetWidth, height: rowHeight)
                y += rowHeight
            }
            if let sep = primaryContentView.viewWithTag(3000 + index) {
                sep.frame = CGRect(x: 0, y: y - hairline, width: sheetWidth, height: hairline)
            }
        }

        let totalPrimaryHeight = y
        let cancelHeight: CGFloat = (cancelCard != nil) ? (rowHeight + cardGap) : 0.0
        let maxAvailableHeight = max(140.0, bounds.height - safeTop - safeBottom - 8.0)
        let maxPrimaryHeight = max(rowHeight, maxAvailableHeight - cancelHeight)
        let primaryVisibleHeight = min(totalPrimaryHeight, maxPrimaryHeight)

        let totalStackHeight = primaryVisibleHeight + cancelHeight
        let stackX = floor((bounds.width - sheetWidth) * 0.5)
        let stackY = bounds.height - safeBottom - 8.0 - totalStackHeight

        let savedTransform = stackContainer.transform
        stackContainer.transform = .identity
        stackContainer.frame = CGRect(x: stackX, y: stackY, width: sheetWidth, height: totalStackHeight)
        primaryContainer.frame = CGRect(x: 0, y: 0, width: sheetWidth, height: primaryVisibleHeight)
        primaryCard.frame = primaryContainer.bounds
        primaryClipView.frame = primaryContainer.bounds
        primaryScrollView.frame = primaryClipView.bounds
        primaryContentView.frame = CGRect(x: 0, y: 0, width: sheetWidth, height: totalPrimaryHeight)
        primaryScrollView.contentSize = CGSize(width: sheetWidth, height: totalPrimaryHeight)
        primaryScrollView.isScrollEnabled = totalPrimaryHeight > primaryVisibleHeight + 1.0

        if let cancelContainer {
            cancelContainer.frame = CGRect(x: 0, y: primaryVisibleHeight + cardGap, width: sheetWidth, height: rowHeight)
            cancelCard?.frame = cancelContainer.bounds
            cancelClipView?.frame = cancelContainer.bounds
            cancelButton?.frame = cancelClipView?.bounds ?? cancelContainer.bounds
        }
        stackContainer.transform = savedTransform
    }

    func presentAnimated() {
        guard !didPresent else { return }
        didPresent = true
        layoutIfNeeded()
        backdropButton.alpha = 0.0
        stackContainer.alpha = 0.0
        stackContainer.transform = CGAffineTransform(translationX: 0, y: 38.0).scaledBy(x: 0.96, y: 0.96)
        UIView.animate(
            withDuration: 0.34,
            delay: 0,
            usingSpringWithDamping: 0.86,
            initialSpringVelocity: 0.35,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.backdropButton.alpha = 1.0
            self.stackContainer.alpha = 1.0
            self.stackContainer.transform = .identity
        }
    }

    @objc private func handleBackdropTap() {
        dismissAndInvoke(cancelAction)
    }

    private func dismissAndInvoke(_ action: UIAlertAction?) {
        guard !didDismiss else { return }
        didDismiss = true
        let haptic = UIImpactFeedbackGenerator(style: .light)
        haptic.impactOccurred()

        let capturedHandler = action.flatMap { NagramGlassActionSheetInterceptor.capturedHandler(for: $0) }
        let alert = self.alertController

        UIView.animate(
            withDuration: 0.17,
            delay: 0,
            options: [.curveEaseIn, .beginFromCurrentState]
        ) {
            self.backdropButton.alpha = 0.0
            self.stackContainer.alpha = 0.0
            self.stackContainer.transform = CGAffineTransform(translationX: 0, y: 24.0)
        } completion: { _ in
            self.removeFromSuperview()
            if let alert {
                alert.dismiss(animated: false) {
                    if let action {
                        capturedHandler?(action)
                    }
                }
            } else if let action {
                capturedHandler?(action)
            }
        }
    }

    @MainActor
    private final class ActionSheetRowButton: UIControl {
        private let label = UILabel()
        private let highlightView = UIView()
        private let isDestructive: Bool
        private let isCancel: Bool
        private let onTap: () -> Void

        init(title: String, isDestructive: Bool, isCancel: Bool, isEnabled: Bool, onTap: @escaping () -> Void) {
            self.isDestructive = isDestructive
            self.isCancel = isCancel
            self.onTap = onTap
            super.init(frame: .zero)
            self.isEnabled = isEnabled
            backgroundColor = .clear

            highlightView.isUserInteractionEnabled = false
            highlightView.alpha = 0.0
            addSubview(highlightView)

            label.text = title
            label.font = .systemFont(ofSize: 17.0, weight: isCancel ? .semibold : .regular)
            label.textAlignment = .center
            label.lineBreakMode = .byTruncatingMiddle
            label.isUserInteractionEnabled = false
            addSubview(label)

            accessibilityTraits = isEnabled ? .button : [.button, .notEnabled]
            accessibilityLabel = title
            addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        }

        required init?(coder: NSCoder) { fatalError() }

        override var isHighlighted: Bool {
            didSet {
                UIView.animate(withDuration: isHighlighted ? 0.06 : 0.18) {
                    self.highlightView.alpha = self.isHighlighted ? 1.0 : 0.0
                }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            highlightView.frame = bounds
            label.frame = bounds.insetBy(dx: 18.0, dy: 0)
        }

        func syncColors(traitCollection: UITraitCollection) {
            let isDark = traitCollection.userInterfaceStyle == .dark
            highlightView.backgroundColor = isDark
                ? UIColor.white.withAlphaComponent(0.10)
                : UIColor.black.withAlphaComponent(0.06)
            let baseColor: UIColor
            if isDestructive {
                baseColor = NagramOpticsThemeBridge.dangerColor().resolvedColor(with: traitCollection)
            } else {
                baseColor = NagramOpticsThemeBridge.primaryTextColor().resolvedColor(with: traitCollection)
            }
            label.textColor = isEnabled ? baseColor : baseColor.withAlphaComponent(0.4)
        }

        @objc private func handleTap() {
            guard isEnabled else { return }
            onTap()
        }
    }
}

/// Centered Liquid Glass + wallpaper/theme-harmonized alert host replacing
/// stock iOS 16 `UIAlertController(preferredStyle: .alert)` boxes (both plain
/// confirmation alerts and textField-bearing input alerts such as "New Group",
/// "Rename Group", and JS `prompt`) with a 20pt continuous glass surface,
/// frosted glass input wells, keyboard avoidance, and capsule action pills.
@MainActor
private final class NagramGlassAlertHostView: UIView, NagramGlassAlertPresentable, UITextFieldDelegate {
    private weak var alertController: UIAlertController?
    private let backdropView = UIView()
    private let cardContainer = UIView()
    private let glassCard = NagramGlassUIView()
    private let clipView = UIView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let sourceTextFields: [UITextField]
    private var inputFields: [AlertGlassTextField] = []
    private var actionButtons: [AlertPillButton] = []
    private let actions: [UIAlertAction]
    private var keyboardTopY: CGFloat?
    private nonisolated(unsafe) var keyboardObservers: [NSObjectProtocol] = []
    private var didPresent = false
    private var didDismiss = false

    private let cardRadius: CGFloat = 20.0
    private let fieldHeight: CGFloat = 42.0
    private let fieldSpacing: CGFloat = 8.0
    private let buttonHeight: CGFloat = 44.0
    private let buttonSpacing: CGFloat = 10.0

    init(alertController: UIAlertController) {
        self.alertController = alertController
        self.actions = alertController.actions
        self.sourceTextFields = alertController.textFields ?? []
        super.init(frame: .zero)
        backgroundColor = .clear

        backdropView.backgroundColor = .clear
        backdropView.alpha = 0.0
        addSubview(backdropView)

        cardContainer.backgroundColor = .clear
        cardContainer.clipsToBounds = false
        cardContainer.alpha = 0.0
        addSubview(cardContainer)

        glassCard.cornerMode = .fixed(cardRadius)
        glassCard.isClearStyle = false
        glassCard.showsShadow = true
        glassCard.isUserInteractionEnabled = false
        cardContainer.addSubview(glassCard)

        clipView.backgroundColor = .clear
        clipView.clipsToBounds = true
        clipView.layer.cornerRadius = cardRadius
        clipView.layer.cornerCurve = .continuous
        cardContainer.addSubview(clipView)

        let rawTitle = alertController.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawMessage = alertController.message?.trimmingCharacters(in: .whitespacesAndNewlines)

        if let rawTitle, !rawTitle.isEmpty {
            titleLabel.text = rawTitle
            titleLabel.font = .systemFont(ofSize: 17.0, weight: .semibold)
            titleLabel.textAlignment = .center
            titleLabel.numberOfLines = 0
            clipView.addSubview(titleLabel)
        }
        if let rawMessage, !rawMessage.isEmpty {
            messageLabel.text = rawMessage
            messageLabel.font = .systemFont(ofSize: 14.0, weight: .regular)
            messageLabel.textAlignment = .center
            messageLabel.numberOfLines = 0
            clipView.addSubview(messageLabel)
        }

        for (index, source) in sourceTextFields.enumerated() {
            let field = AlertGlassTextField()
            field.text = source.text
            field.placeholder = source.placeholder
            field.isSecureTextEntry = source.isSecureTextEntry
            field.keyboardType = source.keyboardType
            field.autocapitalizationType = source.autocapitalizationType
            field.autocorrectionType = source.autocorrectionType
            field.spellCheckingType = source.spellCheckingType
            field.smartQuotesType = source.smartQuotesType
            field.smartDashesType = source.smartDashesType
            field.textContentType = source.textContentType
            field.enablesReturnKeyAutomatically = source.enablesReturnKeyAutomatically
            field.clearButtonMode = (source.clearButtonMode == .never) ? .whileEditing : source.clearButtonMode
            if source.returnKeyType != .default {
                field.returnKeyType = source.returnKeyType
            } else {
                field.returnKeyType = (index < sourceTextFields.count - 1) ? .next : .done
            }
            field.tag = index
            field.delegate = self
            field.addTarget(self, action: #selector(handleFieldEditingChanged(_:)), for: .editingChanged)
            field.addTarget(self, action: #selector(handleFieldFocusChanged(_:)), for: [.editingDidBegin, .editingDidEnd])
            clipView.addSubview(field)
            inputFields.append(field)
        }

        for action in actions {
            let btn = AlertPillButton(
                title: action.title ?? "",
                style: action.style,
                isEnabled: action.isEnabled
            ) { [weak self] in
                self?.dismissAndInvoke(action)
            }
            clipView.addSubview(btn)
            actionButtons.append(btn)
        }

        if !inputFields.isEmpty {
            installKeyboardObservers()
        }

        syncColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        for obs in keyboardObservers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    override func willMove(toSuperview newSuperview: UIView?) {
        super.willMove(toSuperview: newSuperview)
        if newSuperview == nil {
            removeKeyboardObservers()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window {
            glassCard.usesWallpaperTint = NagramOpticsThemeBridge.isChatWallpaperVisibleInWindow(window)
            if !inputFields.isEmpty, let top = NagramKeyboardTracker.shared.keyboardTop(in: window) {
                keyboardTopY = convert(CGPoint(x: 0, y: top), from: window).y
            }
            syncColors()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            syncColors()
        }
    }

    private func installKeyboardObservers() {
        guard keyboardObservers.isEmpty else { return }
        let nc = NotificationCenter.default
        let changeObs = nc.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                self?.handleKeyboardNotification(note, hiding: false)
            }
        }
        let hideObs = nc.addObserver(
            forName: UIResponder.keyboardWillHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                self?.handleKeyboardNotification(note, hiding: true)
            }
        }
        keyboardObservers = [changeObs, hideObs]
    }

    private func removeKeyboardObservers() {
        for obs in keyboardObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        keyboardObservers.removeAll()
    }

    private func handleKeyboardNotification(_ note: Notification, hiding: Bool) {
        guard !didDismiss else { return }
        let newTop: CGFloat?
        if hiding {
            newTop = nil
        } else if let endFrame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
            let localFrame = convert(endFrame, from: nil)
            if localFrame.height > 40 && localFrame.minY < bounds.height - 20 && localFrame.minY > 80 {
                newTop = localFrame.minY
            } else {
                newTop = nil
            }
        } else {
            newTop = nil
        }
        guard keyboardTopY != newTop else { return }
        keyboardTopY = newTop
        let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let rawCurve = (note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7
        let options = UIView.AnimationOptions(rawValue: (rawCurve << 16) | UIView.AnimationOptions.beginFromCurrentState.rawValue)
        UIView.animate(withDuration: max(0.16, duration), delay: 0.0, options: options) {
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
    }

    private func syncTextField(at index: Int) {
        guard inputFields.indices.contains(index), sourceTextFields.indices.contains(index) else { return }
        let source = sourceTextFields[index]
        let value = inputFields[index].text ?? ""
        if source.text != value {
            source.text = value
        }
        source.sendActions(for: .editingChanged)
        NotificationCenter.default.post(name: UITextField.textDidChangeNotification, object: source)
    }

    private func syncAllTextFieldsToSource() {
        for idx in inputFields.indices {
            syncTextField(at: idx)
        }
    }

    @objc private func handleFieldEditingChanged(_ sender: UITextField) {
        syncTextField(at: sender.tag)
        for (idx, action) in actions.enumerated() where actionButtons.indices.contains(idx) {
            actionButtons[idx].updateEnabled(action.isEnabled, traitCollection: traitCollection)
        }
    }

    @objc private func handleFieldFocusChanged(_ sender: UITextField) {
        if let field = sender as? AlertGlassTextField {
            field.syncColors(traitCollection: traitCollection)
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        let idx = textField.tag
        if idx + 1 < inputFields.count {
            inputFields[idx + 1].becomeFirstResponder()
            return false
        }
        syncAllTextFieldsToSource()
        let preferred = alertController?.preferredAction
        let confirmAction: UIAlertAction? = {
            if let preferred, preferred.isEnabled, preferred.style != .cancel {
                return preferred
            }
            return actions.first(where: { $0.style != .cancel && $0.isEnabled })
        }()
        if let confirmAction {
            dismissAndInvoke(confirmAction)
        } else {
            textField.resignFirstResponder()
        }
        return false
    }

    private func syncColors() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        backdropView.backgroundColor = UIColor.black.withAlphaComponent(isDark ? 0.46 : 0.28)
        titleLabel.textColor = NagramOpticsThemeBridge.primaryTextColor().resolvedColor(with: traitCollection)
        messageLabel.textColor = NagramOpticsThemeBridge.secondaryTextColor().resolvedColor(with: traitCollection)
        for field in inputFields {
            field.syncColors(traitCollection: traitCollection)
        }
        for btn in actionButtons {
            btn.syncColors(traitCollection: traitCollection)
        }
        glassCard.applyColors()
    }

    private var usesSideBySideButtons: Bool {
        guard actions.count == 2 else { return false }
        return actions.allSatisfy { ($0.title ?? "").count <= 14 }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backdropView.frame = bounds

        let cardWidth = inputFields.isEmpty
            ? min(max(264.0, bounds.width - 64.0), 308.0)
            : min(max(280.0, bounds.width - 48.0), 324.0)
        let textPadX: CGFloat = 20.0
        let textW = cardWidth - textPadX * 2.0
        var y: CGFloat = 20.0

        if titleLabel.superview != nil {
            let sz = titleLabel.sizeThatFits(CGSize(width: textW, height: 160.0))
            titleLabel.frame = CGRect(x: textPadX, y: y, width: textW, height: ceil(sz.height))
            y = titleLabel.frame.maxY + (messageLabel.superview != nil ? 8.0 : 0.0)
        }
        if messageLabel.superview != nil {
            let sz = messageLabel.sizeThatFits(CGSize(width: textW, height: 240.0))
            messageLabel.frame = CGRect(x: textPadX, y: y, width: textW, height: ceil(sz.height))
            y = messageLabel.frame.maxY
        }

        let btnPadX: CGFloat = 16.0
        let btnAreaW = cardWidth - btnPadX * 2.0

        if !inputFields.isEmpty {
            if titleLabel.superview != nil || messageLabel.superview != nil {
                y += 14.0
            }
            for (idx, field) in inputFields.enumerated() {
                field.frame = CGRect(x: btnPadX, y: y, width: btnAreaW, height: fieldHeight)
                y += fieldHeight + (idx < inputFields.count - 1 ? fieldSpacing : 0.0)
            }
            y += 16.0
        } else {
            y += 20.0
        }

        if usesSideBySideButtons {
            let eachW = floor((btnAreaW - buttonSpacing) * 0.5)
            actionButtons[0].frame = CGRect(x: btnPadX, y: y, width: eachW, height: buttonHeight)
            actionButtons[1].frame = CGRect(x: cardWidth - btnPadX - eachW, y: y, width: eachW, height: buttonHeight)
            y += buttonHeight
        } else {
            for (idx, btn) in actionButtons.enumerated() {
                btn.frame = CGRect(x: btnPadX, y: y, width: btnAreaW, height: buttonHeight)
                y += buttonHeight + (idx < actionButtons.count - 1 ? 8.0 : 0.0)
            }
        }

        let cardHeight = y + 16.0
        let cardX = floor((bounds.width - cardWidth) * 0.5)
        let visibleBottom = keyboardTopY ?? bounds.height
        let topSafe = safeAreaInsets.top + 16.0
        let centeredY = floor((visibleBottom - cardHeight) * 0.5)
        let cardY = max(topSafe, min(centeredY, max(topSafe, visibleBottom - cardHeight - 16.0)))

        let savedTransform = cardContainer.transform
        cardContainer.transform = .identity
        cardContainer.frame = CGRect(x: cardX, y: cardY, width: cardWidth, height: cardHeight)
        glassCard.frame = cardContainer.bounds
        clipView.frame = cardContainer.bounds
        cardContainer.transform = savedTransform
    }

    func presentAnimated() {
        guard !didPresent else { return }
        didPresent = true
        layoutIfNeeded()
        backdropView.alpha = 0.0
        cardContainer.alpha = 0.0
        cardContainer.transform = CGAffineTransform(scaleX: 1.08, y: 1.08)
        if !inputFields.isEmpty {
            sourceTextFields.forEach { $0.resignFirstResponder() }
            inputFields.first?.becomeFirstResponder()
            // Re-assert focus on the next runloop tick in case UIAlertController's
            // own viewDidAppear tries to focus its hidden stock UITextField.
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.didDismiss, self.window != nil else { return }
                let hiddenFocused = self.sourceTextFields.contains(where: { $0.isFirstResponder })
                let oursFocused = self.inputFields.contains(where: { $0.isFirstResponder })
                if hiddenFocused || !oursFocused {
                    self.sourceTextFields.forEach { $0.resignFirstResponder() }
                    self.inputFields.first?.becomeFirstResponder()
                }
            }
        }
        UIView.animate(
            withDuration: 0.30,
            delay: 0.0,
            usingSpringWithDamping: 0.84,
            initialSpringVelocity: 0.25,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.backdropView.alpha = 1.0
            self.cardContainer.alpha = 1.0
            self.cardContainer.transform = .identity
        }
    }

    private func dismissAndInvoke(_ action: UIAlertAction) {
        guard !didDismiss else { return }
        didDismiss = true
        syncAllTextFieldsToSource()
        endEditing(true)
        sourceTextFields.forEach { $0.resignFirstResponder() }
        let haptic = UIImpactFeedbackGenerator(style: .light)
        haptic.impactOccurred()

        let capturedHandler = NagramGlassActionSheetInterceptor.capturedHandler(for: action)
        let alert = self.alertController

        UIView.animate(
            withDuration: 0.15,
            delay: 0.0,
            options: [.curveEaseIn, .beginFromCurrentState]
        ) {
            self.backdropView.alpha = 0.0
            self.cardContainer.alpha = 0.0
            self.cardContainer.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        } completion: { _ in
            self.removeFromSuperview()
            if let alert {
                alert.dismiss(animated: false) {
                    capturedHandler?(action)
                }
            } else {
                capturedHandler?(action)
            }
        }
    }

    @MainActor
    private final class AlertGlassTextField: UITextField {
        private let horizontalInset: CGFloat = 12.0

        override init(frame: CGRect) {
            super.init(frame: frame)
            borderStyle = .none
            font = .systemFont(ofSize: 15.5, weight: .regular)
            layer.cornerRadius = 13.0
            layer.cornerCurve = .continuous
            layer.borderWidth = 0.75
            clipsToBounds = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func textRect(forBounds bounds: CGRect) -> CGRect {
            let rightPad: CGFloat = (clearButtonMode != .never) ? 30.0 : horizontalInset
            return bounds.inset(by: UIEdgeInsets(top: 0, left: horizontalInset, bottom: 0, right: rightPad))
        }

        override func editingRect(forBounds bounds: CGRect) -> CGRect {
            textRect(forBounds: bounds)
        }

        override func placeholderRect(forBounds bounds: CGRect) -> CGRect {
            textRect(forBounds: bounds)
        }

        func syncColors(traitCollection: UITraitCollection) {
            let isDark = traitCollection.userInterfaceStyle == .dark
            let ink = NagramOpticsThemeBridge.primaryTextColor().resolvedColor(with: traitCollection)
            let secondary = NagramOpticsThemeBridge.tertiaryTextColor().resolvedColor(with: traitCollection)
            let tint = NagramOpticsThemeBridge.controlTintColor().resolvedColor(with: traitCollection)

            textColor = ink
            tintColor = tint
            backgroundColor = isDark
                ? UIColor.white.withAlphaComponent(0.10)
                : UIColor.black.withAlphaComponent(0.055)
            layer.borderColor = (isFirstResponder
                ? tint.withAlphaComponent(isDark ? 0.65 : 0.55)
                : (isDark ? UIColor.white.withAlphaComponent(0.16) : UIColor.black.withAlphaComponent(0.08))).cgColor
            if let placeholder, !placeholder.isEmpty {
                attributedPlaceholder = NSAttributedString(
                    string: placeholder,
                    attributes: [.foregroundColor: secondary]
                )
            }
        }
    }

    @MainActor
    private final class AlertPillButton: UIControl {
        private let fillView = UIView()
        private let label = UILabel()
        private let style: UIAlertAction.Style
        private let onTap: () -> Void

        init(title: String, style: UIAlertAction.Style, isEnabled: Bool, onTap: @escaping () -> Void) {
            self.style = style
            self.onTap = onTap
            super.init(frame: .zero)
            self.isEnabled = isEnabled
            backgroundColor = .clear
            clipsToBounds = false

            fillView.isUserInteractionEnabled = false
            fillView.clipsToBounds = true
            fillView.layer.cornerCurve = .continuous
            addSubview(fillView)

            label.text = title
            label.font = .systemFont(ofSize: 16.0, weight: .semibold)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.82
            label.lineBreakMode = .byTruncatingTail
            label.isUserInteractionEnabled = false
            addSubview(label)

            accessibilityTraits = isEnabled ? .button : [.button, .notEnabled]
            accessibilityLabel = title
            addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        func updateEnabled(_ enabled: Bool, traitCollection: UITraitCollection) {
            guard isEnabled != enabled else { return }
            isEnabled = enabled
            accessibilityTraits = enabled ? .button : [.button, .notEnabled]
            syncColors(traitCollection: traitCollection)
        }

        override var isHighlighted: Bool {
            didSet {
                UIView.animate(
                    withDuration: isHighlighted ? 0.08 : 0.20,
                    delay: 0.0,
                    options: [.allowUserInteraction, .beginFromCurrentState]
                ) {
                    self.transform = self.isHighlighted
                        ? CGAffineTransform(scaleX: 0.96, y: 0.96)
                        : .identity
                    self.alpha = self.isHighlighted ? 0.80 : 1.0
                }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            fillView.frame = bounds
            fillView.layer.cornerRadius = bounds.height * 0.5
            label.frame = bounds.insetBy(dx: 12.0, dy: 0)
        }

        func syncColors(traitCollection: UITraitCollection) {
            let isDark = traitCollection.userInterfaceStyle == .dark
            switch style {
            case .destructive:
                let danger = NagramOpticsThemeBridge.dangerColor().resolvedColor(with: traitCollection)
                fillView.backgroundColor = danger.withAlphaComponent(isDark ? 0.18 : 0.12)
                label.textColor = isEnabled ? danger : danger.withAlphaComponent(0.4)
            case .cancel:
                let ink = NagramOpticsThemeBridge.primaryTextColor().resolvedColor(with: traitCollection)
                fillView.backgroundColor = isDark
                    ? UIColor.white.withAlphaComponent(0.11)
                    : UIColor.black.withAlphaComponent(0.06)
                label.textColor = isEnabled ? ink : ink.withAlphaComponent(0.4)
            default:
                let tint = NagramOpticsThemeBridge.controlTintColor().resolvedColor(with: traitCollection)
                fillView.backgroundColor = tint.withAlphaComponent(isDark ? 0.18 : 0.12)
                label.textColor = isEnabled ? tint : tint.withAlphaComponent(0.4)
            }
        }

        @objc private func handleTap() {
            guard isEnabled else { return }
            onTap()
        }
    }
}

private extension UIAlertAction {
    @objc class func nagramActionSheet_action(
        title: String?,
        style: UIAlertAction.Style,
        handler: ((UIAlertAction) -> Void)?
    ) -> UIAlertAction {
        let action = self.nagramActionSheet_action(title: title, style: style, handler: handler)
        NagramGlassActionSheetInterceptor.recordAction(action, handler: handler)
        return action
    }
}

private extension UIViewController {
    @objc func nagramActionSheet_present(
        _ viewControllerToPresent: UIViewController,
        animated flag: Bool,
        completion: (() -> Void)?
    ) {
        if let alert = viewControllerToPresent as? UIAlertController,
           NagramGlassActionSheetInterceptor.shouldStyle(alert) {
            alert.view.alpha = 0.0
            alert.view.isUserInteractionEnabled = false
            self.nagramActionSheet_present(viewControllerToPresent, animated: false, completion: completion)
            return
        }
        self.nagramActionSheet_present(viewControllerToPresent, animated: flag, completion: completion)
    }
}

private extension UIAlertController {
    @objc func nagramActionSheet_viewWillAppear(_ animated: Bool) {
        self.nagramActionSheet_viewWillAppear(animated)
        NagramGlassActionSheetInterceptor.attachOrUpdateHost(for: self)
    }

    @objc func nagramActionSheet_viewDidLayoutSubviews() {
        self.nagramActionSheet_viewDidLayoutSubviews()
        NagramGlassActionSheetInterceptor.attachOrUpdateHost(for: self)
    }
}

// MARK: - Pure-Geometry Placement Solver (compiled & verified standalone on Linux + iOS)

// BEGIN NagramContextMenuPlacement
enum NagramContextMenuPlacement {
    enum HorizontalAnchor: Equatable {
        case auto
        case leading
        case trailing
    }

    struct Result: Equatable {
        let previewRect: CGRect
        let menuRect: CGRect
        let alignsTrailing: Bool
        let opensAbove: Bool
    }

    static func solve(
        containerSize: CGSize,
        safeTop: CGFloat,
        safeBottom: CGFloat,
        naturalMenuSize: CGSize,
        anchorRect: CGRect?,
        hasPreview: Bool,
        preferAboveAnchor: Bool,
        cornerLeadsLeading: Bool,
        visibleKeyboardTop: CGFloat?,
        horizontalAnchor: HorizontalAnchor = .auto
    ) -> Result {
        let minTop = max(safeTop + 8, 52)
        let rawBottom = containerSize.height - max(safeBottom + 8, 16)
        let maxBottom: CGFloat
        if let kbTop = visibleKeyboardTop, !hasPreview {
            maxBottom = min(rawBottom, kbTop - 8)
        } else {
            maxBottom = rawBottom
        }
        let availableBand = max(140, maxBottom - minTop)
        let sideMargin: CGFloat = 12
        let gap: CGFloat = 8

        let panelW = min(naturalMenuSize.width, max(120, containerSize.width - sideMargin * 2))

        guard let anchor = anchorRect else {
            let alignsTrailing: Bool
            switch horizontalAnchor {
            case .leading: alignsTrailing = false
            case .trailing: alignsTrailing = true
            case .auto: alignsTrailing = !cornerLeadsLeading
            }
            let x = alignsTrailing ? (containerSize.width - sideMargin - panelW) : sideMargin
            let preferredTop = max(safeTop + 50, minTop)
            let y: CGFloat
            let h: CGFloat
            if maxBottom - preferredTop >= 180 {
                y = preferredTop
                h = min(naturalMenuSize.height, maxBottom - y)
            } else {
                h = min(naturalMenuSize.height, availableBand)
                y = max(minTop, maxBottom - h)
            }
            return Result(
                previewRect: .zero,
                menuRect: CGRect(x: x, y: y, width: panelW, height: h),
                alignsTrailing: alignsTrailing,
                opensAbove: false
            )
        }

        let alignsTrailing: Bool
        switch horizontalAnchor {
        case .leading: alignsTrailing = false
        case .trailing: alignsTrailing = true
        case .auto: alignsTrailing = anchor.midX > containerSize.width * 0.5
        }
        let rawX = alignsTrailing ? (anchor.maxX - panelW) : anchor.minX
        let clampedX = min(max(sideMargin, rawX), max(sideMargin, containerSize.width - sideMargin - panelW))

        if hasPreview {
            // Long-press with lifted preview card: NEVER overlap `previewRect` and `menuRect`.
            var pRect = anchor
            var mHeight = min(naturalMenuSize.height, max(160, availableBand * 0.65))

            if pRect.maxY + gap + mHeight <= maxBottom {
                return Result(
                    previewRect: pRect,
                    menuRect: CGRect(x: clampedX, y: pRect.maxY + gap, width: panelW, height: mHeight),
                    alignsTrailing: alignsTrailing,
                    opensAbove: false
                )
            } else if pRect.minY - gap - mHeight >= minTop {
                return Result(
                    previewRect: pRect,
                    menuRect: CGRect(x: clampedX, y: pRect.minY - gap - mHeight, width: panelW, height: mHeight),
                    alignsTrailing: alignsTrailing,
                    opensAbove: true
                )
            } else {
                // Shift lifted preview UPWARD (just like UIKit ContextMenu & Nagram ContextController)
                // so the menu fits cleanly below it without covering the pressed row.
                if pRect.height + gap + mHeight > availableBand {
                    if availableBand - pRect.height - gap >= 160 {
                        mHeight = availableBand - pRect.height - gap
                    } else {
                        mHeight = min(mHeight, max(160, availableBand * 0.42))
                        pRect.size.height = max(60, availableBand - mHeight - gap)
                    }
                }
                let targetPreviewY = max(minTop, maxBottom - mHeight - gap - pRect.height)
                pRect.origin.y = targetPreviewY
                let menuY = pRect.maxY + gap
                return Result(
                    previewRect: pRect,
                    menuRect: CGRect(x: clampedX, y: menuY, width: panelW, height: mHeight),
                    alignsTrailing: alignsTrailing,
                    opensAbove: false
                )
            }
        } else {
            // Tap-triggered anchored popover (`+` composer menu, browser reader menu, etc.)
            let spaceBelow = maxBottom - (anchor.maxY + gap)
            let spaceAbove = (anchor.minY - gap) - minTop
            let opensAbove: Bool
            if preferAboveAnchor && spaceAbove >= min(naturalMenuSize.height, 120) {
                opensAbove = true
            } else if !preferAboveAnchor && spaceBelow >= min(naturalMenuSize.height, 140) {
                opensAbove = false
            } else {
                opensAbove = spaceAbove >= spaceBelow
            }

            if opensAbove {
                let maxH = max(120, spaceAbove)
                let h = min(naturalMenuSize.height, maxH)
                let y = max(minTop, anchor.minY - gap - h)
                return Result(
                    previewRect: .zero,
                    menuRect: CGRect(x: clampedX, y: y, width: panelW, height: h),
                    alignsTrailing: alignsTrailing,
                    opensAbove: true
                )
            } else {
                let maxH = max(120, min(availableBand, spaceBelow > 120 ? spaceBelow : availableBand))
                let h = min(naturalMenuSize.height, maxH)
                let rawY = anchor.maxY + gap
                let clampedY = min(max(minTop, rawY), max(minTop, maxBottom - h))
                return Result(
                    previewRect: .zero,
                    menuRect: CGRect(x: clampedX, y: clampedY, width: panelW, height: h),
                    alignsTrailing: alignsTrailing,
                    opensAbove: false
                )
            }
        }
    }
}
// END NagramContextMenuPlacement
