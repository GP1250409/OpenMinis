//
//  NagramSettingsChrome.swift
//  Minis-mod — Full-Screen Nagram Settings Chrome & System-Scale Iconography
//
//  Complements `NagramGroupedListStyle.swift` (26pt continuous grouped cards,
//  52pt min row height, 16pt side inset, 24pt section spacing) by providing:
//    1. `NagramSettingsIconBadge` / `NagramSettingsAssetIconBadge`: 29×29pt
//       continuous rounded-rectangle icon badges matching iOS System Settings
//       (29×29pt) and Nagram Settings (30×30pt), replacing the tiny 21×21pt
//       circles across Settings and secondary settings screens.
//    2. `NagramSettingsChrome`: installs a transparent navigation bar with the
//       Nagram Option-A top `NagramEdgeEffectUIView` feather veil directly on
//       `SettingsSheet`'s enclosing `UINavigationController`, automatically
//       covering the root Settings screen and every pushed secondary/tertiary
//       settings page without per-page boilerplate or duplicate cell swizzles.
//

import SwiftUI
import UIKit

// MARK: - Settings Iconography Metrics

// BEGIN NagramSettingsIconMetrics
enum NagramSettingsIconMetrics {
    /// Leading icon badge size matching iOS System Settings (29×29pt; Nagram 30×30pt).
    static let badgeSize: CGFloat = 29.0
    /// Continuous corner radius for the 29×29pt rounded-rectangle icon badge.
    static let badgeCornerRadius: CGFloat = 7.5
    /// Default SF Symbol point size inside the 29×29pt icon badge.
    static let symbolPointSize: CGFloat = 15.0
    /// Default asset glyph size inside the 29×29pt icon badge.
    static let assetGlyphSize: CGFloat = 16.0
}
// END NagramSettingsIconMetrics

// MARK: - System-Settings-Scale Icon Badges (29×29pt)

/// Unified 29×29pt continuous rounded-rectangle icon badge matching iOS System
/// Settings and Nagram Settings iconography.
struct NagramSettingsIconBadge: View {
    let systemName: String
    let color: Color
    var symbolSize: CGFloat = NagramSettingsIconMetrics.symbolPointSize

    var body: some View {
        ZStack {
            RoundedRectangle(
                cornerRadius: NagramSettingsIconMetrics.badgeCornerRadius,
                style: .continuous
            )
            .fill(color.gradient)
            Image(systemName: systemName)
                .font(.system(size: symbolSize, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(
            width: NagramSettingsIconMetrics.badgeSize,
            height: NagramSettingsIconMetrics.badgeSize
        )
    }
}

/// Asset-image variant for settings rows whose glyph comes from the asset catalog
/// (e.g. template icons such as `"ThinkingIcon"`).
struct NagramSettingsAssetIconBadge: View {
    let assetName: String
    let color: Color
    var glyphSize: CGFloat = NagramSettingsIconMetrics.assetGlyphSize

    var body: some View {
        ZStack {
            RoundedRectangle(
                cornerRadius: NagramSettingsIconMetrics.badgeCornerRadius,
                style: .continuous
            )
            .fill(color.gradient)
            Image(assetName)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .foregroundStyle(.white)
                .frame(width: glyphSize, height: glyphSize)
        }
        .frame(
            width: NagramSettingsIconMetrics.badgeSize,
            height: NagramSettingsIconMetrics.badgeSize
        )
    }
}

// MARK: - Full-Screen Settings Top Chrome (NavigationStack Root + All Secondary Screens)

/// Applied to `SettingsSheet`'s root `NavigationStack`.
/// On iOS 16–25 when legacy Liquid Glass is active, makes the settings
/// navigation bar transparent and installs a Nagram Option-A top feathered
/// `NagramEdgeEffectUIView` directly beneath `navigationBar`, so scrolling
/// grouped cards glide softly beneath the title bar across both Settings and
/// every pushed secondary settings page. Grouped card geometry (26pt corners,
/// 52pt min row height, 16pt inset, 24pt section spacing) is owned centrally
/// by `NagramGroupedListStyle.swift`.
struct NagramSettingsChrome: ViewModifier {
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var usesLegacyGlassNavFeather: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassEnabled
    }

    func body(content: Content) -> some View {
        let _ = colorScheme
        let _ = reduceTransparency
        content
            .background(
                NagramSettingsNavBackdropInstaller(enabled: usesLegacyGlassNavFeather)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            )
    }
}

private struct NagramSettingsNavBackdropInstaller: UIViewRepresentable {
    let enabled: Bool

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.styleEnabled = enabled
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.styleEnabled = enabled
        uiView.syncAttachment()
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.detach()
    }

    final class ProbeView: UIView {
        var styleEnabled: Bool = true
        private weak var attachedNav: UINavigationController?
        private var attachment: NagramSettingsNavBackdropAttachment?
        private var pendingRetryToken: Int = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                detach()
            } else {
                syncAttachment()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if window != nil && attachedNav == nil {
                syncAttachment()
            }
        }

        func syncAttachment() {
            guard window != nil else { return }
            guard let nav = findNavigationController() else {
                scheduleDiscoveryRetries()
                return
            }
            pendingRetryToken &+= 1
            if attachedNav !== nav {
                detach()
                attachedNav = nav
                attachment = NagramSettingsNavBackdropAttachment(nav: nav, enabled: styleEnabled)
            } else {
                attachment?.apply(enabled: styleEnabled)
            }
        }

        private func scheduleDiscoveryRetries() {
            pendingRetryToken &+= 1
            let token = pendingRetryToken
            let delays: [TimeInterval] = [0.0, 0.05, 0.15]
            for delay in delays {
                let work: @Sendable () -> Void = { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.pendingRetryToken == token, self.window != nil else { return }
                        if let nav = self.findNavigationController() {
                            self.pendingRetryToken &+= 1
                            if self.attachedNav !== nav {
                                self.detach()
                                self.attachedNav = nav
                                self.attachment = NagramSettingsNavBackdropAttachment(nav: nav, enabled: self.styleEnabled)
                            } else {
                                self.attachment?.apply(enabled: self.styleEnabled)
                            }
                        }
                    }
                }
                if delay == 0.0 {
                    DispatchQueue.main.async(execute: work)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
                }
            }
        }

