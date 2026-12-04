//
//  LiquidGlassPopoverMenu.swift
//  Minis-mod — Telegram-inspired Liquid Glass Popover Menu & Global NavBar Appearance (iOS 16–18)
//
//  On iOS 16–18, system `Menu` / `UIMenu` renders inside a private UIKit window
//  whose blur and border cannot be customized. Following Telegram iOS's backport
//  pattern, this file provides:
//    1. `LiquidGlassPopoverMenu` — a floating Liquid Glass dropdown menu with
//       spring animation, translucent dividers, inline expandable submenus,
//       haptic feedback, and tap-outside dismissal.
//    2. `LiquidGlassNavBarAppearanceManager` — configures `UINavigationBar`
//       globally on iOS 16–18 when Liquid Glass is ON so Settings and all pushed
//       secondary pages automatically get a borderless translucent glass bar.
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
    var nativeSubmenu = false
    var action: (() -> Void)? = nil
}

struct LiquidGlassMenuSection: Identifiable {
    let id = UUID()
    var headerTitle: String? = nil
    let items: [LiquidGlassMenuItem]
}

/// UIKit owns placement and transition of a child menu. Its parent row
/// lives on the glass panel rather than expanding the scroll view inline.
private struct LiquidGlassNativeSubmenuButton: UIViewRepresentable {
    let item: LiquidGlassMenuItem
    let children: [LiquidGlassMenuItem]
    let onSelect: (LiquidGlassMenuItem) -> Void

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.backgroundColor = .clear
        button.showsMenuAsPrimaryAction = true
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        button.accessibilityLabel = item.title
        button.accessibilityValue = item.subtitle
        button.isEnabled = !item.isDisabled
        button.menu = UIMenu(children: children.map { child in
            var attributes: UIMenuElement.Attributes = []
            if child.isDisabled { attributes.insert(.disabled) }
            if child.isDestructive { attributes.insert(.destructive) }
            return UIAction(title: child.title, image: child.systemImage.flatMap { UIImage(systemName: $0) },
                            attributes: attributes, state: child.isSelected ? .on : .off) { _ in
                onSelect(child)
            }
        })
    }
}

// MARK: - Presenter

@MainActor
enum LiquidGlassPopoverMenu {
    private static weak var activeController: UIViewController?
    /// Retained hosting controller for non-modal window overlays (e.g. the
    /// composer "+" menu) so presenting the menu never resigns the composer's
    /// first responder or drops the software keyboard out from under it.
    private static var activeOverlayHost: UIViewController?
    /// Timestamp of the last presentation, used by long-press hosts to ignore
    /// an accidental tap fired on finger-up right after the menu opens.
    private(set) static var lastPresentedAt: CFTimeInterval = 0

    static var wasJustPresented: Bool {
        CACurrentMediaTime() - lastPresentedAt < 0.35
    }

    /// Presents a Telegram-style Liquid Glass dropdown menu anchored near the
    /// top-right (default) or top-leading navigation bar corner, or positioned
    /// relative to `anchorRect` (in global screen coordinates) for long-press
    /// context menus (with an optional lifted preview snapshot + shadow border).
    static func present(
        sections: [LiquidGlassMenuSection],
        alignment: Alignment = .topTrailing,
        anchorRect: CGRect? = nil,
        aboveComposer: Bool = false,
        sourceWindow: UIWindow? = nil,
        previewSnapshot: UIImage? = nil,
        previewCornerRadius: CGFloat = 16,
        hapticStyle: UIImpactFeedbackGenerator.FeedbackStyle = .light
    ) {
        guard !sections.isEmpty, !aboveComposer || anchorRect != nil else { return }
        dismiss(animated: false)

        let topVC = findTopViewController(in: sourceWindow)
        let targetWindow = sourceWindow ?? topVC?.view.window
        guard targetWindow != nil || topVC != nil else { return }
        let safeInsets = targetWindow?.safeAreaInsets ?? .zero
        lastPresentedAt = CACurrentMediaTime()
        let haptic = UIImpactFeedbackGenerator(style: hapticStyle)
        haptic.impactOccurred()

        var dismissClosure: (() -> Void)?
        let rootView = LiquidGlassPopoverOverlayView(
            sections: sections,
            alignment: alignment,
            anchorRect: anchorRect,
            aboveComposer: aboveComposer,
            safeInsets: safeInsets,
            previewSnapshot: previewSnapshot,
            previewCornerRadius: previewCornerRadius,
            onDismiss: {
                dismissClosure?()
            }
        )
        let host = UIHostingController(rootView: rootView)
        host.view.backgroundColor = .clear

        // Mount non-preview menus directly onto the key window instead of
        // presenting an `.overFullScreen` modal VC. That avoids both:
        //  1) resigning first responder and dropping the software keyboard on "+"
        //  2) UIKit's modal presentation-controller setup hitch on frame 1.
        if (aboveComposer || previewSnapshot == nil), let targetWindow {
            host.view.frame = targetWindow.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            dismissClosure = { [weak host] in
                guard let host else { return }
                host.view.removeFromSuperview()
                if activeOverlayHost === host {
                    activeOverlayHost = nil
                }
            }
            activeOverlayHost = host
            targetWindow.addSubview(host.view)
            return
        }

        guard let topVC else { return }
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve

        dismissClosure = { [weak host] in
            guard let host else { return }
            host.dismiss(animated: false) {
                if activeController === host {
                    activeController = nil
                }
            }
        }

        activeController = host
        topVC.present(host, animated: false)
    }

