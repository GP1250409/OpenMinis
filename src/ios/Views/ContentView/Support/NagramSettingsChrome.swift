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

import ObjectiveC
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
    /// Diameter of the unified `<` circular glass back capsule in settings nav bars,
    /// matching Nagram-iOS and `LiquidGlassNavBarMetrics.toolbarCapsuleDiameter` (44pt).
    static let backCapsuleDiameter: CGFloat = LiquidGlassNavBarMetrics.toolbarCapsuleDiameter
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

private struct NagramSettingsChromeActiveKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    /// True inside full-screen Settings (`NagramSettingsChrome(installsTopFeather: true)`),
    /// allowing `.nagramSettingsTrailingBar` to mount zero-delay per-page trailing
    /// glass capsules inside each controller's own view (matching Nagram's per-VC
    /// `NavigationBar`) while falling back to standard `.toolbar` elsewhere.
    var nagramSettingsChromeActive: Bool {
        get { self[NagramSettingsChromeActiveKey.self] }
        set { self[NagramSettingsChromeActiveKey.self] = newValue }
    }
}

/// Applied to `SettingsSheet`'s root `NavigationStack`.
/// On iOS 16–25 when legacy Liquid Glass is active, makes the settings
/// navigation bar transparent and installs a Nagram Option-A top feathered
/// `NagramEdgeEffectUIView` on each controller's view beneath its own trailing
/// capsules, so scrolling grouped cards glide softly beneath the title bar and
/// trailing capsules slide in/out with each page at 0ms delay (matching Nagram).
/// Grouped card geometry (26pt corners, 52pt min row height, 16pt inset, 24pt
/// section spacing) is owned centrally by `NagramGroupedListStyle.swift`.
struct NagramSettingsChrome: ViewModifier {
    var installsTopFeather: Bool = true
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @ObservedObject private var themeStore = AppThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var usesLegacyGlassNavFeather: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassEnabled
    }

    func body(content: Content) -> some View {
        let _ = colorScheme
        let _ = reduceTransparency
        let theme = themeStore.current
        content
            .environment(\.appTheme, theme)
            .environment(\.nagramSettingsChromeActive, installsTopFeather)
            .tint(theme.isDefault ? nil : theme.controlTint)
            .background(
                NagramSettingsNavBackdropInstaller(
                    enabled: usesLegacyGlassNavFeather,
                    installsTopFeather: installsTopFeather
                )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            )
    }
}

// MARK: - Nagram Per-Page Trailing Navigation Capsules (Zero-Delay Push/Pop)

extension View {
    /// Mounts trailing navigation-bar controls directly on the owning
    /// `UIViewController.view` (above its per-page top feather veil, aligned
    /// symmetrically with `<` at 16pt trailing / 44pt nav bar center) on
    /// iOS 16–25 when Settings Liquid Glass is enabled.
    ///
    /// Completely bypasses iOS 16 `NavigationStack`'s async `ToolbarBridge`
    /// (`UINavigationItem.rightBarButtonItems` post-transition delay) so
    /// trailing capsules slide in and out with each page at 0ms delay — matching
    /// Nagram's per-controller `NavigationBar`. Automatically falls back to
    /// standard `.toolbar { ToolbarItem(placement: .topBarTrailing) }` on
    /// iOS 26+, when Liquid Glass is OFF, or outside full-screen Settings.
    func nagramSettingsTrailingBar<Trailing: View>(
        @ViewBuilder _ content: @escaping () -> Trailing
    ) -> some View {
        modifier(NagramSettingsTrailingBarModifier(trailing: content))
    }
}

private struct NagramSettingsTrailingBarModifier<Trailing: View>: ViewModifier {
    let trailing: () -> Trailing
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @Environment(\.nagramSettingsChromeActive) private var chromeActive
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var appTheme
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var layoutDirection

    private var usesPerPageTrailingHost: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassEnabled && chromeActive
    }

    func body(content: Content) -> some View {
        let erased = AnyView(content)
        if usesPerPageTrailingHost {
            let hosted = AnyView(
                HStack(spacing: 8) {
                    trailing()
                }
                .buttonStyle(.plain)
                .environment(\.colorScheme, colorScheme)
                .environment(\.appTheme, appTheme)
                .environment(\.locale, locale)
                .environment(\.layoutDirection, layoutDirection)
                .fixedSize()
                .ignoresSafeArea()
            )
            erased
                .background(
                    NagramSettingsTrailingHostProbe(content: hosted)
                        .frame(width: 0, height: 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                )
        } else {
            erased
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        HStack(spacing: 8) {
                            trailing()
                        }
                    }
                }
        }
    }
}

/// Pure-UIKit container mounted directly on a Settings page's `UIViewController.view`
/// above its per-page `NagramEdgeEffectUIView`, hosting the page's trailing
/// SwiftUI glass capsules so they slide natively with the page at 0ms delay.
@MainActor
final class NagramSettingsTrailingHostView: UIView {
    let hostingController: UIHostingController<AnyView>
    private weak var ownerVC: UIViewController?

    init(rootView: AnyView) {
        let hc = UIHostingController(rootView: rootView)
        hc.view.backgroundColor = .clear
        hc.view.isOpaque = false
        hc.view.clipsToBounds = false
        if #available(iOS 16.4, *) {
            hc.safeAreaRegions = []
        }
        self.hostingController = hc
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = true
        addSubview(hc.view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func update(rootView: AnyView) {
        hostingController.rootView = rootView
        syncGlassLightShadowSuppression()
    }

    func attach(to vc: UIViewController) {
        if ownerVC !== vc {
            detach()
            ownerVC = vc
            vc.addChild(hostingController)
            vc.view.addSubview(self)
            hostingController.didMove(toParent: vc)
            NagramSettingsNavRegistry.registerTrailingHost(self, for: vc)
        } else if superview !== vc.view {
            vc.view.addSubview(self)
        }
        syncGlassLightShadowSuppression()
    }

    func detach() {
        if let ownerVC {
            NagramSettingsNavRegistry.unregisterTrailingHost(self, for: ownerVC)
        }
        if hostingController.parent != nil {
            hostingController.willMove(toParent: nil)
            removeFromSuperview()
            hostingController.removeFromParent()
        } else {
            removeFromSuperview()
        }
        ownerVC = nil
    }

    func layout(in containerView: UIView, navBarMidYInContainer: CGFloat, sideInset: CGFloat) {
        let containerWidth = containerView.bounds.width
        guard containerWidth > 1 else { return }
        let maxW = max(44.0, containerWidth * 0.55)
        let d = NagramSettingsIconMetrics.backCapsuleDiameter
        let fitted = hostingController.sizeThatFits(in: CGSize(width: maxW, height: d))
        let hasVisibleContent = fitted.width > 1.0 && fitted.height > 1.0
        if isHidden != !hasVisibleContent {
            isHidden = !hasVisibleContent
        }
        guard hasVisibleContent else { return }
        let w = min(maxW, max(d, ceil(fitted.width)))
        let h = max(d, ceil(fitted.height))
        let isRTL = containerView.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let x = isRTL ? sideInset : max(0.0, containerWidth - sideInset - w)
        let y = round((navBarMidYInContainer - h * 0.5) * 2.0) * 0.5
        let targetFrame = CGRect(x: x, y: y, width: w, height: h)
        if abs(frame.origin.x - targetFrame.origin.x) > 0.25
            || abs(frame.origin.y - targetFrame.origin.y) > 0.25
            || abs(frame.width - targetFrame.width) > 0.25
            || abs(frame.height - targetFrame.height) > 0.25 {
            UIView.performWithoutAnimation {
                frame = targetFrame
                hostingController.view.frame = bounds
                hostingController.view.layoutIfNeeded()
            }
        } else if hostingController.view.frame != bounds {
            UIView.performWithoutAnimation {
                hostingController.view.frame = bounds
                hostingController.view.layoutIfNeeded()
            }
        }
        syncGlassLightShadowSuppression()
    }

    func syncGlassLightShadowSuppression() {
        var queue: [UIView] = subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if let glass = current as? NagramGlassUIView {
                if !glass.suppressesShadowInLightMode {
                    glass.suppressesShadowInLightMode = true
                }
                if glass.bounds.width > 0.5 && glass.bounds.height > 0.5 {
                    glass.layoutIfNeeded()
                }
                continue
            }
            queue.append(contentsOf: current.subviews)
        }
    }
}

private struct NagramSettingsTrailingHostProbe: UIViewRepresentable {
    let content: AnyView

    final class ProbeView: UIView {
        var hostView: NagramSettingsTrailingHostView?
        private weak var attachedVC: UIViewController?

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            if superview != nil {
                syncAttachment()
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                syncAttachment()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            syncAttachment()
        }

        func update(content: AnyView) {
            if let hostView {
                hostView.update(rootView: content)
            } else {
                hostView = NagramSettingsTrailingHostView(rootView: content)
            }
            syncAttachment()
        }