        func detach() {
            pendingRetryToken &+= 1
            attachment?.teardown()
            attachment = nil
            attachedNav = nil
        }

        /// Resolves `SettingsSheet`'s `UINavigationController` whether this probe sits
        /// inside the stack (walk up responder chain) OR on the outer `NavigationStack`
        /// wrapper (walk down the hosting `UIViewController`'s `children` via BFS so
        /// the probe stays alive across every secondary/tertiary push & pop).
        private func findNavigationController() -> UINavigationController? {
            var firstHostVC: UIViewController?
            var responder: UIResponder? = next
            while let current = responder {
                if let nav = current as? UINavigationController {
                    return nav
                }
                if let vc = current as? UIViewController {
                    if let nav = vc.navigationController {
                        return nav
                    }
                    if firstHostVC == nil {
                        firstHostVC = vc
                    }
                }
                responder = current.next
            }
            if let host = firstHostVC {
                return Self.findDescendantNavigationController(in: host)
            }
            return nil
        }

        private static func findDescendantNavigationController(in root: UIViewController) -> UINavigationController? {
            var queue: [UIViewController] = root.children
            var index = 0
            while index < queue.count {
                let vc = queue[index]
                index += 1
                if let nav = vc as? UINavigationController {
                    return nav
                }
                if !vc.children.isEmpty {
                    queue.append(contentsOf: vc.children)
                }
            }
            return nil
        }
    }
}

@MainActor
private final class NagramSettingsNavBackdropAttachment {
    weak var nav: UINavigationController?
    private var enabled: Bool = false
    private var edgeEffectView: NagramEdgeEffectUIView?
    private var transparentAppearance: UINavigationBarAppearance?
    private var savedStandardAppearance: UINavigationBarAppearance?
    private var savedScrollEdgeAppearance: UINavigationBarAppearance?
    private var savedCompactAppearance: UINavigationBarAppearance?
    private var savedCompactScrollEdgeAppearance: UINavigationBarAppearance?
    private var hasSavedAppearance = false
    private nonisolated(unsafe) var observations: [NSKeyValueObservation] = []
    private nonisolated(unsafe) var settingsObserver: NSObjectProtocol?

    init(nav: UINavigationController, enabled: Bool) {
        self.nav = nav
        self.enabled = enabled
        installObservers(on: nav)
        apply(enabled: enabled)
    }

