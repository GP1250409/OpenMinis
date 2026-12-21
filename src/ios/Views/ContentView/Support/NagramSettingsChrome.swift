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
import OSLog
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
    /// matching Nagram-iOS and `LiquidGlassNavBarMetrics.toolbarCapsuleDiameter` (`44pt` standard / `40pt` compact).
    static var backCapsuleDiameter: CGFloat { LiquidGlassNavBarMetrics.toolbarCapsuleDiameter }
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

// MARK: - Zero-Latency Pre-Push Navigation Title Seeding

/// Holds a short-lived title hint captured on touch-down of a Settings row
/// (or right before programmatic navigation) so `prepareBeforePush` can populate
/// `toVC.navigationItem.title` BEFORE `UINavigationController.pushViewController`
/// begins — displaying the destination title from frame 0 without forcing a
/// heavy synchronous full-VC `layoutIfNeeded()`.
@MainActor
enum NagramSettingsTitlePreseed {
    private static var pendingTitle: String?
    private static var pendingTimestamp: CFTimeInterval = 0

    static func seed(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        pendingTitle = trimmed
        pendingTimestamp = CACurrentMediaTime()
    }

    static func consumeIfFresh() -> String? {
        guard let title = pendingTitle else { return nil }
        pendingTitle = nil
        guard CACurrentMediaTime() - pendingTimestamp < 0.8 else { return nil }
        return title
    }
}

private struct NagramTitlePreseedProbe: UIViewRepresentable {
    let title: String

    final class ProbeView: UIView {
        var title: String = ""

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = true
            accessibilityElementsHidden = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            if self.point(inside: point, with: event) {
                NagramSettingsTitlePreseed.seed(title)
            }
            // Always return nil: strictly passive, never blocks taps, scrolls, or swipes.
            return nil
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.title = title
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.title = title
    }
}

