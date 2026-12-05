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
        preferAboveAnchor: Bool = false,
        sourceWindow: UIWindow? = nil,
        previewSnapshot: UIImage? = nil,
        previewCornerRadius: CGFloat = 16,
        hapticStyle: UIImpactFeedbackGenerator.FeedbackStyle = .light
    ) {
        guard !sections.isEmpty else { return }
        dismiss(animated: false)

        guard let window = sourceWindow ?? resolveActiveWindow() else { return }
        lastPresentedAt = CACurrentMediaTime()
        let haptic = UIImpactFeedbackGenerator(style: hapticStyle)
        haptic.impactOccurred()

        let overlay = NagramContextMenuOverlayView(
            windowBounds: window.bounds,
            safeInsets: window.safeAreaInsets,
            sections: sections,
            alignment: alignment,
            anchorRect: anchorRect,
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
private final class NagramContextMenuOverlayView: UIView, UIGestureRecognizerDelegate {
    private struct MenuPage {
        let backTitle: String?
        let sections: [LiquidGlassMenuSection]
    }

    var onRemoved: (() -> Void)?

    private let alignment: Alignment
    private let anchorRect: CGRect?
    private let preferAboveAnchor: Bool
    private let previewSnapshot: UIImage?
    private let previewCornerRadius: CGFloat

    private var pageStack: [MenuPage]
    private var blurScrimView: UIVisualEffectView?
    private let dimScrimView = UIView()
    private var previewContainer: UIView?
    private var previewImageView: UIImageView?

    private let menuShadowHost = UIView()
    private let glassView = NagramGlassUIView()
    private let pageClipView = UIView()
    private var currentPageView: NagramMenuPageView?

    private let selectionHaptic = UISelectionFeedbackGenerator()
    private var isDismissing = false
    private var opensAbove = false
    private var alignsTrailing = true
    private var settledPreviewFrame: CGRect = .zero
    private var visibleKeyboardTop: CGFloat?

    init(
        windowBounds: CGRect,
        safeInsets: UIEdgeInsets,
        sections: [LiquidGlassMenuSection],
        alignment: Alignment,
        anchorRect: CGRect?,
        preferAboveAnchor: Bool,
        previewSnapshot: UIImage?,
        previewCornerRadius: CGFloat
    ) {
        self.alignment = alignment
        self.anchorRect = anchorRect
        self.preferAboveAnchor = preferAboveAnchor
        self.previewSnapshot = previewSnapshot
        self.previewCornerRadius = previewCornerRadius
        self.pageStack = [MenuPage(backTitle: nil, sections: sections)]

        super.init(frame: windowBounds)
        backgroundColor = .clear

        // Detect currently visible keyboard window if any so `+` menu stays clear of keyboard.
        self.visibleKeyboardTop = Self.detectVisibleKeyboardMinY(in: windowBounds)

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

        let backSwipe = UIPanGestureRecognizer(target: self, action: #selector(handleBackPan(_:)))
        backSwipe.delegate = self
        pageClipView.addGestureRecognizer(backSwipe)

        selectionHaptic.prepare()
        installPage(pageStack[0], direction: .none, safeInsets: safeInsets)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func detectVisibleKeyboardMinY(in windowBounds: CGRect) -> CGFloat? {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for win in scene.windows where String(describing: type(of: win)).contains("Keyboard") && !win.isHidden && win.alpha > 0.01 {
                for sub in win.subviews {
                    let r = sub.convert(sub.bounds, to: nil)
                    if r.height > 60 && r.minY < windowBounds.height - 20 && r.minY > 80 {
                        return r.minY
                    }
                }
            }
        }
        return nil
    }

    private enum TransitionDirection {
        case none
        case push
        case pop
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, pan.view === pageClipView else {
            return true
        }
        guard pageStack.count > 1 else { return false }
        let v = pan.velocity(in: pageClipView)
        return v.x > 60 && abs(v.x) > abs(v.y) * 1.2
    }

    @objc private func handleBackPan(_ gr: UIPanGestureRecognizer) {
        guard gr.state == .ended, pageStack.count > 1 else { return }
        let tx = gr.translation(in: pageClipView).x
        let vx = gr.velocity(in: pageClipView).x
        if tx > 45 || vx > 350 {
            popSubmenu()
        }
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
            anchorRect: anchorRect,
            hasPreview: previewSnapshot != nil,
            preferAboveAnchor: preferAboveAnchor,
            cornerLeadsLeading: alignment == .topLeading,
            visibleKeyboardTop: visibleKeyboardTop
        )
        alignsTrailing = solved.alignsTrailing
        opensAbove = solved.opensAbove
        return (solved.previewRect, solved.menuRect)
    }

    private func installPage(_ page: MenuPage, direction: TransitionDirection, safeInsets: UIEdgeInsets) {
        let maxW = min(268, bounds.width - 24)
        let nextView = NagramMenuPageView(
            backTitle: page.backTitle,
            sections: page.sections,
            maxWidth: maxW,
            selectionHaptic: selectionHaptic,
            onBack: { [weak self] in self?.popSubmenu() },
            onSelectItem: { [weak self] item in self?.handleItemChosen(item) }
        )
        let naturalSize = nextView.naturalSize
        let (previewTarget, menuTarget) = computePlacement(for: naturalSize, safeInsets: safeInsets)
        settledPreviewFrame = previewTarget

        if direction == .none {
            menuShadowHost.frame = menuTarget
            glassView.frame = CGRect(origin: .zero, size: menuTarget.size)
            pageClipView.frame = CGRect(origin: .zero, size: menuTarget.size)
            nextView.frame = CGRect(origin: .zero, size: menuTarget.size)
            nextView.layoutForFrame(size: menuTarget.size)
            pageClipView.addSubview(nextView)
            currentPageView = nextView
            return
        }

        let oldView = currentPageView
        currentPageView = nextView
        let oldSize = pageClipView.bounds.size
        let slideOffset: CGFloat = (direction == .push) ? menuTarget.width : -menuTarget.width

        nextView.frame = CGRect(x: slideOffset, y: 0, width: menuTarget.width, height: menuTarget.height)
        nextView.layoutForFrame(size: menuTarget.size)
        nextView.alpha = 0.0
        pageClipView.addSubview(nextView)

        let impact = UIImpactFeedbackGenerator(style: .light)
        impact.impactOccurred()

        let animator = UIViewPropertyAnimator(duration: 0.28, dampingRatio: 0.88) {
            self.menuShadowHost.frame = menuTarget
            self.glassView.frame = CGRect(origin: .zero, size: menuTarget.size)
            self.pageClipView.frame = CGRect(origin: .zero, size: menuTarget.size)
            if self.previewContainer != nil {
                self.previewContainer?.frame = previewTarget
            }
            nextView.frame = CGRect(origin: .zero, size: menuTarget.size)
            nextView.alpha = 1.0
            if let oldView {
                oldView.frame = CGRect(
                    x: (direction == .push) ? -oldSize.width * 0.32 : oldSize.width,
                    y: 0,
                    width: oldSize.width,
                    height: oldSize.height
                )
                oldView.alpha = 0.0
            }
        }
        animator.addCompletion { _ in
            oldView?.removeFromSuperview()
        }
        animator.startAnimation()
    }

    private func handleItemChosen(_ item: LiquidGlassMenuItem) {
        guard !item.isDisabled else { return }
        if let children = item.children, !children.isEmpty {
            let subPage = MenuPage(
                backTitle: item.title,
                sections: [LiquidGlassMenuSection(items: children)]
            )
            pageStack.append(subPage)
            installPage(subPage, direction: .push, safeInsets: window?.safeAreaInsets ?? .zero)
            return
        }
        let action = item.action
        animateOut {
            action?()
        }
    }

    private func popSubmenu() {
        guard pageStack.count > 1 else { return }
        pageStack.removeLast()
        if let top = pageStack.last {
            installPage(top, direction: .pop, safeInsets: window?.safeAreaInsets ?? .zero)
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
        animator.startAnimation()
    }

    func animateOut(completion: (() -> Void)?) {
        guard !isDismissing else { return }
        isDismissing = true
        isUserInteractionEnabled = false

        let animator = UIViewPropertyAnimator(duration: 0.18, curve: .easeOut) {
            self.dimScrimView.alpha = 0.0
            self.blurScrimView?.effect = nil
            self.menuShadowHost.alpha = 0.0
            self.menuShadowHost.transform = CGAffineTransform(scaleX: 0.84, y: 0.84)
            if let pc = self.previewContainer, let orig = self.anchorRect {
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

// MARK: - Pure UIKit Menu Page (Nagram ContextActionsContainerNode style)

@MainActor
private final class NagramMenuPageView: UIView, UIGestureRecognizerDelegate {
    private struct RowTarget {
        let view: UIView
        let isEnabled: Bool
        let onTrigger: () -> Void
    }

    private(set) var naturalSize: CGSize = .zero

    private let scrollView = UIScrollView()
    private let contentHost = UIView()
    private let highlightPill = UIView()
    private var rowTargets: [RowTarget] = []
    private var highlightedIndex: Int?
    private var touchStartPoint: CGPoint?
    private var didScrollDuringTouch = false
    private let selectionHaptic: UISelectionFeedbackGenerator

    init(
        backTitle: String?,
        sections: [LiquidGlassMenuSection],
        maxWidth: CGFloat,
        selectionHaptic: UISelectionFeedbackGenerator,
        onBack: @escaping () -> Void,
        onSelectItem: @escaping (LiquidGlassMenuItem) -> Void
    ) {
        self.selectionHaptic = selectionHaptic
        let minWidth: CGFloat = 232
        var measuredWidth = minWidth
        var y: CGFloat = 6

        scrollView.showsVerticalScrollIndicator = false
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = true
        scrollView.contentInsetAdjustmentBehavior = .never

        highlightPill.layer.cornerCurve = .continuous
        highlightPill.layer.cornerRadius = 12
        highlightPill.alpha = 0
        highlightPill.isUserInteractionEnabled = false
        contentHost.addSubview(highlightPill)

        let hasAnySelection = sections.contains { sec in sec.items.contains(where: \.isSelected) }
        let pixel = 1.0 / max(UIScreen.main.scale, 2.0)

        super.init(frame: .zero)
        backgroundColor = .clear

        highlightPill.backgroundColor = UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(white: 1.0, alpha: 0.11)
                : UIColor(white: 0.0, alpha: 0.065)
        }

        // Optional Submenu Back Header
        if let backTitle {
            let rowH: CGFloat = 42
            let backRow = Self.makeBackRow(title: backTitle, width: maxWidth, height: rowH, widthOut: &measuredWidth)
            backRow.frame = CGRect(x: 0, y: y, width: maxWidth, height: rowH)
            contentHost.addSubview(backRow)
            rowTargets.append(RowTarget(view: backRow, isEnabled: true, onTrigger: onBack))
            y += rowH

            let sep = Self.makeSectionBand(y: y)
            contentHost.addSubview(sep)
            y += 7
        }

        let nonEmptySections = sections.filter { !$0.items.isEmpty }
        for (secIdx, section) in nonEmptySections.enumerated() {
            if let header = section.headerTitle, !header.isEmpty {
                let lbl = UILabel()
                lbl.text = header
                lbl.font = .systemFont(ofSize: 12, weight: .medium)
                lbl.textColor = .secondaryLabel
                lbl.frame = CGRect(x: 18, y: y + 4, width: maxWidth - 36, height: 18)
                lbl.autoresizingMask = [.flexibleWidth]
                contentHost.addSubview(lbl)
                y += 24
            }

            for (itemIdx, item) in section.items.enumerated() {
                let hasSub = (item.subtitle != nil && !(item.subtitle?.isEmpty ?? true))
                let rowH: CGFloat = hasSub ? 50 : 42
                let rowView = Self.makeItemRow(
                    item: item,
                    reserveLeadingCheckGutter: hasAnySelection,
                    maxWidth: maxWidth,
                    height: rowH,
                    widthOut: &measuredWidth
                )
                rowView.frame = CGRect(x: 0, y: y, width: maxWidth, height: rowH)
                contentHost.addSubview(rowView)
                rowTargets.append(RowTarget(
                    view: rowView,
                    isEnabled: !item.isDisabled,
                    onTrigger: { onSelectItem(item) }
                ))
                y += rowH

                if itemIdx < section.items.count - 1 {
                    let line = UIView(frame: CGRect(x: 16, y: y, width: maxWidth - 32, height: pixel))
                    line.backgroundColor = UIColor { trait in
                        trait.userInterfaceStyle == .dark
                            ? UIColor(white: 1.0, alpha: 0.08)
                            : UIColor(white: 0.0, alpha: 0.07)
                    }
                    line.autoresizingMask = [.flexibleWidth]
                    line.isUserInteractionEnabled = false
                    contentHost.addSubview(line)
                    y += pixel
                }
            }

            if secIdx < nonEmptySections.count - 1 {
                let band = Self.makeSectionBand(y: y)
                contentHost.addSubview(band)
                y += 7
            }
        }

        y += 6
        let finalW = min(maxWidth, max(minWidth, ceil(measuredWidth)))
        self.naturalSize = CGSize(width: finalW, height: ceil(y))

        contentHost.frame = CGRect(origin: .zero, size: self.naturalSize)
        for sub in contentHost.subviews where sub !== highlightPill {
            sub.frame.size.width = finalW
            if sub.frame.origin.x == 16 {
                sub.frame.size.width = finalW - 32
            }
        }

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

    func layoutForFrame(size: CGSize) {
        scrollView.frame = CGRect(origin: .zero, size: size)
        contentHost.frame = CGRect(x: 0, y: 0, width: size.width, height: naturalSize.height)
        scrollView.contentSize = CGSize(width: size.width, height: naturalSize.height)
        scrollView.isScrollEnabled = naturalSize.height > size.height + 1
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
            didScrollDuringTouch = false
            updateHighlight(at: pt, moved: false)
        case .changed:
            if scrollView.isDragging || scrollView.isDecelerating {
                didScrollDuringTouch = true
                clearHighlight(animated: true)
                return
            }
            if let start = touchStartPoint, scrollView.isScrollEnabled, abs(ptInScroll.y - start.y) > 14 {
                didScrollDuringTouch = true
                clearHighlight(animated: true)
                return
            }
            if !didScrollDuringTouch {
                updateHighlight(at: pt, moved: true)
            }
        case .ended:
            if !didScrollDuringTouch, let idx = highlightedIndex, idx < rowTargets.count {
                let target = rowTargets[idx]
                clearHighlight(animated: true)
                if target.isEnabled && bounds.contains(gr.location(in: self)) {
                    target.onTrigger()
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
        let hit = rowTargets.firstIndex { $0.isEnabled && $0.view.frame.contains(point) }
        guard hit != highlightedIndex else { return }
        highlightedIndex = hit

        guard let idx = hit else {
            clearHighlight(animated: true)
            return
        }
        if moved {
            selectionHaptic.selectionChanged()
        }
        let r = rowTargets[idx].view.frame.insetBy(dx: 6, dy: 2)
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

    private static func makeSectionBand(y: CGFloat) -> UIView {
        let band = UIView(frame: CGRect(x: 0, y: y, width: 240, height: 7))
        band.backgroundColor = UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(white: 0.0, alpha: 0.22)
                : UIColor(white: 0.0, alpha: 0.045)
        }
        band.autoresizingMask = [.flexibleWidth]
        band.isUserInteractionEnabled = false
        return band
    }

    private static func makeBackRow(title: String, width: CGFloat, height: CGFloat, widthOut: inout CGFloat) -> UIView {
        let row = UIView(frame: CGRect(x: 0, y: 0, width: width, height: height))
        row.isUserInteractionEnabled = false

        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        let chev = UIImageView(image: UIImage(systemName: "chevron.left", withConfiguration: cfg))
        chev.tintColor = .secondaryLabel
        chev.contentMode = .scaleAspectFit
        chev.frame = CGRect(x: 14, y: (height - 16) * 0.5, width: 14, height: 16)
        row.addSubview(chev)

        let lbl = UILabel()
        lbl.text = title
        lbl.font = .systemFont(ofSize: 15, weight: .semibold)
        lbl.textColor = .label
        let ideal = lbl.sizeThatFits(CGSize(width: width - 48, height: height))
        lbl.frame = CGRect(x: 34, y: 0, width: width - 48, height: height)
        lbl.autoresizingMask = [.flexibleWidth]
        row.addSubview(lbl)

        widthOut = max(widthOut, 34 + ideal.width + 24)
        return row
    }

    private static func makeItemRow(
        item: LiquidGlassMenuItem,
        reserveLeadingCheckGutter: Bool,
        maxWidth: CGFloat,
        height: CGFloat,
        widthOut: inout CGFloat
    ) -> UIView {
        let row = UIView(frame: CGRect(x: 0, y: 0, width: maxWidth, height: height))
        row.isUserInteractionEnabled = false
        row.alpha = item.isDisabled ? 0.42 : 1.0

        let primaryColor: UIColor = item.isDestructive ? .systemRed : .label
        let leadX: CGFloat = reserveLeadingCheckGutter ? 38 : 16

        if item.isSelected {
            let checkCfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            let check = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: checkCfg))
            check.tintColor = primaryColor
            check.contentMode = .scaleAspectFit
            check.frame = CGRect(x: 14, y: (height - 16) * 0.5, width: 16, height: 16)
            row.addSubview(check)
        }

        let hasChildren = (item.children != nil && !(item.children?.isEmpty ?? true))
        let hasIcon = (item.systemImage != nil) || hasChildren
        let trailReserved: CGFloat = (hasChildren && item.systemImage != nil) ? 58 : (hasIcon ? 42 : 16)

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
            subLabel.textColor = .secondaryLabel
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

        if hasChildren {
            let chevCfg = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            let chev = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: chevCfg))
            chev.tintColor = .tertiaryLabel
            chev.contentMode = .scaleAspectFit
            chev.frame = CGRect(x: maxWidth - 26, y: (height - 14) * 0.5, width: 12, height: 14)
            chev.autoresizingMask = [.flexibleLeftMargin]
            row.addSubview(chev)
        }

        if let sym = item.systemImage {
            let iconCfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)
            let iv = UIImageView(image: UIImage(systemName: sym, withConfiguration: iconCfg))
            iv.tintColor = primaryColor
            iv.contentMode = .scaleAspectFit
            let rightX: CGFloat = hasChildren ? (maxWidth - 50) : (maxWidth - 36)
            iv.frame = CGRect(x: rightX, y: (height - 20) * 0.5, width: 20, height: 20)
            iv.autoresizingMask = [.flexibleLeftMargin]
            row.addSubview(iv)
        }

        return row
    }
}

// MARK: - Global UINavigationBar Appearance Manager (Settings & Secondary Pages on iOS 16–18)

@MainActor
final class LiquidGlassNavBarAppearanceManager {
    static let shared = LiquidGlassNavBarAppearanceManager()
    private var installed = false

    private init() {}

    func install() {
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

private struct LiquidGlassFrameProbe: UIViewRepresentable {
    final class Box {
        weak var view: UIView?
        @MainActor
        func windowInfo() -> (rect: CGRect?, window: UIWindow?) {
            guard let v = view, let window = v.window else { return (nil, nil) }
            let r = v.convert(v.bounds, to: window)
            return (r.isEmpty ? nil : r, window)
        }
    }

    let box: Box

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        box.view = v
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        box.view = uiView
    }
}

struct LiquidGlassAnchorMenuButton<Label: View>: View {
    var preferAboveAnchor: Bool = false
    var verticalAnchorOffset: CGFloat = 0
    let buildSections: () -> [LiquidGlassMenuSection]
    @ViewBuilder let label: () -> Label
    @State private var probeBox = LiquidGlassFrameProbe.Box()

    var body: some View {
        Button {
            let sections = buildSections()
            guard !sections.isEmpty else { return }
            let info = probeBox.windowInfo()
            let adjusted = info.rect.map { r in
                r.offsetBy(dx: 0, dy: verticalAnchorOffset)
            }
            LiquidGlassPopoverMenu.present(
                sections: sections,
                anchorRect: adjusted,
                preferAboveAnchor: preferAboveAnchor,
                sourceWindow: info.window,
                hapticStyle: .light
            )
        } label: {
            label()
                .background(
                    LiquidGlassFrameProbe(box: probeBox)
                        .allowsHitTesting(false)
                )
        }
    }
}

// MARK: - Pure-Geometry Placement Solver (compiled & verified standalone on Linux + iOS)

// BEGIN NagramContextMenuPlacement
enum NagramContextMenuPlacement {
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
        visibleKeyboardTop: CGFloat?
    ) -> Result {
        let minTop = max(safeTop + 8, 52)
        let rawBottom = containerSize.height - max(safeBottom + 8, 16)
        let maxBottom: CGFloat
        if let kbTop = visibleKeyboardTop, !hasPreview {
            maxBottom = min(rawBottom, kbTop - 8)
        } else {
            maxBottom = rawBottom
        }
        let availableBand = max(160, maxBottom - minTop)
        let sideMargin: CGFloat = 12
        let gap: CGFloat = 8

        let panelW = min(naturalMenuSize.width, max(120, containerSize.width - sideMargin * 2))

        guard let anchor = anchorRect else {
            let alignsTrailing = !cornerLeadsLeading
            let h = min(naturalMenuSize.height, availableBand)
            let x = alignsTrailing ? (containerSize.width - sideMargin - panelW) : sideMargin
            let y = min(max(safeTop + 50, minTop), max(minTop, maxBottom - h))
            return Result(
                previewRect: .zero,
                menuRect: CGRect(x: x, y: y, width: panelW, height: h),
                alignsTrailing: alignsTrailing,
                opensAbove: false
            )
        }

        let alignsTrailing = anchor.midX > containerSize.width * 0.5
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
            let h = min(naturalMenuSize.height, max(160, availableBand - 12))
            let spaceBelow = maxBottom - (anchor.maxY + gap)
            let spaceAbove = (anchor.minY - gap) - minTop
            let opensAbove: Bool
            if preferAboveAnchor && spaceAbove >= min(h, 150) {
                opensAbove = true
            } else if !preferAboveAnchor && spaceBelow >= h {
                opensAbove = false
            } else {
                opensAbove = spaceAbove > spaceBelow
            }
            let rawY = opensAbove ? (anchor.minY - gap - h) : (anchor.maxY + gap)
            let clampedY = min(max(minTop, rawY), max(minTop, maxBottom - h))
            return Result(
                previewRect: .zero,
                menuRect: CGRect(x: clampedX, y: clampedY, width: panelW, height: h),
                alignsTrailing: alignsTrailing,
                opensAbove: opensAbove
            )
        }
    }
}
// END NagramContextMenuPlacement
