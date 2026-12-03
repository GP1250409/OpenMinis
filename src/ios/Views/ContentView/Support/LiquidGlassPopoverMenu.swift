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

        // For composer-anchored menus ("+"), mount directly onto the window
        // instead of presenting an `.overFullScreen` modal VC. Modal
        // presentation resigns first responder and drops the keyboard ~300pt,
        // leaving the menu floating at the old pre-dismiss composer position.
        if aboveComposer, let targetWindow {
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

private struct SubmenuRowFramesKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct FloatingGlassSubmenu {
    let parentId: UUID
    let children: [LiquidGlassMenuItem]
    let rowFrame: CGRect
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
    @State private var isPresented = false
    @State private var isDismissing = false
    @State private var dismissGeneration = 0
    @State private var expandedSubmenuID: UUID?
    @State private var submenuRowFrames: [UUID: CGRect] = [:]
    @State private var activeSubmenu: FloatingGlassSubmenu?
    @State private var isSubmenuPresented = false
    @State private var submenuGeneration = 0
    @State private var frameRateClaim: NagramFrameRateBoost.Claim?

    private var anchorPoint: UnitPoint {
        alignment == .topLeading ? .topLeading : .topTrailing
    }

    private var openSpring: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : NagramNavigationMotion.frameMorphSpring
    }

    var body: some View {
        if let anchorRect {
            // Full-screen coordinate space matching `window.bounds` 1:1 so
            // `anchorRect` (window coords) aligns pixel-for-pixel with the
            // underlying card/button with zero safe-area jump on appear/dismiss.
            GeometryReader { geo in
                let minY = safeInsets.top + 12
                let roomAboveComposer = max(1, anchorRect.minY - 5 - minY)
                let normalMaxHeight = max(220, geo.size.height * 0.62)
                let maxHeight = aboveComposer ? min(normalMaxHeight, roomAboveComposer) : normalMaxHeight
                let panelWidth: CGFloat = aboveComposer ? min(252, max(1, geo.size.width - 24)) : 252
                let panelEstHeight = min(maxHeight, estimatedPanelHeight)
                let openAbove = aboveComposer || anchorRect.midY > geo.size.height * 0.52
                let isInPlaceMorph = (previewSnapshot == nil)
                let rightAligned = !aboveComposer && anchorRect.midX > geo.size.width * 0.5
                let rawX: CGFloat = rightAligned
                    ? anchorRect.maxX - panelWidth
                    : anchorRect.minX
                let clampedX = min(max(12, rawX), max(12, geo.size.width - panelWidth - 12))
                // Nagram in-place liquid morph: button-anchored menus emerge from the
                // trigger button's own edge (`±2pt` overlap), while long-press menus
                // with lifted previews sit 10pt away so the lifted card stays unobstructed.
                let gap: CGFloat = aboveComposer ? 5 : (isInPlaceMorph ? -2 : 10)
                let rawY: CGFloat = openAbove
                    ? anchorRect.minY - gap - panelEstHeight
                    : anchorRect.maxY + gap
                let maxY = max(minY, geo.size.height - safeInsets.bottom - 12 - panelEstHeight)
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
                                Color.black.opacity(colorScheme == .dark ? 0.24 : 0.06)
                            }
                        } else {
                            Color.black.opacity(colorScheme == .dark ? 0.22 : 0.07)
                        }
                    }
                    .opacity(isPresented ? 1.0 : 0.0)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissWithAnimation()
                    }

                    // Lifted preview card locked 1:1 over the original card's
                    // window rect with subtle Nagram tactile lift & crisp elevation.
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
                            .offset(x: anchorRect.minX, y: anchorRect.minY)
                            .allowsHitTesting(false)
                    }

                    if !aboveComposer {
                        menuPanel(maxHeight: maxHeight, emphasizeShadow: true)
                        .frame(width: panelWidth)
                        .blur(radius: (isPresented || reduceMotion) ? 0 : 7)
                        .scaleEffect(
                            x: isPresented ? 1.0 : collapsedScaleX,
                            y: isPresented ? 1.0 : collapsedScaleY,
                            anchor: scaleAnchor
                        )
                        .opacity(isPresented ? 1.0 : 0.0)
                        .offset(x: clampedX, y: clampedY)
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
                .overlay {
                    floatingSubmenuOverlay(in: geo.size)
                }
                .coordinateSpace(name: "LiquidGlassPopoverRoot")
                .onPreferenceChange(SubmenuRowFramesKey.self) { submenuRowFrames = $0 }
            }
            .ignoresSafeArea(.container)
            .ignoresSafeArea(.keyboard, edges: aboveComposer ? .bottom : [])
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

                    // Floating Liquid Glass Menu Panel with Nagram morph & cross-blur
                    menuPanel(maxHeight: maxHeight, emphasizeShadow: false)
                        .frame(width: 252)
                        .padding(.top, 52)
                        .padding(.horizontal, 12)
                        .blur(radius: (isPresented || reduceMotion) ? 0 : 7)
                        .scaleEffect(isPresented ? 1.0 : 0.78, anchor: anchorPoint)
                        .opacity(isPresented ? 1.0 : 0.0)
                }
                .overlay {
                    floatingSubmenuOverlay(in: geo.size)
                }
                .coordinateSpace(name: "LiquidGlassPopoverRoot")
                .onPreferenceChange(SubmenuRowFramesKey.self) { submenuRowFrames = $0 }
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

    private var estimatedRowCount: Int {
        sections.reduce(0) { total, section in
            total + section.items.reduce(0) { sub, item in
                let childCount = (expandedSubmenuID == item.id) ? (item.children?.count ?? 0) : 0
                return sub + 1 + childCount
            }
        }
    }

    private var estimatedHeaderHeight: CGFloat {
        CGFloat(sections.filter { $0.headerTitle != nil }.count) * 30
    }

    private var estimatedPanelHeight: CGFloat {
        CGFloat(estimatedRowCount) * 46
            + CGFloat(max(0, sections.count - 1)) * 5
            + estimatedHeaderHeight
            + 16
    }

    @ViewBuilder
    private func menuPanel(maxHeight: CGFloat, emphasizeShadow: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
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
                        .padding(.horizontal, 16)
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
                            .padding(.leading, 16)
                    }
                    menuRow(item)
                        .id(item.id)
                }
            }
        }
        .padding(.vertical, 6)

        // Pure VStack when items fit (zero extra space on iOS 16); only wrap in
        // ScrollView when the estimated height actually exceeds `maxHeight`.
        let estimatedHeight = estimatedPanelHeight

        Group {
            if estimatedHeight > maxHeight {
                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        menuContent
                    }
                    .frame(height: maxHeight)
                    .onChange(of: expandedSubmenuID) { target in
                        guard let target else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            withAnimation(.easeOut(duration: 0.22)) {
                                scrollProxy.scrollTo(target, anchor: .bottom)
                            }
                        }
                    }
                }
            } else {
                menuContent
            }
        }
        .clipShape(shape)
        .modifier(LiquidGlassSurface(shape: shape, style: .menu))
        .overlay {
            if emphasizeShadow {
                shape
                    .strokeBorder(
                        colorScheme == .dark
                            ? Color.white.opacity(0.22)
                            : Color.black.opacity(0.12),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
            }
        }
        .shadow(
            color: emphasizeShadow
                ? Color.black.opacity(colorScheme == .dark ? 0.42 : 0.14)
                : .clear,
            radius: emphasizeShadow ? 6 : 0,
            x: 0,
            y: emphasizeShadow ? 2 : 0
        )
        .shadow(
            color: emphasizeShadow
                ? Color.black.opacity(colorScheme == .dark ? 0.55 : 0.22)
                : .clear,
            radius: emphasizeShadow ? 24 : 0,
            x: 0,
            y: emphasizeShadow ? 12 : 0
        )
    }

    @ViewBuilder
    private func menuRow(_ item: LiquidGlassMenuItem) -> some View {
        if let children = item.children, !children.isEmpty, item.nativeSubmenu {
            HStack(spacing: 10) {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(item.title).font(.system(size: 16)).lineLimit(1)
                Spacer(minLength: 8)
                if let icon = item.systemImage {
                    Image(systemName: icon).frame(width: 22)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .accessibilityHidden(true)
            .overlay {
                LiquidGlassNativeSubmenuButton(item: item, children: children) { child in
                    dismissWithAnimation(after: { child.action?() })
                }
            }
        } else if let children = item.children, !children.isEmpty {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                let rect = submenuRowFrames[item.id] ?? CGRect(x: 120, y: 300, width: 252, height: 46)
                openFloatingSubmenu(parentId: item.id, children: children, rowFrame: rect)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(UIColor.secondaryLabel))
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
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(LiquidGlassMenuRowButtonStyle())
            .background {
                GeometryReader { rowGeo in
                    Color.clear.preference(
                        key: SubmenuRowFramesKey.self,
                        value: [item.id: rowGeo.frame(in: .named("LiquidGlassPopoverRoot"))]
                    )
                }
            }
        } else {
            menuLeafRow(item, indented: false)
        }
    }

    private func menuLeafRow(_ item: LiquidGlassMenuItem, indented: Bool) -> some View {
        Button {
            guard !item.isDisabled else { return }
            let haptic = UISelectionFeedbackGenerator()
            haptic.selectionChanged()
            dismissWithAnimation {
                item.action?()
            }
        } label: {
            HStack(spacing: 10) {
                if item.isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 16, alignment: .center)
                } else if indented {
                    Color.clear.frame(width: 16, height: 1)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.system(size: indented ? 15 : 16, weight: .regular))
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
            .padding(.leading, indented ? 20 : 16)
            .padding(.trailing, 16)
            .padding(.vertical, indented ? 9.5 : 11)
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
    private func floatingSubmenuOverlay(in viewportSize: CGSize) -> some View {
        if let submenu = activeSubmenu {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            let subWidth = min(max(submenu.rowFrame.width, 224), max(1, viewportSize.width - 24))
            let subEstHeight = CGFloat(submenu.children.count) * 46 + 12
            let minY = safeInsets.top + 12
            let maxY = max(minY, viewportSize.height - safeInsets.bottom - 12 - subEstHeight)
            let spaceAbove = submenu.rowFrame.minY - minY
            let spaceBelow = (viewportSize.height - safeInsets.bottom - 12) - submenu.rowFrame.maxY
            let openAbove = spaceAbove >= subEstHeight + 6 || spaceAbove >= spaceBelow
            let rawX = submenu.rowFrame.minX
            let clampedX = min(max(12, rawX), max(12, viewportSize.width - subWidth - 12))
            let rawY = openAbove ? (submenu.rowFrame.minY - 6 - subEstHeight) : (submenu.rowFrame.maxY + 6)
            let clampedY = min(max(minY, rawY), maxY)

            ZStack(alignment: .topLeading) {
                Color.black
                    .opacity(isSubmenuPresented ? (colorScheme == .dark ? 0.24 : 0.06) : 0)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        closeFloatingSubmenu()
                    }

                VStack(spacing: 0) {
                    ForEach(Array(submenu.children.enumerated()), id: \.element.id) { idx, child in
                        if idx > 0 {
                            Rectangle()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07))
                                .frame(height: 0.5)
                                .padding(.leading, 16)
                        }
                        menuLeafRow(child, indented: false)
                    }
                }
                .padding(.vertical, 6)
                .frame(width: subWidth)
                .clipShape(shape)
                .modifier(LiquidGlassSurface(shape: shape, style: .menu))
                .overlay {
                    shape
                        .strokeBorder(
                            colorScheme == .dark
                                ? Color.white.opacity(0.24)
                                : Color.black.opacity(0.12),
                            lineWidth: 0.75
                        )
                        .allowsHitTesting(false)
                }
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.44 : 0.14),
                    radius: 6,
                    x: 0,
                    y: 2
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.58 : 0.24),
                    radius: 22,
                    x: 0,
                    y: 10
                )
                .blur(radius: (isSubmenuPresented || reduceMotion) ? 0 : 4)
                .scaleEffect(isSubmenuPresented ? 1.0 : 0.84, anchor: openAbove ? .bottom : .top)
                .opacity(isSubmenuPresented ? 1.0 : 0.0)
                .offset(x: clampedX, y: clampedY)
            }
            .frame(width: viewportSize.width, height: viewportSize.height, alignment: .topLeading)
        }
    }

    private func openFloatingSubmenu(parentId: UUID, children: [LiquidGlassMenuItem], rowFrame: CGRect) {
        submenuGeneration &+= 1
        let gen = submenuGeneration
        activeSubmenu = FloatingGlassSubmenu(parentId: parentId, children: children, rowFrame: rowFrame)
        isSubmenuPresented = false
        DispatchQueue.main.async {
            guard submenuGeneration == gen, activeSubmenu != nil else { return }
            withAnimation(openSpring) {
                isSubmenuPresented = true
            }
        }
    }

    private func closeFloatingSubmenu() {
        guard activeSubmenu != nil else { return }
        submenuGeneration &+= 1
        let gen = submenuGeneration
        let duration: Double = reduceMotion ? 0.10 : 0.16
        withAnimation(reduceMotion ? .easeOut(duration: duration) : .spring(response: 0.20, dampingFraction: 0.90)) {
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
