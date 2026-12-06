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
            previewCornerRadius: previewCornerRadius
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

    static func dismiss(animated: Bool = false) {
        guard let overlay = activeOverlay else { return }
        activeOverlay = nil
        if animated {
            overlay.animateOut(completion: nil)
        } else {
            overlay.removeFromSuperview()
        }
    }

    private static func resolveActiveWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first
    }
}

// MARK: - Pure UIKit Context Menu Overlay

@MainActor
private final class NagramContextMenuOverlayView: UIView {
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
    private let verticalAnchorOffset: CGFloat
    private let horizontalAnchor: NagramContextMenuPlacement.HorizontalAnchor
    private let preferAboveAnchor: Bool
    private let previewSnapshot: UIImage?
    private let previewCornerRadius: CGFloat

    private var blurScrimView: UIVisualEffectView?
    private let dimScrimView = UIView()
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
        previewCornerRadius: CGFloat
    ) {
        self.alignment = alignment
        self.initialAnchorRect = anchorRect
        self.currentAnchorRect = anchorRect
        self.liveAnchorView = anchorView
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
        let isDark = traitCollection.userInterfaceStyle == .dark
        if previewSnapshot != nil {
            dimScrimView.backgroundColor = UIColor.black.withAlphaComponent(isDark ? 0.24 : 0.08)
        } else {
            dimScrimView.backgroundColor = UIColor.black.withAlphaComponent(isDark ? 0.14 : 0.04)
        }
        dimScrimView.alpha = 0
        let tapScrim = UITapGestureRecognizer(target: self, action: #selector(handleScrimTap))
        dimScrimView.addGestureRecognizer(tapScrim)
        addSubview(dimScrimView)

        // 2. Lifted preview card (for long-press menus)
        if let snapshot = previewSnapshot, let rect = anchorRect {
            let container = UIView(frame: rect)
            container.isUserInteractionEnabled = false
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
            iv.layer.borderWidth = 0.75
            iv.layer.borderColor = (isDark ? UIColor.white.withAlphaComponent(0.20) : UIColor.black.withAlphaComponent(0.10)).cgColor
            container.addSubview(iv)
            addSubview(container)
            previewContainer = container
            previewImageView = iv
        }

        // 3. Glass menu host
        menuShadowHost.backgroundColor = .clear
        glassView.cornerMode = .fixed(22)
        glassView.showsShadow = true
        menuShadowHost.addSubview(glassView)

        pageClipView.clipsToBounds = true
        pageClipView.layer.cornerCurve = .continuous
        pageClipView.layer.cornerRadius = 22
        menuShadowHost.addSubview(pageClipView)
        addSubview(menuShadowHost)

        selectionHaptic.prepare()
        installRootPage(sections: sections, safeInsets: hostWindow.safeAreaInsets)
        installLiveTracking()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func willMove(toSuperview newSuperview: UIView?) {
        super.willMove(toSuperview: newSuperview)
        if newSuperview == nil {
            stopLiveTracking()
        }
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
        keyboardObservers = [kbChange, kbHide]

        if liveAnchorView != nil && previewSnapshot == nil {
            let proxy = DisplayLinkProxy(target: self)
            let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick))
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
        menuShadowHost.transform = CGAffineTransform(scaleX: 0.78, y: 0.78)

        let animator = UIViewPropertyAnimator(duration: 0.28, dampingRatio: 0.82) {
            self.dimScrimView.alpha = 1.0
            self.blurScrimView?.effect = UIBlurEffect(style: .systemUltraThinMaterial)
            self.menuShadowHost.alpha = 1.0
            self.menuShadowHost.transform = .identity
            if let pc = self.previewContainer {
                pc.frame = self.settledPreviewFrame
                pc.transform = CGAffineTransform(scaleX: 1.015, y: 1.015)
            }
        }
        animator.addCompletion { [weak self] _ in
            self?.pageView?.flashScrollIndicatorIfScrollable()
        }
        animator.startAnimation()
    }

    func animateOut(completion: (() -> Void)?) {
        guard !isDismissing else { return }
        isDismissing = true
        isUserInteractionEnabled = false
        stopLiveTracking()

        let animator = UIViewPropertyAnimator(duration: 0.18, curve: .easeOut) {
            self.dimScrimView.alpha = 0.0
            self.blurScrimView?.effect = nil
            self.menuShadowHost.alpha = 0.0
            self.menuShadowHost.transform = CGAffineTransform(scaleX: 0.84, y: 0.84)
            if let pc = self.previewContainer, let orig = self.initialAnchorRect {
                pc.transform = .identity
                pc.frame = orig
                pc.alpha = 0.0
            }
        }
        animator.addCompletion { _ in
            self.removeFromSuperview()
            self.onRemoved?()
            completion?()
        }
        animator.startAnimation()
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
    private struct BuiltRow {
        let view: UIView
        let titleLabel: UILabel
        let leadingIndicator: UIImageView?
    }

    private struct ChildRowEntry {
        let item: LiquidGlassMenuItem
        let view: UIView
        let height: CGFloat
        let dividerAbove: UIView?
    }

    private struct TopRowEntry {
        let item: LiquidGlassMenuItem
        let view: UIView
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
                targets.append(HitTarget(
                    frameInContent: rowRect,
                    isEnabled: !rowItem.isDisabled,
                    isDimmedSibling: isDimmed,
                    onTrigger: { [weak self] in
                        guard let self else { return }
                        if isDimmed {
                            self.toggleSubmenu(for: nil)
                        } else if hasChildren {
                            self.toggleSubmenu(for: isExpanded ? nil : rowItem.id)
                        } else {
                            self.onSelectItem(rowItem)
                        }
                    }
                ))
                y += entry.height

                if let container = entry.childrenContainer {
                    let ch = isExpanded ? entry.childrenTotalHeight : 0
                    container.frame = CGRect(x: 0, y: y, width: width, height: ch)
                    container.alpha = isExpanded ? 1.0 : 0.0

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
                            let rectInContent = CGRect(x: 0, y: y + cy, width: width, height: child.height)
                            targets.append(HitTarget(
                                frameInContent: rectInContent,
                                isEnabled: !childItem.isDisabled,
                                isDimmedSibling: false,
                                onTrigger: { [weak self] in
                                    self?.onSelectItem(childItem)
                                }
                            ))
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
        let row = UIView(frame: CGRect(x: 0, y: 0, width: maxWidth, height: height))
        row.isUserInteractionEnabled = false
        row.alpha = item.isDisabled ? 0.42 : 1.0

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
            let chev = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: chevCfg))
            chev.tintColor = primaryColor
            chev.contentMode = .scaleAspectFit
            chev.frame = CGRect(x: 14, y: (height - 16) * 0.5, width: 16, height: 16)
            row.addSubview(chev)
            leadingIndicator = chev
        } else if item.isSelected {
            let checkCfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            let check = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: checkCfg))
            check.tintColor = primaryColor
            check.contentMode = .scaleAspectFit
            check.frame = CGRect(x: 14, y: (height - 16) * 0.5, width: 16, height: 16)
            row.addSubview(check)
            leadingIndicator = check
        }

        let hasIcon = (item.systemImage != nil)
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
            let iv = UIImageView(image: UIImage(systemName: sym, withConfiguration: iconCfg))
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