    static func dismiss(animated: Bool = false) {
        if let overlay = activeOverlayHost {
            activeOverlayHost = nil
            overlay.view.removeFromSuperview()
        }
        guard let vc = activeController else { return }
        activeController = nil
        vc.dismiss(animated: animated)
    }

    private static func findTopViewController(in sourceWindow: UIWindow?) -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
        let keyWindow = scenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first
        var top = (sourceWindow ?? keyWindow)?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

// MARK: - Popover Overlay View

private struct DockedGlassSubmenu {
    let parentItem: LiquidGlassMenuItem
    let children: [LiquidGlassMenuItem]
}

private struct LiquidGlassMenuContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > value { value = next }
    }
}

private struct CoupledMenuPlacement {
    let openAbove: Bool
    let previewY: CGFloat
    let menuY: CGFloat
}

private struct LiquidGlassPopoverOverlayView: View {
    let sections: [LiquidGlassMenuSection]
    let alignment: Alignment
    let anchorRect: CGRect?
    let aboveComposer: Bool
    let safeInsets: UIEdgeInsets
    let previewSnapshot: UIImage?
    let previewCornerRadius: CGFloat
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var hotTweaks = UIHotTweakStore.shared
    @State private var isPresented = false
    @State private var measuredContentHeight: CGFloat? = nil

    private var popoverTweaks: UIHotTweakConfig.PopoverTweaks? {
        hotTweaks.active?.popover
    }
    @State private var isDismissing = false
    @State private var dismissGeneration = 0
    @State private var activeSubmenu: DockedGlassSubmenu?
    @State private var isSubmenuPresented = false
    @State private var submenuGeneration = 0
    @State private var frameRateClaim: NagramFrameRateBoost.Claim?

    private var anchorPoint: UnitPoint {
        alignment == .topLeading ? .topLeading : .topTrailing
    }