extension View {
    /// Passively seeds the upcoming pushed controller's `UINavigationItem.title`
    /// on touch-down so iOS 16–18 Settings secondary pages slide in with their
    /// title visible from frame 0 while avoiding pre-push `layoutIfNeeded()`.
    func nagramPreseedNavTitle(_ title: String) -> some View {
        self.overlay(NagramTitlePreseedProbe(title: title))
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
    var enablesTrailingHost: Bool = true
    var usesPageBackgroundFeather: Bool = false
    var usesHomeWallpaperFeather: Bool = false
    var usesChatWallpaperTint: Bool = false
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
            .environment(\.nagramSettingsChromeActive, enablesTrailingHost)
            .tint(theme.isDefault ? nil : theme.controlTint)
            .background(
                NagramSettingsNavBackdropInstaller(
                    enabled: usesLegacyGlassNavFeather,
                    installsTopFeather: installsTopFeather,
                    enablesTrailingHost: enablesTrailingHost,
                    usesPageBackgroundFeather: usesPageBackgroundFeather,
                    usesHomeWallpaperFeather: usesHomeWallpaperFeather,
                    usesChatWallpaperTint: usesChatWallpaperTint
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var usesPerPageTrailingHost: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassEnabled && chromeActive
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if usesPerPageTrailingHost {
            let base = HStack(spacing: 8) {
                trailing()
            }
            .buttonStyle(.plain)
            .environment(\.colorScheme, colorScheme)
            .environment(\.appTheme, appTheme)
            .environment(\.locale, locale)
            .environment(\.layoutDirection, layoutDirection)
            .dynamicTypeSize(dynamicTypeSize)
            .fixedSize()
            .ignoresSafeArea()
            let hosted = AnyView(base)
            let contentOnly = AnyView(
                base
                    .environment(\.nagramSuppressGlassSurface, true)
                    .allowsHitTesting(false)
            )
            content
                .background(
                    NagramSettingsTrailingHostProbe(content: hosted, contentOnly: contentOnly)
                        .frame(width: 0, height: 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                )
        } else {
            content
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

/// Lightweight wrapper retaining a content-only SwiftUI hosting controller
/// clipped to one individual trailing capsule's bounds during a platter morph.
@MainActor
private final class NagramPlatterContentSliceView: UIView {
    private let hostingController: UIHostingController<AnyView>

    init(contentOnlyView: AnyView, hostSize: CGSize, sliceFrameInHost: CGRect) {
        let hc = UIHostingController(rootView: contentOnlyView)
        hc.view.backgroundColor = .clear
        hc.view.isOpaque = false
        hc.view.clipsToBounds = false
        hc.view.isUserInteractionEnabled = false
        if #available(iOS 16.4, *) {
            hc.safeAreaRegions = []
        }
        self.hostingController = hc
        super.init(frame: CGRect(origin: .zero, size: sliceFrameInHost.size))
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = true
        isUserInteractionEnabled = false

        hc.view.frame = CGRect(
            x: -sliceFrameInHost.minX,
            y: -sliceFrameInHost.minY,
            width: hostSize.width,
            height: hostSize.height
        )
        addSubview(hc.view)
        UIView.performWithoutAnimation {
            hc.view.setNeedsLayout()
            hc.view.layoutIfNeeded()
        }
        hideEmbeddedGlassViews(in: hc.view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        UIView.performWithoutAnimation {
            hostingController.view.setNeedsLayout()
            hostingController.view.layoutIfNeeded()
        }
        hideEmbeddedGlassViews(in: hostingController.view)
    }

    private func hideEmbeddedGlassViews(in root: UIView) {
        var queue: [UIView] = root.subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if current is NagramGlassUIView {
                current.isHidden = true
                continue
            }
            queue.append(contentsOf: current.subviews)
        }
    }
}

/// Pure-UIKit container mounted directly on a Settings page's `UIViewController.view`
/// above its per-page `NagramEdgeEffectUIView`, hosting the page's trailing
/// SwiftUI glass capsules so they slide natively with the page at 0ms delay and
/// expose exact capsule slots to `NagramSettingsPlatterTransitionView`.
@MainActor
final class NagramSettingsTrailingHostView: UIView {
    struct ExtractedCapsuleSlot {
        let frameInNav: CGRect
        let frameInHost: CGRect
        let tintColor: UIColor?
        let pressScale: CGFloat
        let pressGlow: CGFloat
        let signature: String
    }

    let hostingController: UIHostingController<AnyView>
    private var contentOnlyView: AnyView
    private var cachedContentOnlySnapshot: (size: CGSize, image: UIImage)?
    private weak var ownerVC: UIViewController?
    private(set) var hasVisibleCapsules: Bool = false
    private(set) var reservedTrailingWidth: CGFloat = 0

    /// While true, the real SwiftUI trailing capsules stay visually hidden
    /// beneath `NagramSettingsPlatterTransitionView` while keeping `hitTest`
    /// armed so a touch during the lingering settle phase interrupts the hold
    /// atomically and delivers the tap straight to the real button.
    var isHeldByTransition: Bool = false {
        didSet {
            guard oldValue != isHeldByTransition else { return }
            hostingController.view.isHidden = isHeldByTransition
        }
    }
    var onTouchDuringHold: (() -> Void)?

    init(rootView: AnyView, contentOnlyView: AnyView) {
        let hc = UIHostingController(rootView: rootView)
        hc.view.backgroundColor = .clear
        hc.view.isOpaque = false
        hc.view.clipsToBounds = false
        if #available(iOS 16.4, *) {
            hc.safeAreaRegions = []
        }
        self.hostingController = hc
        self.contentOnlyView = contentOnlyView
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = true
        addSubview(hc.view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if event?.type == .touches, isHeldByTransition, !isHidden,
           alpha > 0.01, self.point(inside: point, with: event) {
            onTouchDuringHold?()
        }
        return super.hitTest(point, with: event)
    }

    func update(rootView: AnyView, contentOnlyView: AnyView) {
        hostingController.rootView = rootView
        self.contentOnlyView = contentOnlyView
        cachedContentOnlySnapshot = nil
        hostingController.view.invalidateIntrinsicContentSize()
        syncGlassLightShadowSuppression()
    }

    /// Extracts each individual visible glass capsule inside this trailing host,
    /// sorted from outermost trailing edge inward (`.trailing(0)`, `.trailing(1)`, ...)
    /// in resting `nav.view` coordinates.
    func extractCapsuleSlots(in navView: UIView, ownerKey: String) -> [ExtractedCapsuleSlot] {
        guard hasVisibleCapsules, bounds.width > 1.0, bounds.height > 1.0 else { return [] }
        let wasSelfHidden = isHidden
        let wasContentHidden = hostingController.view.isHidden
        if wasSelfHidden || wasContentHidden {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            isHidden = false
            hostingController.view.isHidden = false
            CATransaction.commit()
        }
        UIView.performWithoutAnimation {
            hostingController.view.frame = bounds
            hostingController.view.layoutIfNeeded()
        }
        var found: [(glass: NagramGlassUIView, frameInHost: CGRect, frameInNav: CGRect)] = []
        var queue: [UIView] = hostingController.view.subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if let glass = current as? NagramGlassUIView {
                var effectivelyVisible = !glass.isHidden && glass.alpha > 0.01 && glass.layer.opacity > 0.01
                if effectivelyVisible {
                    var ancestor = glass.superview
                    while let v = ancestor, v !== self {
                        if v.isHidden || v.alpha <= 0.01 || v.layer.opacity <= 0.01 {
                            effectivelyVisible = false
                            break
                        }
                        ancestor = v.superview
                    }
                }
                if effectivelyVisible, glass.bounds.width > 10.0, glass.bounds.height > 10.0 {
                    let frameInHost = glass.convert(glass.bounds, to: self)
                    // Host is laid out directly in `navView`'s coordinate frame
                    // (even if temporarily hosted in `vc.view` pre-push, `self.frame`
                    // stores exact resting `(x, y, w, h)` in `navView`).
                    let frameInNav = CGRect(
                        x: frame.minX + frameInHost.minX,
                        y: frame.minY + frameInHost.minY,
                        width: frameInHost.width,
                        height: frameInHost.height
                    )
                    if frameInHost.width > 10.0 && frameInHost.height > 10.0 {
                        found.append((glass, frameInHost, frameInNav))
                    }
                }
                continue
            }
            queue.append(contentsOf: current.subviews)
        }
        // Capture ONE fast content-only raster snapshot of the already-laid-out
        // `hostingController.view` (glass backdrops temporarily hidden in a
        // disabled transaction) so `makeContentSliceView(for:)` avoids spawning
        // a brand-new `UIHostingController` + synchronous `layoutIfNeeded()`
        // per trailing capsule inside `willShowViewController`.
        cachedContentOnlySnapshot = nil
        if !found.isEmpty,
           hostingController.view.window != nil,
           bounds.width > 1.0,
           bounds.height > 1.0 {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for item in found { item.glass.isHidden = true }
            CATransaction.commit()

            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = window?.screen.scale ?? UIScreen.main.scale
            fmt.opaque = false
            let rendered = UIGraphicsImageRenderer(size: bounds.size, format: fmt).image { ctx in
                hostingController.view.layer.render(in: ctx.cgContext)
            }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for item in found { item.glass.isHidden = false }
            CATransaction.commit()

            if Self.snapshotContainsVisiblePixels(rendered) {
                cachedContentOnlySnapshot = (bounds.size, rendered)
            }
        }
        if wasSelfHidden || wasContentHidden {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            isHidden = wasSelfHidden
            hostingController.view.isHidden = wasContentHidden
            CATransaction.commit()
        }
        let isRTL = navView.effectiveUserInterfaceLayoutDirection == .rightToLeft
        found.sort { lhs, rhs in
            if isRTL {
                return lhs.frameInNav.minX < rhs.frameInNav.minX
            }
            return lhs.frameInNav.maxX > rhs.frameInNav.maxX
        }
        return found.enumerated().map { index, item in
            let wBucket = Int(round(item.frameInNav.width))
            let hBucket = Int(round(item.frameInNav.height))
            let press = item.glass.activePressStateForTransition()
            return ExtractedCapsuleSlot(
                frameInNav: item.frameInNav,
                frameInHost: item.frameInHost,
                tintColor: item.glass.customTintColor,
                pressScale: press.scale,
                pressGlow: press.glow,
                signature: "\(ownerKey)#\(index)#\(wBucket)x\(hBucket)"
            )
        }
    }

    func makeContentSliceView(for frameInHost: CGRect) -> UIView {
        if let snap = cachedContentOnlySnapshot,
           abs(snap.size.width - bounds.width) <= 1.0,
           abs(snap.size.height - bounds.height) <= 1.0 {
            let clip = UIView(frame: CGRect(origin: .zero, size: frameInHost.size))
            clip.backgroundColor = .clear
            clip.isOpaque = false
            clip.clipsToBounds = true
            clip.isUserInteractionEnabled = false
            let iv = UIImageView(image: snap.image)
            iv.frame = CGRect(
                x: -frameInHost.minX,
                y: -frameInHost.minY,
                width: snap.size.width,
                height: snap.size.height
            )
            iv.isUserInteractionEnabled = false
            clip.addSubview(iv)
            return clip
        }
        return NagramPlatterContentSliceView(
            contentOnlyView: contentOnlyView,
            hostSize: bounds.size,
            sliceFrameInHost: frameInHost
        )
    }

    private static func snapshotContainsVisiblePixels(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage, cg.width > 0, cg.height > 0 else { return false }
        let sampleW = min(cg.width, 32)
        let sampleH = min(cg.height, 16)
        var bytes = [UInt8](repeating: 0, count: sampleW * sampleH)
        guard let ctx = CGContext(
            data: &bytes,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: sampleW,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
        ) else { return false }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))
        return bytes.contains(where: { $0 > 12 })
    }

    func detachFromParentControllerIfNeeded() {
        if hostingController.parent != nil {
            hostingController.willMove(toParent: nil)
            hostingController.removeFromParent()
        }
    }

    func attach(to vc: UIViewController) {
        let hostedOnNavigationView = (vc.navigationController != nil)
        if ownerVC !== vc {
            detach()
            ownerVC = vc
            if hostedOnNavigationView {
                // `syncPerVCChrome` mounts `self` directly on `nav.view` (above
                // `nav.navigationBar`). UIKit throws `UIViewControllerHierarchyInconsistency`
                // on iOS 16 if a child VC (`hostingController.parent == vc`) has its view
                // inserted into an ancestor VC's view (`nav.view`), and `nav.addChild`
                // mutates `nav.viewControllers`. Keep `hostingController` unparented — its
                // SwiftUI environment (`colorScheme`, `appTheme`, `locale`, `layoutDirection`)
                // is already injected explicitly by `NagramSettingsTrailingBarModifier`.
                detachFromParentControllerIfNeeded()
            } else {
                vc.addChild(hostingController)
                vc.view.addSubview(self)
                hostingController.didMove(toParent: vc)
            }
            NagramSettingsNavRegistry.registerTrailingHost(self, for: vc)
        } else if hostedOnNavigationView {
            // `vc` may have gained a `navigationController` after initial attach.
            detachFromParentControllerIfNeeded()
        } else if superview == nil {
            if hostingController.parent !== vc {
                detachFromParentControllerIfNeeded()
                vc.addChild(hostingController)
                vc.view.addSubview(self)
                hostingController.didMove(toParent: vc)
            } else {
                vc.view.addSubview(self)
            }
        }
        syncGlassLightShadowSuppression()
    }

    func detach() {
        let detachedOwner = ownerVC
        ownerVC = nil
        hasVisibleCapsules = false
        reservedTrailingWidth = 0
        if let detachedOwner {
            NagramSettingsNavRegistry.unregisterTrailingHost(self, for: detachedOwner)
        }
        if hostingController.parent != nil {
            hostingController.willMove(toParent: nil)
            removeFromSuperview()
            hostingController.removeFromParent()
        } else {
            removeFromSuperview()
        }
    }

    func layout(in containerView: UIView, navBarMidYInContainer: CGFloat, sideInset: CGFloat, visible: Bool) {
        let containerWidth = containerView.bounds.width
        guard containerWidth > 1 else { return }
        let maxW = max(44.0, containerWidth * 0.55)
        let d = NagramSettingsIconMetrics.backCapsuleDiameter
        let fitted = hostingController.sizeThatFits(in: CGSize(width: maxW, height: d))
        let hasContent = fitted.width > 1.0 && fitted.height > 1.0
        hasVisibleCapsules = hasContent
        let shouldBeHidden = !hasContent || !visible
        if isHidden != shouldBeHidden {
            isHidden = shouldBeHidden
        }
        guard hasContent else {
            reservedTrailingWidth = 0
            return
        }
        let w = min(maxW, max(d, ceil(fitted.width)))
        reservedTrailingWidth = w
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
    let contentOnly: AnyView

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

        func update(content: AnyView, contentOnly: AnyView) {
            if let hostView {
                hostView.update(rootView: content, contentOnlyView: contentOnly)
            } else {
                hostView = NagramSettingsTrailingHostView(rootView: content, contentOnlyView: contentOnly)
            }
            syncAttachment()
        }

        func syncAttachment() {
            guard let hostView, let vc = findOwningPageViewController() else { return }
            attachedVC = vc
            hostView.attach(to: vc)
            if let nav = vc.navigationController {
                NagramSettingsNavRegistry.trailingHostDidUpdate(hostView, for: vc, in: nav)
            } else {
                let topInset = vc.view.safeAreaInsets.top > 0 ? vc.view.safeAreaInsets.top : (window?.safeAreaInsets.top ?? 47.0)
                hostView.layout(in: vc.view, navBarMidYInContainer: topInset + 22.0, sideInset: 16.0, visible: true)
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
        v.update(content: content, contentOnly: contentOnly)
        return v
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.update(content: content, contentOnly: contentOnly)
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.detach()
    }
}

private struct NagramSettingsNavBackdropInstaller: UIViewRepresentable {
    let enabled: Bool
    let installsTopFeather: Bool
    let enablesTrailingHost: Bool
    let usesPageBackgroundFeather: Bool
    let usesHomeWallpaperFeather: Bool
    let usesChatWallpaperTint: Bool

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.styleEnabled = enabled
        view.installsTopFeather = installsTopFeather
        view.enablesTrailingHost = enablesTrailingHost
        view.usesPageBackgroundFeather = usesPageBackgroundFeather
        view.usesHomeWallpaperFeather = usesHomeWallpaperFeather
        view.usesChatWallpaperTint = usesChatWallpaperTint
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.styleEnabled = enabled
        uiView.installsTopFeather = installsTopFeather
        uiView.enablesTrailingHost = enablesTrailingHost
        uiView.usesPageBackgroundFeather = usesPageBackgroundFeather
        uiView.usesHomeWallpaperFeather = usesHomeWallpaperFeather
        uiView.usesChatWallpaperTint = usesChatWallpaperTint
        uiView.syncAttachment()
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.detach()
    }

    final class ProbeView: UIView {
        var styleEnabled: Bool = true
        var installsTopFeather: Bool = true
        var enablesTrailingHost: Bool = true
        var usesPageBackgroundFeather: Bool = false
        var usesHomeWallpaperFeather: Bool = false
        var usesChatWallpaperTint: Bool = false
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
                    installsTopFeather: installsTopFeather,
                    enablesTrailingHost: enablesTrailingHost,
                    usesPageBackgroundFeather: usesPageBackgroundFeather,
                    usesHomeWallpaperFeather: usesHomeWallpaperFeather,
                    usesChatWallpaperTint: usesChatWallpaperTint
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
                                    installsTopFeather: self.installsTopFeather,
                                    enablesTrailingHost: self.enablesTrailingHost,
                                    usesPageBackgroundFeather: self.usesPageBackgroundFeather,
                                    usesHomeWallpaperFeather: self.usesHomeWallpaperFeather,
                                    usesChatWallpaperTint: self.usesChatWallpaperTint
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
    private var highlightRecognizer: NagramHighlightGestureRecognizer?
    private nonisolated(unsafe) var themeObserver: NSObjectProtocol?
    private nonisolated(unsafe) var chromeSizeObserver: NSObjectProtocol?
    private var widthConstraint: NSLayoutConstraint?
    private var heightConstraint: NSLayoutConstraint?
    private let onTap: () -> Void

    /// Live press expansion & glow read at the moment a tap triggers Pop so
    /// `NagramSettingsPlatterTransitionView` releases the press on Nagram's
    /// `pressRelease = Spring(dampingRatio: 0.375, response: 0.4)`.
    var currentPressStateForTransition: (scale: CGFloat, glow: CGFloat) {
        let recScale = highlightRecognizer?.currentPresentationScale ?? 1.0
        let glassState = glassView.activePressStateForTransition()
        return (max(recScale, glassState.scale), glassState.glow)
    }

    /// While true, the button's glass & chevron stay visually hidden beneath
    /// `NagramSettingsPlatterTransitionView` while keeping `hitTest` active so
    /// a touch during lingering settles immediately hands back control.
    var isHeldByTransition: Bool = false {
        didSet {
            guard oldValue != isHeldByTransition else { return }
            glassView.isHidden = isHeldByTransition
            chevronView.isHidden = isHeldByTransition
        }
    }
    var onTouchDuringHold: (() -> Void)?

    static func makeBackChevronContentView(size: CGSize) -> UIView {
        let container = UIView(frame: CGRect(origin: .zero, size: size))
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = false
        let cfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        let img = UIImageView(image: UIImage(systemName: "chevron.left", withConfiguration: cfg))
        img.tintColor = NagramOpticsThemeBridge.primaryTextColor()
        img.contentMode = .center
        img.isUserInteractionEnabled = false
        img.frame = CGRect(x: -0.5, y: 0, width: size.width, height: size.height)
        container.addSubview(img)
        return container
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if event?.type == .touches, isHeldByTransition, !isHidden,
           alpha > 0.01, self.point(inside: point, with: event) {
            onTouchDuringHold?()
        }
        return super.hitTest(point, with: event)
    }

    init(usesAutoLayoutSize: Bool = true, onTap: @escaping () -> Void) {
        self.onTap = onTap
        let d = NagramSettingsIconMetrics.backCapsuleDiameter
        super.init(frame: CGRect(x: 0, y: 0, width: d, height: d))

        backgroundColor = .clear
        clipsToBounds = false
        if usesAutoLayoutSize {
            translatesAutoresizingMaskIntoConstraints = false
            let wc = widthAnchor.constraint(equalToConstant: d)
            let hc = heightAnchor.constraint(equalToConstant: d)
            widthConstraint = wc
            heightConstraint = hc
            NSLayoutConstraint.activate([wc, hc])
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
        chromeSizeObserver = NotificationCenter.default.addObserver(
            forName: LiquidGlassChromeSizeSettings.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let nextD = NagramSettingsIconMetrics.backCapsuleDiameter
                self.widthConstraint?.constant = nextD
                self.heightConstraint?.constant = nextD
                self.invalidateIntrinsicContentSize()
                self.setNeedsLayout()
            }
        }

        isAccessibilityElement = true
        accessibilityTraits = [.button]
        accessibilityLabel = AppLocalized("Back")

        let rec = NagramHighlightGestureRecognizer(target: nil, action: nil)
        rec.touchEffectView = self
        rec.glassView = glassView
        rec.sizeIncrease = NagramTouchPhysics.defaultSizeIncrease
        addGestureRecognizer(rec)
        highlightRecognizer = rec
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let themeObserver { NotificationCenter.default.removeObserver(themeObserver) }
        if let chromeSizeObserver { NotificationCenter.default.removeObserver(chromeSizeObserver) }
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
            // Press scale, rubber stretch & radial touch sheen are driven 1:1
            // by `NagramHighlightGestureRecognizer` (`TouchEffect.swift`).
            _ = oldValue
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
    private var widthConstraint: NSLayoutConstraint?
    private nonisolated(unsafe) var chromeSizeObserver: NSObjectProtocol?

    init() {
        let d = NagramSettingsIconMetrics.backCapsuleDiameter
        super.init(frame: CGRect(x: 0, y: 0, width: d, height: 1))
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        translatesAutoresizingMaskIntoConstraints = false
        let wc = widthAnchor.constraint(equalToConstant: d)
        widthConstraint = wc
        NSLayoutConstraint.activate([
            wc,
            heightAnchor.constraint(equalToConstant: 1),
        ])
        chromeSizeObserver = NotificationCenter.default.addObserver(
            forName: LiquidGlassChromeSizeSettings.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.widthConstraint?.constant = NagramSettingsIconMetrics.backCapsuleDiameter
                self.invalidateIntrinsicContentSize()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let chromeSizeObserver { NotificationCenter.default.removeObserver(chromeSizeObserver) }
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: NagramSettingsIconMetrics.backCapsuleDiameter, height: 1)
    }
}

/// Invisible `reservedWidth×1pt` trailing placeholder placed in managed
/// controllers' `rightBarButtonItems` while `NagramSettingsTrailingHostView`
/// floats above `UINavigationBar`. UIKit honors this width so the inline title
/// shifts or truncates instead of colliding with multi-button or wide-pill
/// trailing glass capsules across compact widths, Dynamic Type, and RTL.
final class NagramSettingsTrailingSpacerView: UIView {
    private var widthConstraint: NSLayoutConstraint?
    private(set) var reservedWidth: CGFloat

    init(width: CGFloat) {
        let clamped = max(0.0, width)
        self.reservedWidth = clamped
        super.init(frame: CGRect(x: 0, y: 0, width: clamped, height: 1))
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(UILayoutPriority(999), for: .horizontal)
        let wc = widthAnchor.constraint(equalToConstant: clamped)
        wc.priority = UILayoutPriority(999)
        widthConstraint = wc
        NSLayoutConstraint.activate([
            wc,
            heightAnchor.constraint(equalToConstant: 1),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @discardableResult
    func updateWidth(_ width: CGFloat) -> Bool {
        let clamped = max(0.0, width)
        guard abs(reservedWidth - clamped) > 0.5 else { return false }
        reservedWidth = clamped
        widthConstraint?.constant = clamped
        invalidateIntrinsicContentSize()
        setNeedsUpdateConstraints()
        return true
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: reservedWidth, height: 1)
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

    /// Use the same lifecycle as the native edge observer, without touching the
    /// native recognizer. Only called by the armed Chat -> Home experiment.
    static func chatContentSpringWillCommit(in nav: UINavigationController) {
        NagramSettingsNavRegistry.mainPlatterCoordinator(for: nav)?.fixedChromeContentSpringWillCommit(in: nav)
    }

    static func chatContentSwipe(_ state: UIGestureRecognizer.State, in nav: UINavigationController) {
        NagramSettingsNavRegistry.mainPlatterCoordinator(for: nav)?.fixedChromePopGesture(changed: state, in: nav)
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

    private final class WeakMainPlatterBox: NSObject {
        weak var coordinator: NagramMainNavPlatterCoordinator?
        var strongCoordinator: NagramMainNavPlatterCoordinator?
        init(_ coordinator: NagramMainNavPlatterCoordinator, retain: Bool = false) {
            self.coordinator = coordinator
            self.strongCoordinator = retain ? coordinator : nil
        }
    }

    private static var didSwizzle = false
    nonisolated(unsafe) private static var attachmentKey: UInt8 = 0
    nonisolated(unsafe) private static var barAttachmentKey: UInt8 = 0
    nonisolated(unsafe) private static var managedNavItemKey: UInt8 = 0
    nonisolated(unsafe) private static var managedTrailingNavItemKey: UInt8 = 0
    nonisolated(unsafe) private static var trailingHostKey: UInt8 = 0
    nonisolated(unsafe) private static var mainPlatterKey: UInt8 = 0
    nonisolated(unsafe) private static var mainPlatterBarKey: UInt8 = 0

    static func registerMainPlatter(
        _ coordinator: NagramMainNavPlatterCoordinator,
        for nav: UINavigationController,
        retain: Bool = false
    ) {
        installHooksIfNeeded()
        let box = WeakMainPlatterBox(coordinator, retain: retain)
        objc_setAssociatedObject(nav, &mainPlatterKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        objc_setAssociatedObject(nav.navigationBar, &mainPlatterBarKey, WeakMainPlatterBox(coordinator), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func unregisterMainPlatter(for nav: UINavigationController) {
        objc_setAssociatedObject(nav, &mainPlatterKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        objc_setAssociatedObject(nav.navigationBar, &mainPlatterBarKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func mainPlatterCoordinator(for nav: UINavigationController) -> NagramMainNavPlatterCoordinator? {
        (objc_getAssociatedObject(nav, &mainPlatterKey) as? WeakMainPlatterBox)?.coordinator
    }

    static func mainPlatterCoordinator(for bar: UINavigationBar) -> NagramMainNavPlatterCoordinator? {
        (objc_getAssociatedObject(bar, &mainPlatterBarKey) as? WeakMainPlatterBox)?.coordinator
    }

    static func registerTrailingHost(_ host: NagramSettingsTrailingHostView, for vc: UIViewController) {
        objc_setAssociatedObject(vc, &trailingHostKey, WeakTrailingHostBox(host), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func unregisterTrailingHost(_ host: NagramSettingsTrailingHostView, for vc: UIViewController) {
        if let box = objc_getAssociatedObject(vc, &trailingHostKey) as? WeakTrailingHostBox,
           box.host === host {
            objc_setAssociatedObject(vc, &trailingHostKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            if let nav = vc.navigationController,
               let attachBox = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
               let attachment = attachBox.attachment {
                attachment.removeTrailingSpacer(from: vc)
            }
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

    static func registerTrailingNavItem(
        _ navItem: UINavigationItem,
        vc: UIViewController,
        attachment: NagramSettingsNavBackdropAttachment
    ) {
        installHooksIfNeeded()
        objc_setAssociatedObject(
            navItem,
            &managedTrailingNavItemKey,
            ManagedNavItemBox(attachment: attachment, vc: vc),
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
    }

    static func unregisterTrailingNavItem(_ navItem: UINavigationItem) {
        objc_setAssociatedObject(navItem, &managedTrailingNavItemKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func snapshotTrailingButtonsBeforeTransition(on nav: UINavigationController) {
        if #available(iOS 26.0, *) { return }
        if let mainCoord = mainPlatterCoordinator(for: nav) {
            mainCoord.prepareBeforePop(in: nav)
        }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.snapshotTrailingButtonsBeforeTransition(in: nav)
    }

    static func prepareBeforePush(_ viewController: UIViewController, on nav: UINavigationController) {
        if #available(iOS 26.0, *) { return }
        if let mainCoord = mainPlatterCoordinator(for: nav) {
            mainCoord.prepareBeforePush(viewController, in: nav)
        }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.prepareBeforePush(viewController, in: nav)
    }

    static func prepareBeforeSetViewControllers(_ viewControllers: [UIViewController], on nav: UINavigationController) {
        if #available(iOS 26.0, *) { return }
        if let mainCoord = mainPlatterCoordinator(for: nav) {
            mainCoord.prepareBeforeSetViewControllers(viewControllers, in: nav)
        }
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

    static func sanitizedRightBarButtonItems(
        _ items: [UIBarButtonItem]?,
        for navItem: UINavigationItem
    ) -> [UIBarButtonItem]? {
        if #available(iOS 26.0, *) { return nil }
        guard let box = objc_getAssociatedObject(navItem, &managedTrailingNavItemKey) as? ManagedNavItemBox,
              let attachment = box.attachment,
              let vc = box.vc,
              attachment.shouldInterceptTrailingNavItem(for: vc) else {
            return nil
        }
        return attachment.sanitizedRightBarButtonItems(items, for: vc, navItem: navItem)
    }

    static func syncIfManaged(_ nav: UINavigationController) {
        if #available(iOS 26.0, *) { return }
        if let mainCoord = mainPlatterCoordinator(for: nav) {
            mainCoord.syncDuringTransition(in: nav)
        }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.syncBackButtons()
        attachment.layoutBackdrop()
    }

    static func trailingHostDidUpdate(
        _ host: NagramSettingsTrailingHostView,
        for vc: UIViewController,
        in nav: UINavigationController
    ) {
        if #available(iOS 26.0, *) { return }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.handleTrailingHostUpdate(host, for: vc, in: nav)
    }

    static func syncBarIfManaged(_ bar: UINavigationBar) {
        if #available(iOS 26.0, *) { return }
        if let mainCoord = mainPlatterCoordinator(for: bar) {
            mainCoord.syncNavBarDuringTransition(bar)
        }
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
        if let mainCoord = mainPlatterCoordinator(for: nav) {
            mainCoord.handleStackTransition(on: nav, previousCount: previousCount, animated: animated)
        }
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
        swizzle(
            on: UINavigationItem.self,
            original: #selector(UINavigationItem.setRightBarButtonItems(_:animated:)),
            replacement: #selector(UINavigationItem.nagramSettings_setRightBarButtonItems(_:animated:))
        )
        swizzle(
            on: UINavigationItem.self,
            original: #selector(setter: UINavigationItem.rightBarButtonItems),
            replacement: #selector(UINavigationItem.nagramSettings_setRightBarButtonItemsDirect(_:))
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

    @objc func nagramSettings_setRightBarButtonItems(_ items: [UIBarButtonItem]?, animated: Bool) {
        if let sanitized = NagramSettingsNavRegistry.sanitizedRightBarButtonItems(items, for: self) {
            self.nagramSettings_setRightBarButtonItems(sanitized, animated: animated)
            return
        }
        self.nagramSettings_setRightBarButtonItems(items, animated: animated)
    }

    @objc func nagramSettings_setRightBarButtonItemsDirect(_ items: [UIBarButtonItem]?) {
        if let sanitized = NagramSettingsNavRegistry.sanitizedRightBarButtonItems(items, for: self) {
            self.nagramSettings_setRightBarButtonItemsDirect(sanitized)
            return
        }
        self.nagramSettings_setRightBarButtonItemsDirect(items)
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

    private final class TrackedTrailingSpacer {
        weak var vc: UIViewController?
        var reservedWidth: CGFloat
        var rightItemsObservation: NSKeyValueObservation?

        init(vc: UIViewController, reservedWidth: CGFloat) {
            self.vc = vc
            self.reservedWidth = reservedWidth
        }

        func invalidateObservation() {
            rightItemsObservation?.invalidate()
            rightItemsObservation = nil
        }
    }

    weak var nav: UINavigationController?
    private let installsTopFeather: Bool
    private let enablesTrailingHost: Bool
    private let usesPageBackgroundFeather: Bool
    private let usesHomeWallpaperFeather: Bool
    private let usesChatWallpaperTint: Bool
    private var enabled: Bool = false
    private var edgeEffectView: NagramEdgeEffectUIView?
    private var persistentBackButton: NagramSettingsBackCapsuleButton?
    private var pendingBackRequest: UUID?
    private var isAnimatingBackTransition = false
    private var transparentAppearance: UINavigationBarAppearance?
    private var savedStandardAppearance: UINavigationBarAppearance?
    private var savedScrollEdgeAppearance: UINavigationBarAppearance?
    private var savedCompactAppearance: UINavigationBarAppearance?
    private var savedCompactScrollEdgeAppearance: UINavigationBarAppearance?
    private var hasSavedAppearance = false
    private var popGestureDelegate: NagramSettingsPopGestureDelegate?
    private var trackedControllers: [ObjectIdentifier: TrackedController] = [:]
    private var trackedTrailingSpacers: [ObjectIdentifier: TrackedTrailingSpacer] = [:]
    private var pendingOutgoingTrailingButtonIds: Set<ObjectIdentifier> = []
    private var activePlatterView: NagramSettingsPlatterTransitionView?
    private var isPlatterInteractive: Bool = false
    private weak var activeBottomVC: UIViewController?
    private weak var activeTopVC: UIViewController?
    private var activeBottomHasBack: Bool = false
    private var activeTopHasBack: Bool = false
    private var activeBackFrameInNav: CGRect = .zero
    private var activeRowFrameInNav: CGRect = .zero
    private let glassHold = NagramSettingsGlassHold()
    private var lastAppliedThemeRevision: String? = nil
    private var isMutatingNavItems = false
    private nonisolated(unsafe) var observations: [NSKeyValueObservation] = []
    private nonisolated(unsafe) var settingsObserver: NSObjectProtocol?
    private nonisolated(unsafe) var themeObserver: NSObjectProtocol?
    private nonisolated(unsafe) var wallpaperObserver: NSObjectProtocol?
    private nonisolated(unsafe) var chromeSizeObserver: NSObjectProtocol?
    private nonisolated(unsafe) var contentSizeObserver: NSObjectProtocol?

    init(
        nav: UINavigationController,
        enabled: Bool,
        installsTopFeather: Bool = true,
        enablesTrailingHost: Bool = true,
        usesPageBackgroundFeather: Bool = false,
        usesHomeWallpaperFeather: Bool = false,
        usesChatWallpaperTint: Bool = false
    ) {
        self.nav = nav
        self.enabled = enabled
        self.installsTopFeather = installsTopFeather
        self.enablesTrailingHost = enablesTrailingHost
        self.usesPageBackgroundFeather = usesPageBackgroundFeather
        self.usesHomeWallpaperFeather = usesHomeWallpaperFeather
        self.usesChatWallpaperTint = usesChatWallpaperTint
        NagramSettingsNavRegistry.register(self, for: nav)
        installObservers(on: nav)
        apply(enabled: enabled)
    }

    deinit {
        observations.forEach { $0.invalidate() }
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
        if let themeObserver { NotificationCenter.default.removeObserver(themeObserver) }
        if let wallpaperObserver { NotificationCenter.default.removeObserver(wallpaperObserver) }
        if let chromeSizeObserver { NotificationCenter.default.removeObserver(chromeSizeObserver) }
        if let contentSizeObserver { NotificationCenter.default.removeObserver(contentSizeObserver) }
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
        wallpaperObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.wallpaperDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncThemeColors()
                self?.edgeEffectView?.refresh()
            }
        }
        chromeSizeObserver = NotificationCenter.default.addObserver(
            forName: LiquidGlassChromeSizeSettings.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.layoutBackdrop()
            }
        }
        contentSizeObserver = NotificationCenter.default.addObserver(
            forName: UIContentSizeCategory.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.layoutBackdrop()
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
        edgeEffectView?.refresh()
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
                self.removeStationaryEdgeEffect()
                self.pendingBackRequest = nil
                self.cancelActivePlatterTransition()
                self.isAnimatingBackTransition = false
                self.persistentBackButton?.removeFromSuperview()
                self.persistentBackButton = nil
                self.syncNavBarGlassCapsules(on: bar, suppressLightShadow: false)
                self.restoreAllBackButtons()
                self.restoreAllTrailingSpacers()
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
        cancelActivePlatterTransition()
        if let nav {
            NagramSettingsNavRegistry.unregister(for: nav)
        }
        apply(enabled: false)
        removeStationaryEdgeEffect()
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
        if let chromeSizeObserver {
            NotificationCenter.default.removeObserver(chromeSizeObserver)
            self.chromeSizeObserver = nil
        }
        if let contentSizeObserver {
            NotificationCenter.default.removeObserver(contentSizeObserver)
            self.contentSizeObserver = nil
        }
    }

    private func installPopGestureDelegateIfNeeded(on nav: UINavigationController) {
        guard let pop = nav.interactivePopGestureRecognizer else { return }
        NativeInteractivePopHapticBridge.attachIfNeeded(to: nav)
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
        // Configure only the destination's `UINavigationItem` pre-push; never
        // force an off-window synchronous full-view layout pass before
        // `pushViewController` mounts the controller into `nav`, which would
        // trigger redundant full SwiftUI `List`/`Form` builds before frame 0.
        if (viewController.navigationItem.title ?? "").isEmpty,
           let preseeded = NagramSettingsTitlePreseed.consumeIfFresh() {
            viewController.navigationItem.title = preseeded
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

    func shouldInterceptTrailingNavItem(for vc: UIViewController) -> Bool {
        guard enabled, enablesTrailingHost, !isMutatingNavItems else { return false }
        guard let entry = trackedTrailingSpacers[ObjectIdentifier(vc)],
              entry.reservedWidth > 0.5 else {
            return false
        }
        return true
    }

    func sanitizedRightBarButtonItems(
        _ items: [UIBarButtonItem]?,
        for vc: UIViewController,
        navItem: UINavigationItem
    ) -> [UIBarButtonItem]? {
        guard let targetWidth = trackedTrailingSpacers[ObjectIdentifier(vc)]?.reservedWidth,
              targetWidth > 0.5 else {
            return nil
        }
        let incoming = items ?? []
        if let firstSpacer = incoming.first?.customView as? NagramSettingsTrailingSpacerView,
           incoming.dropFirst().allSatisfy({ !($0.customView is NagramSettingsTrailingSpacerView) }) {
            firstSpacer.updateWidth(targetWidth)
            return nil
        }
        let nonSpacerItems = incoming.filter { !($0.customView is NagramSettingsTrailingSpacerView) }
        let existingSpacerItem = incoming.first(where: { $0.customView is NagramSettingsTrailingSpacerView })
            ?? (navItem.rightBarButtonItems ?? []).first(where: { $0.customView is NagramSettingsTrailingSpacerView })
        if let existingSpacerItem,
           let existingSpacer = existingSpacerItem.customView as? NagramSettingsTrailingSpacerView {
            existingSpacer.updateWidth(targetWidth)
            return [existingSpacerItem] + nonSpacerItems
        }
        return [makeTrailingSpacerBarButtonItem(width: targetWidth)] + nonSpacerItems
    }

    func syncBackButtons() {
        guard let nav else { return }
        guard enabled else {
            restoreAllBackButtons()
            restoreAllTrailingSpacers()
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
        for (id, entry) in trackedTrailingSpacers where !activeIDs.contains(id) || entry.vc == nil {
            entry.invalidateObservation()
            if let vc = entry.vc {
                NagramSettingsNavRegistry.unregisterTrailingNavItem(vc.navigationItem)
            }
            trackedTrailingSpacers.removeValue(forKey: id)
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

    private func makeTrailingSpacerBarButtonItem(width: CGFloat) -> UIBarButtonItem {
        let item = UIBarButtonItem(customView: NagramSettingsTrailingSpacerView(width: width))
        item.isAccessibilityElement = false
        return item
    }

    private func syncTrailingSpacer(
        for vc: UIViewController,
        reservedWidth: CGFloat,
        sideInset: CGFloat,
        in nav: UINavigationController
    ) {
        guard enabled, enablesTrailingHost else {
            removeTrailingSpacer(from: vc)
            return
        }
        guard reservedWidth > 0.5 else {
            removeTrailingSpacer(from: vc)
            return
        }

        let barWidth = nav.navigationBar.bounds.width > 1.0
            ? nav.navigationBar.bounds.width
            : nav.view.bounds.width
        let hasBack = nav.viewControllers.first !== vc
        let leadingReserve = sideInset + (hasBack ? NagramSettingsIconMetrics.backCapsuleDiameter : 0.0)
        let maxSafeWidth = barWidth > 1.0
            ? max(0.0, barWidth - leadingReserve - sideInset - 60.0)
            : reservedWidth
        let targetWidth = min(reservedWidth, maxSafeWidth)
        guard targetWidth > 0.5 else {
            removeTrailingSpacer(from: vc)
            return
        }

        guard !isMutatingNavItems else { return }

        let id = ObjectIdentifier(vc)
        let entry: TrackedTrailingSpacer
        if let existing = trackedTrailingSpacers[id] {
            existing.reservedWidth = targetWidth
            entry = existing
        } else {
            entry = TrackedTrailingSpacer(vc: vc, reservedWidth: targetWidth)
            trackedTrailingSpacers[id] = entry
        }

        let navItem = vc.navigationItem
        NagramSettingsNavRegistry.registerTrailingNavItem(navItem, vc: vc, attachment: self)
        if entry.rightItemsObservation == nil {
            entry.rightItemsObservation = navItem.observe(\.rightBarButtonItems, options: [.new]) { [weak self, weak vc] _, _ in
                Task { @MainActor [weak self, weak vc] in
                    guard let self, self.enabled, self.enablesTrailingHost, !self.isMutatingNavItems,
                          let nav = self.nav, let vc,
                          nav.viewControllers.contains(where: { $0 === vc }),
                          let tracked = self.trackedTrailingSpacers[ObjectIdentifier(vc)],
                          tracked.reservedWidth > 0.5 else {
                        return
                    }
                    let rawMargin = nav.navigationBar.layoutMargins.left
                    let inset = max(16.0, min(20.0, rawMargin))
                    self.syncTrailingSpacer(for: vc, reservedWidth: tracked.reservedWidth, sideInset: inset, in: nav)
                }
            }
        }

        let currentItems = navItem.rightBarButtonItems ?? []
        if let firstSpacer = currentItems.first?.customView as? NagramSettingsTrailingSpacerView,
           currentItems.dropFirst().allSatisfy({ !($0.customView is NagramSettingsTrailingSpacerView) }) {
            if firstSpacer.updateWidth(targetWidth) {
                nav.navigationBar.setNeedsLayout()
            }
            return
        }

        isMutatingNavItems = true
        defer { isMutatingNavItems = false }

        let nonSpacerItems = currentItems.filter { !($0.customView is NagramSettingsTrailingSpacerView) }
        let spacerItem: UIBarButtonItem
        if let existingItem = currentItems.first(where: { $0.customView is NagramSettingsTrailingSpacerView }),
           let existingSpacer = existingItem.customView as? NagramSettingsTrailingSpacerView {
            existingSpacer.updateWidth(targetWidth)
            spacerItem = existingItem
        } else {
            spacerItem = makeTrailingSpacerBarButtonItem(width: targetWidth)
        }
        UIView.performWithoutAnimation {
            navItem.setRightBarButtonItems([spacerItem] + nonSpacerItems, animated: false)
        }
        nav.navigationBar.setNeedsLayout()
    }

    func removeTrailingSpacer(from vc: UIViewController) {
        let id = ObjectIdentifier(vc)
        let entry = trackedTrailingSpacers.removeValue(forKey: id)
        entry?.invalidateObservation()

        let navItem = vc.navigationItem
        NagramSettingsNavRegistry.unregisterTrailingNavItem(navItem)
        let currentItems = navItem.rightBarButtonItems ?? []
        guard currentItems.contains(where: { $0.customView is NagramSettingsTrailingSpacerView }) else {
            return
        }

        guard !isMutatingNavItems else { return }
        isMutatingNavItems = true
        defer { isMutatingNavItems = false }

        let remaining = currentItems.filter { !($0.customView is NagramSettingsTrailingSpacerView) }
        UIView.performWithoutAnimation {
            navItem.setRightBarButtonItems(remaining.isEmpty ? nil : remaining, animated: false)
        }
        nav?.navigationBar.setNeedsLayout()
    }

    private func restoreAllTrailingSpacers() {
        let entries = trackedTrailingSpacers
        trackedTrailingSpacers.removeAll()
        for (_, entry) in entries {
            entry.invalidateObservation()
            guard let vc = entry.vc else { continue }
            let navItem = vc.navigationItem
            NagramSettingsNavRegistry.unregisterTrailingNavItem(navItem)
            let currentItems = navItem.rightBarButtonItems ?? []
            guard currentItems.contains(where: { $0.customView is NagramSettingsTrailingSpacerView }) else {
                continue
            }
            let remaining = currentItems.filter { !($0.customView is NagramSettingsTrailingSpacerView) }
            isMutatingNavItems = true
            UIView.performWithoutAnimation {
                navItem.setRightBarButtonItems(remaining.isEmpty ? nil : remaining, animated: false)
            }
            isMutatingNavItems = false
        }
        nav?.navigationBar.setNeedsLayout()
    }

    private func containsTrailingSpacerView(in view: UIView) -> Bool {
        if view is NagramSettingsTrailingSpacerView { return true }
        var queue: [UIView] = view.subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if current is NagramSettingsTrailingSpacerView { return true }
            queue.append(contentsOf: current.subviews)
        }
        return false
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
        let button = NagramSettingsBackCapsuleButton(usesAutoLayoutSize: false) { [weak self, weak nav] in
            guard let self, let nav else { return }
            self.requestBack(on: nav)
        }
        bar.addSubview(button)
        persistentBackButton = button
        return button
    }

    /// Keep at most one deliberate tap while UIKit commits the preceding stack
    /// change. Bind it to the exact destination so a cancelled or superseded
    /// transition cannot pop an unrelated page.
    private func requestBack(on nav: UINavigationController) {
        guard enabled, self.nav === nav, pendingBackRequest == nil,
              nav.viewControllers.count > 1, let target = nav.topViewController else { return }
        guard let coordinator = nav.transitionCoordinator else {
            if nav.popViewController(animated: true) != nil { Haptics.impact(.light) }
            return
        }
        guard !coordinator.isInteractive,
              coordinator.viewController(forKey: .to) === target else { return }
        let request = UUID()
        let deadline = CACurrentMediaTime() + 0.8
        pendingBackRequest = request
        let registered = coordinator.animate(alongsideTransition: nil) { [weak self, weak nav, weak target] context in
            let cancelled = context.isCancelled
            DispatchQueue.main.async { [weak self, weak nav, weak target] in
                self?.completeBackRequest(request, on: nav, target: target, cancelled: cancelled, deadline: deadline)
            }
        }
        if !registered {
            // A late registration may be refused. Wait briefly for UIKit to
            // release the coordinator; never send a competing pop.
            completeBackRequest(request, on: nav, target: target, cancelled: false, deadline: deadline)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            if let self, self.pendingBackRequest == request { self.pendingBackRequest = nil }
        }
    }

    private func completeBackRequest(_ request: UUID, on nav: UINavigationController?,
                                     target: UIViewController?, cancelled: Bool, deadline: CFTimeInterval) {
        guard pendingBackRequest == request else { return }
        guard !cancelled, enabled, let nav, self.nav === nav, let target,
              nav.topViewController === target, nav.viewControllers.count > 1,
              nav.viewIfLoaded?.window != nil, nav.presentedViewController == nil,
              CACurrentMediaTime() < deadline else {
            pendingBackRequest = nil
            return
        }
        if let transition = nav.transitionCoordinator {
            guard !transition.isInteractive, transition.viewController(forKey: .to) === target else {
                pendingBackRequest = nil
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) { [weak self, weak nav, weak target] in
                self?.completeBackRequest(request, on: nav, target: target, cancelled: false, deadline: deadline)
            }
            return
        }
        pendingBackRequest = nil
        if nav.popViewController(animated: true) != nil { Haptics.impact(.light) }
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
        let searchActive = isSearchActive(in: nav, bar: bar, contentFrame: contentFrame)
        if searchActive && activePlatterView != nil {
            cancelActivePlatterTransition()
        }
        // UIKit's title-content alpha can drop during a page/search drawer
        // layout. The persistent control is not owned by that title view.
        let shouldShow = hasBack && !barHidden && !searchActive
        if button.isHidden != !shouldShow {
            button.isHidden = !shouldShow
        }
        let targetAlpha: CGFloat = shouldShow ? 1.0 : 0.0
        if abs(button.alpha - targetAlpha) > 0.01 {
            button.alpha = targetAlpha
        }
        button.isUserInteractionEnabled = shouldShow

        if let topVC = nav.topViewController,
           let trailingHost = NagramSettingsNavRegistry.trailingHost(for: topVC) {
            // Never hide `trailingHost` based on `_UINavigationBarContentView.alpha`:
            // root screens without native toolbar items can report `contentAlpha == 0`
            // on iOS 16 even while the bar is visible, which previously hid "Done".
            let hideTrailing = barHidden || searchActive
            let trailingAlpha: CGFloat = hideTrailing ? 0.0 : 1.0
            if abs(trailingHost.alpha - trailingAlpha) > 0.01 {
                trailingHost.alpha = trailingAlpha
            }
            trailingHost.isUserInteractionEnabled = !hideTrailing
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

    private func cancelActivePlatterTransition() {
        isAnimatingBackTransition = false
        isPlatterInteractive = false
        activeBottomVC = nil
        activeTopVC = nil
        glassHold.release()
        if let platterView = activePlatterView {
            platterView.stopAndClear()
            platterView.removeFromSuperview()
            activePlatterView = nil
        }
    }

    func handleTrailingHostUpdate(
        _ host: NagramSettingsTrailingHostView,
        for vc: UIViewController,
        in nav: UINavigationController
    ) {
        syncBackButtons()
        layoutBackdrop()
        guard enabled, let platterView = activePlatterView else { return }
        let isTopMatch = (vc === activeTopVC)
        let isBottomMatch = (vc === activeBottomVC)
        guard isTopMatch || isBottomMatch else { return }
        glassHold.holdAdditionalHost(host)
        let updatedSide = buildPlatterSide(
            for: vc,
            hasBackCapsule: isTopMatch ? activeTopHasBack : activeBottomHasBack,
            backFrameInNav: activeBackFrameInNav,
            rowFrameInNav: activeRowFrameInNav,
            in: nav
        )
        platterView.updateSide(isTop: isTopMatch, side: updatedSide)
    }

    private func buildPlatterSide(
        for vc: UIViewController,
        hasBackCapsule: Bool,
        backFrameInNav: CGRect,
        rowFrameInNav: CGRect,
        in nav: UINavigationController
    ) -> NagramSettingsPlatterTransitionView.Side {
        let isDark = nav.traitCollection.userInterfaceStyle == .dark
        var slots: [NagramSettingsPlatterTransitionView.Role: NagramSettingsPlatterTransitionView.SideSlot] = [:]

        if hasBackCapsule, backFrameInNav.width > 1.0, backFrameInNav.height > 1.0 {
            let chevron = NagramSettingsBackCapsuleButton.makeBackChevronContentView(size: backFrameInNav.size)
            let backPress: (scale: CGFloat, glow: CGFloat) = persistentBackButton?.currentPressStateForTransition ?? (scale: 1.0, glow: 0.0)
            slots[.leading] = NagramSettingsPlatterTransitionView.SideSlot(
                role: .leading,
                frame: backFrameInNav,
                contentView: chevron,
                tintColor: nil,
                pressScale: backPress.scale,
                pressGlow: backPress.glow,
                signature: "nagram.back"
            )
        }

        if let trailingHost = NagramSettingsNavRegistry.trailingHost(for: vc) {
            let ownerKey = "\(ObjectIdentifier(vc).hashValue)"
            let extracted = trailingHost.extractCapsuleSlots(
                in: nav.view,
                ownerKey: ownerKey
            )
            for (index, item) in extracted.enumerated() {
                let role: NagramSettingsPlatterTransitionView.Role = .trailing(index)
                let slice = trailingHost.makeContentSliceView(for: item.frameInHost)
                slots[role] = NagramSettingsPlatterTransitionView.SideSlot(
                    role: role,
                    frame: item.frameInNav,
                    contentView: slice,
                    tintColor: item.tintColor,
                    pressScale: item.pressScale,
                    pressGlow: item.pressGlow,
                    signature: item.signature
                )
            }
        }

        return NagramSettingsPlatterTransitionView.Side(
            slots: slots,
            rowFrame: rowFrameInNav,
            isDark: isDark
        )
    }

    private func startPlatterTransition(
        on nav: UINavigationController,
        coordinator: UIViewControllerTransitionCoordinator,
        previousCount: Int,
        newCount: Int
    ) -> Bool {
        guard let fromVC = coordinator.viewController(forKey: .from),
              let toVC = coordinator.viewController(forKey: .to) else {
            return false
        }
        let bar = nav.navigationBar
        let contentView = findNavigationBarContentView(in: bar)
        let contentFrame: CGRect
        if let cv = contentView, cv.frame.height > 1.0 {
            contentFrame = cv.frame
        } else {
            let fallbackHeight = min(max(bar.bounds.height, 44.0), 56.0)
            contentFrame = CGRect(x: 0, y: 0, width: bar.bounds.width, height: fallbackHeight)
        }
        if isSearchActive(in: nav, bar: bar, contentFrame: contentFrame)
            || fromVC.navigationItem.searchController?.isActive == true
            || toVC.navigationItem.searchController?.isActive == true {
            return false
        }

        // Avoid forcing an extra full-page `toVC.view.setNeedsLayout() +
        // layoutIfNeeded()` inside `pushViewController`: heavy Settings lists
        // (`ProviderInstancesView`, `ModelGroupsView`, `AppearanceSettingsView`)
        // would otherwise pay 3× synchronous `UICollectionView` builds before
        // the slide begins. If `toVC`'s trailing host mounts on the first
        // transition tick, `handleTrailingHostUpdate` retargets `platterView`
        // seamlessly on `Spring(0.416, bounce: 0.25)`.
        syncPerVCChrome(for: fromVC, in: nav, isTop: false, searchActive: false)
        syncPerVCChrome(for: toVC, in: nav, isTop: true, searchActive: false)

        let button = ensurePersistentBackButton(on: bar, in: nav)
        let d = NagramSettingsIconMetrics.backCapsuleDiameter
        let isRTL = bar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let rawMargin = contentView?.layoutMargins.left ?? bar.layoutMargins.left
        let sideInset = max(16.0, min(20.0, rawMargin))
        let backX = isRTL ? max(0.0, bar.bounds.width - sideInset - d) : sideInset
        let backY = round((contentFrame.midY - d * 0.5) * 2.0) * 0.5
        let backFrameInBar = CGRect(x: backX, y: backY, width: d, height: d)
        let backFrameInNav = bar.convert(backFrameInBar, to: nav.view)
        let rowFrameInNav = bar.convert(contentFrame, to: nav.view)

        let isPush = newCount > previousCount
        let fromHasBack = previousCount > 1
        let toHasBack = newCount > 1

        let fromSide = buildPlatterSide(
            for: fromVC,
            hasBackCapsule: fromHasBack,
            backFrameInNav: backFrameInNav,
            rowFrameInNav: rowFrameInNav,
            in: nav
        )
        let toSide = buildPlatterSide(
            for: toVC,
            hasBackCapsule: toHasBack,
            backFrameInNav: backFrameInNav,
            rowFrameInNav: rowFrameInNav,
            in: nav
        )

        if fromSide.slots.isEmpty && toSide.slots.isEmpty {
            return false
        }

        cancelActivePlatterTransition()

        let bottomSide = isPush ? fromSide : toSide
        let topSide = isPush ? toSide : fromSide
        activeBottomVC = isPush ? fromVC : toVC
        activeTopVC = isPush ? toVC : fromVC
        activeBottomHasBack = isPush ? fromHasBack : toHasBack
        activeTopHasBack = isPush ? toHasBack : fromHasBack
        activeBackFrameInNav = backFrameInNav
        activeRowFrameInNav = rowFrameInNav

        let platterView = NagramSettingsPlatterTransitionView(frame: nav.view.bounds)
        platterView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        nav.view.addSubview(platterView)
        nav.view.bringSubviewToFront(platterView)
        activePlatterView = platterView

        let fromHost = NagramSettingsNavRegistry.trailingHost(for: fromVC)
        let toHost = NagramSettingsNavRegistry.trailingHost(for: toVC)
        let heldHosts = [fromHost, toHost].compactMap { $0 }

        isAnimatingBackTransition = true
        button.layer.removeAllAnimations()
        button.transform = .identity
        button.isHidden = !(fromHasBack || toHasBack)
        button.alpha = (fromHasBack || toHasBack) ? 1.0 : 0.0
        button.isUserInteractionEnabled = (fromHasBack || toHasBack)

        isPlatterInteractive = coordinator.isInteractive
        glassHold.hold(
            backButton: button,
            trailingHosts: heldHosts,
            isInteractive: coordinator.isInteractive,
            interrupted: { [weak self] fromHitTest in
                self?.finishPlatterHandover(fromHitTest: fromHitTest)
            }
        )

        platterView.onSettled = { [weak self] in
            guard let self else { return }
            if let nav = self.nav, nav.transitionCoordinator == nil {
                self.finishPlatterHandover()
            }
        }

        platterView.setSides(bottom: bottomSide, top: topSide)
        platterView.beginTransition(isInteractive: coordinator.isInteractive, toTop: isPush)

        if coordinator.isInteractive {
            coordinator.notifyWhenInteractionChanges { [weak self, weak platterView] context in
                let isCancelled = context.isCancelled
                MainActor.assumeIsolated {
                    guard let self, let platterView, self.activePlatterView === platterView else { return }
                    guard self.isPlatterInteractive else { return }
                    self.isPlatterInteractive = false
                    let towardTop = isPush ? !isCancelled : isCancelled
                    platterView.endInteraction(towardTop: towardTop)
                    self.glassHold.armSafetyCapIfNeeded()
                }
            }
        }

        coordinator.animate(alongsideTransition: nil) { [weak self, weak platterView, weak fromVC, weak toVC] context in
            let isCancelled = context.isCancelled
            MainActor.assumeIsolated {
                guard let self, let platterView, self.activePlatterView === platterView else { return }
                if self.isPlatterInteractive {
                    self.isPlatterInteractive = false
                    let towardTop = isPush ? !isCancelled : isCancelled
                    platterView.endInteraction(towardTop: towardTop)
                }
                let settledVC = isCancelled ? fromVC : toVC
                let departedVC = isCancelled ? toVC : fromVC
                if let departedVC,
                   let departedHost = NagramSettingsNavRegistry.trailingHost(for: departedVC) {
                    self.glassHold.releaseDepartedHost(departedHost)
                }
                let settledHost = settledVC.flatMap { NagramSettingsNavRegistry.trailingHost(for: $0) }
                if let nav = self.nav {
                    self.syncBackButtons()
                    let settledHasBack = nav.viewControllers.count > 1
                    self.persistentBackButton?.isHidden = !settledHasBack
                    self.persistentBackButton?.alpha = settledHasBack ? 1.0 : 0.0
                    self.persistentBackButton?.isUserInteractionEnabled = settledHasBack
                }
                self.glassHold.markSettled(host: settledHost)
                if !platterView.isAnimating {
                    self.finishPlatterHandover()
                }
            }
        }

        return true
    }

    private func finishPlatterHandover(fromHitTest: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isAnimatingBackTransition = false
        isPlatterInteractive = false
        activeBottomVC = nil
        activeTopVC = nil
        glassHold.release()
        if let platterView = activePlatterView {
            activePlatterView = nil
            if fromHitTest {
                // Restore the real control in this hit test, but do not relayout
                // the navigation bar or mutate its hierarchy during traversal.
                platterView.isHidden = true
                DispatchQueue.main.async {
                    platterView.stopAndClear()
                    platterView.removeFromSuperview()
                }
            } else {
                platterView.stopAndClear()
                platterView.removeFromSuperview()
            }
        }
        if !fromHitTest {
            persistentBackButton?.transform = .identity
            layoutBackdrop()
        }
        CATransaction.commit()
        if fromHitTest {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.enabled, let nav = self.nav,
                      self.persistentBackButton?.superview === nav.navigationBar,
                      self.activePlatterView == nil, !self.isAnimatingBackTransition else { return }
                self.layoutBackdrop()
            }
        }
    }

    func handleStackTransition(
        on nav: UINavigationController,
        previousCount: Int,
        animated: Bool
    ) {
        // A separate, newer stack mutation supersedes any pending intent.
        pendingBackRequest = nil
        syncBackButtons()
        layoutBackdrop()
        guard enabled else {
            cancelActivePlatterTransition()
            return
        }
        let bar = nav.navigationBar
        let button = ensurePersistentBackButton(on: bar, in: nav)
        let newCount = nav.viewControllers.count
        let barHidden = nav.isNavigationBarHidden || bar.isHidden || bar.alpha < 0.01

        // For non-per-page modal sheets using standard `.toolbar` trailing items,
        // keep UIKit trailing bar acceleration active alongside our `<` platter.
        if !enablesTrailingHost, animated, !barHidden, let coordinator = nav.transitionCoordinator,
           !coordinator.isInteractive, !UIAccessibility.isReduceMotionEnabled {
            accelerateTrailingBarTransition(on: nav, coordinator: coordinator)
        } else {
            pendingOutgoingTrailingButtonIds.removeAll()
        }

        // Primary path: Nagram-iOS floating platter transition overlay
        // (`NavigationBarPlatterTransitionView` + `NavigationBarGlassHold`).
        if animated, !barHidden, let coordinator = nav.transitionCoordinator,
           startPlatterTransition(
               on: nav,
               coordinator: coordinator,
               previousCount: previousCount,
               newCount: newCount
           ) {
            return
        }

        cancelActivePlatterTransition()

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

        // Fallback depth 1 <-> 2 bloom when coordinator is absent or search is active.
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
                if !containsTrailingSpacerView(in: current),
                   current.bounds.width > 1 && current.bounds.height > 1 {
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

    private func removeStationaryEdgeEffect() {
        edgeEffectView?.removeFromSuperview()
        edgeEffectView = nil
    }

    private func ensureStationaryEdgeEffect() -> NagramEdgeEffectUIView {
        if let existing = edgeEffectView {
            return existing
        }
        let v = NagramEdgeEffectUIView()
        v.edge = .top
        v.featherHeight = 80
        v.blurEnabled = true
        v.usesChatWallpaper = false
        if usesHomeWallpaperFeather {
            v.usesChatWallpaperProvider = { NagramOpticsThemeBridge.hasActiveHomeWallpaper() }
        }
        let usePageBg = usesPageBackgroundFeather
        if usesChatWallpaperTint {
            v.solidColorProvider = {
                UIColor { traits in
                    let isDark = traits.userInterfaceStyle == .dark
                    let tint = NagramOpticsThemeBridge.activeWallpaperTintColor(isDark)
                        ?? NagramOpticsThemeBridge.groupedPageBackground()
                    return tint.resolvedColor(with: traits).withAlphaComponent(1.0)
                }
            }
        } else {
            v.solidColorProvider = {
                usePageBg
                    ? NagramOpticsThemeBridge.fallbackPageBackground()
                    : NagramOpticsThemeBridge.groupedPageBackground()
            }
        }
        edgeEffectView = v
        return v
    }

    private func layoutStationaryEdgeEffect(in nav: UINavigationController) {
        let bar = nav.navigationBar
        let activeSearchBar = visibleSearchBar(in: bar)
        guard installsTopFeather || activeSearchBar != nil else {
            removeStationaryEdgeEffect()
            return
        }
        let barHidden = nav.isNavigationBarHidden || bar.isHidden || bar.alpha < 0.01
        let veil = ensureStationaryEdgeEffect()
        if veil.isHidden != barHidden {
            veil.isHidden = barHidden
        }
        guard !barHidden else { return }
        let width = nav.view.bounds.width
        guard width > 1 else { return }
        let contentView = findNavigationBarContentView(in: bar)
        let contentFrame: CGRect
        if let cv = contentView, cv.frame.height > 1.0 {
            contentFrame = cv.frame
        } else {
            let fallbackHeight = min(max(bar.bounds.height, 44.0), 56.0)
            contentFrame = CGRect(x: 0, y: 0, width: bar.bounds.width, height: fallbackHeight)
        }
        let barMinY = bar.frame.maxY > 1 ? bar.frame.minY : (nav.view.safeAreaInsets.top > 0 ? nav.view.safeAreaInsets.top : 47.0)
        let showingSearchBar = activeSearchBar != nil
        var barBottom = bar.frame.maxY > 1 ? bar.frame.maxY : (barMinY + max(44.0, contentFrame.height))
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
        let targetExtend: CGFloat = showingSearchBar ? 10 : 24
        if abs(veil.featherHeight - targetFeather) > 0.5 {
            veil.featherHeight = targetFeather
        }
        if veil.solidTopAlphaOverride != nil {
            veil.solidTopAlphaOverride = nil
        }
        let targetFrame = CGRect(x: 0, y: 0, width: width, height: barBottom + targetExtend)
        if abs(veil.frame.width - targetFrame.width) > 0.5
            || abs(veil.frame.height - targetFrame.height) > 0.5
            || abs(veil.frame.minY - targetFrame.minY) > 0.5 {
            UIView.performWithoutAnimation {
                veil.frame = targetFrame
            }
        }
        if veil.superview !== nav.view {
            nav.view.insertSubview(veil, belowSubview: bar)
        } else if let vIdx = nav.view.subviews.firstIndex(of: veil),
                  let bIdx = nav.view.subviews.firstIndex(of: bar),
                  vIdx > bIdx {
            nav.view.insertSubview(veil, belowSubview: bar)
        }
        if let platterView = activePlatterView, nav.view.subviews.last !== platterView {
            nav.view.bringSubviewToFront(platterView)
        }
        veil.refresh()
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
            if current is NagramSettingsTrailingSpacerView {
                cursor = current.superview
                continue
            }
            let name = NSStringFromClass(type(of: current))
            if name.contains("ButtonBarButton") && containsTrailingSpacerView(in: current) {
                cursor = current.superview
                continue
            }
            if current is UIControl || current is UISearchBar || current is UITextField {
                return false
            }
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
        let barMinY = bar.frame.maxY > 1 ? bar.frame.minY : (nav.view.safeAreaInsets.top > 0 ? nav.view.safeAreaInsets.top : 47.0)
        let navBarMidYInNav = barMinY + contentFrame.midY
        let rawMargin = contentView?.layoutMargins.left ?? bar.layoutMargins.left
        let sideInset = max(16.0, min(20.0, rawMargin))

        guard let trailingHost = NagramSettingsNavRegistry.trailingHost(for: vc) else {
            removeTrailingSpacer(from: vc)
            return
        }

        // Mount rest-state trailing host directly on `nav.view` right ABOVE
        // `nav.navigationBar` (and above the stationary top feather veil) so it
        // never slides horizontally fighting `NagramSettingsPlatterTransitionView`
        // and never gets blurred/dimmed by the top feather veil.
        // Always detach `hostingController` from any page VC parent before
        // inserting into `nav.view` to avoid UIKit's
        // `UIViewControllerHierarchyInconsistency` crash on iOS 16.
        trailingHost.detachFromParentControllerIfNeeded()
        if trailingHost.superview !== nav.view {
            nav.view.insertSubview(trailingHost, aboveSubview: bar)
        } else if let tIdx = nav.view.subviews.firstIndex(of: trailingHost),
                  let bIdx = nav.view.subviews.firstIndex(of: bar),
                  tIdx < bIdx {
            nav.view.insertSubview(trailingHost, aboveSubview: bar)
        }
        let showInRest = isTop && !barHidden
        trailingHost.layout(
            in: nav.view,
            navBarMidYInContainer: navBarMidYInNav,
            sideInset: sideInset,
            visible: showInRest
        )
        if !searchActive {
            let spacerWidth = trailingHost.hasVisibleCapsules ? trailingHost.reservedTrailingWidth : 0.0
            syncTrailingSpacer(for: vc, reservedWidth: spacerWidth, sideInset: sideInset, in: nav)
        }
        let shouldHideTrailing = !isTop || barHidden || searchActive
        let targetAlpha: CGFloat = shouldHideTrailing ? 0.0 : 1.0
        if abs(trailingHost.alpha - targetAlpha) > 0.01 {
            if searchActive && isTop {
                UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
                    trailingHost.alpha = targetAlpha
                }
            } else {
                trailingHost.alpha = targetAlpha
            }
        }
        trailingHost.isUserInteractionEnabled = !shouldHideTrailing
    }

    func layoutBackdrop() {
        guard enabled, let nav else { return }
        let bar = nav.navigationBar
        ensureTransparentAppearance(on: bar)
        layoutStationaryEdgeEffect(in: nav)
        layoutPersistentBackButton(in: nav)
        syncNavBarGlassCapsules(on: bar, suppressLightShadow: true)

        let stack = nav.viewControllers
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
        let activeHostIDs = Set(
            stack.compactMap { NagramSettingsNavRegistry.trailingHost(for: $0) }.map { ObjectIdentifier($0) }
        )
        for subview in nav.view.subviews {
            if let orphanHost = subview as? NagramSettingsTrailingHostView,
               !activeHostIDs.contains(ObjectIdentifier(orphanHost)) {
                orphanHost.isHidden = true
                orphanHost.alpha = 0.0
                orphanHost.isUserInteractionEnabled = false
            }
        }
        for vc in stack {
            syncPerVCChrome(for: vc, in: nav, isTop: vc === topVC, searchActive: searchActive)
        }
        if let topVC, glassHold.isHeld {
            let settledHost = NagramSettingsNavRegistry.trailingHost(for: topVC)
            glassHold.barLaidOut(settledHost: settledHost)
        }
        if let platterView = activePlatterView {
            if nav.view.subviews.last !== platterView {
                nav.view.bringSubviewToFront(platterView)
            }
        }
    }
}

// MARK: - Nagram-iOS Floating Platter Transition & Lingering Glass Hold
// Ported directly from NextAlone/Nagram-iOS:
//   - `NavigationBarGlassHold.swift`: lingering hand-off after screen slide ends,
//     instant touch/layout interruption, 1.6s safety cap
//   - `NavigationBarPlatterTransitionView.swift`: role-based capsule pairing
//     (`.leading` / `.trailing(0)` / `.trailing(1)`), In-place Morph + ScalePulse,
//     Matched Morph + TranslationKick, Materialize/Dematerialize, interactive
//     swipe-back hold-until-release, and Render-Server `CAKeyframeAnimation` baking.

@MainActor
private final class NagramSettingsGlassHold {
    private final class WeakHostBox {
        weak var host: NagramSettingsTrailingHostView?
        init(_ host: NagramSettingsTrailingHostView) { self.host = host }
    }

    private(set) var isHeld: Bool = false
    private var isSettledLingering: Bool = false
    private var hasArmedSafetyCap: Bool = false
    private var generation: Int = 0
    private var interrupted: ((Bool) -> Void)?
    private weak var heldBackButton: NagramSettingsBackCapsuleButton?
    private var heldHosts: [ObjectIdentifier: WeakHostBox] = [:]
    private var settledHostID: ObjectIdentifier?
    private var heldSettledFrame: CGRect = .zero

    func hold(
        backButton: NagramSettingsBackCapsuleButton?,
        trailingHosts: [NagramSettingsTrailingHostView],
        isInteractive: Bool = false,
        interrupted: @escaping (Bool) -> Void
    ) {
        release()
        generation &+= 1
        isHeld = true
        isSettledLingering = false
        hasArmedSafetyCap = false
        self.interrupted = interrupted
        heldBackButton = backButton
        settledHostID = nil
        heldSettledFrame = .zero

        if let backButton {
            backButton.isHeldByTransition = true
            backButton.onTouchDuringHold = { [weak self] in
                self?.interrupt(fromHitTest: true)
            }
        }
        for host in trailingHosts {
            holdAdditionalHost(host)
        }

        // Only arm the 1.6s linger cap immediately for non-interactive pushes/pops.
        // Interactive swipe-backs can legitimately last 5+ seconds while the user
        // holds their finger on screen (matching Nagram-iOS `NavigationBarGlassHold.swift`).
        if !isInteractive {
            armSafetyCapIfNeeded()
        }
    }

    func armSafetyCapIfNeeded() {
        guard isHeld, !hasArmedSafetyCap else { return }
        hasArmedSafetyCap = true
        let token = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isHeld, self.generation == token else { return }
                self.interrupt()
            }
        }
    }

    func holdAdditionalHost(_ host: NagramSettingsTrailingHostView) {
        guard isHeld else { return }
        let id = ObjectIdentifier(host)
        heldHosts[id] = WeakHostBox(host)
        host.isHeldByTransition = true
        host.onTouchDuringHold = { [weak self] in
            self?.interrupt(fromHitTest: true)
        }
    }

    func releaseDepartedHost(_ host: NagramSettingsTrailingHostView) {
        let id = ObjectIdentifier(host)
        heldHosts.removeValue(forKey: id)
        host.onTouchDuringHold = nil
        host.isHeldByTransition = false
    }

    func markSettled(host: NagramSettingsTrailingHostView?) {
        guard isHeld else { return }
        isSettledLingering = true
        armSafetyCapIfNeeded()
        if let host {
            settledHostID = ObjectIdentifier(host)
            heldSettledFrame = host.frame
        } else {
            settledHostID = nil
            heldSettledFrame = .zero
        }
    }

    func barLaidOut(settledHost: NagramSettingsTrailingHostView?) {
        guard isHeld, isSettledLingering, let settledHostID, let settledHost,
              ObjectIdentifier(settledHost) == settledHostID,
              heldSettledFrame.width > 0.5 else {
            return
        }
        let current = settledHost.frame
        if abs(current.minX - heldSettledFrame.minX) > 1.0
            || abs(current.minY - heldSettledFrame.minY) > 1.0
            || abs(current.width - heldSettledFrame.width) > 1.0
            || abs(current.height - heldSettledFrame.height) > 1.0 {
            interrupt()
        }
    }

    func interrupt(fromHitTest: Bool = false) {
        // Do not change the visual handoff while a swipe can still cancel.
        guard isHeld, !fromHitTest || isSettledLingering else { return }
        let callback = interrupted
        interrupted = nil
        release()
        callback?(fromHitTest)
    }

    func release() {
        generation &+= 1
        isHeld = false
        isSettledLingering = false
        hasArmedSafetyCap = false
        interrupted = nil
        settledHostID = nil
        heldSettledFrame = .zero
        if let back = heldBackButton {
            back.onTouchDuringHold = nil
            back.isHeldByTransition = false
        }
        heldBackButton = nil
        for box in heldHosts.values {
            box.host?.onTouchDuringHold = nil
            box.host?.isHeldByTransition = false
        }
        heldHosts.removeAll()
    }
}

@MainActor
private final class NagramSettingsPlatterTransitionView: UIView {
    enum Role: Hashable {
        case leading
        case center
        case trailing(Int)

        var rightIndex: Int? {
            if case let .trailing(idx) = self { return idx }
            return nil
        }

        static func all(rightCount: Int) -> [Role] {
            var roles: [Role] = [.leading, .center]
            if rightCount > 0 {
                for idx in 0..<rightCount {
                    roles.append(.trailing(idx))
                }
            }
            return roles
        }
    }

    enum SideKind {
        case bottom
        case top
    }

    struct SideSlot {
        let role: Role
        let frame: CGRect
        let contentView: UIView
        let tintColor: UIColor?
        let pressScale: CGFloat
        let pressGlow: CGFloat
        let signature: String
        var usesWallpaperTint: Bool = false
        var suppressesShadowInLightMode: Bool = true
    }

    struct Side {
        var slots: [Role: SideSlot]
        var rowFrame: CGRect
        var isDark: Bool
    }

    private struct Motion {
        let reduce: Bool

        var transition: NagramNavigationSpring {
            reduce ? NagramNavigationGlassSettings.materialize : NagramNavigationGlassSettings.transition
        }

        var blurRadius: CGFloat {
            reduce ? 0.0 : NagramNavigationGlassSettings.blurRadius
        }

        var matchScale: CGSize {
            reduce
                ? CGSize(width: 1.0, height: 1.0)
                : CGSize(width: NagramNavigationGlassSettings.matchScale, height: NagramNavigationGlassSettings.matchScale)
        }

        func materializeScale(size: CGSize) -> CGSize {
            reduce ? CGSize(width: 1.0, height: 1.0) : NagramNavigationGlassSettings.materializeScale(size: size)
        }

        func pulseCurve(size: CGSize, startTime: Double, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5)) -> NagramGlassPulseCurve? {
            reduce ? nil : NagramGlassPulseCurve(size: size, startTime: startTime, anchor: anchor)
        }
    }

    private final class Items {
        let side: SideKind
        let view: UIView
        let frame: CGRect
        var appearance: NagramSpringCurve
        var maxScale: CGSize
        let blurRadius: CGFloat
        var isLeaving: Bool = false

        init(side: SideKind, view: UIView, frame: CGRect, appearance: CGFloat, motion: Motion) {
            self.side = side
            self.view = view
            self.frame = frame
            self.appearance = .constant(appearance, restThreshold: 0.001)
            self.maxScale = motion.materializeScale(size: frame.size)
            self.blurRadius = motion.blurRadius
        }

        func center(inPlatterAt platterFrame: CGRect) -> CGPoint {
            CGPoint(x: frame.midX - platterFrame.minX, y: frame.midY - platterFrame.minY)
        }
    }

    @MainActor
    private final class Platter {
        let role: Role
        let container: UIView
        let glass: NagramGlassUIView
        var fadingContainer: UIView?
        var fadingGlass: NagramGlassUIView?
        var fadingTint: UIColor?
        var tintFade: NagramSpringCurve = .constant(0.0, restThreshold: 0.001)
        let itemsHost: UIView
        var pulse: NagramGlassPulseCurve?
        /// Live press scale inherited from the tapped capsule, releasing on
        /// `NagramNavigationGlassSettings.pressRelease` (damping 0.375, response 0.4).
        var press: NagramSpringCurve = .constant(1.0, restThreshold: 0.0005)
        var x: NagramSpringCurve
        var y: NagramSpringCurve
        var width: NagramSpringCurve
        var height: NagramSpringCurve
        var dematerialization: NagramSpringCurve
        var maxScale: CGSize = CGSize(width: 1.0, height: 1.0)
        var blurRadius: CGFloat = NagramNavigationGlassSettings.blurRadius
        var tintColor: UIColor?
        var isDark: Bool
        var usesWallpaperTint: Bool
        var suppressesShadowInLightMode: Bool
        var items: [Items] = []
        var isLeaving: Bool = false
        var kick: NagramKickCurve?
        var isMatched: Bool = false
        var partner: Role?

        init(
            role: Role,
            frame: CGRect,
            tintColor: UIColor?,
            isDark: Bool,
            usesWallpaperTint: Bool = false,
            suppressesShadowInLightMode: Bool = true
        ) {
            self.role = role
            let container = UIView()
            container.backgroundColor = .clear
            container.isUserInteractionEnabled = false
            container.clipsToBounds = false
            self.container = container

            let glass = NagramGlassUIView()
            glass.cornerMode = .capsule
            glass.showsShadow = true
            glass.suppressesShadowInLightMode = suppressesShadowInLightMode
            glass.overrideUserInterfaceStyle = isDark ? .dark : .light
            glass.customTintColor = tintColor
            glass.usesWallpaperTint = usesWallpaperTint
            glass.isUserInteractionEnabled = false
            container.addSubview(glass)
            self.glass = glass

            let itemsHost = UIView()
            itemsHost.backgroundColor = .clear
            itemsHost.isUserInteractionEnabled = false
            itemsHost.clipsToBounds = false
            self.itemsHost = itemsHost

            self.x = .constant(frame.minX, restThreshold: 0.01)
            self.y = .constant(frame.minY, restThreshold: 0.01)
            self.width = .constant(frame.width, restThreshold: 0.01)
            self.height = .constant(frame.height, restThreshold: 0.01)
            self.dematerialization = .constant(0.0, restThreshold: 0.001)
            self.tintColor = tintColor
            self.isDark = isDark
            self.usesWallpaperTint = usesWallpaperTint
            self.suppressesShadowInLightMode = suppressesShadowInLightMode
        }

        func frame(at time: Double) -> CGRect {
            let k = kick?.translation(at: time) ?? .zero
            return CGRect(
                x: x.value(at: time) + k.width,
                y: y.value(at: time) + k.height,
                width: max(0.0, width.value(at: time)),
                height: max(0.0, height.value(at: time))
            )
        }

        func glassFrame(at time: Double) -> CGRect {
            let f = frame(at: time)
            let d = dematerialization.value(at: time)
            let pressScale = press.value(at: time)
            let base = CGSize(
                width: f.width * (1.0 + d * (maxScale.width - 1.0)) * pressScale,
                height: f.height * (1.0 + d * (maxScale.height - 1.0)) * pressScale
            )
            let p = pulse?.scale(at: time) ?? CGSize(width: 1.0, height: 1.0)
            let anchor = pulse?.anchor ?? CGPoint(x: 0.5, y: 0.5)
            let size = CGSize(width: base.width * p.width, height: base.height * p.height)
            let fixed = CGPoint(
                x: f.midX + (anchor.x - 0.5) * base.width,
                y: f.midY + (anchor.y - 0.5) * base.height
            )
            return CGRect(
                x: fixed.x - anchor.x * size.width,
                y: fixed.y - anchor.y * size.height,
                width: size.width,
                height: size.height
            )
        }

        func drawingTransform(at time: Double) -> CGAffineTransform {
            let f = frame(at: time)
            let gf = glassFrame(at: time)
            let sx = f.width > 0.01 ? gf.width / f.width : 1.0
            let sy = f.height > 0.01 ? gf.height / f.height : 1.0
            return CGAffineTransform(
                a: sx, b: 0.0, c: 0.0, d: sy,
                tx: gf.midX - f.midX, ty: gf.midY - f.midY
            )
        }

        func animateFrame(to target: CGRect, spring: NagramNavigationSpring, at time: Double) {
            x = x.retargeted(at: time, to: target.minX, spring: spring)
            y = y.retargeted(at: time, to: target.minY, spring: spring)
            width = width.retargeted(at: time, to: target.width, spring: spring)
            height = height.retargeted(at: time, to: target.height, spring: spring)
        }

        var restTime: Double {
            var result = max(x.restTime, y.restTime, width.restTime, height.restTime, dematerialization.restTime, press.restTime, tintFade.restTime)
            if let pulse { result = max(result, pulse.restTime) }
            if let kick { result = max(result, kick.restTime) }
            for item in items {
                result = max(result, item.appearance.restTime)
            }
            return result
        }

        func rebase(by offset: Double) {
            x = x.rebased(by: offset)
            y = y.rebased(by: offset)
            width = width.rebased(by: offset)
            height = height.rebased(by: offset)
            dematerialization = dematerialization.rebased(by: offset)
            press = press.rebased(by: offset)
            tintFade = tintFade.rebased(by: offset)
            pulse = pulse?.rebased(by: offset)
            kick = kick?.rebased(by: offset)
            for item in items {
                item.appearance = item.appearance.rebased(by: offset)
            }
        }

        func settle() {
            x = .constant(x.target, restThreshold: x.restThreshold)
            y = .constant(y.target, restThreshold: y.restThreshold)
            width = .constant(width.target, restThreshold: width.restThreshold)
            height = .constant(height.target, restThreshold: height.restThreshold)
            dematerialization = .constant(dematerialization.target, restThreshold: dematerialization.restThreshold)
            press = .constant(press.target, restThreshold: press.restThreshold)
            tintFade = .constant(tintFade.target, restThreshold: tintFade.restThreshold)
            pulse = nil
            kick = nil
            for item in items {
                item.appearance = .constant(item.appearance.target, restThreshold: item.appearance.restThreshold)
            }
        }

        var views: [UIView] {
            [container, fadingContainer, itemsHost].compactMap { $0 }
        }

        func clearAnimations() {
            glass.clearShapeAnimations()
            fadingGlass?.clearShapeAnimations()
            for v in views {
                v.layer.removeAllAnimations()
            }
            for item in items {
                item.view.layer.removeAllAnimations()
                item.view.layer.filters = nil
            }
            itemsHost.layer.filters = nil
        }

        func removeViews() {
            clearAnimations()
            for v in views {
                v.removeFromSuperview()
            }
            glass.removeFromSuperview()
        }
    }

    private static let keyPrefix = "nagramPlatter."

    private var bottomSide = Side(slots: [:], rowFrame: .zero, isDark: false)
    private var topSide = Side(slots: [:], rowFrame: .zero, isDark: false)
    private var platters: [Role: Platter] = [:]
    private var isInteractive: Bool = false
    private var fromSideKind: SideKind = .bottom
    private var toSideKind: SideKind = .top
    private var time: Double = 0.0
    private var bakeStartMediaTime: Double?
    private var clockGeneration: Int = 0
    private var hasReportedSettled: Bool = true
    private(set) var isAnimating: Bool = false
    var onSettled: (() -> Void)?

    private var motion: Motion {
        Motion(reduce: UIAccessibility.isReduceMotionEnabled)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var now: Double {
        guard isAnimating, let start = bakeStartMediaTime else { return 0.0 }
        return max(0.0, CACurrentMediaTime() - start)
    }

    private var rightRoleCount: Int {
        let indices = bottomSide.slots.keys.compactMap(\.rightIndex)
            + topSide.slots.keys.compactMap(\.rightIndex)
            + platters.keys.compactMap(\.rightIndex)
        return (indices.max() ?? -1) + 1
    }

    private func side(for kind: SideKind) -> Side {
        kind == .bottom ? bottomSide : topSide
    }

    func setSides(bottom: Side, top: Side) {
        bottomSide = bottom
        topSide = top
    }

    /// Updates one bar's capsules mid-transition (e.g. when a newly pushed SwiftUI
    /// page mounts its `.nagramSettingsTrailingBar` 1 tick after push begins) and
    /// seamlessly retargets in-flight platters on `Spring(0.416, bounce: 0.25)`.
    func updateSide(isTop: Bool, side newSide: Side, immediateCenterHandoff: Bool = false) {
        let existingSide = isTop ? topSide : bottomSide
        let sameSignatures = existingSide.slots.count == newSide.slots.count
            && existingSide.slots.allSatisfy { role, slot in
                guard let next = newSide.slots[role] else { return false }
                return next.signature == slot.signature
                    && abs(next.frame.minX - slot.frame.minX) < 1.0
                    && abs(next.frame.minY - slot.frame.minY) < 1.0
                    && abs(next.frame.width - slot.frame.width) < 1.0
            }
        if sameSignatures { return }

        if isTop {
            topSide = newSide
        } else {
            bottomSide = newSide
        }
        guard !isInteractive else { return }
        let targetKind: SideKind = isTop ? .top : .bottom
        guard targetKind == toSideKind else { return }
        time = now
        switchTo(toSideKind, immediateCenterHandoff: immediateCenterHandoff)
        rebake()
    }

    func beginTransition(isInteractive: Bool, toTop: Bool) {
        stopClock()
        time = 0.0
        self.isInteractive = isInteractive
        fromSideKind = toTop ? .bottom : .top
        toSideKind = toTop ? .top : .bottom
        for platter in platters.values {
            platter.removeViews()
        }
        platters.removeAll()

        let from = side(for: fromSideKind)
        for role in Role.all(rightCount: rightRoleCount) {
            guard let slot = from.slots[role] else { continue }
            let platter = Platter(
                role: role,
                frame: slot.frame,
                tintColor: slot.tintColor,
                isDark: from.isDark,
                usesWallpaperTint: slot.usesWallpaperTint,
                suppressesShadowInLightMode: slot.suppressesShadowInLightMode
            )
            if abs(slot.pressScale - 1.0) > 0.005 {
                platter.press = NagramSpringCurve(
                    startTime: 0.0,
                    from: slot.pressScale,
                    target: 1.0,
                    spring: NagramNavigationGlassSettings.pressRelease,
                    restThreshold: 0.0005
                )
            }
            platter.items = [Items(side: fromSideKind, view: slot.contentView, frame: slot.frame, appearance: 0.0, motion: motion)]
            platters[role] = platter
            addViews(of: platter)
        }

        if !isInteractive {
            switchTo(toSideKind)
        }
        rebake()
    }

    func endInteraction(towardTop: Bool) {
        time = now
        isInteractive = false
        toSideKind = towardTop ? .top : .bottom
        switchTo(toSideKind)
        rebake()
    }

    func stopAndClear() {
        stopClock()
        onSettled = nil
        for platter in platters.values {
            platter.removeViews()
        }
        platters.removeAll()
    }

    private func stopClock() {
        clockGeneration &+= 1
        bakeStartMediaTime = nil
        isAnimating = false
    }

    private static func tintsEqual(_ a: UIColor?, _ b: UIColor?, isDark: Bool) -> Bool {
        if a == nil && b == nil { return true }
        guard let a, let b else { return false }
        let traits = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
        var r0: CGFloat = 0, g0: CGFloat = 0, b0: CGFloat = 0, a0: CGFloat = 0
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        a.resolvedColor(with: traits).getRed(&r0, green: &g0, blue: &b0, alpha: &a0)
        b.resolvedColor(with: traits).getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        return abs(r0 - r1) < 0.01 && abs(g0 - g1) < 0.01 && abs(b0 - b1) < 0.01 && abs(a0 - a1) < 0.01
    }

    private func switchTo(_ targetKind: SideKind, immediateCenterHandoff: Bool = false) {
        let target = side(for: targetKind)
        let other = side(for: targetKind == .bottom ? .top : .bottom)
        let currentMotion = motion
        let rowFrame = target.rowFrame.width > 1.0 ? target.rowFrame : bounds
        let containerWidth = rowFrame.width

        let oldRight: [(role: Role, platter: Platter)] = platters.compactMap { role, platter in
            (role.rightIndex != nil && !platter.isLeaving) ? (role, platter) : nil
        }
        let targetRight: [(role: Role, frame: CGRect)] = target.slots.compactMap { role, slot in
            role.rightIndex != nil ? (role, slot.frame) : nil
        }

        for role in Role.all(rightCount: rightRoleCount) {
            let existing = platters[role]
            if let slot = target.slots[role] {
                if let platter = existing {
                    // Strategy 1: Both sides have this role -> In-place Morph.
                    // Identical content still gets a spring pulse, without double glyphs.
                    platter.isLeaving = false
                    platter.animateFrame(to: slot.frame, spring: currentMotion.transition, at: time)
                    platter.dematerialization = platter.dematerialization.retargeted(at: time, to: 0.0, spring: currentMotion.transition)
                    platter.isDark = target.isDark
                    platter.usesWallpaperTint = slot.usesWallpaperTint
                    platter.suppressesShadowInLightMode = slot.suppressesShadowInLightMode

                    let currentItems = platter.items.first(where: { !$0.isLeaving })
                    if currentItems?.side != targetKind {
                        if other.slots[role]?.signature == slot.signature, let currentItems {
                            currentItems.view.removeFromSuperview()
                            platter.items.removeAll(where: { $0 === currentItems })
                            platter.items.append(Items(side: targetKind, view: slot.contentView, frame: slot.frame, appearance: 0.0, motion: currentMotion))
                        } else {
                            for item in platter.items where !item.isLeaving {
                                item.isLeaving = true
                                item.maxScale = currentMotion.matchScale
                                item.appearance = item.appearance.retargeted(at: time, to: 1.0, spring: currentMotion.transition)
                            }
                            if let returning = platter.items.first(where: { $0.side == targetKind }) {
                                returning.isLeaving = false
                                returning.maxScale = currentMotion.matchScale
                                returning.appearance = returning.appearance.retargeted(at: time, to: 0.0, spring: currentMotion.transition)
                            } else {
                                let incoming = Items(side: targetKind, view: slot.contentView, frame: slot.frame, appearance: 1.0, motion: currentMotion)
                                incoming.maxScale = currentMotion.matchScale
                                incoming.appearance = incoming.appearance.retargeted(at: time, to: 0.0, spring: currentMotion.transition)
                                platter.items.append(incoming)
                            }
                        }
                        platter.pulse = currentMotion.pulseCurve(size: slot.frame.size, startTime: time)
                    }
                    if !Self.tintsEqual(platter.tintColor, slot.tintColor, isDark: target.isDark) {
                        startTintFade(platter, from: platter.tintColor)
                        platter.tintColor = slot.tintColor
                    }
                } else {
                    // Only target side has this role: Matched Morph insertion OR Materialize in place.
                    let platter = Platter(
                        role: role,
                        frame: slot.frame,
                        tintColor: slot.tintColor,
                        isDark: target.isDark,
                        usesWallpaperTint: slot.usesWallpaperTint,
                        suppressesShadowInLightMode: slot.suppressesShadowInLightMode
                    )
                    let oldPartners = oldRight.filter { ($0.role.rightIndex ?? 0) < (role.rightIndex ?? 0) }
                    if role == .center && immediateCenterHandoff {
                        // The real title is already visible; do not fade it out and
                        // back in when the overlay acquires its slot after layout.
                        platter.dematerialization = .constant(0.0, restThreshold: 0.001)
                    } else if role.rightIndex != nil, !currentMotion.reduce,
                       let partnerIndex = NagramNavigationGlassSettings.nearestPartner(
                           of: slot.frame,
                           among: oldPartners.map { $0.platter.frame(at: time) }
                       ) {
                        let partner = oldPartners[partnerIndex]
                        let partnerTarget = target.slots[partner.role]?.frame ?? partner.platter.frame(at: time)
                        let start = startMatchedMorph(
                            platter,
                            source: partner.platter.frame(at: time),
                            target: slot.frame,
                            appearing: true,
                            containerWidth: containerWidth
                        )
                        platter.partner = partner.role
                        pulseMatchedPair(
                            platter,
                            ownSize: slot.frame.size,
                            start: start,
                            partner: partner.platter,
                            partnerFrame: partnerTarget,
                            rowFrame: rowFrame
                        )
                    } else {
                        platter.maxScale = currentMotion.materializeScale(size: slot.frame.size)
                        platter.blurRadius = currentMotion.blurRadius
                        platter.dematerialization = NagramSpringCurve(
                            startTime: time,
                            from: 1.0,
                            target: 0.0,
                            spring: currentMotion.transition,
                            restThreshold: 0.001
                        )
                    }
                    platter.items = [Items(side: targetKind, view: slot.contentView, frame: slot.frame, appearance: 0.0, motion: currentMotion)]
                    platters[role] = platter
                    addViews(of: platter)
                }
            } else if let platter = existing, !platter.isLeaving {
                // Only outgoing side had this role: Matched Morph removal OR Dematerialize in place.
                let targetPartners = targetRight.filter { ($0.role.rightIndex ?? 0) < (role.rightIndex ?? 0) }
                if role.rightIndex != nil, !currentMotion.reduce,
                   let partnerIndex = NagramNavigationGlassSettings.nearestPartner(
                       of: platter.frame(at: time),
                       among: targetPartners.map(\.frame)
                   ) {
                    let partner = targetPartners[partnerIndex]
                    let own = platter.frame(at: time)
                    let start = startMatchedMorph(
                        platter,
                        source: own,
                        target: partner.frame,
                        appearing: false,
                        containerWidth: containerWidth
                    )
                    platter.partner = partner.role
                    if let partnerPlatter = platters[partner.role] {
                        pulseMatchedPair(
                            platter,
                            ownSize: own.size,
                            start: start,
                            partner: partnerPlatter,
                            partnerFrame: partner.frame,
                            rowFrame: rowFrame
                        )
                    }
                } else {
                    platter.isMatched = false
                    platter.partner = nil
                    platter.isLeaving = true
                    platter.maxScale = currentMotion.materializeScale(size: platter.frame(at: time).size)
                    platter.blurRadius = currentMotion.blurRadius
                    platter.dematerialization = platter.dematerialization.retargeted(at: time, to: 1.0, spring: currentMotion.transition)
                }
            }
        }
    }

    @discardableResult
    private func startMatchedMorph(
        _ platter: Platter,
        source: CGRect,
        target: CGRect,
        appearing: Bool,
        containerWidth: CGFloat
    ) -> Double {
        let currentMotion = motion
        let own = appearing ? target : source
        let partner = appearing ? source : target
        let delta = CGSize(width: own.midX - partner.midX, height: own.midY - partner.midY)
        let disjoint = !source.intersects(target)
        let delay: Double = (disjoint && !appearing)
            ? NagramNavigationGlassSettings.matchedDelay(offset: .zero, containerWidth: containerWidth)
            : 0.0
        let start = time + delay
        func curve(_ from: CGFloat, _ to: CGFloat, rest: CGFloat) -> NagramSpringCurve {
            NagramSpringCurve(startTime: start, from: from, target: to, spring: currentMotion.transition, restThreshold: rest)
        }
        platter.x = curve(source.minX, target.minX, rest: 0.01)
        platter.y = curve(source.minY, target.minY, rest: 0.01)
        platter.width = curve(source.width, target.width, rest: 0.01)
        platter.height = curve(source.height, target.height, rest: 0.01)
        platter.maxScale = currentMotion.matchScale
        platter.blurRadius = currentMotion.blurRadius
        let current = platter.dematerialization.value(at: time)
        platter.dematerialization = curve(appearing ? 1.0 : current, appearing ? 0.0 : 1.0, rest: 0.001)
        platter.isLeaving = !appearing
        platter.isMatched = true
        platter.kick = disjoint
            ? NagramKickCurve(
                offset: CGSize(
                    width: delta.width / NagramNavigationGlassSettings.kickFactor,
                    height: delta.height / NagramNavigationGlassSettings.kickFactor
                ),
                startTime: start
            )
            : nil
        return start
    }

    private func pulseMatchedPair(
        _ platter: Platter,
        ownSize: CGSize,
        start: Double,
        partner: Platter,
        partnerFrame: CGRect,
        rowFrame: CGRect
    ) {
        let currentMotion = motion
        let anchor = NagramNavigationGlassSettings.transitionAnchor(partner: partnerFrame, container: rowFrame)
        partner.pulse = currentMotion.pulseCurve(size: partnerFrame.size, startTime: time, anchor: anchor)
        platter.pulse = currentMotion.pulseCurve(size: ownSize, startTime: start, anchor: anchor)
    }

    private func startTintFade(_ platter: Platter, from oldTint: UIColor?) {
        if platter.fadingContainer == nil {
            let fc = UIView()
            fc.backgroundColor = .clear
            fc.isUserInteractionEnabled = false
            fc.clipsToBounds = false
            let fg = NagramGlassUIView()
            fg.cornerMode = .capsule
            fg.showsShadow = false
            fg.suppressesShadowInLightMode = true
            fg.overrideUserInterfaceStyle = platter.isDark ? .dark : .light
            fg.isUserInteractionEnabled = false
            fc.addSubview(fg)
            platter.fadingContainer = fc
            platter.fadingGlass = fg
            platter.container.superview?.insertSubview(fc, aboveSubview: platter.container)
        }
        platter.fadingTint = oldTint
        platter.fadingGlass?.customTintColor = oldTint
        platter.tintFade = NagramSpringCurve(
            startTime: time,
            from: 1.0,
            target: 0.0,
            spring: NagramNavigationGlassSettings.tintCrossFade,
            restThreshold: 0.001
        )
    }

    // Used only for the outgoing center of the fixed Chat -> Home morph.
    // The wrapper fades independently of the renderer's baked spring layers.
    private var outgoingCenterGroup: UIView?

    func isolateOutgoingCenter() {
        let group = UIView(frame: bounds)
        group.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        group.isUserInteractionEnabled = false
        outgoingCenterGroup = group
        addSubview(group)
    }

    func setOutgoingCenterOpacity(_ opacity: CGFloat) {
        outgoingCenterGroup?.alpha = opacity
    }

    private func addViews(of platter: Platter) {
        let parent = platter.role == .center ? (outgoingCenterGroup ?? self) : self
        parent.addSubview(platter.container)
        parent.addSubview(platter.itemsHost)
    }

    private func rebake() {
        let rebaseTime = time
        for platter in platters.values {
            platter.rebase(by: rebaseTime)
        }
        time = 0.0
        prune()

        let duration = platters.values.map(\.restTime).max() ?? 0.0
        guard duration > 0.004 else {
            stopClock()
            applyAll()
            reportSettledIfNeeded()
            return
        }

        hasReportedSettled = false
        let timing = NagramKeyframeTiming(duration: duration)
        for platter in platters.values {
            bake(platter, timing: timing)
        }

        clockGeneration &+= 1
        let token = clockGeneration
        bakeStartMediaTime = CACurrentMediaTime()
        isAnimating = true
        DispatchQueue.main.asyncAfter(deadline: .now() + timing.duration) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.clockGeneration == token else { return }
                self.clockEnded()
            }
        }
    }

    private func clockEnded() {
        isAnimating = false
        bakeStartMediaTime = nil
        for platter in platters.values {
            platter.clearAnimations()
            platter.settle()
        }
        time = 0.0
        prune()
        applyAll()
        reportSettledIfNeeded()
    }

    private func reportSettledIfNeeded() {
        if !isInteractive && !hasReportedSettled {
            hasReportedSettled = true
            onSettled?()
        }
    }

    private func prune() {
        for (role, platter) in platters {
            if let pulse = platter.pulse, time >= pulse.restTime {
                platter.pulse = nil
            }
            if platter.fadingContainer != nil && time >= platter.tintFade.restTime {
                platter.fadingGlass?.clearShapeAnimations()
                platter.fadingContainer?.removeFromSuperview()
                platter.fadingContainer = nil
                platter.fadingGlass = nil
                platter.fadingTint = nil
            }
            for item in platter.items where item.isLeaving && time >= item.appearance.restTime {
                item.view.layer.removeAllAnimations()
                item.view.layer.filters = nil
                item.view.removeFromSuperview()
            }
            platter.items.removeAll { $0.isLeaving && time >= $0.appearance.restTime }
            if platter.isLeaving && time >= platter.dematerialization.restTime {
                platter.removeViews()
                platters.removeValue(forKey: role)
            }
        }
    }

    private func applyAll() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for platter in platters.values {
            attachItems(platter)
            apply(platter)
        }
        CATransaction.commit()
    }

    private func attachItems(_ platter: Platter) {
        for item in platter.items where item.view.superview !== platter.itemsHost {
            platter.itemsHost.addSubview(item.view)
        }
    }

    private func apply(_ platter: Platter) {
        let frame = platter.frame(at: time)
        let d = max(0.0, min(1.0, platter.dematerialization.value(at: time)))
        let bounds = CGRect(origin: .zero, size: frame.size)
        let transform = platter.drawingTransform(at: time)
        let center = CGPoint(x: frame.midX, y: frame.midY)

        for view in platter.views {
            view.bounds = bounds
            view.center = center
            view.transform = transform
        }

        platter.container.layer.opacity = Float(1.0 - d)
        platter.glass.overrideUserInterfaceStyle = platter.isDark ? .dark : .light
        platter.glass.customTintColor = platter.tintColor
        platter.glass.usesWallpaperTint = platter.usesWallpaperTint
        platter.glass.suppressesShadowInLightMode = platter.suppressesShadowInLightMode
        platter.glass.bounds = bounds
        platter.glass.center = CGPoint(x: bounds.width * 0.5, y: bounds.height * 0.5)
        platter.glass.setNeedsLayout()
        platter.glass.layoutIfNeeded()

        if let fc = platter.fadingContainer, let fg = platter.fadingGlass {
            let fadeAlpha = max(0.0, min(1.0, platter.tintFade.value(at: time))) * (1.0 - d)
            fc.layer.opacity = Float(fadeAlpha)
            fg.overrideUserInterfaceStyle = platter.isDark ? .dark : .light
            fg.customTintColor = platter.fadingTint
            fg.bounds = bounds
            fg.center = CGPoint(x: bounds.width * 0.5, y: bounds.height * 0.5)
            fg.setNeedsLayout()
            fg.layoutIfNeeded()
        }

        platter.itemsHost.layer.opacity = Float(1.0 - d)
        if platter.blurRadius * d <= 0.01 {
            platter.itemsHost.layer.filters = nil
        }

        for item in platter.items {
            let rawA = item.appearance.value(at: time)
            let a = max(0.0, min(1.0, rawA))
            item.view.bounds = CGRect(origin: .zero, size: item.frame.size)
            item.view.center = platter.isMatched
                ? CGPoint(x: frame.width * 0.5, y: frame.height * 0.5)
                : item.center(inPlatterAt: frame)
            let sx = 1.0 + rawA * (item.maxScale.width - 1.0)
            let sy = 1.0 + rawA * (item.maxScale.height - 1.0)
            item.view.transform = CGAffineTransform(scaleX: sx, y: sy)
            item.view.layer.opacity = Float(1.0 - a)
            if item.blurRadius * a <= 0.01 {
                item.view.layer.filters = nil
            }
        }
    }

    private func bake(_ platter: Platter, timing: NagramKeyframeTiming) {
        let times = timing.sampleTimes
        let savedTime = time
        time = timing.duration
        attachItems(platter)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        apply(platter)
        CATransaction.commit()
        time = savedTime

        func add(_ layer: CALayer, _ keyPath: String, _ values: [Any]) {
            nagramAddKeyframes(
                to: layer,
                key: Self.keyPrefix + keyPath,
                keyPath: keyPath,
                values: values,
                timing: timing
            )
        }

        let frames = times.map { platter.frame(at: $0) }
        let demats = times.map { max(0.0, min(1.0, platter.dematerialization.value(at: $0))) }
        let centers = frames.map { NSValue(cgPoint: CGPoint(x: $0.midX, y: $0.midY)) }
        let boundsValues = frames.map { NSValue(cgRect: CGRect(origin: .zero, size: $0.size)) }
        let glassCenters = frames.map { NSValue(cgPoint: CGPoint(x: $0.width * 0.5, y: $0.height * 0.5)) }
        let transforms: [Any] = times.map { t in
            NSValue(caTransform3D: CATransform3DMakeAffineTransform(platter.drawingTransform(at: t)))
        }

        for view in platter.views {
            add(view.layer, "position", centers)
            add(view.layer, "bounds", boundsValues)
            add(view.layer, "transform", transforms)
        }

        let presence = demats.map { NSNumber(value: Float(1.0 - $0)) }
        add(platter.container.layer, "opacity", presence)
        add(platter.itemsHost.layer, "opacity", presence)
        nagramAddBlurKeyframes(
            to: platter.itemsHost.layer,
            radii: demats.map { platter.blurRadius * $0 },
            timing: timing,
            keyPrefix: Self.keyPrefix
        )

        let sizes = frames.map { CGSize(width: max(0.5, $0.width), height: max(0.5, $0.height)) }
        let radii = sizes.map { min($0.width, $0.height) * 0.5 }
        add(platter.glass.layer, "position", glassCenters)
        add(platter.glass.layer, "bounds", boundsValues)
        platter.glass.animateShape(sizes: sizes, cornerRadii: radii, timing: timing)

        if let fc = platter.fadingContainer, let fg = platter.fadingGlass {
            let fadeOpacities = zip(times, demats).map { t, d in
                NSNumber(value: Float(max(0.0, min(1.0, platter.tintFade.value(at: t))) * (1.0 - d)))
            }
            add(fc.layer, "opacity", fadeOpacities)
            add(fg.layer, "position", glassCenters)
            add(fg.layer, "bounds", boundsValues)
            fg.animateShape(sizes: sizes, cornerRadii: radii, timing: timing)
        }

        for item in platter.items {
            let rawApps = times.map { item.appearance.value(at: $0) }
            let clampedApps = rawApps.map { max(0.0, min(1.0, $0)) }
            let itemCenters = frames.map { f in
                NSValue(cgPoint: platter.isMatched
                    ? CGPoint(x: f.width * 0.5, y: f.height * 0.5)
                    : item.center(inPlatterAt: f))
            }
            let itemTransforms: [Any] = rawApps.map { a in
                let sx = 1.0 + a * (item.maxScale.width - 1.0)
                let sy = 1.0 + a * (item.maxScale.height - 1.0)
                return NSValue(caTransform3D: CATransform3DMakeScale(sx, sy, 1.0))
            }
            add(item.view.layer, "position", itemCenters)
            add(item.view.layer, "transform", itemTransforms)
            add(item.view.layer, "opacity", clampedApps.map { NSNumber(value: Float(1.0 - $0)) })
            nagramAddBlurKeyframes(
                to: item.view.layer,
                radii: clampedApps.map { item.blurRadius * $0 },
                timing: timing,
                keyPrefix: Self.keyPrefix
            )
        }
    }
}

// MARK: - Horizontal Left-to-Right Settings Cover & Interactive Root Swipe-Back

/// Finds the first descendant `UINavigationController` inside a presented view
/// controller hierarchy for the Settings dismissal gate and the fixed Chat
/// chrome probe's responder-chain fallback.
@MainActor
func nagramFindFirstNavigationController(in root: UIViewController) -> UINavigationController? {
    if let nav = root as? UINavigationController {
        return nav
    }
    for child in root.children {
        if let found = nagramFindFirstNavigationController(in: child) {
            return found
        }
    }
    return nil
}

/// Custom UIKit modal animator for Settings full-screen presentation:
/// - **Present (Home -> Settings)**: enters **left -> right** (`-W -> 0`),
///   gently pushing Home rightward (`0 -> +0.30*W`) with a subtle shadow & dim scrim.
/// - **Dismiss (Settings -> Home)**: exits **right -> left** (`0 -> -W`),
///   gliding Home back into place from the right (`+0.30*W -> 0`). Drives both
///   non-interactive `"Done"` dismissal and 1:1 finger-tracked interactive
///   swipe-left dismissal on the Settings root page.
@MainActor
final class NagramHorizontalSlideAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    enum Operation {
        case present
        case dismiss
    }

    static let presentDuration: TimeInterval = 0.36
    static let dismissDuration: TimeInterval = 0.34
    static let parallaxFraction: CGFloat = 0.30
    static let dimMaxAlpha: CGFloat = 0.14

    let operation: Operation
    let fromTrailing: Bool
    var onCompleted: ((_ finished: Bool) -> Void)?

    init(operation: Operation, fromTrailing: Bool = false) {
        self.operation = operation
        self.fromTrailing = fromTrailing
        super.init()
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        operation == .present ? Self.presentDuration : Self.dismissDuration
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        let bounds = container.bounds
        let width = max(1.0, bounds.width)
        let reduceMotion = UIAccessibility.isReduceMotionEnabled && !transitionContext.isInteractive

        switch operation {
        case .present:
            guard let toView = transitionContext.view(forKey: .to) else {
                transitionContext.completeTransition(false)
                onCompleted?(false)
                return
            }
            let fromView = transitionContext.view(forKey: .from)
            let rawFinalTo = transitionContext.viewController(forKey: .to)
                .map { transitionContext.finalFrame(for: $0) } ?? .zero
            let finalToFrame = rawFinalTo.isEmpty ? bounds : rawFinalTo

            let dimView = UIView(frame: bounds)
            dimView.backgroundColor = .black
            dimView.alpha = 0.0
            dimView.isUserInteractionEnabled = false
            if let fromView {
                container.insertSubview(dimView, aboveSubview: fromView)
            } else {
                container.addSubview(dimView)
            }
            // Pin `toView` at its final frame once and animate purely via
            // `CGAffineTransform` (matching `ChatSwipeBackPopAnimator`).
            // Mutating `UIHostingController.view.frame` or forcing
            // `layoutIfNeeded()` mid-transition re-enters CoreAutoLayout /
            // SwiftUI layout and triggers iOS 16 SIGSEGV (`far = 0x70`).
            toView.transform = .identity
            if toView.frame != finalToFrame {
                toView.frame = finalToFrame
            }
            if toView.superview !== container {
                container.addSubview(toView)
            }
            fromView?.transform = .identity

            if reduceMotion {
                toView.alpha = 0.0
                UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
                    toView.alpha = 1.0
                } completion: { _ in
                    let cancelled = transitionContext.transitionWasCancelled
                    dimView.removeFromSuperview()
                    toView.alpha = 1.0
                    toView.transform = .identity
                    fromView?.transform = .identity
                    if cancelled { toView.removeFromSuperview() }
                    transitionContext.completeTransition(!cancelled)
                    self.onCompleted?(!cancelled)
                }
                return
            }

            let enterOffsetX: CGFloat = fromTrailing ? width : -width
            let parallaxOffsetX: CGFloat = (fromTrailing ? -width : width) * Self.parallaxFraction
            toView.transform = CGAffineTransform(translationX: enterOffsetX, y: 0)
            toView.layer.shadowColor = UIColor.black.cgColor
            toView.layer.shadowOpacity = 0.16
            toView.layer.shadowRadius = 12.0
            toView.layer.shadowOffset = CGSize(width: fromTrailing ? -4.0 : 4.0, height: 0.0)
            toView.layer.shadowPath = UIBezierPath(rect: CGRect(origin: .zero, size: finalToFrame.size)).cgPath

            let animations = {
                toView.transform = .identity
                fromView?.transform = CGAffineTransform(translationX: parallaxOffsetX, y: 0)
                dimView.alpha = Self.dimMaxAlpha
            }
            let completion: (Bool) -> Void = { _ in
                let cancelled = transitionContext.transitionWasCancelled
                dimView.removeFromSuperview()
                toView.layer.shadowOpacity = 0.0
                toView.layer.shadowPath = nil
                toView.transform = .identity
                fromView?.transform = .identity
                if cancelled { toView.removeFromSuperview() }
                transitionContext.completeTransition(!cancelled)
                self.onCompleted?(!cancelled)
            }
            if transitionContext.isInteractive {
                UIView.animate(withDuration: Self.presentDuration, delay: 0, options: [.curveLinear],
                               animations: animations, completion: completion)
            } else {
                UIView.animate(withDuration: Self.presentDuration, delay: 0, usingSpringWithDamping: 0.96,
                               initialSpringVelocity: 0.25, options: [.allowUserInteraction],
                               animations: animations, completion: completion)
            }

        case .dismiss:
            guard let fromView = transitionContext.view(forKey: .from) else {
                transitionContext.completeTransition(false)
                onCompleted?(false)
                return
            }
            let toView = transitionContext.view(forKey: .to)
            let rawFinalTo = transitionContext.viewController(forKey: .to)
                .map { transitionContext.finalFrame(for: $0) } ?? .zero
            let finalToFrame = rawFinalTo.isEmpty ? bounds : rawFinalTo

            let dimView = UIView(frame: bounds)
            dimView.backgroundColor = .black
            dimView.alpha = Self.dimMaxAlpha
            dimView.isUserInteractionEnabled = false

            fromView.transform = .identity
            let dismissOffsetX: CGFloat = fromTrailing
                ? width
                : NagramSettingsDismissDirection.offset(width)
            let parallaxStartX: CGFloat = fromTrailing
                ? -width * Self.parallaxFraction
                : -NagramSettingsDismissDirection.offset(width) * Self.parallaxFraction

            if let toView {
                toView.transform = .identity
                if toView.frame != finalToFrame {
                    toView.frame = finalToFrame
                }
                if toView.superview !== container {
                    container.insertSubview(toView, belowSubview: fromView)
                }
                if !reduceMotion {
                    toView.transform = CGAffineTransform(translationX: parallaxStartX, y: 0)
                }
                container.insertSubview(dimView, aboveSubview: toView)
            } else {
                container.insertSubview(dimView, belowSubview: fromView)
            }

            if reduceMotion {
                UIView.animate(withDuration: 0.20, delay: 0, options: [.curveEaseOut]) {
                    fromView.alpha = 0.0
                    dimView.alpha = 0.0
                } completion: { _ in
                    let cancelled = transitionContext.transitionWasCancelled
                    dimView.removeFromSuperview()
                    fromView.alpha = 1.0
                    fromView.transform = .identity
                    toView?.transform = .identity
                    if cancelled {
                        toView?.removeFromSuperview()
                    }
                    transitionContext.completeTransition(!cancelled)
                    self.onCompleted?(!cancelled)
                }
                return
            }

            fromView.layer.shadowColor = UIColor.black.cgColor
            fromView.layer.shadowOpacity = 0.16
            fromView.layer.shadowRadius = 12.0
            fromView.layer.shadowOffset = CGSize(
                width: fromTrailing ? -4.0 : -NagramSettingsDismissDirection.offset(4.0),
                height: 0.0
            )
            fromView.layer.shadowPath = UIBezierPath(rect: CGRect(origin: .zero, size: fromView.bounds.size)).cgPath

            let animations = {
                fromView.transform = CGAffineTransform(translationX: dismissOffsetX, y: 0)
                toView?.transform = .identity
                dimView.alpha = 0.0
            }
            let completion: (Bool) -> Void = { _ in
                let cancelled = transitionContext.transitionWasCancelled
                dimView.removeFromSuperview()
                fromView.layer.shadowOpacity = 0.0
                fromView.layer.shadowPath = nil
                fromView.transform = .identity
                toView?.transform = .identity
                if cancelled {
                    toView?.removeFromSuperview()
                }
                transitionContext.completeTransition(!cancelled)
                self.onCompleted?(!cancelled)
            }

            if transitionContext.isInteractive {
                UIView.animate(
                    withDuration: Self.dismissDuration,
                    delay: 0,
                    options: [.curveLinear],
                    animations: animations,
                    completion: completion
                )
            } else {
                UIView.animate(
                    withDuration: Self.dismissDuration,
                    delay: 0,
                    usingSpringWithDamping: 0.96,
                    initialSpringVelocity: 0.2,
                    options: [.allowUserInteraction],
                    animations: animations,
                    completion: completion
                )
            }
        }
    }
}

/// UIKit still owns presentation and completion. While it is interactive we
/// drive the *same* timeline with the release spring, then finish/cancel at the
/// destination. This keeps layout, scrim and shadow on a single progress axis.
@MainActor
private final class NagramSettingsDismissInteraction: ChatSwipeBackDriver {
    private var latest: CGFloat = 0
    private var release: (progress: CGFloat, velocityX: CGFloat, width: CGFloat, commit: Bool)?
    private var didSettle = false
    private var invalidated = false

    override func startInteractiveTransition(_ transitionContext: UIViewControllerContextTransitioning) {
        super.startInteractiveTransition(transitionContext)
        update(latest)
        startReleaseIfReady()
    }

    func track(_ progress: CGFloat) {
        guard release == nil, !invalidated else { return }
        latest = progress
        if hasStarted { update(progress) }
    }

    func settle(progress: CGFloat, velocityX: CGFloat, width: CGFloat, commit: Bool) {
        guard release == nil, !invalidated else { return }
        track(progress)
        release = (progress, velocityX, width, commit)
        startReleaseIfReady()
    }

    private func startReleaseIfReady() {
        guard hasStarted, let release, !invalidated, !didSettle else { return }
        didSettle = true
        let speed = release.commit ? max(0.65, min(1.35, 1.35 - release.progress)) : 0.85
        settlePage(commit: release.commit, velocityX: release.velocityX, width: release.width, fallbackSpeed: speed)
    }

    func invalidate(cancelIfActive: Bool) {
        let shouldCancel = cancelIfActive && !invalidated && hasStarted && (!didSettle || isSpringSettling)
        invalidated = true
        stopPageSpring()
        if shouldCancel { cancel() }
    }
}

/// Manages `NagramHorizontalSlideAnimator` and the interactive left-swipe
/// dismiss gesture on the Settings root page (`nav.viewControllers.count <= 1`).
@MainActor
final class NagramHorizontalSlideTransitionDelegate: NSObject, UIViewControllerTransitioningDelegate, UIGestureRecognizerDelegate {
    let fromTrailing: Bool
    private var activeInteraction: NagramSettingsDismissInteraction?
    private weak var presentedVC: UIViewController?
    private weak var panGesture: UIPanGestureRecognizer?
    private weak var contentPan: ChatSwipeBackPanRecognizer?
    var onDidDismiss: (() -> Void)?
    var presentationDrag: NagramCoverSwipeDrag?
    var onPresentationEnded: ((Bool) -> Void)?

    init(fromTrailing: Bool = false) {
        self.fromTrailing = fromTrailing
        super.init()
    }

    private func usesEdgePan(startX: CGFloat, width: CGFloat) -> Bool {
        if fromTrailing {
            return startX <= 24.0
        }
        return NagramSettingsDismissDirection.usesEdgePan(startX: startX, width: width)
    }

    private func dismissDelta(_ x: CGFloat) -> CGFloat {
        fromTrailing ? x : NagramSettingsDismissDirection.offset(x)
    }

    func attach(to viewController: UIViewController) {
        detach()
        presentedVC = viewController
        viewController.modalPresentationStyle = .fullScreen
        viewController.transitioningDelegate = self
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDismissPan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        viewController.view.addGestureRecognizer(pan)
        panGesture = pan
        if UIDevice.current.userInterfaceIdiom == .phone {
            let content = ChatSwipeBackPanRecognizer(target: self, action: #selector(handleDismissPan(_:)))
            content.maximumNumberOfTouches = 1
            content.delegate = self
            content.delaysTouchesBegan = false
            if fromTrailing {
                content.followsLeftwardIntent = false
            } else {
                content.followsLeftwardIntent = true
            }
            content.vetoProvider = { [weak self] point in self?.contentVeto(point) ?? .noWindow }
            viewController.view.addGestureRecognizer(content)
            contentPan = content
        }
    }

    private func contentVeto(_ point: CGPoint) -> ChatSwipeBackVeto {
        guard let vc = presentedVC, let view = vc.viewIfLoaded, view.window != nil else { return .noWindow }
        guard !UIAccessibility.isReduceMotionEnabled, activeInteraction == nil,
              vc.transitionCoordinator == nil, Self.canBeginRootDismiss(in: vc),
              nagramFindFirstNavigationController(in: vc)?.topViewController?.navigationItem.searchController?.isActive != true else { return .excludedHit }
        guard view.effectiveUserInterfaceLayoutDirection != .rightToLeft else { return .rightToLeft }
        if usesEdgePan(startX: point.x, width: view.bounds.width) { return .systemEdgeZone }
        return Self.isTouchInsideHorizontalControl(view.hitTest(point, with: nil), stoppingAt: view)
            ? .excludedHit : .none
    }

    func detach() {
        if let panGesture, let view = panGesture.view {
            view.removeGestureRecognizer(panGesture)
        }
        if let contentPan { contentPan.view?.removeGestureRecognizer(contentPan) }
        contentPan = nil
        panGesture = nil
        presentedVC = nil
        activeInteraction?.invalidate(cancelIfActive: true)
        activeInteraction = nil
    }

    /// True only when `viewController` is sitting at its root navigation screen
    /// with no nested modal/sheet presented on top and no active push/pop.
    static func canBeginRootDismiss(in viewController: UIViewController) -> Bool {
        if viewController.presentedViewController != nil { return false }
        if viewController.isBeingDismissed || viewController.isBeingPresented { return false }
        if let nav = nagramFindFirstNavigationController(in: viewController) {
            if nav.viewControllers.count > 1 { return false }
            if nav.transitionCoordinator != nil { return false }
        }
        return true
    }

    private static func isTouchInsideHorizontalControl(_ view: UIView?, stoppingAt root: UIView) -> Bool {
        var cursor = view
        while let current = cursor, current !== root {
            if current is UIControl || current is UITextView || current is UISearchBar {
                return true
            }
            if let scroll = current as? UIScrollView, scroll.isScrollEnabled,
               scroll.isPagingEnabled || scroll.alwaysBounceHorizontal
                || ChatSwipeBackPolicy.defersToHorizontalContent(contentSize: scroll.contentSize, boundsSize: scroll.bounds.size) {
                return true
            }
            cursor = current.superview
        }
        return false
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if let content = gestureRecognizer as? ChatSwipeBackPanRecognizer, content === contentPan {
            return content.isFollowing && content.veto == .none
        }
        guard gestureRecognizer === panGesture,
              let pan = gestureRecognizer as? UIPanGestureRecognizer,
              let vc = presentedVC,
              let view = vc.view else {
            return false
        }
        guard activeInteraction == nil, vc.transitionCoordinator == nil,
              Self.canBeginRootDismiss(in: vc),
              nagramFindFirstNavigationController(in: vc)?.topViewController?.navigationItem.searchController?.isActive != true
        else { return false }
        let location = pan.location(in: view)
        let translation = pan.translation(in: view)
        let start = CGPoint(x: location.x - translation.x, y: location.y - translation.y)
        if contentPan != nil, !UIAccessibility.isReduceMotionEnabled,
           view.effectiveUserInterfaceLayoutDirection != .rightToLeft,
           !usesEdgePan(startX: start.x, width: view.bounds.width) { return false }
        let vel = pan.velocity(in: view)
        guard dismissDelta(vel.x) > abs(vel.y) * 1.25 else { return false }
        let hit = view.hitTest(start, with: nil)
        if Self.isTouchInsideHorizontalControl(hit, stoppingAt: view) {
            return false
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        otherGestureRecognizer is UIScreenEdgePanGestureRecognizer
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if gestureRecognizer === contentPan {
            return ChatSwipeBackController.isVerticalScrollerPan(otherGestureRecognizer)
        }
        guard gestureRecognizer === panGesture,
              let pan = gestureRecognizer as? UIPanGestureRecognizer,
              let vc = presentedVC,
              let view = vc.view,
              otherGestureRecognizer.view is UIScrollView,
              Self.canBeginRootDismiss(in: vc) else {
            return false
        }
        if fromTrailing {
            return pan.location(in: view).x <= 48.0
        }
        return view.bounds.width - pan.location(in: view).x <= 48.0
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }

    @objc private func handleDismissPan(_ pan: UIPanGestureRecognizer) {
        guard let vc = presentedVC, let view = vc.view else { return }
        let width = max(1.0, view.bounds.width)
        let content = pan as? ChatSwipeBackPanRecognizer
        let coordinateView: UIView = view.window ?? view
        let tx = dismissDelta(content?.rawTranslation.x ?? pan.translation(in: coordinateView).x)
        let progress = ChatSwipeBackPolicy.progress(translationX: tx, width: width)
        let vx = dismissDelta(content?.motion.velocity ?? pan.velocity(in: coordinateView).x)

        switch pan.state {
        case .began:
            guard activeInteraction == nil, vc.transitionCoordinator == nil,
                  Self.canBeginRootDismiss(in: vc) else { return }
            let interaction = NagramSettingsDismissInteraction()
            if content != nil { interaction.track(progress) }
            activeInteraction = interaction
            vc.dismiss(animated: true)
            DispatchQueue.main.async { [weak self, weak vc, weak interaction] in
                guard let self, let vc, let interaction, self.activeInteraction === interaction,
                      !interaction.hasStarted, vc.transitionCoordinator == nil else { return }
                interaction.invalidate(cancelIfActive: false)
                self.activeInteraction = nil
            }
        case .changed:
            activeInteraction?.track(progress)
        case .ended:
            let commit = content != nil
                ? ChatSwipeBackPolicy.release(progress: progress, velocityX: vx, width: width) == .commit
                : (progress > 0.32 && vx >= -150.0) || vx > 650.0
            activeInteraction?.settle(progress: progress, velocityX: vx, width: width, commit: commit)
        case .cancelled, .failed:
            // A system-cancelled touch carries no reliable release velocity.
            activeInteraction?.settle(progress: progress, velocityX: 0, width: width, commit: false)
        default:
            break
        }
    }

    func animationController(
        forPresented presented: UIViewController,
        presenting: UIViewController,
        source: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        let animator = NagramHorizontalSlideAnimator(operation: .present, fromTrailing: fromTrailing)
        if let drag = presentationDrag {
            animator.onCompleted = { [weak self, weak drag] finished in
                drag?.driver.stopPageSpring()
                guard let self, let drag, self.presentationDrag === drag else { return }
                self.onPresentationEnded?(finished)
            }
        }
        return animator
    }

    func interactionControllerForPresentation(
        using animator: UIViewControllerAnimatedTransitioning
    ) -> UIViewControllerInteractiveTransitioning? {
        presentationDrag?.driver
    }

    func animationController(
        forDismissed dismissed: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        let animator = NagramHorizontalSlideAnimator(operation: .dismiss, fromTrailing: fromTrailing)
        let interaction = activeInteraction
        animator.onCompleted = { [weak self, weak interaction] finished in
            guard let self else { return }
            // Only the current driver can relinquish its presentation.
            if let interaction, self.activeInteraction === interaction {
                interaction.invalidate(cancelIfActive: false)
                self.activeInteraction = nil
            }
            if finished { self.onDidDismiss?() }
        }
        return animator
    }

    func interactionControllerForDismissal(
        using animator: UIViewControllerAnimatedTransitioning
    ) -> UIViewControllerInteractiveTransitioning? {
        activeInteraction
    }
}

/// A per-ContentView route to the existing cover host (no global presenter).
@MainActor
final class NagramCoverSwipeRequest {
    var begin: ((NagramCoverSwipeDrag) -> Bool)?
    var isReady: Bool { begin != nil }

    func startSettings(width: CGFloat, translation: CGFloat) -> NagramCoverSwipeDrag? {
        let drag = NagramCoverSwipeDrag(width: width, translation: translation)
        return begin?(drag) == true ? drag : nil
    }
}

/// Buffers the most recent position and release if UIKit starts after touch-up.
@MainActor
final class NagramCoverSwipeDrag {
    let driver = ChatSwipeBackDriver()
    let width: CGFloat
    private(set) var progress: CGFloat = 0
    private var release: (commit: Bool, velocity: CGFloat)?

    init(width: CGFloat, translation: CGFloat) {
        self.width = max(1, width)
        update(translation: translation)
        driver.onStarted = { [weak self] in self?.flush() }
    }

    func update(translation: CGFloat) {
        guard release == nil else { return }
        progress = ChatSwipeBackPolicy.progress(translationX: translation, width: width)
        if driver.hasStarted { driver.update(progress) }
    }

    func settle(commit: Bool, velocity: CGFloat) {
        guard release == nil else { return }
        release = (commit, velocity)
        if driver.hasStarted { flush() }
    }

    private func flush() {
        driver.update(progress)
        guard let release else { return }
        let speed = ChatSwipeBackPolicy.continuationSpeed(commit: release.commit,
            progress: progress, velocityX: release.velocity, width: width, duration: NagramHorizontalSlideAnimator.presentDuration)
        driver.settlePage(commit: release.commit, velocityX: release.velocity, width: width, fallbackSpeed: speed)
    }
}

extension View {
    /// Presents a full-screen cover that enters **left -> right** and exits
    /// **right -> left**, with 1:1 interactive left-swipe dismissal on the
    /// presented navigation stack's root page.
    func nagramHorizontalSlideCover<Item: Identifiable, CoverContent: View>(
        item: Binding<Item?>,
        isSlideFromTrailing: @escaping @MainActor (Item) -> Bool = { _ in false },
        interactiveCover: NagramCoverSwipeRequest? = nil,
        interactiveCoverItem: Item? = nil,
        canClaimInteractiveCover: @escaping () -> Bool = { true },
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> CoverContent
    ) -> some View {
        modifier(NagramHorizontalSlideCoverModifier(item: item, isSlideFromTrailing: isSlideFromTrailing,
            interactiveCover: interactiveCover,
            interactiveCoverItem: interactiveCoverItem, canClaimInteractiveCover: canClaimInteractiveCover,
            onDismiss: onDismiss, coverContent: content))
    }
}

private struct NagramHorizontalSlideCoverModifier<Item: Identifiable, CoverContent: View>: ViewModifier {
    @Binding var item: Item?
    let isSlideFromTrailing: @MainActor (Item) -> Bool
    let interactiveCover: NagramCoverSwipeRequest?
    let interactiveCoverItem: Item?
    let canClaimInteractiveCover: () -> Bool
    let onDismiss: (() -> Void)?
    let coverContent: (Item) -> CoverContent

    @Environment(\.appTheme) private var appTheme
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        content.background(
            NagramHorizontalCoverBridge(
                item: $item,
                isSlideFromTrailing: isSlideFromTrailing,
                interactiveCover: interactiveCover,
                interactiveCoverItem: interactiveCoverItem,
                canClaimInteractiveCover: canClaimInteractiveCover,
                onDismiss: onDismiss,
                buildRootView: { presentedItem in
                    AnyView(
                        coverContent(presentedItem)
                            .environment(\.appTheme, appTheme)
                            .tint(appTheme.isDefault ? nil : appTheme.controlTint)
                            .modifier(NagramGroupedListEnvironmentModifier())
                            .environment(\.locale, locale)
                            .environment(\.layoutDirection, layoutDirection)
                            .dynamicTypeSize(dynamicTypeSize)
                    )
                }
            )
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        )
    }
}

private struct NagramHorizontalCoverBridge<Item: Identifiable>: UIViewControllerRepresentable {
    @Binding var item: Item?
    let isSlideFromTrailing: @MainActor (Item) -> Bool
    let interactiveCover: NagramCoverSwipeRequest?
    let interactiveCoverItem: Item?
    let canClaimInteractiveCover: () -> Bool
    let onDismiss: (() -> Void)?
    let buildRootView: (Item) -> AnyView

    final class HostViewController: UIViewController {
        var onHostReady: (() -> Void)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onHostReady?()
        }
    }

    @MainActor
    final class Coordinator {
        var itemBinding: Binding<Item?>
        var isSlideFromTrailing: @MainActor (Item) -> Bool = { _ in false }
        var onDismiss: (() -> Void)?
        var buildRootView: (Item) -> AnyView
        weak var hostVC: HostViewController?
        weak var presentedHC: UIHostingController<AnyView>?
        var presentedItemID: Item.ID?
        var transitionDelegate: NagramHorizontalSlideTransitionDelegate?
        private var dragInFlight: NagramCoverSwipeDrag?
        private var dismantled = false
        var canClaimInteractiveCover: () -> Bool = { true }
        weak var installedRequest: NagramCoverSwipeRequest?
        var pendingRetryToken: Int = 0

        init(item: Binding<Item?>, onDismiss: (() -> Void)?, buildRootView: @escaping (Item) -> AnyView) {
            self.itemBinding = item
            self.onDismiss = onDismiss
            self.buildRootView = buildRootView
        }

        private func resolvePresenter(from hostVC: UIViewController) -> UIViewController? {
            guard let window = hostVC.view.window,
                  var top = window.rootViewController else {
                return nil
            }
            while let next = top.presentedViewController, !next.isBeingDismissed {
                if next === presentedHC { return top }
                top = next
            }
            return top
        }

        func sync() {
            guard !dismantled, dragInFlight == nil, let hostVC else { return }
            let targetItem = itemBinding.wrappedValue

            if let targetItem {
                if let existing = presentedHC, presentedItemID == targetItem.id {
                    if existing.isBeingDismissed {
                        scheduleRetry()
                        return
                    }
                    existing.rootView = buildRootView(targetItem)
                    return
                }
                if let existing = presentedHC {
                    existing.dismiss(animated: false)
                    cleanupPresented()
                }
                guard let presenter = resolvePresenter(from: hostVC) else {
                    scheduleRetry()
                    return
                }
                if presenter.isBeingPresented || presenter.isBeingDismissed {
                    scheduleRetry()
                    return
                }
                present(targetItem, from: presenter, drag: nil)
            } else if let existing = presentedHC {
                if existing.presentingViewController != nil && !existing.isBeingDismissed {
                    existing.dismiss(animated: true)
                } else if !existing.isBeingDismissed {
                    cleanupPresented()
                }
            }
        }

        func beginInteractive(_ drag: NagramCoverSwipeDrag, item: Item) -> Bool {
            guard !dismantled, dragInFlight == nil, transitionDelegate == nil,
                  canClaimInteractiveCover(), itemBinding.wrappedValue == nil, let hostVC,
                  let presenter = hostVC.viewIfLoaded?.window?.rootViewController,
                  presenter.presentedViewController == nil, presenter.transitionCoordinator == nil,
                  !presenter.isBeingPresented, !presenter.isBeingDismissed else { return false }
            present(item, from: presenter, drag: drag)
            return true
        }

        private func present(_ item: Item, from presenter: UIViewController, drag: NagramCoverSwipeDrag?) {
            let hc = UIHostingController(rootView: buildRootView(item))
            hc.view.backgroundColor = NagramOpticsThemeBridge.groupedPageBackground()
            let slideFromTrailing = (drag == nil) && isSlideFromTrailing(item)
            let delegate = NagramHorizontalSlideTransitionDelegate(fromTrailing: slideFromTrailing)
            delegate.onDidDismiss = { [weak self, weak hc] in
                guard let self, let hc, self.presentedHC === hc else { return }
                self.cleanupPresented()
                if self.itemBinding.wrappedValue?.id == item.id { self.itemBinding.wrappedValue = nil }
                self.onDismiss?()
            }
            delegate.attach(to: hc)
            if let drag {
                dragInFlight = drag
                delegate.presentationDrag = drag
                delegate.onPresentationEnded = { [weak self, weak hc, weak drag] finished in
                    // Leave UIKit's completion stack before touching SwiftUI state.
                    DispatchQueue.main.async { [weak self, weak hc, weak drag] in
                        guard let self, let drag, self.dragInFlight === drag else { return }
                        if finished, let hc, self.presentedHC === hc {
                            self.dragInFlight = nil
                            self.transitionDelegate?.presentationDrag = nil
                            self.transitionDelegate?.onPresentationEnded = nil
                            if self.dismantled { hc.dismiss(animated: false); self.cleanupPresented(); return }
                            if self.itemBinding.wrappedValue == nil, self.canClaimInteractiveCover() {
                                self.itemBinding.wrappedValue = item
                            }
                        } else {
                            self.cleanupPresented()
                        }
                        self.sync()
                    }
                }
            }
            presentedHC = hc
            presentedItemID = item.id
            transitionDelegate = delegate
            presenter.present(hc, animated: true)
            if let drag {
                DispatchQueue.main.async { [weak self, weak hc, weak drag] in
                    guard let self, let drag, self.dragInFlight === drag,
                          !drag.driver.hasStarted, hc?.presentingViewController == nil else { return }
                    self.cleanupPresented()
                    self.sync()
                }
            }
        }

        func dismantle() {
            dismantled = true
            installedRequest?.begin = nil
            pendingRetryToken &+= 1
            if let dragInFlight {
                dragInFlight.settle(commit: false, velocity: 0)
                hostVC = nil
                return
            }
            if let existing = presentedHC {
                if existing.presentingViewController != nil {
                    existing.dismiss(animated: false)
                }
                cleanupPresented()
            }
            hostVC = nil
        }

        private func cleanupPresented() {
            dragInFlight = nil
            transitionDelegate?.detach()
            transitionDelegate = nil
            presentedHC = nil
            presentedItemID = nil
        }

        private func scheduleRetry() {
            pendingRetryToken &+= 1
            let token = pendingRetryToken
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                guard let self, self.pendingRetryToken == token else { return }
                self.sync()
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        let coord = Coordinator(item: $item, onDismiss: onDismiss, buildRootView: buildRootView)
        coord.isSlideFromTrailing = isSlideFromTrailing
        return coord
    }

    func makeUIViewController(context: Context) -> HostViewController {
        let vc = HostViewController()
        vc.view.backgroundColor = .clear
        vc.view.isUserInteractionEnabled = false
        context.coordinator.hostVC = vc
        vc.onHostReady = { [weak coord = context.coordinator] in
            coord?.sync()
        }
        return vc
    }

    func updateUIViewController(_ uiViewController: HostViewController, context: Context) {
        context.coordinator.itemBinding = $item
        context.coordinator.isSlideFromTrailing = isSlideFromTrailing
        context.coordinator.onDismiss = onDismiss
        context.coordinator.buildRootView = buildRootView
        context.coordinator.hostVC = uiViewController
        context.coordinator.canClaimInteractiveCover = canClaimInteractiveCover
        if let interactiveCover, let interactiveCoverItem {
            context.coordinator.installedRequest = interactiveCover
            interactiveCover.begin = { [weak coord = context.coordinator] drag in
                coord?.beginInteractive(drag, item: interactiveCoverItem) == true
            }
        }
        context.coordinator.sync()
    }

    static func dismantleUIViewController(_ uiViewController: HostViewController, coordinator: Coordinator) {
        coordinator.dismantle()
    }
}

// MARK: - Home <-> Chat Main NavigationStack Platter Transition (iOS 16–25)

/// Associates each pushed `AIChatView` hosting controller with its active
/// `ChatLegacyGlassNavBar` probe so `NagramMainNavPlatterCoordinator` can read
/// exact `<` / title / `...` frames, live press scale, and content-only title
/// views without touching `UINavigationController.isNavigationBarHidden`.
@MainActor
private enum NagramChatLegacyBarRegistry {
    private final class WeakProbeBox: NSObject {
        weak var probe: NagramChatLegacyBarProbe.ProbeView?
        init(_ probe: NagramChatLegacyBarProbe.ProbeView) {
            self.probe = probe
        }
    }

    nonisolated(unsafe) private static var probeKey: UInt8 = 0

    static func register(_ probe: NagramChatLegacyBarProbe.ProbeView, for vc: UIViewController) {
        objc_setAssociatedObject(vc, &probeKey, WeakProbeBox(probe), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func unregister(_ probe: NagramChatLegacyBarProbe.ProbeView, for vc: UIViewController) {
        if let box = objc_getAssociatedObject(vc, &probeKey) as? WeakProbeBox, box.probe === probe {
            objc_setAssociatedObject(vc, &probeKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    static func probe(for vc: UIViewController) -> NagramChatLegacyBarProbe.ProbeView? {
        (objc_getAssociatedObject(vc, &probeKey) as? WeakProbeBox)?.probe
    }
}

/// Reactive visibility hold owned by `ChatLegacyGlassNavBar` so only the 44pt
/// glass navigation bar hides during a `NagramMainNavPlatterCoordinator` flight
/// (never the enclosing `UIHostingController.view` / chat messages).
@MainActor
final class NagramChatLegacyBarHoldState: ObservableObject {
    private struct Visibility: Equatable {
        var edges: Bool
        var center: Bool
    }

    @Published private var visibility: Visibility
    private var requestedVisibility: Visibility
    private weak var visibilityOwner: AnyObject?
    private var flushScheduled = false

    var isHeld: Bool { visibility.edges }
    var isCenterHeld: Bool { visibility.center }

    init() {
        let initial = Visibility(edges: NagramMainNavPlatterCoordinator.shouldStartNewChatBarHeld, center: false)
        visibility = initial
        requestedVisibility = initial
    }

    /// A UIKit layout, transition callback or representable dismantle can run
    /// inside a SwiftUI graph update. Never publish there. Keep only the latest
    /// request and emit both bits atomically on the next main-queue turn.
    func requestVisibility(held: Bool, centerHeld: Bool, from owner: AnyObject) {
        // A retiring probe must not unhide chrome already owned by its replacement.
        if held {
            visibilityOwner = owner
        } else {
            if let visibilityOwner, visibilityOwner !== owner { return }
            visibilityOwner = nil
        }
        requestedVisibility = Visibility(edges: held, center: held && centerHeld)
        guard !flushScheduled, visibility != requestedVisibility else { return }
        flushScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.flushScheduled = false
            let next = self.requestedVisibility
            guard self.visibility != next else { return }
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) { self.visibility = next }
        }
    }
}

/// Marker for real chat bar controls. A button elsewhere in the chat is not chrome.
protocol NagramChatLegacyEdgeCapsule: AnyObject {}

/// Zero-footprint probe attached inside `ChatLegacyGlassNavBar` so the main
/// navigation stack can smoothly morph Home's `⚙️` / `>_` capsules into Chat's
/// `<` / title / `...` capsules (and back on tap or swipe-back) using
/// `NagramSettingsPlatterTransitionView`.
struct NagramChatLegacyBarProbe: UIViewRepresentable {
    let holdState: NagramChatLegacyBarHoldState
    let titleContentOnly: AnyView

    final class ProbeView: UIView {
        private final class WeakViewBox {
            weak var view: UIView?
            let originalAlpha: CGFloat
            let isCenter: Bool
            init(_ view: UIView, originalAlpha: CGFloat, isCenter: Bool) {
                self.view = view
                self.originalAlpha = originalAlpha
                self.isCenter = isCenter
            }
        }

        weak var holdState: NagramChatLegacyBarHoldState?
        var titleContentOnly: AnyView = AnyView(EmptyView())
        private weak var attachedVC: UIViewController?
        private var heldEdgeButtons: [WeakViewBox] = []
        private(set) var isHeldByTransition: Bool = false
        private(set) var isCenterHeldByTransition: Bool = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isOpaque = false
            isUserInteractionEnabled = false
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
            syncAttachment()
        }

        func setHeldByTransition(_ held: Bool, centerHeld: Bool = false) {
            let effectiveCenter = held && centerHeld
            isHeldByTransition = held
            isCenterHeldByTransition = effectiveCenter
            applyDirectBarChromeHold(held: held, centerHeld: effectiveCenter)
            holdState?.requestVisibility(held: held, centerHeld: effectiveCenter, from: self)
        }

        private func applyDirectBarChromeHold(held: Bool, centerHeld: Bool) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if held {
                // Preserve previously captured original alphas across repeated layout passes.
                // If center hold is released while edge capsules remain held, immediately
                // restore previously captured center title views.
                var seen = Set<ObjectIdentifier>()
                heldEdgeButtons = heldEdgeButtons.filter { box in
                    guard let v = box.view else { return false }
                    if box.isCenter && !centerHeld {
                        if v.alpha == 0 { v.alpha = box.originalAlpha }
                        return false
                    }
                    seen.insert(ObjectIdentifier(v))
                    return true
                }
                if let vcView = attachedVC?.viewIfLoaded {
                    let barRect = barFrame(in: vcView)
                    let width = vcView.bounds.width
                    let hitBand = barRect.isEmpty
                        ? CGRect(x: 0, y: 0, width: width, height: 140.0)
                        : barRect.insetBy(dx: -16.0, dy: -16.0)
                    let centerBand = barRect.isEmpty
                        ? CGRect.null
                        : CGRect(
                            x: width * 0.14,
                            y: barRect.minY - 6.0,
                            width: width * 0.72,
                            height: barRect.height + 12.0
                        )
                    let maxChromeHeight = max(barRect.height + 24.0, 76.0)
                    var queue: [UIView] = vcView.subviews
                    var idx = 0
                    while idx < queue.count {
                        let current = queue[idx]
                        idx += 1
                        if current === self { continue }
                        let frameInVC = current.convert(current.bounds, to: vcView)
                        let center = CGPoint(x: frameInVC.midX, y: frameInVC.midY)

                        if let button = current as? UIButton, button is NagramChatLegacyEdgeCapsule {
                            if hitBand.contains(center),
                               frameInVC.width >= 24.0,
                               frameInVC.width <= 80.0,
                               (center.x < width * 0.28 || center.x > width * 0.72) {
                                let id = ObjectIdentifier(button)
                                if button.alpha > 0.0, seen.insert(id).inserted {
                                    heldEdgeButtons.append(WeakViewBox(button, originalAlpha: button.alpha, isCenter: false))
                                }
                                if seen.contains(id), button.alpha != 0 { button.alpha = 0.0 }
                                continue
                            }
                        } else if current is NagramGlassUIView {
                            let isEdge = (center.x < width * 0.28 || center.x > width * 0.72)
                            if hitBand.contains(center),
                               frameInVC.height <= maxChromeHeight,
                               centerHeld, !isEdge {
                                let id = ObjectIdentifier(current)
                                if current.alpha > 0.0, seen.insert(id).inserted {
                                    heldEdgeButtons.append(WeakViewBox(current, originalAlpha: current.alpha, isCenter: true))
                                }
                                if seen.contains(id), current.alpha != 0 { current.alpha = 0.0 }
                                continue
                            }
                        } else if centerHeld,
                                  !centerBand.isNull,
                                  current.subviews.isEmpty,
                                  !current.isHidden,
                                  frameInVC.width > 1.0,
                                  frameInVC.height > 1.0,
                                  frameInVC.height <= maxChromeHeight,
                                  centerBand.contains(frameInVC) {
                            let id = ObjectIdentifier(current)
                            if current.alpha > 0.0, seen.insert(id).inserted {
                                heldEdgeButtons.append(WeakViewBox(current, originalAlpha: current.alpha, isCenter: true))
                            }
                            if seen.contains(id), current.alpha != 0 { current.alpha = 0.0 }
                            continue
                        }
                        queue.append(contentsOf: current.subviews)
                    }
                }
            } else {
                let restoring = heldEdgeButtons
                heldEdgeButtons.removeAll()
                for box in restoring {
                    if let view = box.view, view.alpha == 0 { view.alpha = box.originalAlpha }
                }
            }
            CATransaction.commit()
        }

        func barFrame(in vcView: UIView) -> CGRect {
            guard bounds.width > 10.0, bounds.height > 10.0 else { return .zero }
            return convert(bounds, to: vcView)
        }

        func syncAttachment() {
            guard let vc = findStackPageViewController() else { return }
            if attachedVC !== vc {
                if let prev = attachedVC {
                    NagramChatLegacyBarRegistry.unregister(self, for: prev)
                }
                attachedVC = vc
                NagramChatLegacyBarRegistry.register(self, for: vc)
            }
            if let nav = vc.navigationController {
                let coord = NagramMainNavPlatterCoordinator.ensureInstalled(on: nav)
                if coord.isTransitionActive(for: vc) {
                    coord.scheduleChatBarRefresh(for: vc, in: nav)
                } else if isHeldByTransition || isCenterHeldByTransition || holdState?.isHeld == true || holdState?.isCenterHeld == true {
                    // Self-heal if no platter transition owns this chat page:
                    // guarantees `<`, title, and `...` can never remain stuck hidden.
                    setHeldByTransition(false)
                }
            } else if isHeldByTransition || isCenterHeldByTransition {
                setHeldByTransition(false)
            }
        }

        func detach() {
            if let prev = attachedVC {
                NagramChatLegacyBarRegistry.unregister(self, for: prev)
            }
            attachedVC = nil
            setHeldByTransition(false)
        }

        private func findStackPageViewController() -> UIViewController? {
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
        v.holdState = holdState
        v.titleContentOnly = titleContentOnly
        return v
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.holdState = holdState
        uiView.titleContentOnly = titleContentOnly
        if uiView.window != nil {
            uiView.syncAttachment()
        }
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.detach()
    }
}

/// The title is laid out independently of the fixed-width outer toolbar. Observe
/// its UIKit layout, then defer the overlay update out of the mounting/layout pass.
struct NagramChatTitleLayoutProbe: UIViewRepresentable {
    final class NotifierView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            notifyCoordinator()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            notifyCoordinator()
        }

        private func notifyCoordinator() {
            guard window != nil, bounds.width > 12, bounds.height > 12 else { return }
            var responder: UIResponder? = next
            while let current = responder, !(current is UINavigationController) {
                if let vc = current as? UIViewController,
                   let nav = vc.parent as? UINavigationController,
                   let coord = NagramSettingsNavRegistry.mainPlatterCoordinator(for: nav),
                   coord.isTransitionActive(for: vc) {
                    coord.scheduleChatBarRefresh(for: vc, in: nav)
                    return
                }
                responder = current.next
            }
        }
    }

    func makeUIView(context: Context) -> NotifierView {
        let view = NotifierView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: NotifierView, context: Context) {}
}

/// Attaches `NagramMainNavPlatterCoordinator` to `ContentView.stackLayout`'s
/// `NavigationStack` on iOS 16–25 when Liquid Glass is active so Home <-> Chat
/// transitions morph `⚙️ <-> <`, `>_ <-> ...`, and materialize/dematerialize
/// Chat's center title capsule on Nagram's 120Hz spring curves.
struct NagramMainNavPlatterInstaller: UIViewRepresentable {
    let openHomeSettings: () -> Void

    final class ProbeView: UIView {
        private weak var attachedNav: UINavigationController?
        private weak var coordinator: NagramMainNavPlatterCoordinator?
        private var retryToken: Int = 0
        var openHomeSettings: (() -> Void)? {
            didSet { coordinator?.openHomeSettings = openHomeSettings }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = false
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
            if window != nil && attachedNav == nil {
                syncAttachment()
            }
        }

        func syncAttachment() {
            if #available(iOS 26.0, *) { return }
            guard window != nil else { return }
            guard let nav = findNavigationController() else {
                scheduleRetries()
                return
            }
            retryToken &+= 1
            if attachedNav !== nav {
                detach()
                attachedNav = nav
                coordinator = NagramMainNavPlatterCoordinator.ensureInstalled(on: nav)
                coordinator?.openHomeSettings = openHomeSettings
            }
        }

        private func scheduleRetries() {
            retryToken &+= 1
            let token = retryToken
            for delay in [0.0, 0.05, 0.18, 0.45] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.retryToken == token, self.window != nil else { return }
                        if self.attachedNav == nil {
                            self.syncAttachment()
                        }
                    }
                }
            }
        }

        func detach() {
            retryToken &+= 1
            coordinator?.teardown()
            coordinator = nil
            attachedNav = nil
        }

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
                return nagramFindFirstNavigationController(in: host)
            }
            return nil
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.openHomeSettings = openHomeSettings
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.openHomeSettings = openHomeSettings
        if uiView.window != nil {
            uiView.syncAttachment()
        }
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.detach()
    }
}

/// Passive observer of UIKit's own interactive pop gesture. It only adds a
/// target to the recognizer UIKit already installed: the recognizer, its
/// delegate and its recognition rules are untouched (nothing is added,
/// removed, replaced or re-prioritised). It exists so the fixed chat row can
/// learn that a drag began *before* a transition coordinator or a stack hook
/// is observable, and that it is still dragging, without polling.
@MainActor
final class FixedChatChromePopGestureObserver: NSObject {
    weak var coordinator: NagramMainNavPlatterCoordinator?
    weak var nav: UINavigationController?
    weak var recognizer: UIGestureRecognizer?

    private let backLog = Logger(subsystem: "com.minismod", category: "ChatBack")

    @objc func popGestureStateChanged(_ recognizer: UIGestureRecognizer) {
        switch recognizer.state {
        case .began, .ended, .cancelled, .failed:
            backLog.info("native edge state=\(recognizer.state.rawValue) depth=\(self.nav?.viewControllers.count ?? 0)")
        default: break
        }
        coordinator?.fixedChromePopGesture(changed: recognizer.state, in: nav)
    }
}

// A completed touch is consumed at most once, and cannot present Settings
// before the destination has committed. Cancellation drops any queued tap.
struct NagramHomeSettingsTapIntent {
    private(set) var landed = false
    private var queued = false
    private var spent = false

    mutating func touchUpInside() -> Bool {
        guard !spent, !queued else { return false }
        if landed { spent = true; return true }
        queued = true
        return false
    }

    mutating func finish(committed: Bool) -> Bool {
        guard !spent, !landed else { return false }
        guard committed else { queued = false; spent = true; return false }
        landed = true
        if queued { queued = false; spent = true; return true }
        return false
    }
}

/// A touch-only copy of the gear's hit target, above the animated navigation
/// container (which UIKit may exclude from hit testing). It draws nothing and
/// never forwards touch events or changes the visual ownership of the bar.
@MainActor
final class NagramHomeSettingsTapTarget: UIButton {
    var shouldReceiveTouch: ((CGPoint, UIEvent?) -> Bool)?
    var onTap: (() -> Void)?
    var onAbandon: (() -> Void)?
    var acceptsNewTouches = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        isMultipleTouchEnabled = false
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
        addTarget(self, action: #selector(abandoned), for: [.touchUpOutside, .touchCancel])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard acceptsNewTouches, event?.type == .touches, bounds.contains(point),
              shouldReceiveTouch?(point, event) == true else { return nil }
        return super.hitTest(point, with: event)
    }

    @objc private func tapped() { onTap?() }
    @objc private func abandoned() { onAbandon?() }
}

/// Coordinates Nagram floating platter transitions (`⚙️ <-> <`, `>_ <-> ...`,
/// and center title materialize/dematerialize) on `ContentView.stackLayout`'s
/// `UINavigationController` without ever mutating `isNavigationBarHidden`.
@MainActor
final class NagramMainNavPlatterCoordinator {
    private struct HomeSlotSnapshot {
        let role: NagramSettingsPlatterTransitionView.Role
        let frameInNav: CGRect
        let identifier: String
        let tintColor: UIColor?
        let pressScale: CGFloat
        let pressGlow: CGFloat
    }

    private struct HomePrincipalCapsuleSnapshot {
        let frameInNav: CGRect
        let fullImage: UIImage
        let contentImage: UIImage
        let tintColor: UIColor?
        let pressScale: CGFloat
        let pressGlow: CGFloat
        let signature: String
    }

    private final class WeakAlphaBox {
        weak var view: UIView?
        let originalAlpha: CGFloat
        init(_ view: UIView, originalAlpha: CGFloat) {
            self.view = view
            self.originalAlpha = originalAlpha
        }
    }

    weak var nav: UINavigationController?
    private var cachedHomeSlots: [HomeSlotSnapshot] = []
    private var cachedHomeRowFrame: CGRect = .zero
    private var cachedHomeHasPrincipalCapsule: Bool = false
    private var cachedHomePrincipalCapsule: HomePrincipalCapsuleSnapshot?
    private var fixedChromePushAnimatedToken: Int = -1
    private var heldHomePrincipalCapsuleForPush: WeakAlphaBox?
    private var activePlatterView: NagramSettingsPlatterTransitionView?
    private weak var activeChatVC: UIViewController?
    private weak var heldChatProbe: NagramChatLegacyBarProbe.ProbeView?
    private var heldHomeButtons: [WeakAlphaBox] = []
    private var holdGeneration: Int = 0
    private var scheduledChatRefreshGeneration: Int?
    private var ownsChatCenter = false
    private var isPopping: Bool = false
    private var scheduledHomeRefreshGeneration: Int?
    private var isInteractiveTransition: Bool = false
    private var isHoldingHomeBarChrome: Bool = false
    /// Real chat bar views hidden by the fallback scan while the stationary
    /// platter owns the visible chrome.
    private var fallbackHeldChatViews: [WeakAlphaBox] = []
    private var keepHomeNavBarSuppressed: Bool = false
    private var didFadeHomeNavBarIn: Bool = false
    private var hasArmedSafetyCap: Bool = false

    // [T-fixed-chat-chrome] Ownership of the dedicated, page-independent chat
    // row. While `isFixedChromeTransition` is set, this coordinator is the only
    // thing that may change which surface is visible, and it always does so in
    // a single CATransaction: Home's bar chrome off + fixed Chat row on (push),
    // or fixed Chat row off + Home's bar chrome restored (pop commit).
    private weak var fixedChromeHost: NagramChatFixedChromeHost?
    private var fixedChromeToken: Int = 0
    private var fixedChromeIsPopping: Bool = false
    private var isFixedChromeTransition: Bool = false
    private weak var fixedChromeTransitionVC: UIViewController?
    // [T-fixed-chat-chrome] Interactive-pop bookkeeping. Ownership is adopted
    // when UIKit's own pop gesture begins (or, at the latest, from the real
    // transition coordinator on the next layout pass), kept for the whole drag
    // and handed back only by UIKit's completion — or, if that never arrives,
    // by one bounded fallback that refuses to run while a gesture drags or a
    // matching transition is still settling.
    private var fixedChromeGestureObserver: FixedChatChromePopGestureObserver?
    private var fixedChromeGestureSession: Int = 0
    private var fixedChromeIsDragging: Bool = false
    private weak var fixedChromeBoundCoordinator: UIViewControllerTransitionCoordinator?
    private var fixedChromeFallbackToken: Int?
    /// Last chat controller seen hosting the fixed row at rest. UIKit can drop
    /// the `from` side from `viewControllers` before a transition is observable,
    /// so the known endpoints are remembered instead of re-derived.
    private weak var fixedChromeLastChatVC: UIViewController?
    private weak var fixedChromeLastHomeVC: UIViewController?
    /// Release-only visual (Chat -> Home). Built at the confirmed commit, never
    /// during a drag; while it is set it is the single visible capsule surface
    /// and the fixed row stays hidden.
    private weak var fixedChromeReleaseMorphView: NagramSettingsPlatterTransitionView?
    /// True when the active Chat -> Home release morph includes Home's `.principal`
    /// Recent/Pinned capsule as its `.center` platter (so all 3 capsules morph in place
    /// instead of fading out Chat's center pill to a plain-text Home title).
    private var fixedChromeReleaseMorphHasHomeCenter: Bool = false
    /// Retains the title content hosting view for as long as the morph draws it.
    private var fixedChromeReleaseMorphTitleHosting: UIHostingController<AnyView>?
    // [T-fixed-chat-chrome] Plain Home title reveal for an interactive
    // Chat -> Home pop. Home's bar is suppressed for the whole drag, so without
    // this the arriving page has no title until UIKit's completion. Scope: pop
    // only, non-interactive surface, never unsuppresses the bar.
    private var fixedChromeHomeTitleReveal: NagramHomePlainTitleRevealView?
    // Non-nil only while our fixed row or release renderer covers a pop.
    // Suppress the parent, not UIKit's replaceable content subviews.
    private var fixedChromePopBarOriginalAlpha: CGFloat?
    var openHomeSettings: (() -> Void)?
    private weak var homeSettingsTapDestination: UIViewController?
    private var homeSettingsTapTarget: NagramHomeSettingsTapTarget?
    private var homeSettingsTapIntent = NagramHomeSettingsTapIntent()
    private var homeSettingsTapToken: UInt = 0
    private weak var fixedChromeHomeTitleHomeView: UIView?
    private weak var fixedChromeHomeTitleChatView: UIView?
    private var fixedChromeHomeTitleLink: CADisplayLink?
    private var fixedChromeHomeTitleLinkTarget: FixedChromeHomeTitleLinkTarget?
    private var fixedChromeReleaseChatWidth: CGFloat?
    private var fixedChromeLeastVisibleChatWidth: CGFloat?
    /// Home's plain title captured at rest (string + native rect in navigation
    /// coordinates). Never re-captured while a Chat page is on top.
    private var cachedHomePlainTitle: NagramHomePlainTitleSnapshot?

    /// Display-link target holding the coordinator weakly: the link retains its
    /// target, so a missing owner invalidates instead of keeping it alive.
    @MainActor
    private final class FixedChromeHomeTitleLinkTarget: NSObject {
        weak var coordinator: NagramMainNavPlatterCoordinator?

        @objc func step(_ link: CADisplayLink) {
            guard let coordinator = coordinator else {
                link.invalidate()
                return
            }
            coordinator.fixedChromeHomeTitleStep()
        }
    }


    /// Set right before a Home -> Chat push begins so newly-mounted
    /// `isHeld = true` on frame 0 (zero flash of sliding edge capsules).
    /// Center visibility is negotiated separately against the actual slot.
    private(set) static var shouldStartNewChatBarHeld: Bool = false
    private static var pendingPushHoldToken: Int = 0

    private static func armPendingPushChatBarHold() {
        pendingPushHoldToken &+= 1
        let token = pendingPushHoldToken
        shouldStartNewChatBarHeld = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            MainActor.assumeIsolated {
                if pendingPushHoldToken == token {
                    shouldStartNewChatBarHeld = false
                }
            }
        }
    }

    private static func clearPendingPushChatBarHold() {
        pendingPushHoldToken &+= 1
        shouldStartNewChatBarHeld = false
    }

    @discardableResult
    static func ensureInstalled(on nav: UINavigationController) -> NagramMainNavPlatterCoordinator {
        if let existing = NagramSettingsNavRegistry.mainPlatterCoordinator(for: nav) {
            return existing
        }
        return NagramMainNavPlatterCoordinator(nav: nav)
    }

    init(nav: UINavigationController) {
        self.nav = nav
        NagramSettingsNavRegistry.registerMainPlatter(self, for: nav, retain: true)
        self.installFixedChromeGestureObserver(in: nav)
    }

    /// Idempotent: one observer per coordinator/nav, one target on the
    /// recognizer. A re-install (host remount, session swap) keeps the existing
    /// observer so no duplicate target signals can arrive.
    private func installFixedChromeGestureObserver(in nav: UINavigationController) {
        NativeInteractivePopHapticBridge.attachIfNeeded(to: nav)
        guard NagramChatFixedChromeSettings.isEnabledNow else { return }
        let recognizer = nav.interactivePopGestureRecognizer
        if let existing = fixedChromeGestureObserver, existing.nav === nav, existing.coordinator === self,
           existing.recognizer === recognizer, recognizer != nil {
            return
        }
        // Keep the existing observer when only the recognizer is missing or was
        // replaced, and re-attach to the current one: `interactivePopGesture-
        // Recognizer` can be nil or swapped while a bar/page is being rebuilt.
        if let recognizer, let existing = fixedChromeGestureObserver, existing.recognizer === recognizer {
            return
        }
        let observer = fixedChromeGestureObserver ?? FixedChatChromePopGestureObserver()
        if observer.coordinator == nil {
            observer.coordinator = self
            observer.nav = nav
        }
        fixedChromeGestureObserver = observer
        guard let recognizer else { return }
        recognizer.addTarget(observer, action: #selector(FixedChatChromePopGestureObserver.popGestureStateChanged(_:)))
        observer.recognizer = recognizer
    }

    func teardown() {
        // Nothing may outlive the container: the reveal's link and view go
        // before the registry forgets this coordinator.
        cancelHomeSettingsTap()
        openHomeSettings = nil
        restoreHomePrincipalCapsuleFromPush()
        stopFixedChromeHomeTitleReveal()
        finishHandover()
        if let nav {
            NagramSettingsNavRegistry.unregisterMainPlatter(for: nav)
        }
        nav = nil
    }

    func isTransitionActive(for vc: UIViewController) -> Bool {
        activePlatterView != nil && activeChatVC === vc
    }

    func prepareBeforePush(_ viewController: UIViewController, in nav: UINavigationController) {
        cancelHomeSettingsTap()
        guard LiquidGlassLegacySettings.isEnabledNow else { return }
        guard nav.viewControllers.count == 1 else { return }
        captureHomeSlots(in: nav)
        Self.armPendingPushChatBarHold()
    }

    func prepareBeforeSetViewControllers(_ viewControllers: [UIViewController], in nav: UINavigationController) {
        if let home = homeSettingsTapDestination,
           viewControllers.count != 1 || viewControllers.first !== home { cancelHomeSettingsTap() }
        guard LiquidGlassLegacySettings.isEnabledNow else { return }
        if nav.viewControllers.count == 1 {
            captureHomeSlots(in: nav)
            if viewControllers.count == 2 {
                Self.armPendingPushChatBarHold()
            }
        }
    }

    func prepareBeforePop(in nav: UINavigationController) {
        guard LiquidGlassLegacySettings.isEnabledNow else { return }
        if cachedHomeSlots.isEmpty {
            captureHomeSlots(in: nav)
        }
    }

    /// Keeps `activePlatterView` strictly frontmost above `nav.navigationBar`
    /// and keeps Home's navigation bar chrome suppressed while push/pop or
    /// interactive swipe-back is in flight (UIKit's `viewWillLayoutSubviews`
    /// otherwise re-orders `navigationBar` to the front and resets bar button alpha).
    func syncDuringTransition(in nav: UINavigationController) {
        // [T-fixed-chat-chrome] UIKit's swipe-back never calls the stack hooks
        // until it commits, so ownership is adopted from the real transition
        // coordinator here, on every layout pass, before anything below can
        // treat the drag as "resting chat" and let Home's chrome show through.
        if NagramChatFixedChromeSettings.isEnabledNow {
            _ = adoptInFlightFixedChromeInteractivePop(in: nav)
        }
        if let platterView = activePlatterView {
            if platterView.frame != nav.view.bounds {
                platterView.frame = nav.view.bounds
            }
            if nav.view.subviews.last !== platterView {
                nav.view.bringSubviewToFront(platterView)
            }
            syncNavBarDuringTransition(nav.navigationBar)
            enforceChatBarSuppression(in: nav)
            return
        }
        // [T-fixed-chat-chrome] No platter in fixed mode: the dedicated host has
        // to stay above the navigation bar (UIKit re-orders `navigationBar` to
        // the front on every layout) and keep the Home chrome suppressed while
        // a pop is dragging. Geometry comes from the container's safe area —
        // there is no page scan here.
        if isFixedChromeTransition, (fixedChromeHost ?? NagramChatFixedChromeRegistry.host(for: fixedChromeTransitionVC)) != nil {
            refreshFixedChromeSuppression(in: nav)
            // Settled (or abandoned) and no transition left: the bounded
            // fallback resolves a completion UIKit never delivered. It never
            // arms while the finger is down.
            if !fixedChromeIsDragging, nav.transitionCoordinator == nil {
                armFixedChromeFallback(for: nav, delay: 0.5)
            }
            return
        }
        // Resting chat: UIKit re-orders `navigationBar` above our host on every
        // layout pass, so re-assert the fixed row as the topmost nav subview.
        if let restingHost = NagramChatFixedChromeRegistry.host(for: nav.topViewController) {
            fixedChromeLastChatVC = nav.topViewController
            if let homeSide = nav.viewControllers.first, homeSide !== nav.topViewController {
                fixedChromeLastHomeVC = homeSide
            }
            restingHost.layoutChrome(in: nav)
            restingHost.isHidden = false
            if nav.view.subviews.last !== restingHost {
                nav.view.bringSubviewToFront(restingHost)
            }
            // The fixed row is the chat's only top chrome, so Home's items must
            // not reappear on the shared bar underneath it.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hideHomeBarButtons(in: nav.navigationBar)
            CATransaction.commit()
        }
    }

    /// The stationary platter is the only visible chrome while Chat animates in.
    /// UIKit can remount or re-show the real bar mid-transition, which would
    /// draw a second `‹` / title pill / `...` next to the platter's copy. Re-assert
    /// the hold on every layout pass and restore it exactly once on handover.
    private func enforceChatBarSuppression(in nav: UINavigationController) {
        guard activePlatterView != nil,
              let vc = activeChatVC, let root = vc.viewIfLoaded, root.window != nil else { return }
        if let probe = NagramChatLegacyBarRegistry.probe(for: vc) {
            applyChatProbeHold(probe)
            return
        }
        // Before the probe mounts the overlay can only own the edge slots.
        // Walk through full-size hosting wrappers, but touch only typed buttons.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var seen = Set(fallbackHeldChatViews.compactMap { $0.view.map(ObjectIdentifier.init) })
        let band = CGRect(x: 0, y: 0, width: root.bounds.width, height: restingSafeTop(in: nav) + 80)
        var queue = root.subviews
        while let current = queue.popLast() {
            guard !current.isHidden, !(current is UISearchBar) else { continue }
            let frame = current.convert(current.bounds, to: root)
            guard frame.intersects(band) else { continue }
            if current is NagramChatLegacyEdgeCapsule {
                let id = ObjectIdentifier(current)
                if current.alpha > 0.0, seen.insert(id).inserted {
                    fallbackHeldChatViews.append(WeakAlphaBox(current, originalAlpha: current.alpha))
                }
                if seen.contains(id), current.alpha != 0 { current.alpha = 0 }
                continue
            }
            queue.append(contentsOf: current.subviews)
        }
        CATransaction.commit()
    }

    private func applyChatProbeHold(_ probe: NagramChatLegacyBarProbe.ProbeView) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if heldChatProbe !== probe {
            heldChatProbe?.setHeldByTransition(false)
            // Transfer alpha ownership before the new probe snapshots it.
            restoreFallbackChatChrome()
            heldChatProbe = probe
        }
        probe.setHeldByTransition(true, centerHeld: ownsChatCenter)
        CATransaction.commit()
    }

    private func restoreFallbackChatChrome() {
        let restoring = fallbackHeldChatViews
        fallbackHeldChatViews.removeAll()
        for box in restoring {
            if let view = box.view, view.alpha == 0 { view.alpha = box.originalAlpha }
        }
    }

    func syncNavBarDuringTransition(_ bar: UINavigationBar) {
        guard activePlatterView != nil else { return }
        if isPopping, cachedHomeSlots.isEmpty, bar.bounds.width > 100, let nav {
            scheduleHomeSlotRefresh(in: nav)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if keepHomeNavBarSuppressed && !didFadeHomeNavBarIn && bar.alpha > 0.001 {
            bar.alpha = 0.0
        }
        if isHoldingHomeBarChrome { hideHomeBarButtons(in: bar) }
        CATransaction.commit()
    }

    private func scheduleHomeSlotRefresh(in nav: UINavigationController) {
        let generation = holdGeneration
        guard scheduledHomeRefreshGeneration != generation else { return }
        scheduledHomeRefreshGeneration = generation
        DispatchQueue.main.async { [weak self, weak nav] in
            guard let self, self.holdGeneration == generation else { return }
            self.scheduledHomeRefreshGeneration = nil
            guard let nav, self.isPopping, self.cachedHomeSlots.isEmpty,
                  let platterView = self.activePlatterView else { return }
            self.captureHomeSlots(in: nav)
            if !self.cachedHomeSlots.isEmpty {
                platterView.updateSide(isTop: false, side: self.buildHomeSide(in: nav))
            }
        }
    }

    func scheduleChatBarRefresh(for vc: UIViewController, in nav: UINavigationController) {
        let generation = holdGeneration
        guard scheduledChatRefreshGeneration != generation else { return }
        scheduledChatRefreshGeneration = generation
        DispatchQueue.main.async { [weak self, weak vc, weak nav] in
            MainActor.assumeIsolated {
                guard let self, self.holdGeneration == generation else { return }
                self.scheduledChatRefreshGeneration = nil
                guard let vc, let nav else { return }
                self.chatBarDidLayout(for: vc, in: nav)
            }
        }
    }

    private func chatBarDidLayout(for vc: UIViewController, in nav: UINavigationController) {
        guard let platterView = activePlatterView, activeChatVC === vc else { return }
        let probe = NagramChatLegacyBarRegistry.probe(for: vc)
        if !isPopping {
            let chatSide = buildChatSide(for: vc, in: nav, allowFallback: true, includeCenter: true)
            if !chatSide.slots.isEmpty {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                // A transient zero-sized layout must not remove an owned title.
                if !ownsChatCenter || chatSide.slots[.center] != nil {
                    let takingOverVisibleTitle = !ownsChatCenter && chatSide.slots[.center] != nil
                    platterView.updateSide(isTop: true, side: chatSide, immediateCenterHandoff: takingOverVisibleTitle)
                    // rebake() can synchronously settle a no-op transition.
                    guard activePlatterView === platterView else {
                        CATransaction.commit()
                        return
                    }
                    ownsChatCenter = chatSide.slots[.center] != nil
                }
                if let probe { applyChatProbeHold(probe) }
                CATransaction.commit()
                return
            }
        }
        if let probe { applyChatProbeHold(probe) }
    }

    private func scheduleSafetyCap(token: Int) {
        guard !hasArmedSafetyCap else { return }
        hasArmedSafetyCap = true
        // Linger safety cap matching Nagram-iOS `NavigationBarGlassHold.swift` (1.6s),
        // armed strictly AFTER interactive drag ends (never while the finger drags).
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.holdGeneration == token, self.activePlatterView != nil else { return }
                self.finishHandover()
            }
        }
    }

    private func fadeHomeNavBarTitleInIfNeeded(in nav: UINavigationController) {
        guard !didFadeHomeNavBarIn else { return }
        didFadeHomeNavBarIn = true
        keepHomeNavBarSuppressed = false
        let bar = nav.navigationBar
        hideHomeBarButtons(in: nav.navigationBar)
        bar.layer.removeAnimation(forKey: "opacity")
        UIView.animate(
            withDuration: 0.24,
            delay: 0.0,
            options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
        ) {
            bar.alpha = 1.0
        }
    }

    private func fadeHomeNavBarTitleOutForPush(in nav: UINavigationController) {
        let bar = nav.navigationBar
        bar.layer.removeAnimation(forKey: "opacity")
        UIView.animate(
            withDuration: 0.14,
            delay: 0.0,
            options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
        ) {
            bar.alpha = 0.0
        }
    }

    func handleStackTransition(
        on nav: UINavigationController,
        previousCount: Int,
        animated: Bool
    ) {
        // [T-fixed-chat-chrome] A fixed-chat transition in flight owns both
        // surfaces. The hooks UIKit fires meanwhile — its own pop when the
        // interactive gesture commits (without an animation), a re-entrant
        // push/pop, a host remount — must refresh suppression, never retire the
        // owner or hand over early.
        if isFixedChromeTransition, fixedChromeIsDragging || nav.transitionCoordinator != nil {
            refreshFixedChromeSuppression(in: nav)
            return
        }
        guard LiquidGlassLegacySettings.isEnabledNow,
              animated,
              let coordinator = nav.transitionCoordinator else {
            Self.clearPendingPushChatBarHold()
            retireFixedChromeExceptTop(in: nav)
            finishHandover()
            return
        }
        let newCount = nav.viewControllers.count
        let isPushHomeToChat = (previousCount == 1 && newCount == 2)
        let isPopChatToHome = (previousCount == 2 && newCount == 1)
        guard isPushHomeToChat || isPopChatToHome else {
            Self.clearPendingPushChatBarHold()
            retireFixedChromeExceptTop(in: nav)
            finishHandover()
            return
        }
        guard let fromVC = coordinator.viewController(forKey: .from),
              let toVC = coordinator.viewController(forKey: .to) else {
            Self.clearPendingPushChatBarHold()
            retireFixedChromeExceptTop(in: nav)
            finishHandover()
            return
        }

        let chatVC = isPushHomeToChat ? toVC : fromVC

        // [T-fixed-chat-chrome] The chat row is now hosted OUTSIDE the page, so
        // there is exactly one surface to hand over. The platter (which copied
        // the page's row and then had to hide the original) is not used for
        // Home <-> Chat at all on legacy glass.
        if NagramChatFixedChromeSettings.isEnabledNow {
            handleFixedChromeTransition(on: nav, chatVC: chatVC, isPush: isPushHomeToChat, coordinator: coordinator)
            return
        }

        if cachedHomeSlots.isEmpty {
            captureHomeSlots(in: nav)
        }
        let homeSide = buildHomeSide(in: nav)
        guard !homeSide.slots.isEmpty else {
            Self.clearPendingPushChatBarHold()
            finishHandover()
            return
        }

        // Include `.center` symmetrically on BOTH Home -> Chat push (in-place
        // materialize) and Chat -> Home pop (in-place dematerialize), matching
        // Nagram-iOS so two screens' capsules never coexist in the same viewport.
        let chatSide = buildChatSide(
            for: chatVC,
            in: nav,
            allowFallback: true,
            includeCenter: true
        )
        guard !chatSide.slots.isEmpty else {
            Self.clearPendingPushChatBarHold()
            finishHandover()
            return
        }

        finishHandover()
        if isPushHomeToChat {
            // Keep pending push hold armed until the newly pushed SwiftUI chat
            // bar finishes mounting and registers its probe.
            Self.armPendingPushChatBarHold()
        }

        isPopping = isPopChatToHome
        isInteractiveTransition = coordinator.isInteractive
        isHoldingHomeBarChrome = true
        keepHomeNavBarSuppressed = isPopChatToHome
        didFadeHomeNavBarIn = false
        hasArmedSafetyCap = false
        activeChatVC = chatVC
        ownsChatCenter = chatSide.slots[.center] != nil
        holdGeneration &+= 1
        let token = holdGeneration

        // Hold the real edge capsules and only hold the real center if the
        // stationary platter has a renderable title. Otherwise the real title
        // remains visible until a layout callback can hand it over.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hideHomeBarButtons(in: nav.navigationBar)
        if isPopChatToHome {
            // Suppress Home's sliding `Minis` title while dragging back (or at
            // pop start) so Chat's pinned glass capsules (`<`, title pill, `...`)
            // sit cleanly above the sliding pages (matching Nagram-iOS Plan A).
            nav.navigationBar.alpha = 0.0
        }
        if let probe = NagramChatLegacyBarRegistry.probe(for: chatVC) {
            applyChatProbeHold(probe)
        }

        let platterView = NagramSettingsPlatterTransitionView(frame: nav.view.bounds)
        platterView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        nav.view.addSubview(platterView)
        nav.view.bringSubviewToFront(platterView)
        activePlatterView = platterView

        platterView.setSides(bottom: homeSide, top: chatSide)
        platterView.beginTransition(isInteractive: coordinator.isInteractive, toTop: isPushHomeToChat)
        CATransaction.commit()

        if !coordinator.isInteractive {
            scheduleSafetyCap(token: token)
            if isPopChatToHome {
                fadeHomeNavBarTitleInIfNeeded(in: nav)
            } else if isPushHomeToChat {
                fadeHomeNavBarTitleOutForPush(in: nav)
            }
        }

        if coordinator.isInteractive {
            coordinator.notifyWhenInteractionChanges { [weak self, weak platterView, weak nav] context in
                let isCancelled = context.isCancelled
                MainActor.assumeIsolated {
                    guard let self, let platterView, self.activePlatterView === platterView else { return }
                    guard self.isInteractiveTransition else { return }
                    self.isInteractiveTransition = false
                    let towardTop = isPushHomeToChat ? !isCancelled : isCancelled
                    platterView.endInteraction(towardTop: towardTop)
                    self.scheduleSafetyCap(token: token)
                    if isPopChatToHome, !isCancelled, let nav {
                        self.fadeHomeNavBarTitleInIfNeeded(in: nav)
                    }
                }
            }
        }

        coordinator.animate(alongsideTransition: nil) { [weak self, weak platterView] _ in
            MainActor.assumeIsolated {
                guard let self, let platterView, self.activePlatterView === platterView else { return }
                // UIKit completion, not the glass spring or hit-testing, is
                // the ownership boundary on both commit and cancellation.
                self.finishHandover()
            }
        }
    }

    private func finishHandover() {
        holdGeneration &+= 1
        Self.clearPendingPushChatBarHold()
        guard let platterView = activePlatterView else { return }
        let chatProbe = heldChatProbe
        // Invalidate callbacks and stop suppressing before touching any view.
        activePlatterView = nil
        heldChatProbe = nil
        activeChatVC = nil
        scheduledChatRefreshGeneration = nil
        scheduledHomeRefreshGeneration = nil
        ownsChatCenter = false
        isPopping = false
        isInteractiveTransition = false
        isHoldingHomeBarChrome = false
        keepHomeNavBarSuppressed = false
        didFadeHomeNavBarIn = false
        hasArmedSafetyCap = false
        // This path restores Home's bar too: the plain title must leave first.
        stopFixedChromeHomeTitleReveal()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        platterView.isHidden = true
        if let bar = nav?.navigationBar {
            bar.layer.removeAnimation(forKey: "opacity")
            bar.alpha = 1.0
        }
        restoreHomeBarButtons()
        restoreFallbackChatChrome()
        chatProbe?.setHeldByTransition(false)
        CATransaction.commit()
        // Removing hosted SwiftUI slices can trigger representable dismantling.
        // Never do that inside UIKit/SwiftUI's stack transition callback.
        DispatchQueue.main.async {
            platterView.stopAndClear()
            platterView.removeFromSuperview()
        }
    }

    /// Any registered chat row that is no longer the top view controller must
    /// leave. Covers non-animated pops and `setViewControllers` replacements,
    /// which never produce a transition completion to hand over on.
    private func retireFixedChromeExceptTop(in nav: UINavigationController) {
        // Never retire the row out from under a live drag or settle.
        guard !isFixedChromeTransition || (!fixedChromeIsDragging && nav.transitionCoordinator == nil) else { return }
        let top = nav.topViewController
        for vc in nav.viewControllers where vc !== top {
            guard let host = NagramChatFixedChromeRegistry.host(for: vc) else { continue }
            NagramChatFixedChromeRegistry.unregister(host, for: vc)
            host.isHidden = true
            DispatchQueue.main.async { [weak host] in
                MainActor.assumeIsolated { host?.detachFromNavigation() }
            }
        }
    }

    // MARK: - Fixed chat chrome ownership [T-fixed-chat-chrome]

    /// Called by the page's bridge the moment its dedicated row is mounted on
    /// `nav.view`. This is the only place that hands the row over while a
    /// Home <-> Chat transition is still in flight.
    func fixedChromeDidMount(_ host: NagramChatFixedChromeHost, in nav: UINavigationController) {
        guard NagramChatFixedChromeSettings.isEnabledNow else { return }
        // The setting can be enabled after this coordinator was created, when
        // the pop recognizer may not have been observable yet.
        installFixedChromeGestureObserver(in: nav)
        host.layoutChrome(in: nav)
        guard let vc = host.chatViewController,
              nav.viewControllers.contains(where: { $0 === vc }) else { return }
        if isFixedChromeTransition, fixedChromeTransitionVC === vc {
            takeFixedChromeOwnership(host, in: nav)
            return
        }
        guard nav.topViewController === vc else { return }
        fixedChromeLastChatVC = vc
        if vc !== nav.viewControllers.first { fixedChromeLastHomeVC = nav.viewControllers.first }
        // Resting chat: the host is the only row. Ensure UIKit has not left a
        // Home capsule visible under it after a completed push.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hideHomeBarButtons(in: nav.navigationBar)
        host.isHidden = false
        if nav.view.subviews.last !== host {
            nav.view.bringSubviewToFront(host)
        }
        CATransaction.commit()
    }

    /// True while this host's row is the surface an in-flight Home<->Chat
    /// transition owns. The bridge will not detach it during that window.
    func isFixedChromeTransitionActive(for host: NagramChatFixedChromeHost) -> Bool {
        guard isFixedChromeTransition else { return false }
        if fixedChromeHost === host { return true }
        return fixedChromeTransitionVC === host.chatViewController
    }

    private func handleFixedChromeTransition(
        on nav: UINavigationController,
        chatVC: UIViewController,
        isPush: Bool,
        coordinator: UIViewControllerTransitionCoordinator
    ) {
        beginFixedChromeTransition(on: nav, chatVC: chatVC, isPush: isPush, coordinator: coordinator)
    }

    /// UIKit's swipe-back does not run through `popViewController`: until it
    /// commits there is no stack hook at all, and when it does commit the hook
    /// arrives with `animated: false`. Ownership is therefore recognised from
    /// the actual transition coordinator — interactive (or becoming so) — with
    /// the registered fixed chat row as the `from` side and the page directly
    /// beneath it as the `to` side. Stack counts are never consulted, so a
    /// container root that is not index 0, or a stack that changed shape early,
    /// still matches.
    @discardableResult
    func adoptInFlightFixedChromeInteractivePop(in nav: UINavigationController) -> Bool {
        guard NagramChatFixedChromeSettings.isEnabledNow else { return false }
        if isFixedChromeTransition {
            // Already owning: nothing to adopt, just make sure the drag's
            // suppression is still asserted (idempotent).
            if fixedChromeIsPopping { refreshFixedChromeSuppression(in: nav) }
            return true
        }
        guard let coordinator = nav.transitionCoordinator,
              coordinator.isInteractive || coordinator.initiallyInteractive,
              let fromVC = coordinator.viewController(forKey: .from),
              let toVC = coordinator.viewController(forKey: .to),
              fromVC !== toVC else {
            return false
        }
        // The chat side: a registered row, or the endpoint remembered at rest
        // (UIKit may have retired the row's registration mid-flight).
        let knownChatVC = fixedChromeLastChatVC
        let host = NagramChatFixedChromeRegistry.host(for: fromVC)
        guard host != nil || (knownChatVC != nil && fromVC === knownChatVC) else { return false }
        // The Home side: the page directly beneath `from` when UIKit still has
        // both in the stack, or the container root when `from` was already
        // removed — never another chat page.
        let toIsHomeSide: Bool
        if let fromIndex = nav.viewControllers.firstIndex(where: { $0 === fromVC }) {
            toIsHomeSide = fromIndex > 0 && nav.viewControllers[fromIndex - 1] === toVC
        } else {
            toIsHomeSide = toVC === nav.viewControllers.first
                && NagramChatFixedChromeRegistry.host(for: toVC) == nil
                && (fixedChromeLastHomeVC == nil || toVC === fixedChromeLastHomeVC)
        }
        guard toIsHomeSide else { return false }
        beginFixedChromeTransition(on: nav, chatVC: fromVC, isPush: false, coordinator: coordinator, host: host)
        return true
    }

    /// One entry point for push, pop, and an in-flight interactive pop.
    /// Repeated calls for the same transition (layout passes, stack hooks,
    /// gesture targets) are no-ops, so a second registration can never hand the
    /// row back early or clear the drag state of a live gesture.
    private func beginFixedChromeTransition(
        on nav: UINavigationController,
        chatVC: UIViewController,
        isPush: Bool,
        coordinator: UIViewControllerTransitionCoordinator,
        host explicitHost: NagramChatFixedChromeHost? = nil
    ) {
        if isFixedChromeTransition,
           fixedChromeTransitionVC === chatVC,
           fixedChromeBoundCoordinator === coordinator {
            refreshFixedChromeSuppression(in: nav)
            return
        }
        // A leftover release morph/touch belongs to the previous flight.
        cancelHomeSettingsTap()
        restoreHomePrincipalCapsuleFromPush()
        stopFixedChromeReleaseMorph()
        // …and so does a leftover plain Home title.
        stopFixedChromeHomeTitleReveal()
        restoreFixedChromePopBar(in: nav, showingHome: false)
        finishHandover()

        activeChatVC = chatVC
        fixedChromeTransitionVC = chatVC
        fixedChromeBoundCoordinator = coordinator
        fixedChromeIsPopping = !isPush
        isPopping = !isPush
        isHoldingHomeBarChrome = true
        isFixedChromeTransition = true
        fixedChromeToken &+= 1
        let token = fixedChromeToken
        fixedChromeFallbackToken = nil

        let isInteractive = coordinator.isInteractive || coordinator.initiallyInteractive
        let host = explicitHost ?? NagramChatFixedChromeRegistry.host(for: chatVC)
        if isPush {
            // With no mounted Chat host yet, Home remains the owner until mount.
            if let host { takeFixedChromeOwnership(host, in: nav) }
        } else {
            fixedChromeHost = host
            host?.layoutChrome(in: nav)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // Do not leave held Home buttons behind on a native fallback.
            restoreHomeBarButtons()
            if let host, host.superview === nav.view, !host.isHidden {
                startFixedChromeHomeTitleReveal(in: nav, coordinator: coordinator)
            }
            if isInteractive, fixedChromeHomeTitleReveal != nil {
                // A drag retains the real, stationary Chat row until a commit.
                holdFixedChromePopBar(in: nav)
                fixedChromeHomeTitleStep()
            } else if !isInteractive {
                // UIKit has accepted the pop; no speculative title animation on tap.
                commitFixedChromePop(in: nav, fromDrag: false)
                if fixedChromeReleaseMorphView != nil,
                   let home = coordinator.viewController(forKey: .to), home === nav.viewControllers.first {
                    homeSettingsTapDestination = home
                }
            }
            refreshFixedChromeSuppression(in: nav)
            CATransaction.commit()
        }

        coordinator.animate(alongsideTransition: nil) { [weak self, weak nav] context in
            MainActor.assumeIsolated {
                guard let self, let nav, self.fixedChromeToken == token,
                      self.isFixedChromeTransition else { return }
                self.fixedChromeIsDragging = false
                self.finishFixedChromeHandover(committed: !context.isCancelled, in: nav, chatVC: chatVC)
            }
        }

        if isInteractive {
            // Release: UIKit's decision on where the pages stop. Recorded for
            // the fallback only; the completion above stays authoritative.
            coordinator.notifyWhenInteractionChanges { [weak self, weak nav] context in
                MainActor.assumeIsolated {
                    guard let self, let nav, self.fixedChromeToken == token,
                          self.isFixedChromeTransition else { return }
                    self.fixedChromeIsDragging = false
                    self.refreshFixedChromeSuppression(in: nav)
                    if !context.isCancelled, self.fixedChromeReleaseMorphView == nil {
                        self.commitFixedChromePop(in: nav, fromDrag: true)
                    }
                    self.armFixedChromeFallback(for: nav, delay: 0.65)
                }
            }
        } else {
            // No drag involved, so a late completion can be resolved by the
            // bounded fallback after the animation's own duration.
            armFixedChromeFallback(for: nav, delay: 1.6)
        }
    }

    /// Re-asserts the single visible surface while a fixed-chat transition owns
    /// the chrome: the row stays frontmost, Home's buttons stay at zero alpha
    /// and, during a pop, Home's item stays invisible. Idempotent, one
    /// transaction, and it never changes the row's own hit behaviour.
    private func refreshFixedChromeSuppression(in nav: UINavigationController) {
        guard isFixedChromeTransition else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let host = fixedChromeHost ?? NagramChatFixedChromeRegistry.host(for: fixedChromeTransitionVC) {
            host.layoutChrome(in: nav)
            host.isHidden = fixedChromeReleaseMorphView != nil
                || (fixedChromeIsPopping && fixedChromePopBarOriginalAlpha == nil)
            let front: UIView = fixedChromeReleaseMorphView.map { $0 as UIView } ?? host
            if !front.isHidden, front.superview === nav.view, nav.view.subviews.last !== front {
                nav.view.bringSubviewToFront(front)
            }
        }
        if fixedChromeIsPopping {
            if fixedChromePopBarOriginalAlpha != nil { holdFixedChromePopBar(in: nav) }
        } else {
            hideHomeBarButtons(in: nav.navigationBar)
        }
        CATransaction.commit()
    }

    /// UIKit's completion is the only authority. This runs once, and only if a
    /// matching completion never arrived: it waits out any live gesture and any
    /// still-running transition, and a fallback belonging to an older token or
    /// an older gesture session is discarded instead of restoring surfaces
    /// under a newer drag.
    private func armFixedChromeFallback(for nav: UINavigationController, delay: Double) {
        guard isFixedChromeTransition else { return }
        guard !fixedChromeIsDragging, nav.transitionCoordinator == nil else { return }
        let token = fixedChromeToken
        guard fixedChromeFallbackToken == nil else { return }
        fixedChromeFallbackToken = token
        let session = fixedChromeGestureSession
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak nav] in
            MainActor.assumeIsolated {
                guard let self, let nav, self.fixedChromeToken == token,
                      self.isFixedChromeTransition else { return }
                self.fixedChromeFallbackToken = nil
                // A newer gesture (or a resumed settle) owns the surfaces: an
                // owner from the previous gesture must not restore anything.
                guard self.fixedChromeGestureSession == session,
                      !self.fixedChromeIsDragging,
                      nav.transitionCoordinator == nil,
                      let chatVC = self.fixedChromeTransitionVC else { return }
                self.finishFixedChromeHandover(committed: nav.topViewController !== chatVC, in: nav, chatVC: chatVC)
            }
        }
    }

    /// Passive gesture feed: begin takes ownership before the transition's own
    /// coordinator may be readable, and only a release re-arms the fallback.
    func fixedChromePopGesture(changed state: UIGestureRecognizer.State, in nav: UINavigationController?) {
        guard NagramChatFixedChromeSettings.isEnabledNow else { return }
        switch state {
        case .began:
            fixedChromeGestureSession &+= 1
            fixedChromeIsDragging = true
            fixedChromeFallbackToken = nil
            // UIKit may not publish its coordinator this early; `.changed`
            // retries, and `syncDuringTransition` adopts on the first layout.
            if let nav {
                _ = adoptInFlightFixedChromeInteractivePop(in: nav)
            }
        case .changed:
            guard fixedChromeIsDragging, let nav else { break }
            if !isFixedChromeTransition {
                _ = adoptInFlightFixedChromeInteractivePop(in: nav)
            }
            if isFixedChromeTransition {
                refreshFixedChromeSuppression(in: nav)
            }
        case .ended, .cancelled, .failed:
            fixedChromeIsDragging = false
            if let nav, isFixedChromeTransition {
                armFixedChromeFallback(for: nav, delay: 0.65)
            }
        default:
            break
        }
    }

    /// One transaction: Home's bar chrome leaves, the fixed Chat row arrives.
    private func takeFixedChromeOwnership(_ host: NagramChatFixedChromeHost, in nav: UINavigationController) {
        fixedChromeHost = host
        refreshFixedChromeSuppression(in: nav)
        animateFixedChromePushArrivalIfNeeded(host, in: nav)
    }

    /// Gives Home -> Chat push transitions (including tapping/holding the Home
    /// Recent/Pinned capsule) a soft 120Hz presentation-layer bloom on the newly
    /// mounted chat top row while gently fading out Home's centered capsule so
    /// the two centered pills never hard-cut or collide mid-flight.
    private func animateFixedChromePushArrivalIfNeeded(_ host: NagramChatFixedChromeHost, in nav: UINavigationController) {
        guard isFixedChromeTransition,
              !fixedChromeIsPopping,
              cachedHomeHasPrincipalCapsule,
              fixedChromePushAnimatedToken != fixedChromeToken else { return }
        fixedChromePushAnimatedToken = fixedChromeToken
        fadeOutHomePrincipalCapsuleForPush(in: nav.navigationBar)
        guard !UIAccessibility.isReduceMotionEnabled else { return }

        let layer = host.layer
        layer.removeAnimation(forKey: "nagramFixedPushOpacity")
        layer.removeAnimation(forKey: "nagramFixedPushTransform")

        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 0.0
        opacity.toValue = 1.0
        opacity.duration = 0.28
        opacity.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        opacity.fillMode = .backwards
        layer.add(opacity, forKey: "nagramFixedPushOpacity")

        var fromTransform = CATransform3DIdentity
        fromTransform = CATransform3DTranslate(fromTransform, 0, 2.5, 0)
        fromTransform = CATransform3DScale(fromTransform, 0.96, 0.96, 1.0)
        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: fromTransform)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.mass = 1.0
        spring.stiffness = 260.0
        spring.damping = 32.0
        spring.duration = spring.settlingDuration
        spring.fillMode = .backwards
        spring.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        layer.add(spring, forKey: "nagramFixedPushTransform")
    }

    private func fadeOutHomePrincipalCapsuleForPush(in bar: UINavigationBar) {
        restoreHomePrincipalCapsuleFromPush()
        guard let capsuleView = findHomePrincipalCapsuleHost(in: bar) else { return }
        heldHomePrincipalCapsuleForPush = WeakAlphaBox(capsuleView, originalAlpha: capsuleView.alpha)
        if UIAccessibility.isReduceMotionEnabled {
            capsuleView.alpha = 0.0
            return
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = capsuleView.layer.presentation()?.opacity ?? Float(capsuleView.alpha)
        fade.toValue = 0.0
        fade.duration = 0.20
        fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        capsuleView.layer.add(fade, forKey: "nagramHomeCapsulePushFade")
        capsuleView.alpha = 0.0
    }

    private func restoreHomePrincipalCapsuleFromPush() {
        guard let box = heldHomePrincipalCapsuleForPush else { return }
        heldHomePrincipalCapsuleForPush = nil
        guard let view = box.view else { return }
        view.layer.removeAnimation(forKey: "nagramHomeCapsulePushFade")
        view.alpha = box.originalAlpha
    }

    private func findHomePrincipalCapsuleHost(in bar: UINavigationBar) -> UIView? {
        let maxHostWidth = bar.bounds.width > 1.0 ? bar.bounds.width * 0.88 : CGFloat.greatestFiniteMagnitude
        var queue: [UIView] = bar.subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if let glass = current as? NagramGlassUIView, isHomeNavPrincipalCapsule(glass, in: bar) {
                // Walk up to the `.principal` item container (`_UIHostingView` /
                // `_UITAMICAdaptorView`) beneath `_UINavigationBarContentView`
                // so snapshotting and push fade cover the full capsule (glass,
                // stripe, avatar, text, icon) without touching edge buttons.
                var host: UIView = glass
                var cursor = glass.superview
                var depth = 0
                while let parent = cursor, parent !== bar, depth < 8 {
                    let className = NSStringFromClass(type(of: parent))
                    if className.contains("NavigationBarContentView") || className.contains("ButtonBarStackView") {
                        break
                    }
                    if parent.bounds.width <= maxHostWidth {
                        host = parent
                    }
                    cursor = parent.superview
                    depth += 1
                }
                return host
            }
            queue.append(contentsOf: current.subviews)
        }
        return nil
    }

    /// UIKit completion is the ownership boundary for both commit and cancel.
    /// One transaction: either the fixed Chat row goes and Home's chrome comes
    /// back, or the Chat row stays and Home's chrome stays suppressed. The two
    /// are never visible together.
    private func finishFixedChromeHandover(
        committed: Bool,
        in nav: UINavigationController,
        chatVC: UIViewController
    ) {
        guard isFixedChromeTransition else { return }
        isFixedChromeTransition = false
        fixedChromeToken &+= 1
        let wasPopping = fixedChromeIsPopping
        let leavesChat = !NagramChatFixedChromeDecision.chatRowRemainsVisible(
            isPush: !wasPopping,
            committed: committed
        )
        let hosted = fixedChromeHost ?? NagramChatFixedChromeRegistry.host(for: chatVC)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Clear transient visuals and return hit testing to the real bar in
        // the *same* frame. UIKit has settled; no fading host may outlive it.
        stopFixedChromeHomeTitleReveal()
        stopFixedChromeReleaseMorph()
        restoreFixedChromePopBar(in: nav, showingHome: leavesChat)
        restoreHomePrincipalCapsuleFromPush()
        if leavesChat {
            restoreHomeBarButtons()
        } else {
            hideHomeBarButtons(in: nav.navigationBar)
        }
        hosted?.isHidden = leavesChat
        CATransaction.commit()

        fixedChromeHost = nil
        fixedChromeBoundCoordinator = nil
        fixedChromeFallbackToken = nil
        fixedChromeIsDragging = false
        activeChatVC = nil
        fixedChromeIsPopping = false
        isPopping = false
        isHoldingHomeBarChrome = false
        keepHomeNavBarSuppressed = false
        fixedChromeTransitionVC = nil
        finishHomeSettingsTap(in: nav, committed: leavesChat)

        if leavesChat, let hosted {
            // Never remove hosted SwiftUI content inside the transition
            // callback; the bridge's own retire path also waits a turn.
            DispatchQueue.main.async { [weak hosted] in
                MainActor.assumeIsolated {
                    guard let hosted else { return }
                    if let vc = hosted.chatViewController,
                       let nav = vc.navigationController,
                       nav.viewControllers.contains(where: { $0 === vc }) {
                        return
                    }
                    NagramChatFixedChromeRegistry.unregister(hosted, for: hosted.chatViewController ?? chatVC)
                    hosted.detachFromNavigation()
                }
            }
        }
    }

    // MARK: - First Home Settings tap during the last part of a button pop

    private func currentHomeSettingsEndpoint(in nav: UINavigationController) -> UIViewController? {
        guard let home = homeSettingsTapDestination,
              nav.viewControllers.count == 1, nav.topViewController === home,
              nav.presentedViewController == nil,
              let window = nav.viewIfLoaded?.window, window.isKeyWindow,
              window.windowScene?.activationState == .foregroundActive,
              openHomeSettings != nil else { return nil }
        return home
    }

    private func installHomeSettingsTapTarget(in nav: UINavigationController) {
        guard homeSettingsTapTarget == nil, currentHomeSettingsEndpoint(in: nav) != nil,
              let gear = cachedHomeSlots.first(where: { $0.identifier == "home.nav.settings" }),
              let window = nav.view.window else { return }
        let slot = LiquidGlassNavBarMetrics.navSlotDiameter
        let isRTL = nav.view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let slotRect = CGRect(
            x: isRTL ? (gear.frameInNav.maxX - slot) : gear.frameInNav.minX,
            y: gear.frameInNav.midY - slot * 0.5,
            width: slot,
            height: slot
        )
        let frame = nav.view.convert(slotRect, to: window)
        guard !frame.isEmpty, window.bounds.contains(frame) else { return }
        let target = NagramHomeSettingsTapTarget(frame: frame)
        target.shouldReceiveTouch = { [weak self, weak nav, weak target] point, event in
            guard let self, let nav, let target, self.homeSettingsTapTarget === target,
                  self.currentHomeSettingsEndpoint(in: nav) != nil else { return false }
            // At rest prefer UIKit's normal button. Probe the nav view, not
            // the window (the latter would recurse back through this target).
            if self.homeSettingsTapIntent.landed,
               let hit = nav.view.hitTest(target.convert(point, to: nav.view), with: event),
               hit.isDescendant(of: nav.navigationBar) {
                var view: UIView? = hit
                while let current = view, current !== nav.navigationBar {
                    if let button = current as? NagramNavBarIconCapsuleButton.CapsuleButton,
                       button.accessibilityIdentifier == "home.nav.settings", button.isEnabled {
                        return false
                    }
                    view = current.superview
                }
            }
            return true
        }
        target.onTap = { [weak self, weak nav, weak target] in
            guard let self, let nav, let target, self.homeSettingsTapTarget === target else { return }
            guard self.currentHomeSettingsEndpoint(in: nav) != nil else { self.cancelHomeSettingsTap(); return }
            target.acceptsNewTouches = false
            if self.homeSettingsTapIntent.touchUpInside() {
                self.deliverHomeSettingsTap(in: nav)
            }
        }
        target.onAbandon = { [weak self, weak target] in
            guard let self, let target, self.homeSettingsTapTarget === target,
                  self.homeSettingsTapIntent.landed, !target.acceptsNewTouches else { return }
            self.cancelHomeSettingsTap()
        }
        homeSettingsTapTarget = target
        window.addSubview(target)
    }

    private func finishHomeSettingsTap(in nav: UINavigationController, committed: Bool) {
        guard committed, currentHomeSettingsEndpoint(in: nav) != nil else { cancelHomeSettingsTap(); return }
        // The final display-link sample can be skipped on a very short pop.
        installHomeSettingsTapTarget(in: nav)
        if homeSettingsTapIntent.finish(committed: true) {
            deliverHomeSettingsTap(in: nav)
            return
        }
        // A bounded landing grace period handles UIKit rebuilding its toolbar.
        // Native gear hits always win; only a touch already tracking may finish
        // beyond this period. No delayed/synthetic tap is generated here.
        let token = homeSettingsTapToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.homeSettingsTapToken == token else { return }
            self.homeSettingsTapTarget?.acceptsNewTouches = false
            if self.homeSettingsTapTarget?.isTracking != true { self.cancelHomeSettingsTap() }
        }
    }

    private func deliverHomeSettingsTap(in nav: UINavigationController) {
        homeSettingsTapTarget?.removeFromSuperview()
        homeSettingsTapTarget = nil
        let token = homeSettingsTapToken
        // Present on the next main turn, not inside the UIKit stack callback.
        DispatchQueue.main.async { [weak self, weak nav] in
            guard let self, let nav, self.homeSettingsTapToken == token,
                  !self.isFixedChromeTransition, self.currentHomeSettingsEndpoint(in: nav) != nil else { return }
            let open = self.openHomeSettings
            self.cancelHomeSettingsTap()
            open?()
        }
    }

    private func cancelHomeSettingsTap() {
        homeSettingsTapToken &+= 1
        homeSettingsTapTarget?.removeFromSuperview()
        homeSettingsTapTarget = nil
        homeSettingsTapDestination = nil
        homeSettingsTapIntent = NagramHomeSettingsTapIntent()
    }

    // MARK: - Release morph (Chat -> Home, confirmed commit only)

    /// Both accepted pop styles use this same renderer. Only the drag's
    /// remaining distance differs; a cancelled gesture never calls this.
    func fixedChromeContentSpringWillCommit(in nav: UINavigationController) {
        // Leave the original UIKit handoff in charge if a complete fixed row
        // cannot be captured. Only custom content gestures send this cue.
        guard fixedChromeReleaseMorphView == nil, fixedChromeHomeTitleReveal != nil,
              fixedChromeHomeTitleChatView != nil, startFixedChromeReleaseMorph(in: nav) else { return }
        commitFixedChromePop(in: nav, fromDrag: true)
    }

    private func commitFixedChromePop(in nav: UINavigationController, fromDrag: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {
            refreshFixedChromeSuppression(in: nav)
            CATransaction.commit()
        }
        guard let reveal = fixedChromeHomeTitleReveal,
              let chatView = fixedChromeHomeTitleChatView,
              startFixedChromeReleaseMorph(in: nav) else {
            stopFixedChromeHomeTitleReveal()
            restoreFixedChromePopBar(in: nav, showingHome: true)
            return
        }
        let navView = nav.view!
        let width = fromDrag
            ? visibleFixedChromeChatWidth(presentationRect(of: chatView, in: navView), in: navView.bounds)
            : navView.bounds.width
        fixedChromeReleaseChatWidth = width
        // Initialize before the display link samples the settling page. From
        // now on the title is only faded, never moved with Home's pane.
        reveal.alpha = 0
        reveal.apply(clip: navView.bounds, titleRect: reveal.restingTitleRect)
        holdFixedChromePopBar(in: nav)
    }

    /// Build all visible slots before taking ownership away from UIKit/Chat.
    private func startFixedChromeReleaseMorph(in nav: UINavigationController) -> Bool {
        guard NagramChatFixedChromeSettings.isEnabledNow,
              isFixedChromeTransition, fixedChromeIsPopping,
              !UIAccessibility.isReduceMotionEnabled else { return false }
        if fixedChromeReleaseMorphView != nil { return true }
        guard let host = fixedChromeHost ?? NagramChatFixedChromeRegistry.host(for: fixedChromeTransitionVC),
              host.superview === nav.view, !host.isHidden,
              host.bounds.width > 100.0, host.frame.width > 100.0 else { return false }
        let homeSide = buildHomeSide(in: nav, includePrincipalCapsule: true)
        guard !cachedHomeSlots.isEmpty,
              homeSide.slots[.leading] != nil, homeSide.slots[.trailing(0)] != nil,
              abs(homeSide.rowFrame.width - nav.view.bounds.width) < 2.0,
              let chatSide = buildFixedChatSide(from: host, in: nav) else { return false }

        let morph = NagramSettingsPlatterTransitionView(frame: nav.view.bounds)
        morph.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let hasHomeCenter = homeSide.slots[.center] != nil
        fixedChromeReleaseMorphHasHomeCenter = hasHomeCenter
        // Chat is the outgoing bar, Home the arriving one: the renderer's top
        // side is the from-bar and its bottom side the to-bar
        // (`beginTransition(isInteractive:toTop:)` reads `toTop ? .bottom : .top`),
        // so bottom = Home, top = Chat, toTop = false. Never the reverse.
        morph.setSides(bottom: homeSide, top: chatSide)
        if !hasHomeCenter {
            morph.isolateOutgoingCenter()
        }
        nav.view.addSubview(morph)
        fixedChromeReleaseMorphView = morph
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Exactly one surface from this frame on: the row leaves while its own
        // frames start morphing, so no frame shows both and none is blank.
        host.isHidden = true
        CATransaction.commit()
        // Hold while the finger lifted, then release into Home, exactly as the
        // framework's interactive path does.
        morph.beginTransition(isInteractive: true, toTop: false)
        morph.endInteraction(towardTop: false)
        return true
    }

    /// Retires the release morph. Ownership and visibility are cleared
    /// synchronously (so the completion transaction can hand the surfaces over
    /// in one frame), but the teardown itself — `stopAndClear` plus removal of
    /// the view that carries the transient `UIHostingController` title — is
    /// deferred to the next main-queue turn and the title host is retained
    /// until then. Removing hosting-controller content from inside a UIKit
    /// transition callback is the crash/dangling-view path this project already
    /// guards elsewhere (d45 family); the extra turn costs one runloop and
    /// happens after the boundary, never during a gesture.
    private func stopFixedChromeReleaseMorph() {
        fixedChromeReleaseMorphHasHomeCenter = false
        guard let morph = fixedChromeReleaseMorphView else { return }
        fixedChromeReleaseMorphView = nil
        morph.isUserInteractionEnabled = false
        morph.isHidden = true
        scheduleFixedChromeReleaseMorphDisposal(morph, titleHosting: fixedChromeReleaseMorphTitleHosting)
        fixedChromeReleaseMorphTitleHosting = nil
    }

    /// The deferred half of `stopFixedChromeReleaseMorph`. Retains the hosting
    /// controller through the removal and drops the view only when nothing can
    /// be drawing it any more.
    private func scheduleFixedChromeReleaseMorphDisposal(
        _ morph: NagramSettingsPlatterTransitionView?,
        titleHosting: UIHostingController<AnyView>?
    ) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                withExtendedLifetime(titleHosting) {
                    guard let morph else { return }
                    morph.stopAndClear()
                    morph.removeFromSuperview()
                }
            }
        }
    }

    // MARK: - Home plain title reveal (Chat -> Home)

    /// During a drag, clip the plain title to Home's revealed pane; after a
    /// committed pop the same view fades at the native title's resting rect.
    /// The reveal never takes touches and UIKit completion retires it.
    private func startFixedChromeHomeTitleReveal(
        in nav: UINavigationController,
        coordinator: UIViewControllerTransitionCoordinator
    ) {
        guard NagramChatFixedChromeSettings.isEnabledNow,
              isFixedChromeTransition,
              fixedChromeIsPopping,
              fixedChromeHomeTitleLink == nil else { return }
        // Reduce Motion: the pages cross-fade, so "revealed Home" has no sliding
        // pane to clip against. Keeping the native hand-over is the safe read.
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        guard let navView = nav.viewIfLoaded, navView.window != nil,
              let homeVC = coordinator.viewController(forKey: .to),
              let chatVC = coordinator.viewController(forKey: .from),
              homeVC !== chatVC,
              NagramChatFixedChromeRegistry.host(for: homeVC) == nil,
              let homeView = homeVC.viewIfLoaded,
              let chatView = chatVC.viewIfLoaded else { return }

        let reveal: NagramHomePlainTitleRevealView
        if cachedHomeHasPrincipalCapsule {
            guard let capsule = cachedHomePrincipalCapsule else { return }
            let clamped = clampedHomePlainTitleRect(capsule.frameInNav, in: navView)
            guard clamped.width >= 12.0, clamped.height >= 12.0 else { return }
            reveal = NagramHomePlainTitleRevealView(capsuleImage: capsule.fullImage, rectInNav: clamped)
        } else {
            guard let snapshot = resolvedHomePlainTitleSnapshot(in: nav, navView: navView) else { return }
            reveal = NagramHomePlainTitleRevealView(snapshot: snapshot)
        }
        reveal.frame = navView.bounds
        reveal.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if nav.navigationBar.superview === navView {
            navView.insertSubview(reveal, belowSubview: nav.navigationBar)
        } else {
            navView.addSubview(reveal)
        }
        fixedChromeHomeTitleReveal = reveal
        fixedChromeHomeTitleHomeView = homeView
        fixedChromeHomeTitleChatView = chatView

        let target = FixedChromeHomeTitleLinkTarget()
        target.coordinator = self
        let link = CADisplayLink(target: target, selector: #selector(FixedChromeHomeTitleLinkTarget.step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        // `.common` includes UITrackingRunLoopMode: the link has to tick while
        // the finger is down.
        link.add(to: .main, forMode: .common)
        fixedChromeHomeTitleLink = link
        fixedChromeHomeTitleLinkTarget = target

    }

    private func visibleFixedChromeChatWidth(_ chat: CGRect, in container: CGRect) -> CGFloat {
        max(0, min(chat.maxX, container.maxX) - max(chat.minX, container.minX))
    }

    /// One tick, one set of presentation frames for both title surfaces.
    private func fixedChromeHomeTitleStep() {
        guard isFixedChromeTransition,
              fixedChromeIsPopping,
              let nav = nav,
              let navView = nav.viewIfLoaded,
              let homeView = fixedChromeHomeTitleHomeView,
              let chatView = fixedChromeHomeTitleChatView else { return }
        guard navView.window != nil else {
            cancelHomeSettingsTap()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            stopFixedChromeHomeTitleReveal()
            stopFixedChromeReleaseMorph()
            restoreFixedChromePopBar(in: nav, showingHome: false)
            refreshFixedChromeSuppression(in: nav)
            CATransaction.commit()
            return
        }
        // If UIKit no longer publishes the coordinator before completion,
        // keep the last drag frame or finish sampling the committed settle.
        guard fixedChromeIsDragging || nav.transitionCoordinator != nil || fixedChromeReleaseChatWidth != nil else { return }
        applyFixedChromeTitleFrame(in: nav, navView: navView, homeView: homeView, chatView: chatView)
    }

    private func applyFixedChromeTitleFrame(in nav: UINavigationController, navView: UIView, homeView: UIView, chatView: UIView) {
        guard let reveal = fixedChromeHomeTitleReveal else { return }
        let chat = presentationRect(of: chatView, in: navView)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if fixedChromePopBarOriginalAlpha != nil { holdFixedChromePopBar(in: nav) }
        if let releaseWidth = fixedChromeReleaseChatWidth, let morph = fixedChromeReleaseMorphView {
            let visibleWidth = visibleFixedChromeChatWidth(chat, in: navView.bounds)
            let least = min(fixedChromeLeastVisibleChatWidth ?? releaseWidth, visibleWidth)
            fixedChromeLeastVisibleChatWidth = least
            let handoff = NagramHomePlainTitleRevealGeometry.titleHandoff(
                visibleChatWidth: least, releaseChatWidth: releaseWidth
            )
            if !fixedChromeReleaseMorphHasHomeCenter {
                morph.setOutgoingCenterOpacity(handoff.chat)
            }
            if fixedChromeReleaseMorphHasHomeCenter || reveal.isPrincipalCapsule {
                // Glass is drawn by the morph alone. If it lacks a Home
                // center, UIKit shows the real Home capsule at completion.
                reveal.alpha = 0
            } else {
                reveal.alpha = handoff.home
            }
            // Only once incoming Home chrome has started to appear; while the
            // glyph is still Back this hit target must not exist.
            if handoff.home > 0 { installHomeSettingsTapTarget(in: nav) }
            return
        }
        // The fixed Chat row does not move with the pane. A clipped Home
        // capsule can pass underneath Back (or More in RTL) even outside
        // the protected title band. Reserve glass for the confirmed morph.
        guard !reveal.isPrincipalCapsule else { return }
        let home = presentationRect(of: homeView, in: navView)
        var clip = NagramHomePlainTitleRevealGeometry.revealedRect(home: home, chat: chat, container: navView.bounds)
        let host = fixedChromeHost ?? NagramChatFixedChromeRegistry.host(for: fixedChromeTransitionVC)
        if let host {
            let center = host.convert(host.titleExitBand, to: navView)
            let towardRight = chat.minX >= max(home.minX, navView.bounds.minX)
            clip = NagramHomePlainTitleRevealGeometry.clipTitle(clip, avoiding: center, reveal: 0, towardRight: towardRight)
        }
        let title = NagramHomePlainTitleRevealGeometry.titleRect(restingTitle: reveal.restingTitleRect, home: home)
        reveal.apply(clip: clip, titleRect: title)
    }

    /// On-screen rect of a page in the container's coordinates. Presentation
    /// geometry is what a drag has on screen right now; at a release UIKit
    /// animates model values to the end, so the model frame would jump while
    /// the pages are still settling.
    private func presentationRect(of view: UIView, in container: UIView) -> CGRect {
        if let presentation = view.layer.presentation() {
            return presentation.convert(presentation.bounds, to: container.layer)
        }
        return view.convert(view.bounds, to: container)
    }

    /// Retires the reveal. Visibility and ownership change synchronously (so
    /// the completion transaction hands over to the native bar in one frame);
    /// only the detach of a plain, content-free `UIView` waits one main-queue
    /// turn, so a completion callback never removes a view UIKit is still
    /// drawing. No hosting controller, no SwiftUI content, no recognizer.
    private func stopFixedChromeHomeTitleReveal() {
        fixedChromeReleaseChatWidth = nil
        fixedChromeLeastVisibleChatWidth = nil
        fixedChromeHomeTitleLink?.invalidate()
        fixedChromeHomeTitleLink = nil
        fixedChromeHomeTitleLinkTarget?.coordinator = nil
        fixedChromeHomeTitleLinkTarget = nil
        fixedChromeHomeTitleHomeView = nil
        fixedChromeHomeTitleChatView = nil
        guard let reveal = fixedChromeHomeTitleReveal else { return }
        fixedChromeHomeTitleReveal = nil
        reveal.isHidden = true
        DispatchQueue.main.async { [weak reveal] in
            MainActor.assumeIsolated { reveal?.removeFromSuperview() }
        }
    }

    /// The title to draw: Home's own string and the rect its native bar uses,
    /// both captured at rest. Falls back to the container's own geometry when
    /// the app cold-launched straight into a chat and Home was never on top.
    private func resolvedHomePlainTitleSnapshot(
        in nav: UINavigationController,
        navView: UIView
    ) -> NagramHomePlainTitleSnapshot? {
        let liveText = homePlainTitleText(homeViewController: nav.viewControllers.first, preferBarItem: false)
        if let cached = cachedHomePlainTitle, liveText.isEmpty || cached.text == liveText {
            let clamped = clampedHomePlainTitleRect(cached.rectInNav, in: navView)
            if clamped.width >= 8.0, clamped.height >= 8.0 {
                return NagramHomePlainTitleSnapshot(text: cached.text, rectInNav: clamped)
            }
        }
        // Harmless when a chat page is on top (it returns early), and the only
        // chance to read a native rect when Home never rested on top.
        captureHomePlainTitle(in: nav)
        if let cached = cachedHomePlainTitle, liveText.isEmpty || cached.text == liveText {
            let clamped = clampedHomePlainTitleRect(cached.rectInNav, in: navView)
            if clamped.width >= 8.0, clamped.height >= 8.0 {
                return NagramHomePlainTitleSnapshot(text: cached.text, rectInNav: clamped)
            }
        }
        guard !liveText.isEmpty else { return nil }
        let rect = centredHomePlainTitleRect(text: liveText, in: nav, navView: navView)
        guard rect.width >= 8.0 else { return nil }
        let snapshot = NagramHomePlainTitleSnapshot(text: liveText, rectInNav: rect)
        cachedHomePlainTitle = snapshot
        return snapshot
    }

    /// Captures Home's plain title while Home itself is at rest on top. A Chat
    /// page's item title must never be captured as Home's, so this returns
    /// early whenever any other page is on top.
    private func captureHomePlainTitle(in nav: UINavigationController) {
        guard NagramChatFixedChromeSettings.isEnabledNow,
              let navView = nav.viewIfLoaded,
              let top = nav.topViewController,
              top === nav.viewControllers.first,
              NagramChatFixedChromeRegistry.host(for: top) == nil else { return }
        let text = homePlainTitleText(homeViewController: top, preferBarItem: true)
        guard !text.isEmpty else { return }
        let bar = nav.navigationBar
        let barWidth = bar.bounds.width > 1.0 ? bar.bounds.width : navView.bounds.width
        guard barWidth > 1.0 else { return }
        // The bar's own title view, read from its item — not a scan of the view
        // tree. SwiftUI principal items may not publish one; the centred
        // measurement below is then the native inline rect.
        if let titleView = bar.topItem?.titleView,
           !titleView.isHidden,
           titleView.window != nil,
           titleView.bounds.width > 8.0,
           titleView.bounds.height > 8.0 {
            let frameInBar = titleView.convert(titleView.bounds, to: bar)
            let inNav = frameInBar.offsetBy(dx: bar.frame.minX, dy: bar.frame.minY)
            if inNav.width <= barWidth,
               inNav.height <= NagramHomePlainTitleMetrics.contentBandHeight + 8.0,
               inNav.midY >= restingSafeTop(in: nav) - 1.0 {
                cachedHomePlainTitle = NagramHomePlainTitleSnapshot(text: text, rectInNav: inNav)
                return
            }
        }
        let rect = centredHomePlainTitleRect(text: text, in: nav, navView: navView)
        guard rect.width >= 8.0 else { return }
        cachedHomePlainTitle = NagramHomePlainTitleSnapshot(text: text, rectInNav: rect)
    }

    /// Home's title string. The native item's own title wins (a plain
    /// `navigationItem.title`, or the bar item's title / its title view's
    /// accessibility label); otherwise the app's display name, which is what
    /// Home's `.principal` label shows by default ("Minis"). Deliberately no
    /// dependency on the session/agent modules: this chrome layer is compiled
    /// by the standalone UIKit regression fixture, which does not include them.
    private func homePlainTitleText(homeViewController vc: UIViewController?, preferBarItem: Bool) -> String {
        if let title = vc?.navigationItem.title, !title.isEmpty { return title }
        if preferBarItem, let nav = nav, nav.topViewController === nav.viewControllers.first {
            if let title = nav.navigationBar.topItem?.title, !title.isEmpty {
                return title
            }
            if let label = nav.navigationBar.topItem?.titleView?.accessibilityLabel, !label.isEmpty {
                return label
            }
        }
        if let bridged = NagramOpticsThemeBridge.homePlainTitleProvider(), !bridged.isEmpty {
            return bridged
        }
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            if let name = Bundle.main.object(forInfoDictionaryKey: key) as? String, !name.isEmpty {
                return name
            }
        }
        return "Minis"
    }

    /// The inline rect the native bar would use when no title view is
    /// published: the bar's own content band, centred, measured with the font
    /// Home's principal label renders in. Read-only geometry, no view scan.
    private func centredHomePlainTitleRect(
        text: String,
        in nav: UINavigationController,
        navView: UIView
    ) -> CGRect {
        let bar = nav.navigationBar
        let barWidth = bar.bounds.width > 1.0 ? bar.bounds.width : navView.bounds.width
        guard barWidth > 1.0 else { return .zero }
        let font = NagramHomePlainTitleMetrics.font
        let measured = (text as NSString).size(withAttributes: [.font: font])
        let maxWidth = max(40.0, barWidth * NagramHomePlainTitleMetrics.maximumWidthRatio)
        let titleWidth = min(maxWidth, max(8.0, ceil(measured.width) + 1.0))
        let titleHeight = min(
            NagramHomePlainTitleMetrics.contentBandHeight,
            max(24.0, ceil(font.lineHeight) + 8.0)
        )
        // A bar taller than the inline band carries the status area on top, so
        // the band starts at the difference; with no visible bar the
        // container's own safe top is the band.
        let barHeight = bar.bounds.height
        let bandTop: CGFloat
        if !nav.isNavigationBarHidden,
           bar.window != nil,
           !bar.isHidden,
           barHeight > NagramHomePlainTitleMetrics.contentBandHeight + 1.0 {
            bandTop = bar.frame.minY + (barHeight - NagramHomePlainTitleMetrics.contentBandHeight)
        } else {
            bandTop = restingSafeTop(in: nav)
        }
        let midY = bandTop + NagramHomePlainTitleMetrics.contentBandHeight * 0.5
        let midX = bar.frame.minX + barWidth * 0.5
        return CGRect(
            x: round(midX - titleWidth * 0.5),
            y: round(midY - titleHeight * 0.5),
            width: titleWidth,
            height: titleHeight
        )
    }

    /// Keeps a captured rect inside the current container (rotation between the
    /// capture and the pop must not put the title off screen).
    private func clampedHomePlainTitleRect(_ rect: CGRect, in navView: UIView) -> CGRect {
        let bounds = navView.bounds
        var result = rect
        result.size.width = min(max(1.0, rect.width), max(1.0, bounds.width))
        result.size.height = min(max(1.0, rect.height), max(1.0, bounds.height))
        result.origin.x = min(max(0.0, result.origin.x), max(0.0, bounds.width - result.width))
        result.origin.y = min(max(0.0, result.origin.y), max(0.0, bounds.height - result.height))
        return result
    }

    /// The fixed row's capsule band as renderer slots. Geometry comes from the
    /// row's own metrics and the host's own frame — never from a scan of the
    /// page or of the navigation hierarchy. Content is rendered, not
    /// snapshotted whole: the back chevron and the ellipsis use the existing
    /// glyph helpers, and the title pill carries the page's real title content
    /// with its glass suppressed by the bridge.
    private func buildFixedChatSide(
        from host: NagramChatFixedChromeHost,
        in nav: UINavigationController
    ) -> NagramSettingsPlatterTransitionView.Side? {
        let diameter = NagramChatFixedChromeMetrics.capsuleDiameter
        let padding = NagramChatFixedChromeMetrics.horizontalPadding
        let width = host.bounds.width
        guard width > 100.0, host.bounds.height >= diameter else { return nil }
        guard let titleBuilder = host.titleContentBuilder else { return nil }

        let isRTL = nav.view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let useWallpaperTint = NagramOpticsThemeBridge.hasActiveWallpaper()
        let y = host.frame.minY + NagramChatFixedChromeMetrics.verticalPadding
        var slots: [NagramSettingsPlatterTransitionView.Role: NagramSettingsPlatterTransitionView.SideSlot] = [:]

        let leadingFrame = CGRect(
            x: isRTL ? width - padding - diameter : padding,
            y: y,
            width: diameter,
            height: diameter
        )
        slots[.leading] = NagramSettingsPlatterTransitionView.SideSlot(
            role: .leading,
            frame: leadingFrame,
            contentView: NagramSettingsBackCapsuleButton.makeBackChevronContentView(size: leadingFrame.size),
            tintColor: nil,
            pressScale: 1.0,
            pressGlow: 0.0,
            signature: "fixed.chat.back",
            usesWallpaperTint: useWallpaperTint,
            suppressesShadowInLightMode: false
        )

        if host.displaysTrailing {
            let trailingFrame = CGRect(
                x: isRTL ? padding : width - padding - diameter,
                y: y,
                width: diameter,
                height: diameter
            )
            slots[.trailing(0)] = NagramSettingsPlatterTransitionView.SideSlot(
                role: .trailing(0),
                frame: trailingFrame,
                contentView: makeSymbolContentView(
                    systemName: "ellipsis",
                    pointSize: 14,
                    weight: .medium,
                    size: trailingFrame.size
                ),
                tintColor: nil,
                pressScale: 1.0,
                pressGlow: 0.0,
                signature: "fixed.chat.more",
                usesWallpaperTint: useWallpaperTint,
                suppressesShadowInLightMode: false
            )
        }

        // The outgoing title pill: the page's own title subtree, measured with
        // the public `UIHostingController.sizeThatFits(in:)` (the only
        // supported way to ask SwiftUI for its ideal size). The fixed row
        // publishes no per-pill anchor, so this size is APPROXIMATE: it is the
        // content's ideal size, not a read-back of the row's laid-out pill. It
        // is therefore only used inside the row's real middle band, and a
        // proposal that comes back fully filled means the content expands to
        // whatever it is given — the real pill shape is then unknown, so no
        // morph runs and the plain hand-over stays (never a guessed shape).
        guard #available(iOS 16.0, *) else { return nil }
        let hosting = UIHostingController(rootView: titleBuilder())
        hosting.view.backgroundColor = .clear
        hosting.view.isOpaque = false
        hosting.view.clipsToBounds = false
        let maxTitleWidth = max(diameter, width - 2.0 * (padding + diameter + 8.0))
        let fitted = hosting.sizeThatFits(in: CGSize(width: maxTitleWidth, height: diameter))
        guard fitted.width > 4.0, fitted.height > 4.0 else { return nil }
        guard fitted.width < maxTitleWidth - 1.0 else { return nil }
        let titleWidth = min(maxTitleWidth, max(diameter, fitted.width))
        let titleHeight = min(diameter, max(8.0, fitted.height))
        let titleFrame = CGRect(
            x: ((width - titleWidth) * 0.5).rounded(),
            y: y + ((diameter - titleHeight) * 0.5).rounded(),
            width: titleWidth,
            height: titleHeight
        )
        hosting.view.frame = CGRect(origin: .zero, size: titleFrame.size)
        slots[.center] = NagramSettingsPlatterTransitionView.SideSlot(
            role: .center,
            frame: titleFrame,
            contentView: hosting.view,
            tintColor: nil,
            pressScale: 1.0,
            pressGlow: 0.0,
            signature: "fixed.chat.title.\(Int(titleWidth.rounded()))",
            usesWallpaperTint: useWallpaperTint,
            suppressesShadowInLightMode: false
        )
        fixedChromeReleaseMorphTitleHosting = hosting

        return NagramSettingsPlatterTransitionView.Side(
            slots: slots,
            rowFrame: CGRect(x: 0, y: host.frame.minY, width: width, height: host.frame.height),
            isDark: nav.traitCollection.userInterfaceStyle == .dark
        )
    }

    /// True when `view` belongs to the centered Home `.principal` Recent/Pinned
    /// floating capsule rather than a leading/trailing circular bar button.
    private func isHomeNavPrincipalCapsule(_ view: UIView, in bar: UINavigationBar) -> Bool {
        if resolveAccessibilityIdentifier(for: view, stopAt: bar) == "home.nav.recentPinnedCapsule" {
            return true
        }
        guard view is NagramGlassUIView else { return false }
        let frameInBar = view.convert(view.bounds, to: bar)
        guard frameInBar.height > 1.0, frameInBar.width > frameInBar.height * 1.45 else {
            return false
        }
        let barWidth = bar.bounds.width
        if barWidth <= 1.0 { return true }
        return frameInBar.midX >= barWidth * 0.28 && frameInBar.midX <= barWidth * 0.72
    }

    private func isHomeBarCapsuleChrome(_ view: UIView, in bar: UINavigationBar) -> Bool {
        if isHomeNavPrincipalCapsule(view, in: bar) {
            return false
        }
        if view is NagramGlassUIView {
            return true
        }
        let name = NSStringFromClass(type(of: view))
        if name.contains("ButtonBarButton") || name.contains("ButtonBarStackView") {
            return true
        }
        if view is UIButton {
            let barWidth = bar.bounds.width
            if barWidth > 1.0 {
                let frameInBar = view.convert(view.bounds, to: bar)
                return frameInBar.midX < barWidth * 0.30 || frameInBar.midX > barWidth * 0.70
            }
            return true
        }
        return false
    }

    /// Suppress only the ancestor we own, capturing its value once. Incoming
    /// UIKit items may be rebuilt, but never escape the same parent alpha.
    private func holdFixedChromePopBar(in nav: UINavigationController) {
        let bar = nav.navigationBar
        if fixedChromePopBarOriginalAlpha == nil { fixedChromePopBarOriginalAlpha = bar.alpha }
        if bar.alpha > 0.001 || bar.layer.animation(forKey: "opacity") != nil {
            bar.layer.removeAnimation(forKey: "opacity")
            bar.alpha = 0.0
        }
    }

    /// A nil hold means native fallback owns this bar; leave it untouched.
    private func restoreFixedChromePopBar(in nav: UINavigationController, showingHome: Bool) {
        guard let originalAlpha = fixedChromePopBarOriginalAlpha else { return }
        fixedChromePopBarOriginalAlpha = nil
        let bar = nav.navigationBar
        bar.layer.removeAnimation(forKey: "opacity")
        bar.alpha = showingHome ? 1.0 : originalAlpha
    }

    private func hideHomeBarButtons(in bar: UINavigationBar) {
        var seen = Set(heldHomeButtons.compactMap { $0.view.map(ObjectIdentifier.init) })
        var queue = bar.subviews
        while let current = queue.popLast() {
            if current is UISearchBar { continue }
            if isHomeBarCapsuleChrome(current, in: bar) {
                let id = ObjectIdentifier(current)
                if current.alpha > 0.0, seen.insert(id).inserted {
                    heldHomeButtons.append(WeakAlphaBox(current, originalAlpha: current.alpha))
                }
                if seen.contains(id), current.alpha != 0 { current.alpha = 0 }
                continue
            }
            queue.append(contentsOf: current.subviews)
        }
    }

    private func restoreHomeBarButtons() {
        let restoring = heldHomeButtons
        heldHomeButtons.removeAll()
        for box in restoring {
            if let view = box.view, view.alpha == 0 { view.alpha = box.originalAlpha }
        }
    }

    private func restingSafeTop(in nav: UINavigationController) -> CGFloat {
        if nav.view.safeAreaInsets.top > 1.0 { return nav.view.safeAreaInsets.top }
        if let winTop = nav.view.window?.safeAreaInsets.top, winTop > 1.0 { return winTop }
        return 47.0
    }

    private func captureHomeSlots(in nav: UINavigationController) {
        let bar = nav.navigationBar
        let barWidth = bar.bounds.width > 1.0 ? bar.bounds.width : nav.view.bounds.width
        guard barWidth > 1.0 else { return }
        let safeTop = restingSafeTop(in: nav)
        let barHeight = max(44.0, min(56.0, bar.bounds.height > 1.0 ? bar.bounds.height : 44.0))
        let barVisibleInNav = !nav.isNavigationBarHidden && !bar.isHidden && bar.frame.height > 1.0 && bar.frame.minY >= 0.0
        cachedHomeRowFrame = CGRect(
            x: 0,
            y: barVisibleInNav ? bar.frame.minY : safeTop,
            width: barWidth,
            height: barHeight
        )

        var leadingCandidates: [(glass: NagramGlassUIView, frame: CGRect, id: String)] = []
        var trailingCandidates: [(glass: NagramGlassUIView, frame: CGRect, id: String)] = []
        var sawPrincipalCapsule = false
        var principalCapsuleGlass: NagramGlassUIView?
        var principalCapsuleFrameInNav: CGRect = .zero
        let isRTL = nav.view.effectiveUserInterfaceLayoutDirection == .rightToLeft

        var queue: [UIView] = bar.subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if let glass = current as? NagramGlassUIView,
               !glass.isHidden,
               glass.bounds.width > 12.0,
               glass.bounds.height > 12.0 {
                let frameInBar = glass.convert(glass.bounds, to: bar)
                let frameInNav: CGRect
                if barVisibleInNav {
                    let converted = glass.convert(glass.bounds, to: nav.view)
                    frameInNav = CGRect(
                        x: frameInBar.minX,
                        y: converted.minY,
                        width: frameInBar.width,
                        height: frameInBar.height
                    )
                } else {
                    frameInNav = CGRect(
                        x: frameInBar.minX,
                        y: safeTop + frameInBar.minY,
                        width: frameInBar.width,
                        height: frameInBar.height
                    )
                }
                if isHomeNavPrincipalCapsule(glass, in: bar) {
                    sawPrincipalCapsule = true
                    if principalCapsuleGlass == nil {
                        principalCapsuleGlass = glass
                        principalCapsuleFrameInNav = frameInNav
                    }
                    continue
                }
                let ident = resolveAccessibilityIdentifier(for: glass, stopAt: bar)
                let isLeading = isRTL ? (frameInNav.midX > barWidth * 0.5) : (frameInNav.midX < barWidth * 0.5)
                if isLeading {
                    leadingCandidates.append((glass, frameInNav, ident))
                } else {
                    trailingCandidates.append((glass, frameInNav, ident))
                }
                continue
            }
            queue.append(contentsOf: current.subviews)
        }

        trailingCandidates.sort { lhs, rhs in
            isRTL ? (lhs.frame.minX < rhs.frame.minX) : (lhs.frame.maxX > rhs.frame.maxX)
        }

        var result: [HomeSlotSnapshot] = []
        if let lead = leadingCandidates.first {
            let press = lead.glass.activePressStateForTransition()
            result.append(HomeSlotSnapshot(
                role: .leading,
                frameInNav: lead.frame,
                identifier: lead.id.isEmpty ? "home.nav.settings" : lead.id,
                tintColor: lead.glass.customTintColor,
                pressScale: press.scale,
                pressGlow: press.glow
            ))
        }
        for (index, item) in trailingCandidates.enumerated() {
            let press = item.glass.activePressStateForTransition()
            let fallbackId = (index == 0) ? "home.nav.tools" : "home.nav.alarms"
            result.append(HomeSlotSnapshot(
                role: .trailing(index),
                frameInNav: item.frame,
                identifier: item.id.isEmpty ? fallbackId : item.id,
                tintColor: item.glass.customTintColor,
                pressScale: press.scale,
                pressGlow: press.glow
            ))
        }
        if !result.isEmpty {
            cachedHomeSlots = result
        }
        let homeBarVisibleAtRest = barVisibleInNav
            && bar.alpha > 0.5
            && nav.topViewController === nav.viewControllers.first
        if homeBarVisibleAtRest {
            cachedHomeHasPrincipalCapsule = sawPrincipalCapsule
            if sawPrincipalCapsule,
               let capsuleGlass = principalCapsuleGlass,
               principalCapsuleFrameInNav.width > 12.0,
               principalCapsuleFrameInNav.height > 12.0,
               let captured = captureHomePrincipalCapsule(
                   glass: capsuleGlass,
                   frameInNav: principalCapsuleFrameInNav,
                   in: bar
               ) {
                cachedHomePrincipalCapsule = captured
            } else if !sawPrincipalCapsule {
                cachedHomePrincipalCapsule = nil
            }
        }
        // The plain title is captured in the same at-rest pass as the capsule
        // slots (it returns early unless Home itself is on top).
        captureHomePlainTitle(in: nav)
    }

    /// Snapshots Home's centered `.principal` Recent/Pinned capsule while Home is
    /// resting on top:
    /// - `fullImage`: full frosted capsule (`drawHierarchy` without screen update)
    ///   for the interactive-drag reveal layer (`NagramHomePlainTitleRevealView`).
    /// - `contentImage`: foreground content ONLY (`layer.render` with `glass.isHidden`)
    ///   for `NagramSettingsPlatterTransitionView`'s `.center` live glass platter so
    ///   the release morph never doubles up glass or shadows.
    private func captureHomePrincipalCapsule(
        glass: NagramGlassUIView,
        frameInNav: CGRect,
        in bar: UINavigationBar
    ) -> HomePrincipalCapsuleSnapshot? {
        let capsuleHost = findHomePrincipalCapsuleHost(in: bar) ?? glass
        guard capsuleHost.window != nil,
              !capsuleHost.isHidden,
              capsuleHost.alpha > 0.5,
              glass.bounds.width > 12.0,
              glass.bounds.height > 12.0 else { return nil }

        let glassRectInHost = glass.convert(glass.bounds, to: capsuleHost)
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        format.scale = nav?.viewIfLoaded?.window?.screen.scale ?? UIScreen.main.scale
        let renderer = UIGraphicsImageRenderer(size: glass.bounds.size, format: format)

        let fullImage = renderer.image { ctx in
            ctx.cgContext.translateBy(x: -glassRectInHost.minX, y: -glassRectInHost.minY)
            if !capsuleHost.drawHierarchy(in: capsuleHost.bounds, afterScreenUpdates: false) {
                capsuleHost.layer.render(in: ctx.cgContext)
            }
        }

        let contentImage: UIImage
        if capsuleHost === glass {
            contentImage = fullImage
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let wasHidden = glass.isHidden
            glass.isHidden = true
            contentImage = renderer.image { ctx in
                ctx.cgContext.translateBy(x: -glassRectInHost.minX, y: -glassRectInHost.minY)
                capsuleHost.layer.render(in: ctx.cgContext)
            }
            glass.isHidden = wasHidden
            CATransaction.commit()
        }

        let press = glass.activePressStateForTransition()
        let sig = "home.nav.recentPinnedCapsule.\(Int(frameInNav.width.rounded()))x\(Int(frameInNav.height.rounded()))"
        return HomePrincipalCapsuleSnapshot(
            frameInNav: frameInNav,
            fullImage: fullImage,
            contentImage: contentImage,
            tintColor: glass.customTintColor,
            pressScale: press.scale,
            pressGlow: press.glow,
            signature: sig
        )
    }

    private func makeHomePrincipalCapsuleContentView(_ capsule: HomePrincipalCapsuleSnapshot, size: CGSize) -> UIView {
        let imageView = UIImageView(image: capsule.contentImage)
        imageView.frame = CGRect(origin: .zero, size: size)
        imageView.contentMode = .scaleToFill
        imageView.backgroundColor = .clear
        imageView.isOpaque = false
        imageView.isUserInteractionEnabled = false
        return imageView
    }

    private func resolveAccessibilityIdentifier(for view: UIView, stopAt root: UIView) -> String {
        var cur: UIView? = view
        var depth = 0
        while let v = cur, v !== root, depth < 8 {
            if let id = v.accessibilityIdentifier, !id.isEmpty {
                return id
            }
            cur = v.superview
            depth += 1
        }
        return ""
    }

    private func buildHomeSide(
        in nav: UINavigationController,
        includePrincipalCapsule: Bool = false
    ) -> NagramSettingsPlatterTransitionView.Side {
        let isDark = nav.traitCollection.userInterfaceStyle == .dark
        let homeUsesWallpaperTint = NagramOpticsThemeBridge.hasActiveHomeWallpaper()
        var slots: [NagramSettingsPlatterTransitionView.Role: NagramSettingsPlatterTransitionView.SideSlot] = [:]
        var rowFrame = cachedHomeRowFrame

        if cachedHomeSlots.isEmpty {
            // Geometric fallback when cold-launching directly into a chat so
            // swipe-back to Home still runs the full Nagram platter transition.
            let width = nav.view.bounds.width
            if width > 100.0 {
                let safeTop = restingSafeTop(in: nav)
                let d = LiquidGlassNavBarMetrics.toolbarCapsuleDiameter
                let slot = LiquidGlassNavBarMetrics.navSlotDiameter
                let isRTL = nav.view.effectiveUserInterfaceLayoutDirection == .rightToLeft
                let sideInset: CGFloat = 16.0
                let leadX = isRTL ? (width - sideInset - d) : sideInset
                let trailX = isRTL ? sideInset : (width - sideInset - d)
                let y = safeTop + (slot - d) * 0.5
                rowFrame = CGRect(x: 0, y: safeTop, width: width, height: max(slot, d))
                let leadFrame = CGRect(x: leadX, y: y, width: d, height: d)
                let trailFrame = CGRect(x: trailX, y: y, width: d, height: d)
                slots[.leading] = NagramSettingsPlatterTransitionView.SideSlot(
                    role: .leading,
                    frame: leadFrame,
                    contentView: makeHomeGlyphContentView(identifier: "home.nav.settings", size: leadFrame.size),
                    tintColor: nil,
                    pressScale: 1.0,
                    pressGlow: 0.0,
                    signature: "home.home.nav.settings",
                    usesWallpaperTint: homeUsesWallpaperTint,
                    suppressesShadowInLightMode: true
                )
                slots[.trailing(0)] = NagramSettingsPlatterTransitionView.SideSlot(
                    role: .trailing(0),
                    frame: trailFrame,
                    contentView: makeHomeGlyphContentView(identifier: "home.nav.tools", size: trailFrame.size),
                    tintColor: nil,
                    pressScale: 1.0,
                    pressGlow: 0.0,
                    signature: "home.home.nav.tools",
                    usesWallpaperTint: homeUsesWallpaperTint,
                    suppressesShadowInLightMode: true
                )
            }
        } else {
            for item in cachedHomeSlots {
                let contentView = makeHomeGlyphContentView(identifier: item.identifier, size: item.frameInNav.size)
                slots[item.role] = NagramSettingsPlatterTransitionView.SideSlot(
                    role: item.role,
                    frame: item.frameInNav,
                    contentView: contentView,
                    tintColor: item.tintColor,
                    pressScale: item.pressScale,
                    pressGlow: item.pressGlow,
                    signature: "home.\(item.identifier)",
                    usesWallpaperTint: homeUsesWallpaperTint,
                    suppressesShadowInLightMode: true
                )
            }
        }
        if includePrincipalCapsule,
           cachedHomeHasPrincipalCapsule,
           let capsule = cachedHomePrincipalCapsule,
           let navView = nav.viewIfLoaded {
            let clampedFrame = clampedHomePlainTitleRect(capsule.frameInNav, in: navView)
            if clampedFrame.width > 12.0, clampedFrame.height > 12.0 {
                slots[.center] = NagramSettingsPlatterTransitionView.SideSlot(
                    role: .center,
                    frame: clampedFrame,
                    contentView: makeHomePrincipalCapsuleContentView(capsule, size: clampedFrame.size),
                    tintColor: capsule.tintColor,
                    pressScale: capsule.pressScale,
                    pressGlow: capsule.pressGlow,
                    signature: capsule.signature,
                    usesWallpaperTint: homeUsesWallpaperTint,
                    suppressesShadowInLightMode: true
                )
            }
        }
        return NagramSettingsPlatterTransitionView.Side(
            slots: slots,
            rowFrame: rowFrame,
            isDark: isDark
        )
    }

    private func buildChatSide(
        for vc: UIViewController,
        in nav: UINavigationController,
        allowFallback: Bool,
        includeCenter: Bool = true
    ) -> NagramSettingsPlatterTransitionView.Side {
        let isDark = nav.traitCollection.userInterfaceStyle == .dark
        let width = nav.view.bounds.width
        let safeTop = restingSafeTop(in: nav)
        let d = LiquidGlassNavBarMetrics.chatCapsuleHeight
        let rowFrame = CGRect(x: 0, y: safeTop, width: width, height: d + 4.0)
        let isRTL = nav.view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        var slots: [NagramSettingsPlatterTransitionView.Role: NagramSettingsPlatterTransitionView.SideSlot] = [:]
        var fallbackY = safeTop + 2.0

        if let probe = NagramChatLegacyBarRegistry.probe(for: vc),
           let vcView = vc.viewIfLoaded {
            let probeRectInVC = probe.barFrame(in: vcView)
            if !probeRectInVC.isEmpty {
                fallbackY = round((probeRectInVC.midY - d * 0.5) * 2.0) * 0.5
            }
            let hitBand = probeRectInVC.isEmpty
                ? CGRect(x: 0, y: max(0, safeTop - 8.0), width: width, height: d + 28.0)
                : probeRectInVC.insetBy(dx: -16.0, dy: -16.0)
            var found: [(glass: NagramGlassUIView, frameInNav: CGRect)] = []
            var queue: [UIView] = vcView.subviews
            var idx = 0
            while idx < queue.count {
                let current = queue[idx]
                idx += 1
                if let glass = current as? NagramGlassUIView,
                   !glass.isHidden,
                   glass.bounds.width > 12.0,
                   glass.bounds.height > 12.0 {
                    // Use `vc.view` local coordinates so push/pop horizontal slide
                    // translation on `vc.view.frame.minX` never skews resting frames.
                    let frameInVC = glass.convert(glass.bounds, to: vcView)
                    let centerInVC = CGPoint(x: frameInVC.midX, y: frameInVC.midY)
                    if hitBand.contains(centerInVC),
                       frameInVC.width > 12.0,
                       frameInVC.height > 12.0 {
                        found.append((glass, frameInVC))
                    }
                    continue
                }
                queue.append(contentsOf: current.subviews)
            }

            for item in found {
                let midX = item.frameInNav.midX
                let isLeading = isRTL ? (midX > width * 0.72) : (midX < width * 0.28)
                let isTrailing = isRTL ? (midX < width * 0.28) : (midX > width * 0.72)
                let press = item.glass.activePressStateForTransition()
                if isLeading {
                    slots[.leading] = NagramSettingsPlatterTransitionView.SideSlot(
                        role: .leading,
                        frame: item.frameInNav,
                        contentView: NagramSettingsBackCapsuleButton.makeBackChevronContentView(size: item.frameInNav.size),
                        tintColor: item.glass.customTintColor,
                        pressScale: press.scale,
                        pressGlow: press.glow,
                        signature: "chat.back",
                        usesWallpaperTint: item.glass.usesWallpaperTint,
                        suppressesShadowInLightMode: false
                    )
                } else if isTrailing {
                    slots[.trailing(0)] = NagramSettingsPlatterTransitionView.SideSlot(
                        role: .trailing(0),
                        frame: item.frameInNav,
                        contentView: makeSymbolContentView(
                            systemName: "ellipsis",
                            pointSize: 14,
                            weight: .medium,
                            size: item.frameInNav.size
                        ),
                        tintColor: item.glass.customTintColor,
                        pressScale: press.scale,
                        pressGlow: press.glow,
                        signature: "chat.more",
                        usesWallpaperTint: item.glass.usesWallpaperTint,
                        suppressesShadowInLightMode: false
                    )
                } else if includeCenter {
                    let slice = NagramPlatterContentSliceView(
                        contentOnlyView: probe.titleContentOnly,
                        hostSize: item.frameInNav.size,
                        sliceFrameInHost: CGRect(origin: .zero, size: item.frameInNav.size)
                    )
                    let wBucket = Int(round(item.frameInNav.width))
                    slots[.center] = NagramSettingsPlatterTransitionView.SideSlot(
                        role: .center,
                        frame: item.frameInNav,
                        contentView: slice,
                        tintColor: item.glass.customTintColor,
                        pressScale: press.scale,
                        pressGlow: press.glow,
                        signature: "chat.title.\(wBucket)",
                        usesWallpaperTint: item.glass.usesWallpaperTint,
                        suppressesShadowInLightMode: false
                    )
                }
            }
        }

        if allowFallback && width > 100.0 {
            let useWallpaperTint = NagramOpticsThemeBridge.hasActiveWallpaper()
            let leadX = isRTL ? (width - 16.0 - d) : 16.0
            let trailX = isRTL ? 16.0 : (width - 16.0 - d)
            if slots[.leading] == nil {
                let leadFrame = CGRect(x: leadX, y: fallbackY, width: d, height: d)
                slots[.leading] = NagramSettingsPlatterTransitionView.SideSlot(
                    role: .leading,
                    frame: leadFrame,
                    contentView: NagramSettingsBackCapsuleButton.makeBackChevronContentView(size: leadFrame.size),
                    tintColor: nil,
                    pressScale: 1.0,
                    pressGlow: 0.0,
                    signature: "chat.back",
                    usesWallpaperTint: useWallpaperTint,
                    suppressesShadowInLightMode: false
                )
            }
            if slots[.trailing(0)] == nil {
                let trailFrame = CGRect(x: trailX, y: fallbackY, width: d, height: d)
                slots[.trailing(0)] = NagramSettingsPlatterTransitionView.SideSlot(
                    role: .trailing(0),
                    frame: trailFrame,
                    contentView: makeSymbolContentView(systemName: "ellipsis", pointSize: 14, weight: .medium, size: trailFrame.size),
                    tintColor: nil,
                    pressScale: 1.0,
                    pressGlow: 0.0,
                    signature: "chat.more",
                    usesWallpaperTint: useWallpaperTint,
                    suppressesShadowInLightMode: false
                )
            }
        }

        return NagramSettingsPlatterTransitionView.Side(
            slots: slots,
            rowFrame: rowFrame,
            isDark: isDark
        )
    }

    private func makeHomeGlyphContentView(identifier: String, size: CGSize) -> UIView {
        switch identifier {
        case "home.nav.settings":
            return makeSymbolContentView(systemName: "gear", pointSize: 19.5, weight: .medium, size: size)
        case "home.nav.alarms":
            return makeSymbolContentView(systemName: "alarm", pointSize: 15, weight: .medium, size: size)
        case "home.nav.tools":
            let container = UIView(frame: CGRect(origin: .zero, size: size))
            container.backgroundColor = .clear
            container.isUserInteractionEnabled = false
            if let raw = UIImage(named: "TerminalCircle") {
                let side: CGFloat = 24.0
                let scaled = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
                    raw.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
                }.withRenderingMode(.alwaysTemplate)
                let iv = UIImageView(image: scaled)
                iv.tintColor = NagramOpticsThemeBridge.primaryTextColor()
                iv.contentMode = .center
                iv.frame = CGRect(origin: .zero, size: size)
                container.addSubview(iv)
            }
            return container
        default:
            return makeSymbolContentView(systemName: "circle", pointSize: 15, weight: .medium, size: size)
        }
    }

    private func makeSymbolContentView(
        systemName: String,
        pointSize: CGFloat,
        weight: UIImage.SymbolWeight,
        size: CGSize
    ) -> UIView {
        let container = UIView(frame: CGRect(origin: .zero, size: size))
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = false
        let cfg = UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        let iv = UIImageView(image: UIImage(systemName: systemName, withConfiguration: cfg))
        iv.tintColor = NagramOpticsThemeBridge.primaryTextColor()
        iv.contentMode = .center
        iv.isUserInteractionEnabled = false
        iv.frame = CGRect(origin: .zero, size: size)
        container.addSubview(iv)
        return container
    }
}