        func syncAttachment() {
            guard let hostView, let vc = findOwningPageViewController() else { return }
            attachedVC = vc
            hostView.attach(to: vc)
            if let nav = vc.navigationController {
                NagramSettingsNavRegistry.syncIfManaged(nav)
            } else {
                let topInset = vc.view.safeAreaInsets.top > 0 ? vc.view.safeAreaInsets.top : (window?.safeAreaInsets.top ?? 47.0)
                hostView.layout(in: vc.view, navBarMidYInContainer: topInset + 22.0, sideInset: 16.0)
                vc.view.bringSubviewToFront(hostView)
            }
        }

        func detach() {
            hostView?.detach()
            hostView = nil
            attachedVC = nil
        }

        private func findOwningPageViewController() -> UIViewController? {
            var responder: UIResponder? = next
            var firstVC: UIViewController?
            while let current = responder {
                if let vc = current as? UIViewController {
                    if vc is UINavigationController {
                        return firstVC
                    }
                    if vc.parent is UINavigationController {
                        return vc
                    }
                    if firstVC == nil {
                        firstVC = vc
                    }
                }
                responder = current.next
            }
            return firstVC
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.isHidden = true
        v.isUserInteractionEnabled = false
        v.update(content: content)
        return v
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.update(content: content)
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.detach()
    }
}

private struct NagramSettingsNavBackdropInstaller: UIViewRepresentable {
    let enabled: Bool
    let installsTopFeather: Bool

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.styleEnabled = enabled
        view.installsTopFeather = installsTopFeather
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.styleEnabled = enabled
        uiView.installsTopFeather = installsTopFeather
        uiView.syncAttachment()
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.detach()
    }

    final class ProbeView: UIView {
        var styleEnabled: Bool = true
        var installsTopFeather: Bool = true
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
                attachment = NagramSettingsNavBackdropAttachment(
                    nav: nav,
                    enabled: styleEnabled,
                    installsTopFeather: installsTopFeather
                )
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
                                self.attachment = NagramSettingsNavBackdropAttachment(
                                    nav: nav,
                                    enabled: self.styleEnabled,
                                    installsTopFeather: self.installsTopFeather
                                )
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

        /// Resolves `SettingsSheet` or modal sheet's `UINavigationController`
        /// whether this probe sits inside the stack (walk up responder chain,
        /// stopping at any modal presentation boundary) OR on the outer
        /// `NavigationStack` wrapper (walk down the hosting `UIViewController`'s
        /// `children` via BFS so the probe stays alive across every push & pop).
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
                    if vc.presentingViewController != nil {
                        break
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

// MARK: - Unified Circular Glass Back Button (All Pushed Settings Pages)

/// Pure-UIKit 44×44pt circular Liquid Glass `<` back button for all pushed
/// secondary/tertiary screens inside `SettingsSheet`'s `NavigationStack` on
/// iOS 16–25. Replaces the legacy `< Settings` / `< Providers` blue text back
/// button with a clean Nagram-style `<` glass circle matching home/chat/Nagram
/// 44pt capsules with spring lift feedback.
final class NagramSettingsBackCapsuleButton: UIControl {
    private let glassView = NagramGlassUIView()
    private let chevronView = UIImageView()
    private var touchAnimator: NagramTouchAnimator?
    private nonisolated(unsafe) var themeObserver: NSObjectProtocol?
    private let onTap: () -> Void

    init(usesAutoLayoutSize: Bool = true, onTap: @escaping () -> Void) {
        self.onTap = onTap
        let d = NagramSettingsIconMetrics.backCapsuleDiameter
        super.init(frame: CGRect(x: 0, y: 0, width: d, height: d))

        backgroundColor = .clear
        clipsToBounds = false
        if usesAutoLayoutSize {
            translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                widthAnchor.constraint(equalToConstant: d),
                heightAnchor.constraint(equalToConstant: d),
            ])
        } else {
            translatesAutoresizingMaskIntoConstraints = true
        }

        glassView.cornerMode = .capsule
        glassView.showsShadow = true
        glassView.suppressesShadowInLightMode = true
        glassView.isUserInteractionEnabled = false
        addSubview(glassView)

        let cfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        chevronView.image = UIImage(systemName: "chevron.left", withConfiguration: cfg)
        chevronView.tintColor = NagramOpticsThemeBridge.primaryTextColor()
        chevronView.contentMode = .center
        chevronView.isUserInteractionEnabled = false
        addSubview(chevronView)

        themeObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.themeDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.chevronView.tintColor = NagramOpticsThemeBridge.primaryTextColor()
            }
        }

        isAccessibilityElement = true
        accessibilityTraits = [.button]
        accessibilityLabel = AppLocalized("Back")

        touchAnimator = NagramTouchAnimator(targetView: self, pressedScale: 1.08)
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let themeObserver { NotificationCenter.default.removeObserver(themeObserver) }
    }

    override var intrinsicContentSize: CGSize {
        let d = NagramSettingsIconMetrics.backCapsuleDiameter
        return CGSize(width: d, height: d)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glassView.frame = bounds
        // Optical -0.5pt shift centers `<` inside the circular glass silhouette.
        chevronView.frame = CGRect(
            x: -0.5,
            y: 0,
            width: bounds.width,
            height: bounds.height
        )
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // Expand interactive hit slop to 44×44pt around the 34×34pt visual circle.
        let pad = max(0, (44.0 - min(bounds.width, bounds.height)) * 0.5)
        return bounds.insetBy(dx: -pad, dy: -pad).contains(point)
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            touchAnimator?.updateTracking(isHighlighted, animated: true)
            let targetAlpha: CGFloat = isHighlighted ? 0.6 : 1.0
            UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.chevronView.alpha = targetAlpha
            }
        }
    }

    @objc private func handleTap() {
        onTap()
    }
}

/// Invisible `44×1pt` leading placeholder placed in pushed controllers'
/// `leftBarButtonItems` so UIKit reserves the left `44pt` title margin without
/// rendering per-VC back capsules that cross-fade or drop during transitions.
/// The actual `<` glass capsule is rendered persistently on `UINavigationBar`.
final class NagramSettingsBackSpacerView: UIView {
    init() {
        let d = NagramSettingsIconMetrics.backCapsuleDiameter
        super.init(frame: CGRect(x: 0, y: 0, width: d, height: 1))
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: d),
            heightAnchor.constraint(equalToConstant: 1),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        CGSize(width: NagramSettingsIconMetrics.backCapsuleDiameter, height: 1)
    }
}

/// Keeps `UINavigationController.interactivePopGestureRecognizer` working when
/// pushed settings controllers hide the system back button in favor of
/// `NagramSettingsBackCapsuleButton`, while yielding to direct `UISlider` drags.
@MainActor
private final class NagramSettingsPopGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var nav: UINavigationController?
    weak var previousDelegate: UIGestureRecognizerDelegate?

    init(nav: UINavigationController, previousDelegate: UIGestureRecognizerDelegate?) {
        self.nav = nav
        self.previousDelegate = previousDelegate
        super.init()
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let nav else { return false }
        guard gestureRecognizer.isEnabled else { return false }
        guard nav.viewControllers.count > 1 else { return false }
        guard nav.transitionCoordinator == nil else { return false }
        if let navView = nav.view {
            let pt = gestureRecognizer.location(in: navView)
            if let hit = navView.hitTest(pt, with: nil), hit is UISlider {
                return false
            }
        }
        return true
    }
}

/// Lightweight bridge allowing `NagramGroupedListStyle`'s `UISearchBar` hooks
/// to notify an attached `NagramSettingsChrome` immediately when search
/// activation state changes, keeping the persistent `<` capsule synchronized.
@MainActor
enum NagramSettingsChromeBridge {
    static func syncSearchState(on bar: UINavigationBar) {
        NagramSettingsNavRegistry.syncBarIfManaged(bar)
    }
}

/// Scoped O(1) registry associating only `SettingsSheet`'s `UINavigationController`
/// with its `NagramSettingsNavBackdropAttachment`, so non-settings navigation
/// controllers incur a single pointer lookup and zero side effects.
@MainActor
private enum NagramSettingsNavRegistry {
    private final class WeakAttachmentBox: NSObject {
        weak var attachment: NagramSettingsNavBackdropAttachment?
        init(_ attachment: NagramSettingsNavBackdropAttachment) {
            self.attachment = attachment
        }
    }

    private final class ManagedNavItemBox: NSObject {
        weak var attachment: NagramSettingsNavBackdropAttachment?
        weak var vc: UIViewController?
        init(attachment: NagramSettingsNavBackdropAttachment, vc: UIViewController) {
            self.attachment = attachment
            self.vc = vc
        }
    }

    private final class WeakTrailingHostBox: NSObject {
        weak var host: NagramSettingsTrailingHostView?
        init(_ host: NagramSettingsTrailingHostView) {
            self.host = host
        }
    }