    private var openSpring: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.26, dampingFraction: 0.86)
    }

    /// Computes coupled `(previewY, menuY)` for long-press preview menus so the
    /// lifted session/folder card and the menu panel never overlap each other
    /// and both stay inside `[minY, maxBottomY]`, matching native `.contextMenu`.
    private static func solvePreviewAndMenuPlacement(
        anchorRect: CGRect,
        menuHeight: CGFloat,
        viewportHeight: CGFloat,
        minY: CGFloat,
        maxBottomY: CGFloat,
        gap: CGFloat
    ) -> CoupledMenuPlacement {
        let spaceAbove = max(0, anchorRect.minY - minY - gap)
        let spaceBelow = max(0, maxBottomY - anchorRect.maxY - gap)
        let openAbove: Bool
        if spaceBelow >= menuHeight && spaceAbove < menuHeight {
            openAbove = false
        } else if spaceAbove >= menuHeight && spaceBelow < menuHeight {
            openAbove = true
        } else if spaceBelow >= menuHeight && spaceAbove >= menuHeight {
            openAbove = anchorRect.midY > viewportHeight * 0.52
        } else {
            // Neither side fits without shifting the card; pick the side with more room
            // so the lifted card only shifts the minimum distance needed.
            openAbove = spaceAbove > spaceBelow
        }

        let maxCardY = max(minY, maxBottomY - anchorRect.height)
        let previewY: CGFloat
        if openAbove {
            previewY = min(max(anchorRect.minY, minY + menuHeight + gap), maxCardY)
        } else {
            let maxYBeforeMenu = max(minY, maxBottomY - menuHeight - gap - anchorRect.height)
            previewY = min(max(minY, anchorRect.minY), maxYBeforeMenu)
        }

        let rawMenuY = openAbove
            ? previewY - gap - menuHeight
            : previewY + anchorRect.height + gap
        let maxMenuY = max(minY, maxBottomY - menuHeight)
        let menuY = min(max(minY, rawMenuY), maxMenuY)
        return CoupledMenuPlacement(openAbove: openAbove, previewY: previewY, menuY: menuY)
    }

    var body: some View {
        if let anchorRect {
            // Full-screen coordinate space matching `window.bounds` 1:1 so
            // `anchorRect` (window coords) aligns pixel-for-pixel with the
            // underlying card/button with zero safe-area jump on appear/dismiss.
            GeometryReader { geo in
                let minY = safeInsets.top + 12
                let maxBottomY = geo.size.height - safeInsets.bottom - 12
                let roomAboveComposer = max(1, anchorRect.minY - 5 - minY)
                let normalMaxHeight = max(220, geo.size.height * 0.62)
                let hasPreview = (previewSnapshot != nil)
                let isInPlaceMorph = !hasPreview
                // Nagram in-place liquid morph: button-anchored menus emerge from the
                // trigger button's own edge (`±2pt` overlap), while long-press menus
                // with lifted previews sit 10pt away so the lifted card stays unobstructed.
                let gap: CGFloat = aboveComposer ? 5 : (isInPlaceMorph ? -2 : 10)
                let previewSafeMaxHeight: CGFloat = (hasPreview && !aboveComposer)
                    ? max(120, maxBottomY - minY - anchorRect.height - gap)
                    : normalMaxHeight
                let maxHeight = aboveComposer
                    ? min(normalMaxHeight, roomAboveComposer)
                    : min(normalMaxHeight, previewSafeMaxHeight)
                let panelWidth: CGFloat = aboveComposer ? min(252, max(1, geo.size.width - 24)) : 252
                let panelEstHeight = min(maxHeight, estimatedPanelHeight)
                let openAbove = aboveComposer || anchorRect.midY > geo.size.height * 0.52
                let rightAligned = !aboveComposer && anchorRect.midX > geo.size.width * 0.5
                let rawX: CGFloat = rightAligned
                    ? anchorRect.maxX - panelWidth
                    : anchorRect.minX
                let clampedX = min(max(12, rawX), max(12, geo.size.width - panelWidth - 12))
                let rawY: CGFloat = openAbove
                    ? anchorRect.minY - gap - panelEstHeight
                    : anchorRect.maxY + gap
                let maxY = max(minY, maxBottomY - panelEstHeight)
                let clampedY = aboveComposer ? max(minY, rawY) : min(max(minY, rawY), maxY)
                let scaleAnchor: UnitPoint = {
                    let h: CGFloat = rightAligned ? 0.90 : 0.10
                    return UnitPoint(x: h, y: openAbove ? 1.0 : 0.0)
                }()
                let collapsedScaleX: CGFloat = aboveComposer ? 0.24 : isInPlaceMorph
                    ? min(0.82, max(0.24, anchorRect.width / panelWidth))
                    : 0.86
                let collapsedScaleY: CGFloat = aboveComposer ? 0.22 : isInPlaceMorph
                    ? min(0.70, max(0.22, anchorRect.height / max(panelEstHeight, 44)))
                    : 0.86

                let activeMenuHeight = min(maxHeight, measuredContentHeight ?? panelEstHeight)
                let placement: CoupledMenuPlacement = (hasPreview && !aboveComposer)
                    ? Self.solvePreviewAndMenuPlacement(
                        anchorRect: anchorRect,
                        menuHeight: activeMenuHeight,
                        viewportHeight: geo.size.height,
                        minY: minY,
                        maxBottomY: maxBottomY,
                        gap: gap
                    )
                    : CoupledMenuPlacement(openAbove: openAbove, previewY: anchorRect.minY, menuY: clampedY)
                let resolvedScaleAnchor = UnitPoint(
                    x: rightAligned ? 0.90 : 0.10,
                    y: placement.openAbove ? 1.0 : 0.0
                )

                ZStack(alignment: .topLeading) {
                    // Long-press menus with a lifted preview card use a frosted
                    // backdrop matching native contextMenu; tap-triggered
                    // anchored dropdowns use a lighter dimmed scrim so the
                    // underlying composer/toolbar remains legible.
                    Group {
                        if previewSnapshot != nil {
                            ZStack {
                                Rectangle()
                                    .fill(.ultraThinMaterial)
                                Color.black.opacity(colorScheme == .dark
                                    ? (popoverTweaks?.dimmerAlphaDark ?? 0.24)
                                    : (popoverTweaks?.dimmerAlphaLight ?? 0.06))
                            }
                        } else {
                            Color.black.opacity(colorScheme == .dark
                                ? (popoverTweaks?.dimmerAlphaDark ?? 0.22)
                                : (popoverTweaks?.dimmerAlphaLight ?? 0.07))
                        }
                    }
                    .opacity(isPresented ? 1.0 : 0.0)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissWithAnimation()
                    }

                    // Lifted preview card locked to the session/folder card rect,
                    // smoothly shifting out of the menu's way when needed so the
                    // menu never overlaps the pressed item (matching native contextMenu).
                    if let previewSnapshot {
                        let previewShape = RoundedRectangle(cornerRadius: previewCornerRadius, style: .continuous)
                        Image(uiImage: previewSnapshot)
                            .resizable()
                            .frame(width: anchorRect.width, height: anchorRect.height)
                            .clipShape(previewShape)
                            .overlay {
                                previewShape
                                    .strokeBorder(
                                        colorScheme == .dark
                                            ? Color.white.opacity(0.22)
                                            : Color.black.opacity(0.12),
                                        lineWidth: 0.75
                                    )
                            }
                            .shadow(
                                color: Color.black.opacity(colorScheme == .dark ? 0.40 : 0.12),
                                radius: 5,
                                x: 0,
                                y: 2
                            )
                            .shadow(
                                color: Color.black.opacity(colorScheme == .dark ? 0.52 : 0.22),
                                radius: 20,
                                x: 0,
                                y: 10
                            )
                            .scaleEffect(isPresented ? 1.0 : 0.96)
                            .opacity(isPresented ? 1.0 : 0.0)
                            .offset(x: anchorRect.minX, y: isPresented ? placement.previewY : anchorRect.minY)
                            .allowsHitTesting(false)
                    }

                    if !aboveComposer {
                        menuPanel(maxHeight: maxHeight, emphasizeShadow: true)
                            .frame(width: panelWidth)
                            .scaleEffect(
                                x: isPresented ? 1.0 : collapsedScaleX,
                                y: isPresented ? 1.0 : collapsedScaleY,
                                anchor: resolvedScaleAnchor
                            )
                            .opacity(isPresented ? 1.0 : 0.0)
                            .offset(x: clampedX, y: placement.menuY)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .overlay {
                    if aboveComposer {
                        // Explicit viewport coordinates. Keep the real panel's
                        // bottom edge attached even when height was overestimated.
                        menuPanel(maxHeight: maxHeight, emphasizeShadow: true)
                            .frame(width: panelWidth, height: panelEstHeight, alignment: .bottom)
                            .scaleEffect(isPresented ? 1 : 0.82, anchor: .bottomLeading)
                            .opacity(isPresented ? 1 : 0)
                            .position(x: clampedX + panelWidth / 2, y: clampedY + panelEstHeight / 2)
                    }
                }
            }
            .ignoresSafeArea(.container)
            .ignoresSafeArea(.keyboard, edges: aboveComposer ? .bottom : [])
            .onPreferenceChange(LiquidGlassMenuContentHeightKey.self) { height in
                guard height > 1 else { return }
                if abs((measuredContentHeight ?? 0) - height) > 0.5 {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        measuredContentHeight = height
                    }
                }
            }
            .onAppear {
                frameRateClaim = NagramFrameRateBoost.shared.claim()
                withAnimation(openSpring) {
                    isPresented = true
                }
            }
            .onDisappear {
                frameRateClaim?.end()
                frameRateClaim = nil
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                if aboveComposer && isPresented && !isDismissing {
                    dismissWithAnimation()
                }
            }
        } else {
            GeometryReader { geo in
                let maxHeight = max(220, geo.size.height * 0.66)
                ZStack(alignment: alignment) {
                    // Subtle dimmed scrim — tap anywhere outside to dismiss.
                    Color.black
                        .opacity(isPresented ? (colorScheme == .dark ? 0.26 : 0.08) : 0)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            dismissWithAnimation()
                        }

                    // Floating Liquid Glass Menu Panel
                    menuPanel(maxHeight: maxHeight, emphasizeShadow: false)
                        .frame(width: 252)
                        .padding(.top, 52)
                        .padding(.horizontal, 12)
                        .scaleEffect(isPresented ? 1.0 : 0.84, anchor: anchorPoint)
                        .opacity(isPresented ? 1.0 : 0.0)
                }
            }
            .onAppear {
                frameRateClaim = NagramFrameRateBoost.shared.claim()
                withAnimation(openSpring) {
                    isPresented = true
                }
            }
            .onDisappear {
                frameRateClaim?.end()
                frameRateClaim = nil
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                if aboveComposer && isPresented && !isDismissing {
                    dismissWithAnimation()
                }
            }
        }
    }

    private var estimatedPanelHeight: CGFloat {
        let vPad = CGFloat(popoverTweaks?.rowVerticalPadding ?? 11)
        let rowsHeight = sections.reduce(CGFloat(0)) { total, section in
            total + section.items.reduce(CGFloat(0)) { sub, item in
                let hasSubtitle = !(item.subtitle?.isEmpty ?? true)
                let textHeight: CGFloat = hasSubtitle ? 35 : 20
                return sub + textHeight + vPad * 2
            }
        }
        let itemSeparators = sections.reduce(CGFloat(0)) { total, section in
            total + CGFloat(max(0, section.items.count - 1)) * 0.5
        }
        let sectionDividers = CGFloat(max(0, sections.count - 1)) * 5
        let headersHeight = CGFloat(sections.filter { !($0.headerTitle?.isEmpty ?? true) }.count) * 30.5
        return rowsHeight + itemSeparators + sectionDividers + headersHeight + 12
    }

    /// Mirrors native iOS `UIMenu`: when any top-level item has a leading
    /// indicator (`>` submenu chevron or `✓` selection checkmark), every row
    /// reserves the same leading accessory column (`10 + 14 + 8 = 32pt`) so
    /// all item titles align cleanly on one vertical axis.
    private var reservesLeadingAccessoryGutter: Bool {
        sections.contains { section in
            section.items.contains { item in
                item.isSelected || !(item.children?.isEmpty ?? true)
            }
        }
    }

    @ViewBuilder
    private func menuPanel(maxHeight: CGFloat, emphasizeShadow: Bool = false) -> some View {
        let cornerRadius = CGFloat(popoverTweaks?.cornerRadius ?? 20)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let reserveGutter = reservesLeadingAccessoryGutter
        let leadingPad = CGFloat(popoverTweaks?.rowLeadingPadding ?? 10)
        let trailingPad = CGFloat(popoverTweaks?.rowTrailingPadding ?? 16)
        let menuContent = VStack(spacing: 0) {
            ForEach(Array(sections.enumerated()), id: \.element.id) { sectionIdx, section in
                if sectionIdx > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.09))
                        .frame(height: 5)
                        .opacity(0.45)
                }
                if let headerTitle = section.headerTitle, !headerTitle.isEmpty {
                    Text(headerTitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(UIColor.secondaryLabel))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, reserveGutter ? (leadingPad + 22) : trailingPad)
                        .padding(.trailing, trailingPad)
                        .padding(.top, 8)
                        .padding(.bottom, 6)
                    Rectangle()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07))
                        .frame(height: 0.5)
                }
                ForEach(Array(section.items.enumerated()), id: \.element.id) { itemIdx, item in
                    if itemIdx > 0 {
                        Rectangle()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07))
                            .frame(height: 0.5)
                    }
                    menuRow(item, reserveGutter: reserveGutter)
                        .id(item.id)
                }
            }
        }
        .padding(.vertical, 6)
        .background(
            GeometryReader { contentGeo in
                Color.clear
                    .preference(key: LiquidGlassMenuContentHeightKey.self, value: contentGeo.size.height)
            }
        )

        // Pure VStack when items fit (zero extra space on iOS 16); only wrap in
        // ScrollView when the measured/estimated height actually exceeds `maxHeight`.
        let effectiveHeight = measuredContentHeight ?? estimatedPanelHeight

        Group {
            if effectiveHeight > maxHeight {
                ScrollView(.vertical, showsIndicators: false) {
                    menuContent
                }
                .frame(height: maxHeight)
            } else {
                menuContent
            }
        }
        .opacity(isSubmenuPresented ? 0.36 : 1.0)
        .allowsHitTesting(activeSubmenu == nil)
        .overlay {
            if activeSubmenu != nil {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        closeDockedSubmenu()
                    }
            }
        }
        .overlay(alignment: .bottom) {
            if let submenu = activeSubmenu {
                dockedSubmenuPanel(submenu)
            }
        }
        .clipShape(shape)
        .modifier(LiquidGlassSurface(shape: shape, style: .menu))
        .overlay {
            if emphasizeShadow {
                shape
                    .strokeBorder(
                        colorScheme == .dark
                            ? Color.white.opacity(popoverTweaks?.borderAlphaDark ?? 0.22)
                            : Color.black.opacity(popoverTweaks?.borderAlphaLight ?? 0.12),
                        lineWidth: CGFloat(popoverTweaks?.borderWidth ?? 0.75)
                    )
                    .allowsHitTesting(false)
            }
        }
        .background {
            if emphasizeShadow {
                // Single vector-path shadow (avoids per-frame alpha-mask
                // rasterization of the live blurred panel during scale anims).
                shape
                    .fill(Color.black.opacity(0.001))
                    .shadow(
                        color: Color.black.opacity(colorScheme == .dark
                            ? (popoverTweaks?.shadowAlphaDark ?? 0.50)
                            : (popoverTweaks?.shadowAlphaLight ?? 0.18)),
                        radius: 18,
                        x: 0,
                        y: 8
                    )
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func menuRow(_ item: LiquidGlassMenuItem, reserveGutter: Bool) -> some View {
        let leadingPad = CGFloat(popoverTweaks?.rowLeadingPadding ?? 10)
        let trailingPad = CGFloat(popoverTweaks?.rowTrailingPadding ?? 16)
        let vPad = CGFloat(popoverTweaks?.rowVerticalPadding ?? 11)
        if let children = item.children, !children.isEmpty, item.nativeSubmenu {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 14, alignment: .center)
                Text(item.title).font(.system(size: 16)).lineLimit(1)
                Spacer(minLength: 8)
                if let icon = item.systemImage {
                    Image(systemName: icon).frame(width: 22)
                }
            }
            .padding(.leading, leadingPad)
            .padding(.trailing, trailingPad)
            .padding(.vertical, vPad)
            .accessibilityHidden(true)
            .overlay {
                LiquidGlassNativeSubmenuButton(item: item, children: children) { child in
                    dismissWithAnimation(after: { child.action?() })
                }
            }
        } else if let children = item.children, !children.isEmpty {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                openDockedSubmenu(parentItem: item, children: children)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(UIColor.secondaryLabel))
                        .frame(width: 14, alignment: .center)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(Color(UIColor.label))
                            .lineLimit(1)
                        if let subtitle = item.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 12))
                                .foregroundStyle(Color(UIColor.secondaryLabel))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    if let icon = item.systemImage {
                        Image(systemName: icon)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color(UIColor.label))
                            .frame(width: 22, alignment: .center)
                    }
                }
                .padding(.leading, leadingPad)
                .padding(.trailing, trailingPad)
                .padding(.vertical, vPad)
                .contentShape(Rectangle())
            }
            .buttonStyle(LiquidGlassMenuRowButtonStyle())
        } else {
            menuLeafRow(item, reserveGutter: reserveGutter)
        }
    }

    private func menuLeafRow(_ item: LiquidGlassMenuItem, reserveGutter: Bool) -> some View {
        let showsGutter = reserveGutter || item.isSelected
        let leadingPad = CGFloat(popoverTweaks?.rowLeadingPadding ?? 10)
        let trailingPad = CGFloat(popoverTweaks?.rowTrailingPadding ?? 16)
        let vPad = CGFloat(popoverTweaks?.rowVerticalPadding ?? 11)
        return Button {
            guard !item.isDisabled else { return }
            let haptic = UISelectionFeedbackGenerator()
            haptic.selectionChanged()
            dismissWithAnimation {
                item.action?()
            }
        } label: {
            HStack(spacing: showsGutter ? 8 : 10) {
                if item.isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 14, alignment: .center)
                } else if showsGutter {
                    Color.clear.frame(width: 14, height: 1)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(rowForegroundColor(item))
                        .lineLimit(1)
                    if let subtitle = item.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let icon = item.systemImage {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(rowForegroundColor(item))
                        .frame(width: 22, alignment: .center)
                }
            }
            .padding(.leading, showsGutter ? leadingPad : trailingPad)
            .padding(.trailing, trailingPad)
            .padding(.vertical, vPad)
            .contentShape(Rectangle())
        }
        .buttonStyle(LiquidGlassMenuRowButtonStyle())
        .disabled(item.isDisabled)
    }

    private func rowForegroundColor(_ item: LiquidGlassMenuItem) -> Color {
        if item.isDisabled {
            return Color(UIColor.tertiaryLabel)
        }
        if item.isDestructive {
            return Color(UIColor.systemRed)
        }
        return Color(UIColor.label)
    }

    @ViewBuilder
    private func dockedSubmenuPanel(_ submenu: DockedGlassSubmenu) -> some View {
        let cornerRadius = CGFloat(popoverTweaks?.cornerRadius ?? 20)
        let leadingPad = CGFloat(popoverTweaks?.rowLeadingPadding ?? 10)
        let trailingPad = CGFloat(popoverTweaks?.rowTrailingPadding ?? 16)
        let subShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        VStack(spacing: 0) {
            // Native iOS UIMenu-style bold collapse header ("∨ 保持屏幕常亮 ☀️")
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                closeDockedSubmenu()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(UIColor.label))
                        .frame(width: 14, alignment: .center)
                    Text(submenu.parentItem.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(UIColor.label))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let icon = submenu.parentItem.systemImage {
                        Image(systemName: icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color(UIColor.label))
                            .frame(width: 22, alignment: .center)
                    }
                }
                .padding(.leading, leadingPad)
                .padding(.trailing, trailingPad)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(LiquidGlassMenuRowButtonStyle())

            Rectangle()
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10))
                .frame(height: 0.5)

            ForEach(Array(submenu.children.enumerated()), id: \.element.id) { idx, child in
                if idx > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07))
                        .frame(height: 0.5)
                }
                menuLeafRow(child, reserveGutter: true)
            }
        }
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .clipShape(subShape)
        .modifier(LiquidGlassSurface(shape: subShape, style: .menu))
        .overlay {
            subShape
                .strokeBorder(
                    colorScheme == .dark
                        ? Color.white.opacity(popoverTweaks?.borderAlphaDark ?? 0.24)
                        : Color.black.opacity(popoverTweaks?.borderAlphaLight ?? 0.10),
                    lineWidth: CGFloat(popoverTweaks?.borderWidth ?? 0.75)
                )
                .allowsHitTesting(false)
        }
        .background {
            subShape
                .fill(Color.black.opacity(0.001))
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark
                        ? (popoverTweaks?.shadowAlphaDark ?? 0.45)
                        : (popoverTweaks?.shadowAlphaLight ?? 0.14)),
                    radius: 14,
                    x: 0,
                    y: -4
                )
                .allowsHitTesting(false)
        }
        .scaleEffect(y: isSubmenuPresented ? 1.0 : 0.86, anchor: .bottom)
        .offset(y: isSubmenuPresented ? 0 : 10)
        .opacity(isSubmenuPresented ? 1.0 : 0.0)
    }

    private func openDockedSubmenu(parentItem: LiquidGlassMenuItem, children: [LiquidGlassMenuItem]) {
        submenuGeneration &+= 1
        let gen = submenuGeneration
        activeSubmenu = DockedGlassSubmenu(parentItem: parentItem, children: children)
        isSubmenuPresented = false
        DispatchQueue.main.async {
            guard submenuGeneration == gen, activeSubmenu != nil else { return }
            withAnimation(openSpring) {
                isSubmenuPresented = true
            }
        }
    }

    private func closeDockedSubmenu() {
        guard activeSubmenu != nil else { return }
        submenuGeneration &+= 1
        let gen = submenuGeneration
        let duration: Double = reduceMotion ? 0.10 : 0.16
        withAnimation(reduceMotion ? .easeOut(duration: duration) : .spring(response: 0.22, dampingFraction: 0.90)) {
            isSubmenuPresented = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            guard submenuGeneration == gen else { return }
            activeSubmenu = nil
        }
    }

    private func dismissWithAnimation(after: (() -> Void)? = nil) {
        // Interruptible dismissal: tapping outside mid-open immediately reverses
        // the morph without waiting for the open spring to settle, guarded by a
        // generation counter so duplicate taps never fire `onDismiss` twice.
        guard !isDismissing else { return }
        isDismissing = true
        dismissGeneration &+= 1
        let gen = dismissGeneration
        let duration: Double = reduceMotion ? 0.10 : 0.18
        if frameRateClaim == nil {
            frameRateClaim = NagramFrameRateBoost.shared.claim()
        }
        withAnimation(reduceMotion ? .easeOut(duration: duration) : .spring(response: 0.22, dampingFraction: 0.92)) {
            isSubmenuPresented = false
            isPresented = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            guard dismissGeneration == gen else { return }
            activeSubmenu = nil
            frameRateClaim?.end()
            frameRateClaim = nil
            onDismiss()
            after?()
        }
    }
}

private struct LiquidGlassMenuRowButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                configuration.isPressed
                    ? Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
                    : Color.clear
            )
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

        // Live-refresh already-mounted navigation bars across active scenes.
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

/// Bridges a native UIKit `UILongPressGestureRecognizer` onto the enclosing
/// hosting view while keeping `probe.isUserInteractionEnabled = false`.
///
/// Why UIKit instead of SwiftUI `.simultaneousGesture(LongPressGesture)`:
/// On iOS 16, a SwiftUI `LongPressGesture` inside a `UIHostingController` cell
/// hosted by `UICollectionView` (`NativeAccordionList`) blocks the outer
/// `UIScrollView.panGestureRecognizer`, freezing vertical scrolling.
/// A UIKit `UILongPressGestureRecognizer` with `cancelsTouchesInView = false`
/// and `shouldRecognizeSimultaneouslyWith = true` coexists cleanly with
/// `UICollectionView` scrolling, `Button` taps, and `DraggableFAB` drags.
private struct LiquidGlassLongPressBridge: UIViewRepresentable {
    let previewInsets: UIEdgeInsets
    let onLongPress: @MainActor (CGRect?, UIImage?) -> Void

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var previewInsets: UIEdgeInsets
        var onLongPress: @MainActor (CGRect?, UIImage?) -> Void
        weak var probeView: UIView?
        weak var attachedHostView: UIView?
        var recognizer: UILongPressGestureRecognizer?

