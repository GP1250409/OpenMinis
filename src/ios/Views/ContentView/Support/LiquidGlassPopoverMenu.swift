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
    var action: (() -> Void)? = nil
}

struct LiquidGlassMenuSection: Identifiable {
    let id = UUID()
    let items: [LiquidGlassMenuItem]
}

// MARK: - Presenter

@MainActor
enum LiquidGlassPopoverMenu {
    private static weak var activeController: UIViewController?

    /// Presents a Telegram-style Liquid Glass dropdown menu anchored near the
    /// top-right (default) or top-leading navigation bar corner.
    static func present(
        sections: [LiquidGlassMenuSection],
        alignment: Alignment = .topTrailing
    ) {
        guard !sections.isEmpty else { return }
        dismiss(animated: false)

        guard let topVC = findTopViewController() else { return }
        let haptic = UIImpactFeedbackGenerator(style: .light)
        haptic.impactOccurred()

        var dismissClosure: (() -> Void)?
        let rootView = LiquidGlassPopoverOverlayView(
            sections: sections,
            alignment: alignment,
            onDismiss: {
                dismissClosure?()
            }
        )
        let host = UIHostingController(rootView: rootView)
        host.view.backgroundColor = .clear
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
        guard let vc = activeController else { return }
        activeController = nil
        vc.dismiss(animated: animated)
    }

    private static func findTopViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
        let keyWindow = scenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

// MARK: - Popover Overlay View

private struct LiquidGlassPopoverOverlayView: View {
    let sections: [LiquidGlassMenuSection]
    let alignment: Alignment
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isPresented = false
    @State private var expandedSubmenuID: UUID?

    private var anchorPoint: UnitPoint {
        alignment == .topLeading ? .topLeading : .topTrailing
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: alignment) {
                // Subtle dimmed scrim — tap anywhere outside to dismiss.
                Color.black
                    .opacity(isPresented ? (colorScheme == .dark ? 0.28 : 0.08) : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissWithAnimation()
                    }

                // Floating Liquid Glass Menu Panel
                menuPanel(maxHeight: max(220, geo.size.height * 0.66))
                    .frame(width: 252)
                    .padding(.top, 52)
                    .padding(.horizontal, 12)
                    .scaleEffect(isPresented ? 1.0 : 0.86, anchor: anchorPoint)
                    .opacity(isPresented ? 1.0 : 0.0)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                isPresented = true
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

    @ViewBuilder
    private func menuPanel(maxHeight: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let menuContent = VStack(spacing: 0) {
            ForEach(Array(sections.enumerated()), id: \.element.id) { sectionIdx, section in
                if sectionIdx > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.09))
                        .frame(height: 5)
                        .opacity(0.45)
                }
                ForEach(Array(section.items.enumerated()), id: \.element.id) { itemIdx, item in
                    if itemIdx > 0 {
                        Rectangle()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07))
                            .frame(height: 0.5)
                            .padding(.leading, 16)
                    }
                    menuRow(item)
                }
            }
        }
        .padding(.vertical, 6)

        // Pure VStack when items fit (zero extra space on iOS 16); only wrap in
        // ScrollView when the estimated height actually exceeds `maxHeight`.
        let estimatedHeight = CGFloat(estimatedRowCount) * 46
            + CGFloat(max(0, sections.count - 1)) * 5
            + 16

        Group {
            if estimatedHeight > maxHeight {
                ScrollView(.vertical, showsIndicators: false) {
                    menuContent
                }
                .frame(height: maxHeight)
            } else {
                menuContent
            }
        }
        .clipShape(shape)
        .modifier(LiquidGlassSurface(shape: shape, style: .menu))
    }

    @ViewBuilder
    private func menuRow(_ item: LiquidGlassMenuItem) -> some View {
        if let children = item.children, !children.isEmpty {
            let isExpanded = expandedSubmenuID == item.id
            VStack(spacing: 0) {
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        expandedSubmenuID = isExpanded ? nil : item.id
                    }
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title)
                                .font(.system(size: 16, weight: .regular))
                                .foregroundStyle(Color(UIColor.label))
                            if let subtitle = item.subtitle, !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(UIColor.secondaryLabel))
                            }
                        }
                        Spacer(minLength: 8)
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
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

                if isExpanded {
                    VStack(spacing: 0) {
                        ForEach(children) { child in
                            Rectangle()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))
                                .frame(height: 0.5)
                                .padding(.leading, 28)
                            menuLeafRow(child, indented: true)
                        }
                    }
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03))
                    .transition(.opacity.combined(with: .move(edge: .top)))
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

    private func dismissWithAnimation(after: (() -> Void)? = nil) {
        withAnimation(.easeOut(duration: 0.16)) {
            isPresented = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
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