    deinit {
        observations.forEach { $0.invalidate() }
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
    }

    private func installObservers(on nav: UINavigationController) {
        let bar = nav.navigationBar
        observations = [
            bar.observe(\.frame, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
            bar.observe(\.bounds, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
            bar.observe(\.center, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
            bar.observe(\.isHidden, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
            bar.observe(\.alpha, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
            nav.view.observe(\.bounds, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
        ]
        settingsObserver = NotificationCenter.default.addObserver(
            forName: LiquidGlassLegacySettings.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.apply(enabled: LiquidGlassLegacySettings.isEnabledNow)
            }
        }
    }

    private func ensureTransparentAppearance(on bar: UINavigationBar) {
        let transparent = transparentAppearance ?? {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithTransparentBackground()
            appearance.shadowColor = .clear
            appearance.backgroundColor = .clear
            transparentAppearance = appearance
            return appearance
        }()
        if bar.standardAppearance !== transparent {
            bar.standardAppearance = transparent
        }
        if bar.scrollEdgeAppearance !== transparent {
            bar.scrollEdgeAppearance = transparent
        }
        if bar.compactAppearance !== transparent {
            bar.compactAppearance = transparent
        }
        if bar.compactScrollEdgeAppearance !== transparent {
            bar.compactScrollEdgeAppearance = transparent
        }
    }

    func apply(enabled: Bool) {
        self.enabled = enabled
        guard let nav else { return }
        let bar = nav.navigationBar

        if enabled {
            if !hasSavedAppearance {
                savedStandardAppearance = bar.standardAppearance
                savedScrollEdgeAppearance = bar.scrollEdgeAppearance
                savedCompactAppearance = bar.compactAppearance
                savedCompactScrollEdgeAppearance = bar.compactScrollEdgeAppearance
                hasSavedAppearance = true
            }
            ensureTransparentAppearance(on: bar)

            if edgeEffectView == nil {
                let v = NagramEdgeEffectUIView()
                v.edge = .top
                v.featherHeight = 80
                v.blurEnabled = true
                v.usesChatWallpaper = false
                v.solidColorProvider = { .systemGroupedBackground }
                edgeEffectView = v
            }
            if let v = edgeEffectView {
                if v.superview !== nav.view {
                    nav.view.insertSubview(v, belowSubview: bar)
                }
                layoutBackdrop()
            }
        } else {
            if hasSavedAppearance {
                if let std = savedStandardAppearance { bar.standardAppearance = std }
                bar.scrollEdgeAppearance = savedScrollEdgeAppearance
                bar.compactAppearance = savedCompactAppearance
                bar.compactScrollEdgeAppearance = savedCompactScrollEdgeAppearance
            }
            edgeEffectView?.isHidden = true
        }
    }

    func teardown() {
        apply(enabled: false)
        edgeEffectView?.removeFromSuperview()
        edgeEffectView = nil
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
            self.settingsObserver = nil
        }
    }

    func layoutBackdrop() {
        guard enabled, let nav, let v = edgeEffectView else { return }
        let bar = nav.navigationBar
        ensureTransparentAppearance(on: bar)
        let shouldHide = nav.isNavigationBarHidden || bar.isHidden || bar.alpha < 0.01
        if v.isHidden != shouldHide {
            v.isHidden = shouldHide
        }
        guard !shouldHide else { return }
        let width = nav.view.bounds.width
        guard width > 1 else { return }
        let barBottom = bar.frame.maxY > 1 ? bar.frame.maxY : (nav.view.safeAreaInsets.top + 44)
        let targetFrame = CGRect(x: 0, y: 0, width: width, height: barBottom + 24)
        if abs(v.frame.width - targetFrame.width) > 0.5
            || abs(v.frame.height - targetFrame.height) > 0.5
            || abs(v.frame.minY - targetFrame.minY) > 0.5 {
            v.frame = targetFrame
        }
        if let barIdx = nav.view.subviews.firstIndex(of: bar),
           let vIdx = nav.view.subviews.firstIndex(of: v) {
            if vIdx != barIdx - 1 {
                nav.view.insertSubview(v, belowSubview: bar)
            }
        } else if v.superview !== nav.view {
            nav.view.insertSubview(v, belowSubview: bar)
        }
        v.refresh()
    }
}