    private static var didSwizzle = false
    nonisolated(unsafe) private static var attachmentKey: UInt8 = 0
    nonisolated(unsafe) private static var barAttachmentKey: UInt8 = 0
    nonisolated(unsafe) private static var managedNavItemKey: UInt8 = 0
    nonisolated(unsafe) private static var trailingHostKey: UInt8 = 0

    static func registerTrailingHost(_ host: NagramSettingsTrailingHostView, for vc: UIViewController) {
        objc_setAssociatedObject(vc, &trailingHostKey, WeakTrailingHostBox(host), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func unregisterTrailingHost(_ host: NagramSettingsTrailingHostView, for vc: UIViewController) {
        if let box = objc_getAssociatedObject(vc, &trailingHostKey) as? WeakTrailingHostBox,
           box.host === host {
            objc_setAssociatedObject(vc, &trailingHostKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    static func trailingHost(for vc: UIViewController) -> NagramSettingsTrailingHostView? {
        (objc_getAssociatedObject(vc, &trailingHostKey) as? WeakTrailingHostBox)?.host
    }

    static func shouldPassThroughNavBarHit(_ hit: UIView, at point: CGPoint, in bar: UINavigationBar) -> Bool {
        if #available(iOS 26.0, *) { return false }
        guard let box = objc_getAssociatedObject(bar, &barAttachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment,
              let nav = attachment.nav else {
            return false
        }
        return attachment.shouldPassThroughNavBarHit(hit, at: point, in: bar, nav: nav)
    }

    static func register(_ attachment: NagramSettingsNavBackdropAttachment, for nav: UINavigationController) {
        installHooksIfNeeded()
        let box = WeakAttachmentBox(attachment)
        objc_setAssociatedObject(nav, &attachmentKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        objc_setAssociatedObject(nav.navigationBar, &barAttachmentKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func unregister(for nav: UINavigationController) {
        objc_setAssociatedObject(nav, &attachmentKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        objc_setAssociatedObject(nav.navigationBar, &barAttachmentKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func registerNavItem(
        _ navItem: UINavigationItem,
        vc: UIViewController,
        attachment: NagramSettingsNavBackdropAttachment
    ) {
        installHooksIfNeeded()
        objc_setAssociatedObject(
            navItem,
            &managedNavItemKey,
            ManagedNavItemBox(attachment: attachment, vc: vc),
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
    }

    static func unregisterNavItem(_ navItem: UINavigationItem) {
        objc_setAssociatedObject(navItem, &managedNavItemKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func snapshotTrailingButtonsBeforeTransition(on nav: UINavigationController) {
        if #available(iOS 26.0, *) { return }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.snapshotTrailingButtonsBeforeTransition(in: nav)
    }

    static func prepareBeforePush(_ viewController: UIViewController, on nav: UINavigationController) {
        if #available(iOS 26.0, *) { return }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.prepareBeforePush(viewController, in: nav)
    }

    static func prepareBeforeSetViewControllers(_ viewControllers: [UIViewController], on nav: UINavigationController) {
        if #available(iOS 26.0, *) { return }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.prepareBeforeSetViewControllers(viewControllers, in: nav)
    }

    static func shouldSuppressBackButton(for navItem: UINavigationItem) -> Bool {
        if #available(iOS 26.0, *) { return false }
        guard let box = objc_getAssociatedObject(navItem, &managedNavItemKey) as? ManagedNavItemBox,
              let attachment = box.attachment,
              let vc = box.vc else {
            return false
        }
        return attachment.shouldInterceptNavItem(for: vc)
    }

    static func sanitizedLeftBarButtonItems(
        _ items: [UIBarButtonItem]?,
        for navItem: UINavigationItem
    ) -> [UIBarButtonItem]? {
        if #available(iOS 26.0, *) { return nil }
        guard let box = objc_getAssociatedObject(navItem, &managedNavItemKey) as? ManagedNavItemBox,
              let attachment = box.attachment,
              let vc = box.vc,
              attachment.shouldInterceptNavItem(for: vc) else {
            return nil
        }
        return attachment.sanitizedLeftBarButtonItems(items, for: vc, navItem: navItem)
    }

    static func syncIfManaged(_ nav: UINavigationController) {
        if #available(iOS 26.0, *) { return }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.syncBackButtons()
        attachment.layoutBackdrop()
    }

    static func syncBarIfManaged(_ bar: UINavigationBar) {
        if #available(iOS 26.0, *) { return }
        guard let box = objc_getAssociatedObject(bar, &barAttachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment,
              let nav = attachment.nav else {
            return
        }
        attachment.layoutPersistentBackButton(in: nav)
        attachment.syncNavBarGlassCapsulesIfEnabled(on: bar)
    }

    static func handleStackTransition(
        on nav: UINavigationController,
        previousCount: Int,
        animated: Bool
    ) {
        if #available(iOS 26.0, *) { return }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.handleStackTransition(on: nav, previousCount: previousCount, animated: animated)
    }

    private static func installHooksIfNeeded() {
        if #available(iOS 26.0, *) { return }
        guard !didSwizzle else { return }
        didSwizzle = true

        swizzle(
            on: UINavigationController.self,
            original: #selector(UINavigationController.pushViewController(_:animated:)),
            replacement: #selector(UINavigationController.nagramSettings_pushViewController(_:animated:))
        )
        swizzle(
            on: UINavigationController.self,
            original: #selector(UINavigationController.popViewController(animated:)),
            replacement: #selector(UINavigationController.nagramSettings_popViewController(animated:))
        )
        swizzle(
            on: UINavigationController.self,
            original: #selector(UINavigationController.popToViewController(_:animated:)),
            replacement: #selector(UINavigationController.nagramSettings_popToViewController(_:animated:))
        )
        swizzle(
            on: UINavigationController.self,
            original: #selector(UINavigationController.popToRootViewController(animated:)),
            replacement: #selector(UINavigationController.nagramSettings_popToRootViewController(animated:))
        )
        swizzle(
            on: UINavigationController.self,
            original: #selector(UINavigationController.setViewControllers(_:animated:)),
            replacement: #selector(UINavigationController.nagramSettings_setViewControllers(_:animated:))
        )
        swizzle(
            on: UINavigationController.self,
            original: #selector(UINavigationController.viewWillLayoutSubviews),
            replacement: #selector(UINavigationController.nagramSettings_viewWillLayoutSubviews)
        )
        swizzle(
            on: UINavigationBar.self,
            original: #selector(UINavigationBar.layoutSubviews),
            replacement: #selector(UINavigationBar.nagramSettings_layoutSubviews)
        )
        swizzle(
            on: UINavigationBar.self,
            original: #selector(UIView.hitTest(_:with:)),
            replacement: #selector(UINavigationBar.nagramSettings_hitTest(_:with:))
        )
        // Synchronous UINavigationItem guards eliminate 1–2 frame `< Settings` /
        // `< AI Providers` flashes when SwiftUI updates toolbar / `.searchable` items.
        swizzle(
            on: UINavigationItem.self,
            original: #selector(UINavigationItem.setHidesBackButton(_:animated:)),
            replacement: #selector(UINavigationItem.nagramSettings_setHidesBackButton(_:animated:))
        )
        swizzle(
            on: UINavigationItem.self,
            original: #selector(setter: UINavigationItem.hidesBackButton),
            replacement: #selector(UINavigationItem.nagramSettings_setHidesBackButtonDirect(_:))
        )
        swizzle(
            on: UINavigationItem.self,
            original: #selector(setter: UINavigationItem.leftItemsSupplementBackButton),
            replacement: #selector(UINavigationItem.nagramSettings_setLeftItemsSupplementBackButton(_:))
        )
        swizzle(
            on: UINavigationItem.self,
            original: #selector(UINavigationItem.setLeftBarButtonItems(_:animated:)),
            replacement: #selector(UINavigationItem.nagramSettings_setLeftBarButtonItems(_:animated:))
        )
        swizzle(
            on: UINavigationItem.self,
            original: #selector(setter: UINavigationItem.leftBarButtonItems),
            replacement: #selector(UINavigationItem.nagramSettings_setLeftBarButtonItemsDirect(_:))
        )
    }

    private static func swizzle(on targetClass: AnyClass, original: Selector, replacement: Selector) {
        guard let origMethod = class_getInstanceMethod(targetClass, original),
              let replMethod = class_getInstanceMethod(targetClass, replacement) else {
            return
        }
        let added = class_addMethod(
            targetClass,
            original,
            method_getImplementation(replMethod),
            method_getTypeEncoding(replMethod)
        )
        if added {
            class_replaceMethod(
                targetClass,
                replacement,
                method_getImplementation(origMethod),
                method_getTypeEncoding(origMethod)
            )
        } else {
            method_exchangeImplementations(origMethod, replMethod)
        }
    }
}

private extension UINavigationController {
    @objc func nagramSettings_pushViewController(_ viewController: UIViewController, animated: Bool) {
        let previousCount = viewControllers.count
        NagramSettingsNavRegistry.prepareBeforePush(viewController, on: self)
        self.nagramSettings_pushViewController(viewController, animated: animated)
        NagramSettingsNavRegistry.handleStackTransition(on: self, previousCount: previousCount, animated: animated)
    }

    @objc func nagramSettings_popViewController(animated: Bool) -> UIViewController? {
        let previousCount = viewControllers.count
        NagramSettingsNavRegistry.snapshotTrailingButtonsBeforeTransition(on: self)
        let popped = self.nagramSettings_popViewController(animated: animated)
        NagramSettingsNavRegistry.handleStackTransition(on: self, previousCount: previousCount, animated: animated)
        return popped
    }

    @objc func nagramSettings_popToViewController(_ viewController: UIViewController, animated: Bool) -> [UIViewController]? {
        let previousCount = viewControllers.count
        NagramSettingsNavRegistry.snapshotTrailingButtonsBeforeTransition(on: self)
        let popped = self.nagramSettings_popToViewController(viewController, animated: animated)
        NagramSettingsNavRegistry.handleStackTransition(on: self, previousCount: previousCount, animated: animated)
        return popped
    }

    @objc func nagramSettings_popToRootViewController(animated: Bool) -> [UIViewController]? {
        let previousCount = viewControllers.count
        NagramSettingsNavRegistry.snapshotTrailingButtonsBeforeTransition(on: self)
        let popped = self.nagramSettings_popToRootViewController(animated: animated)
        NagramSettingsNavRegistry.handleStackTransition(on: self, previousCount: previousCount, animated: animated)
        return popped
    }

    @objc func nagramSettings_setViewControllers(_ viewControllers: [UIViewController], animated: Bool) {
        let previousCount = self.viewControllers.count
        NagramSettingsNavRegistry.snapshotTrailingButtonsBeforeTransition(on: self)
        NagramSettingsNavRegistry.prepareBeforeSetViewControllers(viewControllers, on: self)
        self.nagramSettings_setViewControllers(viewControllers, animated: animated)
        NagramSettingsNavRegistry.handleStackTransition(on: self, previousCount: previousCount, animated: animated)
    }

    @objc func nagramSettings_viewWillLayoutSubviews() {
        self.nagramSettings_viewWillLayoutSubviews()
        NagramSettingsNavRegistry.syncIfManaged(self)
    }
}

private extension UINavigationBar {
    @objc func nagramSettings_layoutSubviews() {
        self.nagramSettings_layoutSubviews()
        NagramSettingsNavRegistry.syncBarIfManaged(self)
    }

    @objc func nagramSettings_hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = self.nagramSettings_hitTest(point, with: event)
        guard let hit else { return nil }
        if NagramSettingsNavRegistry.shouldPassThroughNavBarHit(hit, at: point, in: self) {
            return nil
        }
        return hit
    }
}

private extension UINavigationItem {
    @objc func nagramSettings_setHidesBackButton(_ hidesBackButton: Bool, animated: Bool) {
        if !hidesBackButton && NagramSettingsNavRegistry.shouldSuppressBackButton(for: self) {
            self.nagramSettings_setHidesBackButton(true, animated: false)
            return
        }
        self.nagramSettings_setHidesBackButton(hidesBackButton, animated: animated)
    }

    @objc func nagramSettings_setHidesBackButtonDirect(_ hidesBackButton: Bool) {
        if !hidesBackButton && NagramSettingsNavRegistry.shouldSuppressBackButton(for: self) {
            self.nagramSettings_setHidesBackButtonDirect(true)
            return
        }
        self.nagramSettings_setHidesBackButtonDirect(hidesBackButton)
    }

    @objc func nagramSettings_setLeftItemsSupplementBackButton(_ supplement: Bool) {
        if supplement && NagramSettingsNavRegistry.shouldSuppressBackButton(for: self) {
            self.nagramSettings_setLeftItemsSupplementBackButton(false)
            return
        }
        self.nagramSettings_setLeftItemsSupplementBackButton(supplement)
    }

    @objc func nagramSettings_setLeftBarButtonItems(_ items: [UIBarButtonItem]?, animated: Bool) {
        if let sanitized = NagramSettingsNavRegistry.sanitizedLeftBarButtonItems(items, for: self) {
            self.nagramSettings_setLeftBarButtonItems(sanitized, animated: animated)
            return
        }
        self.nagramSettings_setLeftBarButtonItems(items, animated: animated)
    }

    @objc func nagramSettings_setLeftBarButtonItemsDirect(_ items: [UIBarButtonItem]?) {
        if let sanitized = NagramSettingsNavRegistry.sanitizedLeftBarButtonItems(items, for: self) {
            self.nagramSettings_setLeftBarButtonItemsDirect(sanitized)
            return
        }
        self.nagramSettings_setLeftBarButtonItemsDirect(items)
    }
}

@MainActor
private final class NagramSettingsNavBackdropAttachment {
    private final class TrackedController {
        weak var vc: UIViewController?
        let savedHidesBackButton: Bool
        let savedLeftItemsSupplementBackButton: Bool
        var leftItemsObservation: NSKeyValueObservation?
        var hidesBackObservation: NSKeyValueObservation?
        var supplementBackObservation: NSKeyValueObservation?

        init(
            vc: UIViewController,
            savedHidesBackButton: Bool,
            savedLeftItemsSupplementBackButton: Bool
        ) {
            self.vc = vc
            self.savedHidesBackButton = savedHidesBackButton
            self.savedLeftItemsSupplementBackButton = savedLeftItemsSupplementBackButton
        }

        func invalidateObservations() {
            leftItemsObservation?.invalidate()
            leftItemsObservation = nil
            hidesBackObservation?.invalidate()
            hidesBackObservation = nil
            supplementBackObservation?.invalidate()
            supplementBackObservation = nil
        }
    }

    weak var nav: UINavigationController?
    private let installsTopFeather: Bool
    private var enabled: Bool = false
    private var perVCEdgeEffects: [ObjectIdentifier: NagramEdgeEffectUIView] = [:]
    private var persistentBackButton: NagramSettingsBackCapsuleButton?
    private var isAnimatingBackTransition = false
    private var transparentAppearance: UINavigationBarAppearance?
    private var savedStandardAppearance: UINavigationBarAppearance?
    private var savedScrollEdgeAppearance: UINavigationBarAppearance?
    private var savedCompactAppearance: UINavigationBarAppearance?
    private var savedCompactScrollEdgeAppearance: UINavigationBarAppearance?
    private var hasSavedAppearance = false
    private var popGestureDelegate: NagramSettingsPopGestureDelegate?
    private var trackedControllers: [ObjectIdentifier: TrackedController] = [:]
    private var pendingOutgoingTrailingButtonIds: Set<ObjectIdentifier> = []
    private var lastAppliedThemeRevision: String? = nil
    private var isMutatingNavItems = false
    private nonisolated(unsafe) var observations: [NSKeyValueObservation] = []
    private nonisolated(unsafe) var settingsObserver: NSObjectProtocol?
    private nonisolated(unsafe) var themeObserver: NSObjectProtocol?

    init(nav: UINavigationController, enabled: Bool, installsTopFeather: Bool = true) {
        self.nav = nav
        self.enabled = enabled
        self.installsTopFeather = installsTopFeather
        NagramSettingsNavRegistry.register(self, for: nav)
        installObservers(on: nav)
        apply(enabled: enabled)
    }

    deinit {
        observations.forEach { $0.invalidate() }
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
        if let themeObserver { NotificationCenter.default.removeObserver(themeObserver) }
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
            MainActor.assumeIsolated {
                self?.apply(
                    enabled: LiquidGlassLegacySettings.isEnabledNow,
                    animated: false
                )
            }
        }
        themeObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.themeDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncThemeColors()
            }
        }
    }

    private func syncThemeColors() {
        guard let nav else { return }
        let revision = NagramOpticsThemeBridge.themeRevision()
        guard lastAppliedThemeRevision != revision else { return }
        lastAppliedThemeRevision = revision

        let bar = nav.navigationBar
        let isCustom = NagramOpticsThemeBridge.isCustomThemeActive()
        let targetTint: UIColor? = isCustom ? NagramOpticsThemeBridge.controlTintColor() : nil
        if bar.tintColor != targetTint {
            bar.tintColor = targetTint
        }
        if let transparent = transparentAppearance {
            let titleAttrs: [NSAttributedString.Key: Any] = isCustom
                ? [.foregroundColor: NagramOpticsThemeBridge.primaryTextColor()]
                : [:]
            transparent.titleTextAttributes = titleAttrs
            transparent.largeTitleTextAttributes = titleAttrs
            if enabled {
                bar.standardAppearance = transparent
                bar.scrollEdgeAppearance = transparent
                bar.compactAppearance = transparent
                bar.compactScrollEdgeAppearance = transparent
            }
        }
        for veil in perVCEdgeEffects.values {
            veil.refresh()
        }
    }

    private static let emptyBackIndicatorImage: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in }
    }()

    private func ensureTransparentAppearance(on bar: UINavigationBar) {
        let transparent = transparentAppearance ?? {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithTransparentBackground()
            appearance.shadowColor = .clear
            appearance.backgroundColor = .clear
            // Make UIKit's native system back indicator and title invisible while
            // Liquid Glass manages the `<` capsule, so transient UIKit transition
            // frames can never flash a blue `< Settings` / `< AI Providers` label.
            let clearImage = Self.emptyBackIndicatorImage
            appearance.setBackIndicatorImage(clearImage, transitionMaskImage: clearImage)
            let clearBackAttrs: [NSAttributedString.Key: Any] = [.foregroundColor: UIColor.clear]
            let backAppearance = UIBarButtonItemAppearance(style: .plain)
            backAppearance.normal.titleTextAttributes = clearBackAttrs
            backAppearance.highlighted.titleTextAttributes = clearBackAttrs
            backAppearance.disabled.titleTextAttributes = clearBackAttrs
            backAppearance.focused.titleTextAttributes = clearBackAttrs
            appearance.backButtonAppearance = backAppearance
            if NagramOpticsThemeBridge.isCustomThemeActive() {
                let titleAttrs: [NSAttributedString.Key: Any] = [.foregroundColor: NagramOpticsThemeBridge.primaryTextColor()]
                appearance.titleTextAttributes = titleAttrs
                appearance.largeTitleTextAttributes = titleAttrs
            }
            transparentAppearance = appearance
            return appearance
        }()
        if NagramOpticsThemeBridge.isCustomThemeActive() {
            let titleAttrs: [NSAttributedString.Key: Any] = [.foregroundColor: NagramOpticsThemeBridge.primaryTextColor()]
            transparent.titleTextAttributes = titleAttrs
            transparent.largeTitleTextAttributes = titleAttrs
            bar.tintColor = NagramOpticsThemeBridge.controlTintColor()
        } else {
            transparent.titleTextAttributes = [:]
            transparent.largeTitleTextAttributes = [:]
            bar.tintColor = nil
        }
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

    func apply(enabled: Bool, animated: Bool = false) {
        let wasEnabled = self.enabled
        self.enabled = enabled
        guard let nav else { return }
        let bar = nav.navigationBar
        let shouldAnimate = animated && (wasEnabled != enabled) && !UIAccessibility.isReduceMotionEnabled

        let applyBarState = {
            if enabled {
                if !self.hasSavedAppearance {
                    self.savedStandardAppearance = bar.standardAppearance
                    self.savedScrollEdgeAppearance = bar.scrollEdgeAppearance
                    self.savedCompactAppearance = bar.compactAppearance
                    self.savedCompactScrollEdgeAppearance = bar.compactScrollEdgeAppearance
                    self.hasSavedAppearance = true
                }
                self.ensureTransparentAppearance(on: bar)
                self.installPopGestureDelegateIfNeeded(on: nav)
                self.syncBackButtons()
                self.layoutBackdrop()
                self.syncNavBarGlassCapsules(on: bar, suppressLightShadow: true)
            } else {
                if self.hasSavedAppearance {
                    if let std = self.savedStandardAppearance { bar.standardAppearance = std }
                    bar.scrollEdgeAppearance = self.savedScrollEdgeAppearance
                    bar.compactAppearance = self.savedCompactAppearance
                    bar.compactScrollEdgeAppearance = self.savedCompactScrollEdgeAppearance
                }
                self.removeAllPerVCEdgeEffects()
                self.isAnimatingBackTransition = false
                self.persistentBackButton?.removeFromSuperview()
                self.persistentBackButton = nil
                self.syncNavBarGlassCapsules(on: bar, suppressLightShadow: false)
                self.restoreAllBackButtons()
                self.restorePopGestureDelegate(on: nav)
            }
        }

        if shouldAnimate {
            UIView.transition(
                with: bar,
                duration: 0.24,
                options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: applyBarState
            )
        } else {
            applyBarState()
        }
    }

    func teardown() {
        if let nav {
            NagramSettingsNavRegistry.unregister(for: nav)
        }
        apply(enabled: false)
        removeAllPerVCEdgeEffects()
        persistentBackButton?.removeFromSuperview()
        persistentBackButton = nil
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
            self.settingsObserver = nil
        }
        if let themeObserver {
            NotificationCenter.default.removeObserver(themeObserver)
            self.themeObserver = nil
        }
    }

    private func installPopGestureDelegateIfNeeded(on nav: UINavigationController) {
        guard let pop = nav.interactivePopGestureRecognizer else { return }
        if let existing = popGestureDelegate {
            if pop.delegate !== existing {
                existing.previousDelegate = pop.delegate
                pop.delegate = existing
            }
            return
        }
        let bridge = NagramSettingsPopGestureDelegate(nav: nav, previousDelegate: pop.delegate)
        popGestureDelegate = bridge
        pop.delegate = bridge
    }

    private func restorePopGestureDelegate(on nav: UINavigationController) {
        guard let bridge = popGestureDelegate else { return }
        if let pop = nav.interactivePopGestureRecognizer, pop.delegate === bridge {
            pop.delegate = bridge.previousDelegate
        }
        popGestureDelegate = nil
    }

    func snapshotTrailingButtonsBeforeTransition(in nav: UINavigationController) {
        guard enabled else {
            pendingOutgoingTrailingButtonIds.removeAll()
            return
        }
        let buttons = collectTrailingBarButtonViews(in: nav.navigationBar)
        pendingOutgoingTrailingButtonIds = Set(buttons.map { ObjectIdentifier($0) })
    }

    func prepareBeforePush(_ viewController: UIViewController, in nav: UINavigationController) {
        guard enabled, !nav.viewControllers.isEmpty, nav.viewControllers.first !== viewController else {
            return
        }
        snapshotTrailingButtonsBeforeTransition(in: nav)
        // Pre-warm the destination SwiftUI hosting controller synchronously
        // before `pushViewController` begins so `.nagramSettingsTrailingBar`
        // mounts its `NagramSettingsTrailingHostView` inside `viewController.view`
        // on frame 0 (matching Nagram's per-VC NavigationBar zero-delay slide).
        UIView.performWithoutAnimation {
            viewController.loadViewIfNeeded()
            if viewController.view.bounds.width < 1 || viewController.view.bounds.height < 1 {
                viewController.view.frame = nav.view.bounds
            }
            viewController.view.setNeedsLayout()
            viewController.view.layoutIfNeeded()
        }
        ensureBackCapsule(on: viewController, in: nav)
        syncPerVCChrome(for: viewController, in: nav, isTop: true, searchActive: false)
    }

    func prepareBeforeSetViewControllers(_ viewControllers: [UIViewController], in nav: UINavigationController) {
        guard enabled else { return }
        for (index, vc) in viewControllers.enumerated() {
            if index == 0 {
                removeBackCapsule(from: vc)
            } else {
                ensureBackCapsule(on: vc, in: nav)
            }
        }
    }

    func shouldInterceptNavItem(for vc: UIViewController) -> Bool {
        guard enabled, !isMutatingNavItems else { return false }
        if let nav, !nav.viewControllers.isEmpty, nav.viewControllers.first === vc {
            return false
        }
        return true
    }

    func sanitizedLeftBarButtonItems(
        _ items: [UIBarButtonItem]?,
        for vc: UIViewController,
        navItem: UINavigationItem
    ) -> [UIBarButtonItem]? {
        let incoming = items ?? []
        let hasValidLeadingSpacer = (incoming.first?.customView is NagramSettingsBackSpacerView)
            && incoming.dropFirst().allSatisfy { !($0.customView is NagramSettingsBackSpacerView) }
        if hasValidLeadingSpacer {
            return nil
        }
        let nonSpacerItems = incoming.filter { !($0.customView is NagramSettingsBackSpacerView) }
        let existingSpacerItem = incoming.first(where: { $0.customView is NagramSettingsBackSpacerView })
            ?? (navItem.leftBarButtonItems ?? []).first(where: { $0.customView is NagramSettingsBackSpacerView })
        let spacerItem = existingSpacerItem ?? makeBackSpacerBarButtonItem()
        return [spacerItem] + nonSpacerItems
    }

    func syncBackButtons() {
        guard let nav else { return }
        guard enabled else {
            restoreAllBackButtons()
            return
        }
        installPopGestureDelegateIfNeeded(on: nav)

        let stack = nav.viewControllers
        let activeIDs = Set(stack.map { ObjectIdentifier($0) })
        // Prune popped or deallocated controllers.
        for (id, entry) in trackedControllers where !activeIDs.contains(id) || entry.vc == nil {
            entry.invalidateObservations()
            if let vc = entry.vc {
                NagramSettingsNavRegistry.unregisterNavItem(vc.navigationItem)
            }
            trackedControllers.removeValue(forKey: id)
        }

        for (index, vc) in stack.enumerated() {
            if index == 0 {
                // Root Settings screen never displays a back capsule.
                removeBackCapsule(from: vc)
            } else {
                ensureBackCapsule(on: vc, in: nav)
            }
        }
        layoutPersistentBackButton(in: nav)
    }

    private func ensureBackCapsule(on vc: UIViewController, in nav: UINavigationController) {
        guard !isMutatingNavItems else { return }
        let id = ObjectIdentifier(vc)
        let entry: TrackedController
        if let existing = trackedControllers[id] {
            entry = existing
        } else {
            entry = TrackedController(
                vc: vc,
                savedHidesBackButton: vc.navigationItem.hidesBackButton,
                savedLeftItemsSupplementBackButton: vc.navigationItem.leftItemsSupplementBackButton
            )
            trackedControllers[id] = entry
        }

        let navItem = vc.navigationItem
        NagramSettingsNavRegistry.registerNavItem(navItem, vc: vc, attachment: self)
        let scheduleResync: () -> Void = { [weak self, weak vc] in
            Task { @MainActor [weak self, weak vc] in
                guard let self, self.enabled, !self.isMutatingNavItems,
                      let nav = self.nav, let vc,
                      let idx = nav.viewControllers.firstIndex(of: vc), idx > 0 else {
                    return
                }
                self.ensureBackCapsule(on: vc, in: nav)
            }
        }
        if entry.leftItemsObservation == nil {
            entry.leftItemsObservation = navItem.observe(\.leftBarButtonItems, options: [.new]) { _, _ in
                scheduleResync()
            }
        }
        if entry.hidesBackObservation == nil {
            // SwiftUI `.searchable` and toolbar updates can reset `hidesBackButton`
            // back to `false` without touching `leftBarButtonItems`, which would
            // render BOTH `< Settings` and our circular `[<]` button side-by-side.
            entry.hidesBackObservation = navItem.observe(\.hidesBackButton, options: [.new]) { _, _ in
                scheduleResync()
            }
        }
        if entry.supplementBackObservation == nil {
            entry.supplementBackObservation = navItem.observe(\.leftItemsSupplementBackButton, options: [.new]) { _, _ in
                scheduleResync()
            }
        }

        let currentItems = navItem.leftBarButtonItems ?? []
        let hasValidLeadingSpacer = (currentItems.first?.customView is NagramSettingsBackSpacerView)
            && currentItems.dropFirst().allSatisfy { !($0.customView is NagramSettingsBackSpacerView) }

        if hasValidLeadingSpacer && navItem.hidesBackButton && !navItem.leftItemsSupplementBackButton {
            return
        }

        isMutatingNavItems = true
        defer { isMutatingNavItems = false }

        if navItem.leftItemsSupplementBackButton {
            navItem.leftItemsSupplementBackButton = false
        }
        if !navItem.hidesBackButton {
            navItem.setHidesBackButton(true, animated: false)
        }
        let nonSpacerItems = currentItems.filter { !($0.customView is NagramSettingsBackSpacerView) }
        let existingSpacerItem = currentItems.first(where: { $0.customView is NagramSettingsBackSpacerView })
        let spacerItem = existingSpacerItem ?? makeBackSpacerBarButtonItem()
        navItem.leftBarButtonItems = [spacerItem] + nonSpacerItems
    }

    private func removeBackCapsule(from vc: UIViewController) {
        let id = ObjectIdentifier(vc)
        let entry = trackedControllers.removeValue(forKey: id)
        entry?.invalidateObservations()

        let navItem = vc.navigationItem
        NagramSettingsNavRegistry.unregisterNavItem(navItem)
        let currentItems = navItem.leftBarButtonItems ?? []
        let hadSpacer = currentItems.contains { $0.customView is NagramSettingsBackSpacerView }
        guard hadSpacer || entry != nil else { return }

        isMutatingNavItems = true
        defer { isMutatingNavItems = false }

        if hadSpacer {
            let remaining = currentItems.filter { !($0.customView is NagramSettingsBackSpacerView) }
            navItem.leftBarButtonItems = remaining.isEmpty ? nil : remaining
        }
        if let entry {
            navItem.hidesBackButton = entry.savedHidesBackButton
            navItem.leftItemsSupplementBackButton = entry.savedLeftItemsSupplementBackButton
        }
    }

    private func restoreAllBackButtons() {
        let entries = trackedControllers
        trackedControllers.removeAll()
        for (_, entry) in entries {
            entry.invalidateObservations()
            guard let vc = entry.vc else { continue }
            let navItem = vc.navigationItem
            NagramSettingsNavRegistry.unregisterNavItem(navItem)
            let currentItems = navItem.leftBarButtonItems ?? []
            let remaining = currentItems.filter { !($0.customView is NagramSettingsBackSpacerView) }
            isMutatingNavItems = true
            navItem.leftBarButtonItems = remaining.isEmpty ? nil : remaining
            navItem.hidesBackButton = entry.savedHidesBackButton
            navItem.leftItemsSupplementBackButton = entry.savedLeftItemsSupplementBackButton
            isMutatingNavItems = false
        }
    }

    private func makeBackSpacerBarButtonItem() -> UIBarButtonItem {
        UIBarButtonItem(customView: NagramSettingsBackSpacerView())
    }

    private func ensurePersistentBackButton(
        on bar: UINavigationBar,
        in nav: UINavigationController
    ) -> NagramSettingsBackCapsuleButton {
        if let existing = persistentBackButton {
            if existing.superview !== bar {
                bar.addSubview(existing)
            }
            return existing
        }
        let button = NagramSettingsBackCapsuleButton(usesAutoLayoutSize: false) { [weak nav] in
            guard let nav, nav.viewControllers.count > 1 else { return }
            nav.popViewController(animated: true)
        }
        bar.addSubview(button)
        persistentBackButton = button
        return button
    }

    private func findNavigationBarContentView(in bar: UINavigationBar) -> UIView? {
        for subview in bar.subviews {
            let name = NSStringFromClass(type(of: subview))
            if name.contains("NavigationBarContentView") || (name.contains("ContentView") && !name.contains("Search")) {
                return subview
            }
        }
        return nil
    }

    func layoutPersistentBackButton(in nav: UINavigationController) {
        guard enabled else {
            persistentBackButton?.isHidden = true
            return
        }
        let bar = nav.navigationBar
        let button = ensurePersistentBackButton(on: bar, in: nav)
        if bar.subviews.last !== button {
            bar.bringSubviewToFront(button)
        }

        let d = NagramSettingsIconMetrics.backCapsuleDiameter
        let contentView = findNavigationBarContentView(in: bar)
        let contentFrame: CGRect
        if let cv = contentView, cv.frame.height > 1.0 {
            contentFrame = cv.frame
        } else {
            let fallbackHeight = min(max(bar.bounds.height, 44.0), 56.0)
            contentFrame = CGRect(x: 0, y: 0, width: bar.bounds.width, height: fallbackHeight)
        }

        let isRTL = bar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let rawMargin = contentView?.layoutMargins.left ?? bar.layoutMargins.left
        let sideInset = max(16.0, min(20.0, rawMargin))
        let x = isRTL ? max(0.0, bar.bounds.width - sideInset - d) : sideInset
        let y = round((contentFrame.midY - d * 0.5) * 2.0) * 0.5
        let targetFrame = CGRect(x: x, y: y, width: d, height: d)
        let targetCenter = CGPoint(x: targetFrame.midX, y: targetFrame.midY)
        let targetBounds = CGRect(origin: .zero, size: targetFrame.size)
        if abs(button.center.x - targetCenter.x) > 0.25
            || abs(button.center.y - targetCenter.y) > 0.25
            || abs(button.bounds.width - targetBounds.width) > 0.25
            || abs(button.bounds.height - targetBounds.height) > 0.25 {
            UIView.performWithoutAnimation {
                button.bounds = targetBounds
                button.center = targetCenter
                button.layoutIfNeeded()
            }
        }

        guard !isAnimatingBackTransition else { return }

        let barHidden = nav.isNavigationBarHidden || bar.isHidden || bar.alpha < 0.01
        let hasBack = nav.viewControllers.count > 1
        let contentAlpha: CGFloat
        if let cv = contentView {
            contentAlpha = cv.isHidden ? 0.0 : cv.alpha
        } else {
            contentAlpha = 1.0
        }
        let searchActive = isSearchActive(in: nav, bar: bar, contentFrame: contentFrame)
        let shouldShow = hasBack && !barHidden && contentAlpha > 0.05 && !searchActive
        if button.isHidden != !shouldShow {
            button.isHidden = !shouldShow
        }
        let targetAlpha: CGFloat = shouldShow ? contentAlpha : 0.0
        if abs(button.alpha - targetAlpha) > 0.01 {
            button.alpha = targetAlpha
        }
        button.isUserInteractionEnabled = shouldShow && contentAlpha > 0.5

        if let topVC = nav.topViewController,
           let trailingHost = NagramSettingsNavRegistry.trailingHost(for: topVC) {
            let hideTrailing = barHidden || searchActive || contentAlpha <= 0.05
            let trailingAlpha: CGFloat = hideTrailing ? 0.0 : contentAlpha
            if abs(trailingHost.alpha - trailingAlpha) > 0.01 {
                trailingHost.alpha = trailingAlpha
            }
            trailingHost.isUserInteractionEnabled = !hideTrailing && contentAlpha > 0.5
        }
    }

    private func isSearchActive(
        in nav: UINavigationController,
        bar: UINavigationBar,
        contentFrame: CGRect
    ) -> Bool {
        if nav.topViewController?.navigationItem.searchController?.isActive == true {
            return true
        }
        if let searchBar = visibleSearchBar(in: bar) {
            if searchBar.showsCancelButton || searchBar.searchTextField.isFirstResponder {
                return true
            }
            let frameInBar = searchBar.convert(searchBar.bounds, to: bar)
            if frameInBar.height >= 36.0 && frameInBar.minY < contentFrame.midY {
                return true
            }
        }
        return false
    }

    func handleStackTransition(
        on nav: UINavigationController,
        previousCount: Int,
        animated: Bool
    ) {
        syncBackButtons()
        layoutBackdrop()
        guard enabled else { return }
        let bar = nav.navigationBar
        let button = ensurePersistentBackButton(on: bar, in: nav)
        let newCount = nav.viewControllers.count
        let barHidden = nav.isNavigationBarHidden || bar.isHidden || bar.alpha < 0.01

        // Mirror Nagram's parallel top-bar transitions for trailing capsules:
        // cancel UIKit's delayed 50%→100% sequential fade on incoming right bar
        // buttons and bloom them in lockstep with `<` at t = 0.
        if animated, !barHidden, let coordinator = nav.transitionCoordinator,
           !coordinator.isInteractive, !UIAccessibility.isReduceMotionEnabled {
            accelerateTrailingBarTransition(on: nav, coordinator: coordinator)
        } else {
            pendingOutgoingTrailingButtonIds.removeAll()
        }

        // Depth >= 2 <-> Depth >= 2 (e.g. AI Providers <-> RNCPA): keep the
        // persistent `<` glass capsule completely stationary at alpha 1.0 with
        // zero cross-fade or recreation flicker (matches Nagram).
        if previousCount >= 2 && newCount >= 2 {
            isAnimatingBackTransition = false
            button.layer.removeAllAnimations()
            button.transform = .identity
            button.isHidden = barHidden
            button.alpha = barHidden ? 0.0 : 1.0
            button.isUserInteractionEnabled = !barHidden
            layoutPersistentBackButton(in: nav)
            return
        }

        // Depth 1 <-> Depth 2 boundary:
        // - Non-interactive push/pop: front-loaded Nagram-style bloom/recede
        //   (0.20s spring / 0.16s easeOut with subtle 0.86 ↔ 1.0 scale) so the
        //   `<` glass capsule appears crisply as the push begins instead of
        //   lagging behind until the end of UIKit's 0.35s cross-fade.
        // - Interactive edge-swipe back: stay bound 1:1 to `transitionCoordinator`
        //   so `<` tracks finger progress and restores cleanly on cancel.
        if animated, !barHidden, let coordinator = nav.transitionCoordinator {
            let becomingVisible = newCount > 1
            isAnimatingBackTransition = true
            button.layer.removeAllAnimations()
            button.isHidden = false
            button.isUserInteractionEnabled = becomingVisible
            button.layoutIfNeeded()

            if !coordinator.isInteractive && !UIAccessibility.isReduceMotionEnabled {
                if becomingVisible {
                    button.alpha = 0.0
                    button.transform = CGAffineTransform(scaleX: 0.86, y: 0.86)
                    UIView.animate(
                        withDuration: 0.20,
                        delay: 0.0,
                        usingSpringWithDamping: 0.88,
                        initialSpringVelocity: 0.3,
                        options: [.allowUserInteraction, .beginFromCurrentState]
                    ) {
                        button.alpha = 1.0
                        button.transform = .identity
                    }
                } else {
                    button.alpha = 1.0
                    button.transform = .identity
                    UIView.animate(
                        withDuration: 0.16,
                        delay: 0.0,
                        options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]
                    ) {
                        button.alpha = 0.0
                        button.transform = CGAffineTransform(scaleX: 0.86, y: 0.86)
                    }
                }
                coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.isAnimatingBackTransition = false
                        self.persistentBackButton?.transform = .identity
                        if let nav = self.nav {
                            self.layoutPersistentBackButton(in: nav)
                        }
                    }
                }
            } else {
                button.transform = .identity
                button.alpha = becomingVisible ? 0.0 : 1.0
                coordinator.animate(alongsideTransition: { _ in
                    button.alpha = becomingVisible ? 1.0 : 0.0
                }) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.isAnimatingBackTransition = false
                        self.persistentBackButton?.transform = .identity
                        if let nav = self.nav {
                            self.layoutPersistentBackButton(in: nav)
                        }
                    }
                }
            }
            return
        }

        isAnimatingBackTransition = false
        button.transform = .identity
        layoutPersistentBackButton(in: nav)
    }

    private func collectTrailingBarButtonViews(in bar: UINavigationBar) -> [UIView] {
        guard bar.bounds.width > 1 else { return [] }
        let isRTL = bar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let midX = bar.bounds.midX
        var result: [UIView] = []
        var queue: [UIView] = bar.subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if current === persistentBackButton { continue }
            let className = NSStringFromClass(type(of: current))
            if className.contains("ButtonBarButton") {
                if current.bounds.width > 1 && current.bounds.height > 1 {
                    let frameInBar = current.convert(current.bounds, to: bar)
                    let isTrailing = isRTL ? (frameInBar.midX < midX) : (frameInBar.midX > midX)
                    if isTrailing {
                        result.append(current)
                    }
                }
                continue
            }
            queue.append(contentsOf: current.subviews)
        }
        return result
    }

    private func accelerateTrailingBarTransition(
        on nav: UINavigationController,
        coordinator: UIViewControllerTransitionCoordinator
    ) {
        let outgoingIds = pendingOutgoingTrailingButtonIds
        pendingOutgoingTrailingButtonIds.removeAll()

        DispatchQueue.main.async { [weak self, weak nav] in
            guard let self, self.enabled, let nav else { return }
            let bar = nav.navigationBar
            self.syncNavBarGlassCapsulesIfEnabled(on: bar)
            let allTrailing = self.collectTrailingBarButtonViews(in: bar)
            guard !allTrailing.isEmpty else { return }

            let outgoing = allTrailing.filter { outgoingIds.contains(ObjectIdentifier($0)) }
            let incoming = allTrailing.filter { !outgoingIds.contains(ObjectIdentifier($0)) }

            for view in outgoing {
                view.layer.removeAnimation(forKey: "opacity")
                UIView.animate(
                    withDuration: 0.11,
                    delay: 0.0,
                    options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]
                ) {
                    view.alpha = 0.0
                }
            }

            for view in incoming {
                // Release UIKit's 0%→50% opacity hold on the enclosing trailing
                // button stack so incoming capsules bloom immediately at t = 0.
                var ancestor = view.superview
                while let parent = ancestor, parent !== bar {
                    let name = NSStringFromClass(type(of: parent))
                    if name.contains("ButtonBarStackView") || name.contains("NavigationBarContentView") {
                        parent.layer.removeAnimation(forKey: "opacity")
                        if parent.alpha < 0.99 {
                            parent.alpha = 1.0
                        }
                    }
                    ancestor = parent.superview
                }
                view.layer.removeAnimation(forKey: "opacity")
                view.layer.removeAnimation(forKey: "transform")
                UIView.performWithoutAnimation {
                    view.alpha = 0.0
                    view.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
                    view.layoutIfNeeded()
                }
                UIView.animate(
                    withDuration: 0.20,
                    delay: 0.0,
                    usingSpringWithDamping: 0.88,
                    initialSpringVelocity: 0.3,
                    options: [.allowUserInteraction, .beginFromCurrentState]
                ) {
                    view.alpha = 1.0
                    view.transform = .identity
                }
            }
        }

        coordinator.animate(alongsideTransition: nil) { [weak self, weak nav] _ in
            Task { @MainActor [weak self, weak nav] in
                guard let self, let nav else { return }
                let bar = nav.navigationBar
                self.syncNavBarGlassCapsulesIfEnabled(on: bar)
                for view in self.collectTrailingBarButtonViews(in: bar) {
                    view.transform = .identity
                    if !view.isHidden {
                        view.alpha = 1.0
                    }
                }
            }
        }
    }

    func syncNavBarGlassCapsulesIfEnabled(on bar: UINavigationBar) {
        guard enabled else { return }
        syncNavBarGlassCapsules(on: bar, suppressLightShadow: true)
    }

    private func syncNavBarGlassCapsules(on bar: UINavigationBar, suppressLightShadow: Bool) {
        bar.nagramSuppressesLightModeGlassShadow = suppressLightShadow
        var queue: [UIView] = bar.subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if let glass = current as? NagramGlassUIView {
                if glass.suppressesShadowInLightMode != suppressLightShadow {
                    glass.suppressesShadowInLightMode = suppressLightShadow
                }
                if glass.bounds.width > 0.5 && glass.bounds.height > 0.5 {
                    glass.layoutIfNeeded()
                }
                continue
            }
            queue.append(contentsOf: current.subviews)
        }
    }

    private func visibleSearchBar(in bar: UINavigationBar) -> UISearchBar? {
        var queue: [UIView] = bar.subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if let searchBar = current as? UISearchBar,
               !searchBar.isHidden,
               searchBar.alpha > 0.01,
               searchBar.bounds.height > 10 {
                return searchBar
            }
            queue.append(contentsOf: current.subviews)
        }
        return nil
    }

    private func removeAllPerVCEdgeEffects() {
        for veil in perVCEdgeEffects.values {
            veil.removeFromSuperview()
        }
        perVCEdgeEffects.removeAll()
    }

    private func makePerVCEdgeEffectView() -> NagramEdgeEffectUIView {
        let v = NagramEdgeEffectUIView()
        v.edge = .top
        v.featherHeight = 80
        v.blurEnabled = true
        v.usesChatWallpaper = false
        v.solidColorProvider = { NagramOpticsThemeBridge.groupedPageBackground() }
        return v
    }

    /// Passes taps on the empty trailing area of `UINavigationBar` straight
    /// through to the active page's `NagramSettingsTrailingHostView` mounted
    /// inside `topViewController.view`, while never intercepting `<`,
    /// `UISearchBar`, or any native `UIControl` / `_UIButtonBarButton`.
    func shouldPassThroughNavBarHit(
        _ hit: UIView,
        at point: CGPoint,
        in bar: UINavigationBar,
        nav: UINavigationController
    ) -> Bool {
        guard enabled,
              let topVC = nav.topViewController,
              let trailingHost = NagramSettingsNavRegistry.trailingHost(for: topVC),
              trailingHost.superview != nil,
              !trailingHost.isHidden,
              trailingHost.alpha > 0.5,
              trailingHost.isUserInteractionEnabled else {
            return false
        }
        if let back = persistentBackButton, hit === back || hit.isDescendant(of: back) {
            return false
        }
        var cursor: UIView? = hit
        while let current = cursor, current !== bar {
            if current is UIControl || current is UISearchBar || current is UITextField {
                return false
            }
            let name = NSStringFromClass(type(of: current))
            if name.contains("ButtonBarButton") || name.contains("Search") {
                return false
            }
            cursor = current.superview
        }
        let pointInTrailing = bar.convert(point, to: trailingHost)
        return trailingHost.bounds.insetBy(dx: -4.0, dy: -4.0).contains(pointInTrailing)
    }

    private func syncPerVCChrome(
        for vc: UIViewController,
        in nav: UINavigationController,
        isTop: Bool,
        searchActive: Bool
    ) {
        guard vc.isViewLoaded, let vcView = vc.view else { return }
        let width = vcView.bounds.width > 1 ? vcView.bounds.width : nav.view.bounds.width
        guard width > 1 else { return }

        let bar = nav.navigationBar
        let barHidden = nav.isNavigationBarHidden || bar.isHidden || bar.alpha < 0.01
        let contentView = findNavigationBarContentView(in: bar)
        let contentFrame: CGRect
        if let cv = contentView, cv.frame.height > 1.0 {
            contentFrame = cv.frame
        } else {
            let fallbackHeight = min(max(bar.bounds.height, 44.0), 56.0)
            contentFrame = CGRect(x: 0, y: 0, width: bar.bounds.width, height: fallbackHeight)
        }
        let barMinY = bar.frame.maxY > 1 ? bar.frame.minY : (nav.view.safeAreaInsets.top > 0 ? nav.view.safeAreaInsets.top : (vcView.safeAreaInsets.top > 0 ? vcView.safeAreaInsets.top : 47.0))
        let navBarMidYInVC = barMinY + contentFrame.midY
        let rawMargin = contentView?.layoutMargins.left ?? bar.layoutMargins.left
        let sideInset = max(16.0, min(20.0, rawMargin))

        let trailingHost = NagramSettingsNavRegistry.trailingHost(for: vc)

        if installsTopFeather {
            let id = ObjectIdentifier(vc)
            let veil = perVCEdgeEffects[id] ?? {
                let v = makePerVCEdgeEffectView()
                perVCEdgeEffects[id] = v
                return v
            }()
            if veil.isHidden != barHidden {
                veil.isHidden = barHidden
            }
            if !barHidden {
                let activeSearchBar = isTop ? visibleSearchBar(in: bar) : nil
                let showingSearchBar = activeSearchBar != nil
                var barBottom = isTop && bar.frame.maxY > 1
                    ? bar.frame.maxY
                    : (barMinY + max(44.0, contentFrame.height))
                if let activeSearchBar {
                    let fieldFrameInNav = activeSearchBar.searchTextField.convert(
                        activeSearchBar.searchTextField.bounds,
                        to: nav.view
                    )
                    if fieldFrameInNav.height > 10 && activeSearchBar.searchTextField.alpha > 0.1 {
                        barBottom = max(barBottom, fieldFrameInNav.maxY + 2.0)
                    }
                }
                let targetFeather: CGFloat = showingSearchBar ? 24 : 80
                let targetAlphaOverride: CGFloat? = nil
                let targetExtend: CGFloat = showingSearchBar ? 10 : 24
                if abs(veil.featherHeight - targetFeather) > 0.5 {
                    veil.featherHeight = targetFeather
                }
                if veil.solidTopAlphaOverride != targetAlphaOverride {
                    veil.solidTopAlphaOverride = targetAlphaOverride
                }
                let targetFrame = CGRect(x: 0, y: 0, width: width, height: barBottom + targetExtend)
                if abs(veil.frame.width - targetFrame.width) > 0.5
                    || abs(veil.frame.height - targetFrame.height) > 0.5
                    || abs(veil.frame.minY - targetFrame.minY) > 0.5 {
                    UIView.performWithoutAnimation {
                        veil.frame = targetFrame
                    }
                }
                if let trailingHost, trailingHost.superview === vcView {
                    if veil.superview !== vcView {
                        vcView.insertSubview(veil, belowSubview: trailingHost)
                    } else if let tIdx = vcView.subviews.firstIndex(of: trailingHost),
                              let vIdx = vcView.subviews.firstIndex(of: veil),
                              vIdx > tIdx {
                        vcView.insertSubview(veil, belowSubview: trailingHost)
                    }
                } else if veil.superview !== vcView {
                    vcView.addSubview(veil)
                } else if vcView.subviews.last !== veil {
                    vcView.bringSubviewToFront(veil)
                }
                veil.refresh()
            }
        }

        if let trailingHost {
            if trailingHost.superview !== vcView {
                vcView.addSubview(trailingHost)
            }
            if vcView.subviews.last !== trailingHost {
                vcView.bringSubviewToFront(trailingHost)
            }
            trailingHost.layout(in: vcView, navBarMidYInContainer: navBarMidYInVC, sideInset: sideInset)
            let shouldHideTrailing = barHidden || (isTop && searchActive)
            let targetAlpha: CGFloat = shouldHideTrailing ? 0.0 : 1.0
            if abs(trailingHost.alpha - targetAlpha) > 0.01 {
                if searchActive || trailingHost.alpha < 0.99 {
                    UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
                        trailingHost.alpha = targetAlpha
                    }
                } else {
                    trailingHost.alpha = targetAlpha
                }
            }
            trailingHost.isUserInteractionEnabled = !shouldHideTrailing
        }
    }

    func layoutBackdrop() {
        guard enabled, let nav else { return }
        let bar = nav.navigationBar
        ensureTransparentAppearance(on: bar)
        layoutPersistentBackButton(in: nav)
        syncNavBarGlassCapsules(on: bar, suppressLightShadow: true)

        let stack = nav.viewControllers
        let activeIDs = Set(stack.map { ObjectIdentifier($0) })
        for (id, veil) in perVCEdgeEffects where !activeIDs.contains(id) {
            veil.removeFromSuperview()
            perVCEdgeEffects.removeValue(forKey: id)
        }

        let contentView = findNavigationBarContentView(in: bar)
        let contentFrame: CGRect
        if let cv = contentView, cv.frame.height > 1.0 {
            contentFrame = cv.frame
        } else {
            let fallbackHeight = min(max(bar.bounds.height, 44.0), 56.0)
            contentFrame = CGRect(x: 0, y: 0, width: bar.bounds.width, height: fallbackHeight)
        }
        let searchActive = isSearchActive(in: nav, bar: bar, contentFrame: contentFrame)
        let topVC = nav.topViewController
        for vc in stack {
            syncPerVCChrome(for: vc, in: nav, isTop: vc === topVC, searchActive: searchActive)
        }
    }
}