// MARK: - Long-Press Liquid Glass Context Menu Helper (iOS 16–25)

private struct LiquidGlassLongPressBridge: UIViewRepresentable {
    let previewInsets: UIEdgeInsets
    let onLongPress: @MainActor (CGRect?, UIImage?, UIWindow?) -> Void

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var previewInsets: UIEdgeInsets
        var onLongPress: @MainActor (CGRect?, UIImage?, UIWindow?) -> Void
        weak var probeView: UIView?
        weak var attachedHostView: UIView?
        var recognizer: UILongPressGestureRecognizer?

        init(previewInsets: UIEdgeInsets, onLongPress: @escaping @MainActor (CGRect?, UIImage?, UIWindow?) -> Void) {
            self.previewInsets = previewInsets
            self.onLongPress = onLongPress
        }

        private func findHostingControllerView(from probe: UIView) -> UIView? {
            var responder: UIResponder? = probe.next
            while let r = responder {
                if let vc = r as? UIViewController, let hostView = vc.view {
                    return hostView
                }
                responder = r.next
            }
            return probe.window
        }

        func attach(to probe: UIView) {
            probeView = probe
            guard let host = findHostingControllerView(from: probe) else { return }
            if attachedHostView === host, recognizer != nil { return }
            detach()

            let gr = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            gr.minimumPressDuration = 0.36
            gr.allowableMovement = 10
            gr.cancelsTouchesInView = false
            gr.delaysTouchesBegan = false
            gr.delaysTouchesEnded = false
            gr.delegate = self
            host.addGestureRecognizer(gr)
            attachedHostView = host
            recognizer = gr
        }

        func detach() {
            if let gr = recognizer, let host = attachedHostView {
                host.removeGestureRecognizer(gr)
            }
            recognizer = nil
            attachedHostView = nil
        }

        private func cancelCompetingGestures(in view: UIView, except active: UIGestureRecognizer) {
            if let recognizers = view.gestureRecognizers {
                for other in recognizers where other !== active {
                    if other is UIPanGestureRecognizer { continue }
                    if other.isEnabled {
                        other.isEnabled = false
                        other.isEnabled = true
                    }
                }
            }
            for sub in view.subviews {
                cancelCompetingGestures(in: sub, except: active)
            }
        }

        @objc private func handleLongPress(_ gr: UILongPressGestureRecognizer) {
            guard gr.state == .began else { return }
            if let host = attachedHostView {
                cancelCompetingGestures(in: host, except: gr)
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
            onLongPress(rect, snapshot, win)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let probe = probeView, !probe.isHidden, probe.window != nil else { return false }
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
            true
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
        Coordinator(previewInsets: previewInsets, onLongPress: onLongPress)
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
        context.coordinator.previewInsets = previewInsets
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
                LiquidGlassLongPressBridge(previewInsets: uiInsets) { anchorRect, snapshot, win in
                    let sections = buildSections()
                    guard !sections.isEmpty else { return }
                    LiquidGlassPopoverMenu.present(
                        sections: sections,
                        anchorRect: anchorRect,
                        sourceWindow: win,
                        previewSnapshot: snapshot,
                        previewCornerRadius: previewCornerRadius,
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