        init(previewInsets: UIEdgeInsets, onLongPress: @escaping @MainActor (CGRect?, UIImage?) -> Void) {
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
            gr.minimumPressDuration = 0.38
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
                    // Never disturb scroll-view pan gestures; cancel competing
                    // drag-lift / tap / long-press recognizers so modal
                    // presentation fires immediately while the finger is held.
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
            if let v = probeView, let window = v.window {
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
            onLongPress(rect, snapshot)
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
            if window != nil {
                onAttach?(self)
            } else {
                onDetach?()
            }
        }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            if window != nil && superview != nil {
                onAttach?(self)
            }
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

/// Attaches a scroll-safe UIKit long-press gesture that presents
/// `LiquidGlassPopoverMenu` anchored to the pressed view's live window frame,
/// complete with a lifted preview card + shadow border over a blurred backdrop.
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
                LiquidGlassLongPressBridge(previewInsets: uiInsets) { anchorRect, snapshot in
                    let sections = buildSections()
                    guard !sections.isEmpty else { return }
                    LiquidGlassPopoverMenu.present(
                        sections: sections,
                        anchorRect: anchorRect,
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

/// Captures a view's live window frame on demand so tap-triggered buttons
/// (e.g. composer `+` attachment, selection toolbar `Export`) can anchor
/// `LiquidGlassPopoverMenu` directly above or below themselves.
struct LiquidGlassFrameProbe: UIViewRepresentable {
    final class Box {
        weak var view: UIView?
        @MainActor
        func windowAnchor() -> (rect: CGRect, window: UIWindow)? {
            guard let v = view, let window = v.window else { return nil }
            let r = v.convert(v.bounds, to: window)
            guard !r.isEmpty, !r.isInfinite, !r.isNull, window.bounds.intersects(r) else { return nil }
            return (r, window)
        }

        @MainActor
        func windowRect() -> CGRect? { windowAnchor()?.rect }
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

/// Button that presents `LiquidGlassPopoverMenu` anchored to its own live
/// window frame on tap (no frosted preview lift; crisp lightweight scrim).
struct LiquidGlassAnchorMenuButton<Label: View>: View {
    let buildSections: () -> [LiquidGlassMenuSection]
    @ViewBuilder let label: () -> Label
    @State private var probeBox = LiquidGlassFrameProbe.Box()

    var body: some View {
        Button {
            let sections = buildSections()
            guard !sections.isEmpty else { return }
            LiquidGlassPopoverMenu.present(
                sections: sections,
                anchorRect: probeBox.windowRect(),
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
