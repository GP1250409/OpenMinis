//
//  LiquidGlassSurface.swift
//  Minis-mod — iOS 16–25 Liquid Glass backport (Telegram-inspired)
//
//  Provides a reusable, GPU-friendly Liquid Glass surface family for iOS < 26
//  devices where SwiftUI's native `.glassEffect(...)` is unavailable:
//    1. Real-time system blur (`Material` / `UIVisualEffectView`) painted
//       directly INTO the shape (preserving the [T-popup-white-patch] invariant
//       with no rectangular backing layer).
//    2. Directional top-to-bottom inner specular luminance wash (light/dark
//       adaptive) so glass reads bright and watery even over flat white or
//       pure black backgrounds.
//    3. Diagonal Fresnel rim highlight (`strokeBorder` / `CAGradientLayer` ring)
//       plus a hairline light-mode outer edge for crisp separation.
//    4. Soft floating elevation shadow outside the clipped material.
//    5. Respects `accessibilityReduceTransparency` and a user-facing toggle
//       (`liquidGlassLegacyEnabled`, default ON).
//
//  On iOS 26+ all legacy helpers are strictly no-ops so native Liquid Glass
//  behavior is completely untouched.
//

import SwiftUI
import OSLog
import UIKit

// MARK: - Settings

enum LiquidGlassLegacySettings {
    /// Persisted toggle key. Literal string is mirrored in `AppearanceSettingsView`
    /// so that file can continue compiling standalone in the settings harness.
    nonisolated static let defaultsKey = "liquidGlassLegacyEnabled"
    static let didChangeNotification = Notification.Name("LiquidGlassLegacySettingsDidChange")

    /// True on iOS < 26 when the user has not explicitly disabled the toggle
    /// (default ON). Always false on iOS 26+ where native `.glassEffect` runs.
    nonisolated static var isEnabledNow: Bool {
        if #available(iOS 26.0, *) { return false }
        if let stored = UserDefaults.standard.object(forKey: defaultsKey) as? Bool {
            return stored
        }
        return true
    }
}

enum LiquidGlassChromeSizeSettings {
    /// Persisted capsule/control toggle key (`false` = standard 44pt / 38pt, `true` = compact 40pt / 36pt).
    /// Literal string is mirrored in `AppearanceSettingsView` so standalone harnesses compile cleanly.
    nonisolated static let defaultsKey = "compact40ptChromeEnabled"
    /// Persisted icon toggle key (`false` = standard 44pt, `true` = compact 40pt).
    /// When unset in `UserDefaults`, falls back to `isCompact40ptNow` so existing users keep their choice.
    nonisolated static let iconDefaultsKey = "compact40ptIconEnabled"
    nonisolated static let didChangeNotification = Notification.Name("LiquidGlassChromeSizeSettingsDidChange")

    nonisolated static var isCompact40ptNow: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }

    nonisolated static var isCompact40ptIconNow: Bool {
        if let explicit = UserDefaults.standard.object(forKey: iconDefaultsKey) as? Bool {
            return explicit
        }
        return isCompact40ptNow
    }

    nonisolated static var controlDiameter: CGFloat {
        isCompact40ptNow ? 40 : 44
    }

    nonisolated static var iconDiameter: CGFloat {
        isCompact40ptIconNow ? 40 : 44
    }

    nonisolated static var sheetCornerRadius: CGFloat {
        isCompact40ptNow ? 36.0 : 38.0
    }
}

// MARK: - Visual Style Presets

enum LiquidGlassStyle {
    /// Floating circular buttons (FABs, scroll-to-bottom, browser downloads).
    case floatingButton
    /// Top navigation bar circular/capsule buttons (gear, alarm, terminal, back, "...").
    case navBarButton
    /// Chat composer container and expanded search bar capsule.
    case composer
    /// Floating popups (`/` and `@` pickers) and tool status bar.
    case popup
    /// Floating dropdown popover menus (Telegram-style translucent glass panel).
    case menu
    /// Floating pill / segmented switch (share sheet controls).
    case pill
    /// User message bubble in Default Theme (lightweight rim + subtle depth).
    case bubble

    var material: Material {
        switch self {
        case .floatingButton, .navBarButton, .pill, .bubble, .menu:
            return .ultraThinMaterial
        case .composer:
            return .thinMaterial
        case .popup:
            return .regularMaterial
        }
    }

    var rimWidth: CGFloat {
        switch self {
        case .bubble: return 0.75
        case .navBarButton, .pill: return 1.0
        case .floatingButton, .composer, .popup, .menu: return 1.0
        }
    }
}

// MARK: - SwiftUI Liquid Glass Surface Modifier

/// Renders a Telegram-inspired Liquid Glass surface directly into `shape` on
/// iOS < 26. Callers wrap their content directly so foreground glyphs sit ABOVE
/// the material and specular layers.
struct LiquidGlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let style: LiquidGlassStyle
    var tint: Color? = nil
    /// Optional explicit corner radius for `CALayer.shadowPath`. When `nil`,
    /// `LiquidGlassHardwareShadow` derives a default from `style`.
    var shadowCornerRadius: CGFloat? = nil
    /// Only opts a particular surface out of the outer shadow. Material,
    /// highlights and the rim remain unchanged.
    var showsShadow = true

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.chatWallpaperTintEnabled) private var chatWallpaperTintEnabled
    @Environment(\.nagramSuppressGlassSurface) private var suppressGlassSurface
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0
    @AppStorage(NagramOpticsThemeBridge.glassTransparencyModeStorageKey) private var glassTransparencyMode: String = "system"
    @AppStorage(NagramOpticsThemeBridge.glassTintStrengthPercentStorageKey) private var glassTintStrengthPercent: Int = 100

    private var usesNagramOptics: Bool {
        style != .bubble && !reduceTransparency && NagramBackdropRuntime.supportsGlassBackdrop
    }

    private var glassTintStrength: Double {
        Double(NagramOpticsThemeBridge.glassTintStrength(
            mode: glassTransparencyMode,
            percent: glassTintStrengthPercent
        ))
    }

    private var nagramCornerMode: NagramGlassUIView.CornerMode {
        if let explicit = shadowCornerRadius {
            return .fixed(explicit)
        }
        switch style {
        case .floatingButton, .navBarButton, .pill:
            return .capsule
        case .composer:
            return .fixed(25)
        case .popup, .menu:
            return .fixed(20)
        case .bubble:
            return .fixed(LiquidGlassPopupMetrics.cornerRadius)
        }
    }

    func body(content: Content) -> some View {
        content
            .background {
                if !suppressGlassSurface {
                    if usesNagramOptics {
                        NagramGlassSwiftUIBackdrop(
                            cornerMode: nagramCornerMode,
                            tint: tint.map { UIColor($0) },
                            showsShadow: showsShadow,
                            usesWallpaperTint: chatWallpaperTintEnabled
                        )
                    } else {
                        ZStack {
                            if style != .bubble && showsShadow {
                                LiquidGlassHardwareShadow(
                                    style: style,
                                    colorScheme: colorScheme,
                                    cornerRadiusOverride: shadowCornerRadius
                                )
                            }
                            if style == .bubble {
                                // Zero-blur glass-styled fill for scrolling message cells:
                                // avoids per-cell CABackdropLayer readbacks on iOS 16–18
                                // while preserving the luminous glass aesthetic and rim.
                                shape.fill(bubbleStaticFillColor)
                            } else if reduceTransparency {
                                shape.fill(opaqueFallbackColor)
                            } else {
                                shape.fill(style.material)
                                if let wallpaperFallbackTint {
                                    shape.fill(wallpaperFallbackTint)
                                        .opacity(glassTintStrength)
                                }
                            }
                            if let tint {
                                shape.fill(tint)
                                    .opacity(style == .bubble ? 1.0 : glassTintStrength)
                            }
                            shape.fill(innerSpecularWash)
                                .opacity(style == .bubble ? 1.0 : glassTintStrength)
                        }
                    }
                }
            }
            .overlay {
                if !suppressGlassSurface && !usesNagramOptics {
                    ZStack {
                        shape.strokeBorder(specularRimGradient, lineWidth: style == .bubble ? 0.8 : (0.8 + 0.3 * (1.0 - glassTintStrength)))
                        if colorScheme == .light {
                            shape.strokeBorder(Color.black.opacity(lightOuterHairlineOpacity), lineWidth: 0.5)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
    }

    private var bubbleStaticFillColor: Color {
        _ = chatThemeId
        _ = wallpaperId
        _ = wallpaperDimPercent
        let isDark = (colorScheme == .dark)
        if let wallpaperBubble = NagramOpticsThemeBridge.activeWallpaperBubbleColor(isDark) {
            return Color(wallpaperBubble)
        }
        if let themed = NagramOpticsThemeBridge.customThemeBubbleSurfaceColor(isDark) {
            return Color(themed).opacity(0.92)
        }
        return isDark
            ? Color(UIColor(red: 44/255.0, green: 44/255.0, blue: 46/255.0, alpha: 0.92))
            : Color(UIColor(red: 242/255.0, green: 242/255.0, blue: 247/255.0, alpha: 0.92))
    }

    private var wallpaperFallbackTint: Color? {
        _ = wallpaperId
        _ = wallpaperDimPercent
        guard chatWallpaperTintEnabled else { return nil }
        let isDark = (colorScheme == .dark)
        guard let tint = NagramOpticsThemeBridge.activeWallpaperTintColor(isDark) else { return nil }
        return Color(tint).opacity(isDark ? 0.62 : 0.56)
    }

    private var opaqueFallbackColor: Color {
        _ = chatThemeId
        if let themed = NagramOpticsThemeBridge.customThemeSurfaceColor(colorScheme == .dark) {
            return Color(themed)
        }
        return colorScheme == .dark
            ? Color(UIColor.secondarySystemBackground)
            : Color(UIColor.systemBackground)
    }

    /// Directional inner sheen: simulates light refracting across the curved
    /// glass face (bright top catchlight, clearer waist, subtle bottom bounce).
    private var innerSpecularWash: LinearGradient {
        if colorScheme == .dark {
            let top: Double = (style == .bubble) ? 0.10 : 0.15
            let mid: Double = (style == .bubble) ? 0.02 : 0.03
            let bottom: Double = (style == .bubble) ? 0.06 : 0.09
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(top), location: 0.0),
                    .init(color: .white.opacity(mid), location: 0.48),
                    .init(color: .white.opacity(bottom), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            let top: Double = (style == .menu) ? 0.28 : ((style == .bubble) ? 0.42 : 0.58)
            let mid: Double = (style == .menu) ? 0.06 : ((style == .bubble) ? 0.14 : 0.22)
            let bottom: Double = (style == .menu) ? 0.14 : ((style == .bubble) ? 0.24 : 0.34)
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(top), location: 0.0),
                    .init(color: .white.opacity(mid), location: 0.48),
                    .init(color: .white.opacity(bottom), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    /// Diagonal Fresnel rim highlight — bright specular arcs on top-leading and
    /// bottom-trailing, softer across the sides.
    private var specularRimGradient: LinearGradient {
        if colorScheme == .dark {
            let peak: Double = (style == .bubble) ? 0.30 : 0.44
            let mid: Double = (style == .bubble) ? 0.06 : 0.09
            let tail: Double = (style == .bubble) ? 0.18 : 0.26
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(peak), location: 0.0),
                    .init(color: .white.opacity(mid), location: 0.45),
                    .init(color: .white.opacity(mid * 0.7), location: 0.62),
                    .init(color: .white.opacity(tail), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            let peak: Double = (style == .bubble) ? 0.80 : 0.94
            let mid: Double = (style == .bubble) ? 0.12 : 0.18
            let tail: Double = (style == .bubble) ? 0.55 : 0.70
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(peak), location: 0.0),
                    .init(color: .white.opacity(mid), location: 0.45),
                    .init(color: .white.opacity(tail), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var lightOuterHairlineOpacity: Double {
        switch style {
        case .bubble: return 0.055
        case .navBarButton: return 0.075
        default: return 0.07
        }
    }
}

/// Hardware-accelerated shadow using `CALayer.shadowPath` so CoreAnimation never
/// runs an offscreen alpha-channel shadow pass over live `Material` during
/// 60/120fps scrolling on iOS 16–18.
private struct LiquidGlassHardwareShadow: UIViewRepresentable {
    let style: LiquidGlassStyle
    let colorScheme: ColorScheme
    var cornerRadiusOverride: CGFloat? = nil

    final class ShadowView: UIView {
        var cornerRadiusStyle: LiquidGlassStyle = .floatingButton
        var cornerRadiusOverride: CGFloat? = nil
        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = false
            clipsToBounds = false
            layer.shadowColor = UIColor.black.cgColor
        }
        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            let r: CGFloat
            if let override = cornerRadiusOverride {
                r = min(override, min(bounds.width, bounds.height) / 2)
            } else {
                switch cornerRadiusStyle {
                case .floatingButton, .navBarButton, .pill:
                    r = min(bounds.width, bounds.height) / 2
                case .composer:
                    r = min(25, min(bounds.width, bounds.height) / 2)
                case .popup, .menu:
                    r = 20
                case .bubble:
                    r = 18
                }
            }
            layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: r).cgPath
        }
    }

    func makeUIView(context: Context) -> ShadowView {
        let v = ShadowView()
        apply(to: v)
        return v
    }

    func updateUIView(_ uiView: ShadowView, context: Context) {
        apply(to: uiView)
    }

    private func apply(to v: ShadowView) {
        v.cornerRadiusStyle = style
        v.cornerRadiusOverride = cornerRadiusOverride
        let isDark = colorScheme == .dark
        switch style {
        case .bubble:
            v.layer.shadowOpacity = 0
            v.layer.shadowRadius = 0
            v.layer.shadowOffset = .zero
        case .navBarButton:
            v.layer.shadowOpacity = isDark ? 0.34 : 0.10
            v.layer.shadowRadius = 6
            v.layer.shadowOffset = CGSize(width: 0, height: 2)
        case .floatingButton, .pill:
            v.layer.shadowOpacity = isDark ? 0.42 : 0.13
            v.layer.shadowRadius = 10
            v.layer.shadowOffset = CGSize(width: 0, height: 4)
        case .composer:
            v.layer.shadowOpacity = isDark ? 0.44 : 0.12
            v.layer.shadowRadius = 12
            v.layer.shadowOffset = CGSize(width: 0, height: 4)
        case .popup, .menu:
            v.layer.shadowOpacity = isDark ? 0.46 : 0.14
            v.layer.shadowRadius = 16
            v.layer.shadowOffset = CGSize(width: 0, height: 7)
        }
        v.setNeedsLayout()
    }
}

// MARK: - Legacy raised browser bottom bar

/// Translucent Telegram-inspired floating glass capsule for the legacy browser
/// bottom bar: uniform `.ultraThinMaterial` live blur + restrained specular wash
/// + bright Fresnel rim and soft hardware shadow (no opaque `.thinMaterial` or
/// dark bottom border seam).
struct LiquidGlassReaderBarSurface: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let capsule = Capsule(style: .circular)

    var body: some View {
        if !reduceTransparency && NagramBackdropRuntime.supportsGlassBackdrop {
            NagramGlassSwiftUIBackdrop(cornerMode: .capsule, showsShadow: true)
        } else {
            ZStack {
                LiquidGlassHardwareShadow(style: .floatingButton, colorScheme: colorScheme)
                capsule.fill(.ultraThinMaterial)
                capsule.fill(luminanceWash)
                capsule.strokeBorder(fresnelRim, lineWidth: 0.8)
            }
        }
    }

    private var luminanceWash: LinearGradient {
        if colorScheme == .dark {
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.15), location: 0.0),
                    .init(color: .white.opacity(0.03), location: 0.48),
                    .init(color: .white.opacity(0.09), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.46), location: 0.0),
                    .init(color: .white.opacity(0.26), location: 0.48),
                    .init(color: .white.opacity(0.36), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private var fresnelRim: LinearGradient {
        if colorScheme == .dark {
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.46), location: 0.0),
                    .init(color: .white.opacity(0.09), location: 0.45),
                    .init(color: .white.opacity(0.06), location: 0.62),
                    .init(color: .white.opacity(0.28), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.95), location: 0.0),
                    .init(color: .white.opacity(0.24), location: 0.45),
                    .init(color: .white.opacity(0.75), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

// MARK: - Top Navigation Bar Glass Chrome (iOS < 26)

enum LiquidGlassNavBarMetrics {
    /// Retained layout/interaction slot inside UIKit `UINavigationBar` so leading
    /// and trailing capsules keep their exact screen-edge margins (`16pt`).
    static let navSlotDiameter: CGFloat = 44

    /// Shared diameter for the home settings/tools circles, chat bar, and nav pills
    /// (`44pt` standard default, or `40pt` when compact sizing is enabled).
    static var toolbarCapsuleDiameter: CGFloat { LiquidGlassChromeSizeSettings.controlDiameter }

    /// Height/diameter of all three capsules in the compact glass chat bar.
    static var chatCapsuleHeight: CGFloat { toolbarCapsuleDiameter }
}

/// Shared outline for input popups and the tool strip they cover. Keep
/// the material, clipping, edge and shadow radii in sync across both.
enum LiquidGlassPopupMetrics {
    static let cornerRadius: CGFloat = 20
}

/// Shared geometry for Nagram-aligned modal sheets & floating action controls
/// on iOS 16–25 Liquid Glass:
/// - `cornerRadius = 38pt` (standard 44pt) / `36pt` (compact 40pt): strictly
///   concentric with top-corner circular buttons (`16pt inset + diameter / 2`).
/// - `ctaHeight = 50pt`: full-width primary pill button at the bottom of sheets.
/// - `actionCircleDiameter = 48pt`: independent floating circular action buttons
///   (multi-select / export toolbars) with no rectangular backing bar.
enum LiquidGlassSheetMetrics {
    static var cornerRadius: CGFloat { LiquidGlassChromeSizeSettings.sheetCornerRadius }
    static let ctaHeight: CGFloat = 50.0
    static let actionCircleDiameter: CGFloat = 48.0

    /// Concentric inner card corner radius for content inset by `inset` inside a
    /// Liquid Glass modal sheet (`38 - 12 = 26pt` standard, `36 - 12 = 24pt` compact).
    static func concentricCardCornerRadius(inset: CGFloat = 12.0, minimum: CGFloat = 12.0) -> CGFloat {
        max(minimum, cornerRadius - inset)
    }

    /// Concentric top safe-area inset added to a modal sheet's root hosting
    /// controller so top-corner navigation bar capsules sit at exact
    /// `cornerRadius - capsuleDiameter / 2 = 16pt` from the sheet's top edge.
    /// - Standard 44pt (`38pt` corner): nav bar `56pt` -> adds `10pt`; `44pt` -> adds `16pt`.
    /// - Compact 40pt (`36pt` corner): nav bar `56pt` -> adds `8pt`; `44pt` -> adds `14pt`.
    static func concentricTopInset(forNavBarHeight navBarHeight: CGFloat) -> CGFloat {
        let capsuleDiameter = LiquidGlassNavBarMetrics.toolbarCapsuleDiameter
        let targetButtonTop = cornerRadius - capsuleDiameter * 0.5
        let effectiveBarHeight = navBarHeight > 1.0 ? navBarHeight : 56.0
        let buttonTopInBar = max(0.0, (effectiveBarHeight - capsuleDiameter) * 0.5)
        return max(0.0, min(targetButtonTop, targetButtonTop - buttonTopInBar))
    }
}

/// Local opt-out for the home icons; every other navigation surface retains
/// its original shadow, and the home icons retain their dark-mode depth.
enum LiquidGlassNavBarShadowPolicy {
    case standard
    case noneInLightMode

    func showsShadow(in colorScheme: ColorScheme) -> Bool {
        switch self {
        case .standard: return true
        case .noneInLightMode: return colorScheme != .light
        }
    }
}

/// Wraps a top navigation bar icon button in a Liquid Glass circle on
/// iOS < 26 when `liquidGlassLegacyEnabled` is ON. No-op on iOS 26+ or when OFF.
/// Defaults to `LiquidGlassNavBarMetrics.toolbarCapsuleDiameter` (`44pt` standard
/// or `40pt` compact) while preserving the `44pt` bar slot's outer screen-edge
/// margin when hosted inside a `UINavigationBar`.
struct LiquidGlassNavBarIconChrome: ViewModifier {
    var diameter: CGFloat? = nil
    var shadowPolicy: LiquidGlassNavBarShadowPolicy = .standard
    var foregroundTint: Color? = nil
    var alignsToNavSlotEdge: Bool = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage(LiquidGlassChromeSizeSettings.defaultsKey) private var compact40ptEnabled: Bool = false
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""
    @State private var navEdgeOffsetX: CGFloat = 0

    private var resolvedDiameter: CGFloat {
        diameter ?? LiquidGlassNavBarMetrics.toolbarCapsuleDiameter
    }

    private var usesNavSlotAlignment: Bool {
        let d = resolvedDiameter
        return alignsToNavSlotEdge
            && d == LiquidGlassNavBarMetrics.toolbarCapsuleDiameter
            && LiquidGlassNavBarMetrics.navSlotDiameter > d
    }

    func body(content: Content) -> some View {
        let _ = chatThemeId
        let _ = compact40ptEnabled
        let d = resolvedDiameter
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            erased
        } else if glassEnabled {
            let circle = erased
                .foregroundStyle(foregroundTint ?? Color(NagramOpticsThemeBridge.primaryTextColor()))
                .opacity(isEnabled ? 1.0 : 0.38)
                .frame(width: d, height: d)
                .modifier(LiquidGlassSurface(shape: Circle(), style: .navBarButton,
                                           showsShadow: shadowPolicy.showsShadow(in: colorScheme)))
                .contentShape(Circle())
            if usesNavSlotAlignment {
                let slot = LiquidGlassNavBarMetrics.navSlotDiameter
                circle
                    .offset(x: navEdgeOffsetX)
                    .frame(width: slot, height: slot)
                    .contentShape(Rectangle())
                    .background {
                        NagramNavEdgeSlotProbe(diameter: d, slotDiameter: slot) { offset in
                            navEdgeOffsetX = offset
                        }
                    }
                    .nagramTouchEffect(enabled: isEnabled)
            } else {
                circle
                    .nagramTouchEffect(enabled: isEnabled)
            }
        } else {
            erased
        }
    }
}

@MainActor
private struct NagramNavEdgeSlotProbe: UIViewRepresentable {
    let diameter: CGFloat
    let slotDiameter: CGFloat
    let onOffsetChange: (CGFloat) -> Void

    final class ProbeView: UIView {
        var diameter: CGFloat = 40
        var slotDiameter: CGFloat = 44
        var onOffsetChange: ((CGFloat) -> Void)?
        private var lastOffset: CGFloat?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        func report() {
            guard window != nil else { return }
            var current: UIView? = superview
            var navBar: UINavigationBar?
            var depth = 0
            while let view = current, depth < 14 {
                if let bar = view as? UINavigationBar {
                    navBar = bar
                    break
                }
                current = view.superview
                depth += 1
            }
            let offset: CGFloat
            if let navBar {
                let delta = max(0, (slotDiameter - diameter) * 0.5)
                let midX = convert(bounds, to: navBar).midX
                offset = midX < navBar.bounds.midX ? -delta : delta
            } else {
                offset = 0
            }
            guard lastOffset.map({ abs($0 - offset) > 0.1 }) ?? true else { return }
            lastOffset = offset
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, self.lastOffset == offset else { return }
                self.onOffsetChange?(offset)
            }
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView(frame: .zero)
        view.diameter = diameter
        view.slotDiameter = slotDiameter
        view.onOffsetChange = onOffsetChange
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.diameter = diameter
        uiView.slotDiameter = slotDiameter
        uiView.onOffsetChange = onOffsetChange
        uiView.report()
    }
}

/// Pure UIKit navigation-bar circular Liquid Glass icon button matching
/// `NagramSettingsBackCapsuleButton` and `NagramChatBackCapsuleButton`.
/// Used inside SwiftUI `ToolbarItem`s (e.g. Home `⚙️`, `>_`, `alarm`) on
/// iOS 16–25 when Liquid Glass is active so SwiftUI hosts it as a live
/// interactive `customView` rather than collapsing a SwiftUI `Button` into
/// a non-interactive `_UIButtonBarButton` label — guaranteeing 120fps
/// CoreAnimation `NagramHighlightGestureRecognizer` press-swell, rubber
/// stretch, radial sheen, and live press-state handoff to `PlatterTransition`.
struct NagramNavBarIconCapsuleButton: UIViewRepresentable {
    enum Icon {
        case symbol(name: String, pointSize: CGFloat, weight: UIImage.SymbolWeight)
        case templateImage(UIImage)
    }

    let icon: Icon
    var leading: Bool = false
    var diameter: CGFloat = LiquidGlassNavBarMetrics.toolbarCapsuleDiameter
    var showsGlass: Bool = true
    var suppressesShadowInLightMode: Bool = true
    var usesWallpaperTint: Bool = false
    var accessibilityId: String? = nil
    var accessibilityText: String? = nil
    var nativeMenu: (() -> UIMenu)? = nil
    let onTap: (UIView) -> Void

    final class CapsuleButton: UIButton {
        private let glassView = NagramGlassUIView()
        private let iconView = UIImageView()
        private var highlightRecognizer: NagramHighlightGestureRecognizer?
        private nonisolated(unsafe) var themeObserver: NSObjectProtocol?
        private nonisolated(unsafe) var wallpaperObserver: NSObjectProtocol?
        var diameter: CGFloat = LiquidGlassNavBarMetrics.toolbarCapsuleDiameter
        var leading: Bool = false
        private var showsGlass: Bool = true
        private var hasNativeMenu: Bool = false
        var onTap: ((UIView) -> Void)?

        override var isHighlighted: Bool {
            didSet {
                if !showsGlass {
                    iconView.alpha = isHighlighted ? 0.35 : 1.0
                } else if iconView.alpha != 1.0 {
                    iconView.alpha = 1.0
                }
            }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            clipsToBounds = false
            layer.masksToBounds = false

            glassView.cornerMode = .capsule
            glassView.showsShadow = true
            glassView.suppressesShadowInLightMode = true
            glassView.usesWallpaperTint = false
            glassView.isUserInteractionEnabled = false
            addSubview(glassView)

            iconView.contentMode = .center
            iconView.tintColor = NagramOpticsThemeBridge.primaryTextColor()
            iconView.isUserInteractionEnabled = false
            addSubview(iconView)

            let rec = NagramHighlightGestureRecognizer(target: nil, action: nil)
            rec.touchEffectView = self
            rec.glassView = glassView
            rec.sizeIncrease = NagramTouchPhysics.defaultSizeIncrease
            addGestureRecognizer(rec)
            highlightRecognizer = rec

            addTarget(self, action: #selector(handleTap), for: .touchUpInside)

            themeObserver = NotificationCenter.default.addObserver(
                forName: NagramOpticsThemeBridge.themeDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.applyThemeColors()
                }
            }
            wallpaperObserver = NotificationCenter.default.addObserver(
                forName: NagramOpticsThemeBridge.wallpaperDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.applyThemeColors()
                }
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        deinit {
            if let themeObserver {
                NotificationCenter.default.removeObserver(themeObserver)
            }
            if let wallpaperObserver {
                NotificationCenter.default.removeObserver(wallpaperObserver)
            }
        }

        func configure(
            icon: Icon,
            leading: Bool,
            diameter: CGFloat,
            showsGlass: Bool,
            suppressesShadowInLightMode: Bool,
            usesWallpaperTint: Bool,
            accessibilityId: String?,
            accessibilityText: String?,
            nativeMenu: (() -> UIMenu)?,
            onTap: @escaping (UIView) -> Void
        ) {
            if abs(self.diameter - diameter) > 0.25 {
                self.diameter = diameter
                invalidateIntrinsicContentSize()
            }
            self.leading = leading
            self.showsGlass = showsGlass
            glassView.isHidden = !showsGlass
            glassView.suppressesShadowInLightMode = suppressesShadowInLightMode
            glassView.usesWallpaperTint = usesWallpaperTint
            highlightRecognizer?.isEnabled = showsGlass
            if showsGlass {
                iconView.alpha = 1.0
                hasNativeMenu = false
                showsMenuAsPrimaryAction = false
                menu = nil
            } else if let nativeMenu {
                menu = nativeMenu()
                showsMenuAsPrimaryAction = true
                hasNativeMenu = true
            } else {
                hasNativeMenu = false
                showsMenuAsPrimaryAction = false
                menu = nil
            }
            switch icon {
            case .symbol(let name, let pointSize, let weight):
                let cfg = UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
                iconView.image = UIImage(systemName: name, withConfiguration: cfg)
            case .templateImage(let image):
                iconView.image = image.withRenderingMode(.alwaysTemplate)
            }
            self.accessibilityIdentifier = accessibilityId
            self.accessibilityLabel = accessibilityText
            self.onTap = onTap
            applyThemeColors()
            setNeedsLayout()
        }

        private func applyThemeColors() {
            if showsGlass {
                iconView.tintColor = NagramOpticsThemeBridge.primaryTextColor()
                glassView.applyColors()
            } else {
                iconView.tintColor = NagramOpticsThemeBridge.isCustomThemeActive()
                    ? NagramOpticsThemeBridge.controlTintColor()
                    : nil
            }
        }

        private func unclipNavBarAncestors() {
            var cur: UIView? = self
            var depth = 0
            while let v = cur, depth < 14 {
                if v.clipsToBounds { v.clipsToBounds = false }
                if v.layer.masksToBounds { v.layer.masksToBounds = false }
                if v is UINavigationBar { break }
                cur = v.superview
                depth += 1
            }
        }

        override var intrinsicContentSize: CGSize {
            let slot = max(diameter, LiquidGlassNavBarMetrics.navSlotDiameter)
            return CGSize(width: slot, height: slot)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                unclipNavBarAncestors()
                applyThemeColors()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            unclipNavBarAncestors()
            let d = min(diameter, bounds.width, bounds.height)
            let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
            let isLeft = leading != rtl
            let x = isLeft ? 0.0 : (bounds.width - d)
            let y = (bounds.height - d) * 0.5
            let face = CGRect(x: x, y: y, width: d, height: d)
            glassView.frame = face
            iconView.frame = face
        }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            let pad = max(0, (44.0 - min(bounds.width, bounds.height)) * 0.5)
            return bounds.insetBy(dx: -pad, dy: -pad).contains(point)
        }

        @objc private func handleTap() {
            guard !hasNativeMenu else { return }
            onTap?(self)
        }
    }

    func makeUIView(context: Context) -> CapsuleButton {
        let slot = max(diameter, LiquidGlassNavBarMetrics.navSlotDiameter)
        let button = CapsuleButton(frame: CGRect(x: 0, y: 0, width: slot, height: slot))
        button.configure(
            icon: icon,
            leading: leading,
            diameter: diameter,
            showsGlass: showsGlass,
            suppressesShadowInLightMode: suppressesShadowInLightMode,
            usesWallpaperTint: usesWallpaperTint,
            accessibilityId: accessibilityId,
            accessibilityText: accessibilityText,
            nativeMenu: nativeMenu,
            onTap: onTap
        )
        return button
    }

    func updateUIView(_ uiView: CapsuleButton, context: Context) {
        uiView.configure(
            icon: icon,
            leading: leading,
            diameter: diameter,
            showsGlass: showsGlass,
            suppressesShadowInLightMode: suppressesShadowInLightMode,
            usesWallpaperTint: usesWallpaperTint,
            accessibilityId: accessibilityId,
            accessibilityText: accessibilityText,
            nativeMenu: nativeMenu,
            onTap: onTap
        )
    }
}

/// Wraps a top navigation bar text button (e.g. Cancel, Done, Edit, Select All)
/// in a `44pt`-tall Liquid Glass capsule on iOS < 26 when `liquidGlassLegacyEnabled`
/// is ON, matching Nagram-iOS `GlassBarButtonComponent` height 1:1.
struct LiquidGlassNavBarPillChrome: ViewModifier {
    var shadowPolicy: LiquidGlassNavBarShadowPolicy = .noneInLightMode
    var foregroundTint: Color? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage(LiquidGlassChromeSizeSettings.defaultsKey) private var compact40ptEnabled: Bool = false
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""

    func body(content: Content) -> some View {
        let _ = chatThemeId
        let _ = compact40ptEnabled
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            erased
        } else if glassEnabled {
            erased
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(foregroundTint ?? Color(NagramOpticsThemeBridge.primaryTextColor()))
                .opacity(isEnabled ? 1.0 : 0.38)
                .padding(.horizontal, 14)
                .frame(height: LiquidGlassNavBarMetrics.toolbarCapsuleDiameter)
                .modifier(LiquidGlassSurface(
                    shape: Capsule(),
                    style: .navBarButton,
                    showsShadow: shadowPolicy.showsShadow(in: colorScheme)
                ))
                .contentShape(Capsule())
                .nagramTouchEffect(enabled: isEnabled)
        } else {
            erased
        }
    }
}

/// Shared silky critically-damped motion tokens matching Nagram-iOS and the
/// home sidebar's `0.36s` folder accordion (immediate launch, velvety settle,
/// zero harsh bounce).
enum NagramMotion {
    static let smoothFold: Animation = .spring(response: 0.36, dampingFraction: 0.94)
}

/// Compact Liquid Glass pill chrome for inline `Section` header action buttons
/// (e.g. "Edit", "Done", "Refresh") on iOS 16–25 when `liquidGlassLegacyEnabled`
/// is ON. Sized to `26pt` tall so it aligns with section-header controls without
/// inflating grouped list headers; falls back cleanly to the caller's native style
/// on iOS 26+ or when Liquid Glass is OFF.
struct LiquidGlassSectionHeaderPillChrome: ViewModifier {
    var foregroundTint: Color? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""

    func body(content: Content) -> some View {
        let _ = chatThemeId
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            erased
        } else if glassEnabled {
            erased
                .font(.system(size: 12, weight: .medium))
                .fontWeight(.medium)
                .textCase(nil)
                .foregroundStyle(foregroundTint ?? Color(NagramOpticsThemeBridge.primaryTextColor()))
                .opacity(isEnabled ? 1.0 : 0.38)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .modifier(LiquidGlassSurface(
                    shape: Capsule(),
                    style: .navBarButton,
                    showsShadow: colorScheme != .light
                ))
                .contentShape(Capsule())
                .nagramTouchEffect(enabled: isEnabled)
        } else {
            erased
        }
    }
}

/// Compact `28×28pt` circular Liquid Glass chrome for inline `Section` header
/// icon buttons (e.g. New Folder, section collapse chevrons) on iOS 16–25.
struct LiquidGlassSectionHeaderIconChrome: ViewModifier {
    var diameter: CGFloat = 28
    var foregroundTint: Color? = nil
    var fallbackFill: Color? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""

    func body(content: Content) -> some View {
        let _ = chatThemeId
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            fallbackView(erased)
        } else if glassEnabled {
            erased
                .foregroundStyle(foregroundTint ?? Color(NagramOpticsThemeBridge.primaryTextColor()))
                .opacity(isEnabled ? 1.0 : 0.38)
                .frame(width: diameter, height: diameter)
                .modifier(LiquidGlassSurface(
                    shape: Circle(),
                    style: .navBarButton,
                    showsShadow: colorScheme != .light
                ))
                .contentShape(Circle())
                .nagramTouchEffect(enabled: isEnabled)
        } else {
            fallbackView(erased)
        }
    }

    @ViewBuilder
    private func fallbackView(_ content: AnyView) -> some View {
        if let fallbackFill {
            content
                .frame(width: diameter, height: diameter)
                .background(fallbackFill)
                .clipShape(Circle())
        } else {
            content
        }
    }
}

/// Native iOS 16 `Layout` that hugs its child's natural (untruncated) width
/// whenever `idealWidth <= maxWidth`, and only clamps to `maxWidth` (triggering
/// ellipsis truncation) when the widest line actually exceeds `maxWidth`.
/// Unlike `.frame(maxWidth:)`, it never greedily stretches a short/medium
/// title capsule to `maxWidth`.
private struct MaxWidthHuggingLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let cap = min(proposal.width ?? maxWidth, maxWidth)
        let ideal = child.sizeThatFits(ProposedViewSize(width: nil, height: proposal.height))
        if ideal.width <= cap {
            return CGSize(width: ideal.width, height: ideal.height)
        }
        return child.sizeThatFits(ProposedViewSize(width: cap, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        child.place(
            at: CGPoint(x: bounds.midX, y: bounds.midY),
            anchor: .center,
            proposal: ProposedViewSize(bounds.size)
        )
    }
}

/// Wraps the chat page's central multi-line title block (session title +
/// model/group row + provider/thinking row) in ONE unified, horizontally
/// centered Liquid Glass capsule on iOS 16–18 (Telegram chat header style).
///
/// Width hugs the widest visible line plus horizontal padding (via
/// `MaxWidthHuggingLayout`) and caps at `maxWidth` so long titles truncate
/// cleanly without overlapping side buttons. No-op on iOS 26+ or when OFF.
struct LiquidGlassNavTitleCapsule: ViewModifier {
    let maxWidth: CGFloat
    var legacyTopPadding: CGFloat = 6
    var decoration: AnyView? = nil
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true

    func body(content: Content) -> some View {
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            erased.frame(maxWidth: maxWidth)
        } else if glassEnabled {
            MaxWidthHuggingLayout(maxWidth: maxWidth) {
                erased
                    .padding(.horizontal, 12)
                    .frame(height: LiquidGlassNavBarMetrics.chatCapsuleHeight, alignment: .center)
            }
            .background {
                // Between the material and the labels; never changes layout or hits.
                decoration?
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .modifier(LiquidGlassSurface(shape: Capsule(), style: .navBarButton))
            .nagramTouchEffect()
        } else {
            erased
                .padding(.top, ProcessInfo.processInfo.isiOSAppOnMac ? 0 : legacyTopPadding)
                .frame(maxWidth: maxWidth)
        }
    }
}

// MARK: - UIKit Liquid Glass Disc (for UIKit-hosted bar buttons like ChatTrailingMenuButton)

/// Lightweight UIKit equivalent of `LiquidGlassSurface(shape: Circle(), style: .navBarButton)`.
/// Modeled on Telegram's `GlassBackgroundView`: `UIVisualEffectView` + inner
/// specular gradient + masked Fresnel rim `CAGradientLayer` + outer drop shadow.
final class LiquidGlassUIKitDiscView: UIView {
    private let glassView = NagramGlassUIView()

    var backingGlassView: NagramGlassUIView { glassView }

    var usesWallpaperTint: Bool {
        get { glassView.usesWallpaperTint }
        set { glassView.usesWallpaperTint = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = false

        glassView.cornerMode = .capsule
        glassView.showsShadow = true
        addSubview(glassView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        glassView.frame = bounds
    }
}

// MARK: - Interactive Pop Gesture Restorer (for custom glass back button on iOS < 26)

/// Fires a single `.light` impact haptic when UIKit's native left-edge
/// `interactivePopGestureRecognizer` commits a pop (never on cancel, never on
/// programmatic pops), matching `ChatSwipeBackDriver`'s committed page-swipe
/// feedback across both Chat ↔ Home and Settings subpages.
@MainActor
final class NativeInteractivePopHapticBridge: NSObject {
    private static let bridges = NSMapTable<UIGestureRecognizer, NativeInteractivePopHapticBridge>.weakToStrongObjects()

    weak var nav: UINavigationController?
    private let feedback = UIImpactFeedbackGenerator(style: .light)
    private var boundCoordinatorId: ObjectIdentifier?
    private var firedCoordinatorId: ObjectIdentifier?

    static func attachIfNeeded(to nav: UINavigationController) {
        guard let pop = nav.interactivePopGestureRecognizer else { return }
        if let existing = bridges.object(forKey: pop) {
            existing.nav = nav
            return
        }
        let bridge = NativeInteractivePopHapticBridge()
        bridge.nav = nav
        bridges.setObject(bridge, forKey: pop)
        pop.addTarget(bridge, action: #selector(handlePopGesture(_:)))
    }

    @objc private func handlePopGesture(_ recognizer: UIGestureRecognizer) {
        switch recognizer.state {
        case .began:
            feedback.prepare()
            bindCurrentTransitionCoordinatorIfNeeded()
        case .changed:
            bindCurrentTransitionCoordinatorIfNeeded()
        case .ended:
            bindCurrentTransitionCoordinatorIfNeeded()
        case .cancelled, .failed:
            boundCoordinatorId = nil
        default:
            break
        }
    }

    private func bindCurrentTransitionCoordinatorIfNeeded() {
        guard let coordinator = nav?.transitionCoordinator else { return }
        let cid = ObjectIdentifier(coordinator)
        guard boundCoordinatorId != cid else { return }
        boundCoordinatorId = cid
        coordinator.notifyWhenInteractionChanges { [weak self] context in
            MainActor.assumeIsolated {
                guard let self, !context.isCancelled else { return }
                self.fireOnce(for: cid)
            }
        }
        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !context.isCancelled {
                    self.fireOnce(for: cid)
                }
                if self.boundCoordinatorId == cid {
                    self.boundCoordinatorId = nil
                }
            }
        }
    }

    private func fireOnce(for coordinatorId: ObjectIdentifier) {
        guard firedCoordinatorId != coordinatorId else { return }
        firedCoordinatorId = coordinatorId
        feedback.impactOccurred()
    }
}

/// Re-enables `UINavigationController.interactivePopGestureRecognizer` when a
/// pushed page hides the system back button to draw a custom Liquid Glass back
/// circle. Explicitly guards `viewControllers.count > 1` so swiping on the root
/// view controller can never freeze the navigation stack.
struct LiquidGlassInteractivePopRestorer: UIViewRepresentable {
    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var navController: UINavigationController?
        weak var owningVC: UIViewController?
        weak var previousDelegate: UIGestureRecognizerDelegate?
        private var barHiddenObservation: NSKeyValueObservation?
        private var barHiddenRehideScheduled = false

        private static func pushedController(for vc: UIViewController, in nav: UINavigationController) -> UIViewController {
            var cursor: UIViewController? = vc
            while let current = cursor {
                if nav.viewControllers.contains(where: { $0 === current }) {
                    return current
                }
                cursor = current.parent
            }
            return vc
        }

        func attach(to view: UIView) {
            var responder: UIResponder? = view.next
            while let r = responder {
                if let vc = r as? UIViewController, let nav = vc.navigationController {
                    let pushed = Self.pushedController(for: vc, in: nav)
                    owningVC = pushed
                    if navController !== nav {
                        detachObservations()
                        navController = nav
                        if let pop = nav.interactivePopGestureRecognizer {
                            previousDelegate = pop.delegate
                            pop.delegate = self
                            pop.isEnabled = true
                        }
                        NativeInteractivePopHapticBridge.attachIfNeeded(to: nav)
                        // Defense-in-depth: if any child hosting controller or
                        // sheet dismissal resurfaces the hidden UINavigationBar
                        // while this custom-glass chat page is resting at the
                        // top of the stack, re-hide it so the transparent bar
                        // can never swallow `<` / `...` touches.
                        barHiddenObservation = nav.navigationBar.observe(\.isHidden, options: [.new]) { [weak self] _, _ in
                            DispatchQueue.main.async {
                                MainActor.assumeIsolated {
                                    self?.enforceHiddenNavBarIfRestingTop()
                                }
                            }
                        }
                    }
                    enforceHiddenNavBarIfRestingTop()
                    return
                }
                responder = r.next
            }
        }

        private func enforceHiddenNavBarIfRestingTop() {
            guard !barHiddenRehideScheduled,
                  let nav = navController,
                  let owner = owningVC,
                  nav.transitionCoordinator == nil,
                  nav.topViewController === owner,
                  owner.presentedViewController == nil,
                  nav.presentedViewController == nil,
                  (!nav.isNavigationBarHidden || !nav.navigationBar.isHidden) else {
                return
            }
            barHiddenRehideScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.barHiddenRehideScheduled = false
                guard let nav = self.navController,
                      let owner = self.owningVC,
                      nav.transitionCoordinator == nil,
                      nav.topViewController === owner,
                      owner.presentedViewController == nil,
                      nav.presentedViewController == nil,
                      (!nav.isNavigationBarHidden || !nav.navigationBar.isHidden) else {
                    return
                }
                nav.setNavigationBarHidden(true, animated: false)
            }
        }

        private func detachObservations() {
            barHiddenObservation?.invalidate()
            barHiddenObservation = nil
            barHiddenRehideScheduled = false
        }

        func detach() {
            detachObservations()
            if let pop = navController?.interactivePopGestureRecognizer, pop.delegate === self {
                pop.delegate = previousDelegate
            }
            navController = nil
            owningVC = nil
            previousDelegate = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let nav = navController else { return false }
            let depth = nav.viewControllers.count
            let transitioning = nav.transitionCoordinator != nil
            let canBegin = depth > 1 && !transitioning
            Logger(subsystem: "com.minismod", category: "ChatBack").info(
                "native edge gate allow=\(canBegin) depth=\(depth) transitioning=\(transitioning)"
            )
            return canBegin
        }
    }

    final class AnchorView: UIView {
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
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AnchorView {
        let v = AnchorView()
        v.isHidden = true
        v.isUserInteractionEnabled = false
        v.onAttach = { [weak coordinator = context.coordinator] view in
            coordinator?.attach(to: view)
        }
        v.onDetach = { [weak coordinator = context.coordinator] in
            coordinator?.detach()
        }
        return v
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        if uiView.window != nil {
            context.coordinator.attach(to: uiView)
        }
    }

    static func dismantleUIView(_ uiView: AnchorView, coordinator: Coordinator) {
        coordinator.detach()
    }
}

// MARK: - Sheet Liquid Glass Backdrop (iOS 16–25)

/// Reveal the backing of an opted-in glass sheet without changing row fills.
/// Keep the native list background when glass is off, on iOS 26+, or when
/// accessibility requires an opaque surface. Apply this to the list itself.
struct LiquidGlassSheetListBackground: ViewModifier {
    var enabled = true
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else if enabled {
            content.scrollContentBackground(glassEnabled && !reduceTransparency ? .hidden : .automatic)
        } else {
            content
        }
    }
}

/// Gives a presented `.sheet` a translucent frosted Liquid Glass backdrop on
/// iOS 16–25 when `liquidGlassLegacyEnabled` is ON. Uses `.presentationBackground`
/// on iOS 16.4+ and a UIKit visual-effect fallback on iOS 16.0–16.3. No-op on
/// iOS 26+ or when Liquid Glass is OFF.
struct LiquidGlassSheetChrome: ViewModifier {
    var installsTopFeather: Bool = false
    var usesPageBackgroundFeather: Bool = false
    var usesHomeWallpaperFeather: Bool = false
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false
    @ObservedObject private var themeStore = AppThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.chatWallpaperTintEnabled) private var chatWallpaperTintEnabled

    private var usesChatWallpaperTint: Bool {
        let _ = wallpaperId
        let _ = wallpaperDimPercent
        return chatWallpaperTintEnabled
            && !usesHomeWallpaperFeather
            && NagramOpticsThemeBridge.hasActiveWallpaper()
    }

    func body(content: Content) -> some View {
        // Erase the sheet's root `NavigationStack` generic tree ONCE before
        // availability/toggle branching so Release WMO (`-O`) never multiplies
        // huge view hierarchies (e.g. `SettingsSheet`, `UnifiedModelPicker`)
        // across 5 conditional branches and stalls `swift-frontend`.
        let theme = themeStore.current
        let chatWallpaperTint = usesChatWallpaperTint
        let erased = AnyView(
            content
                .environment(\.appTheme, theme)
                .tint(theme.isDefault ? nil : theme.controlTint)
        )
        if #available(iOS 26.0, *) {
            erased
        } else if glassEnabled {
            let listAware = erased
                .scrollContentBackground(chatWallpaperTint ? .hidden : .automatic)
                .background(ChatSheetWallpaperSurfaceHelper(
                    usesChatWallpaperTint: chatWallpaperTint,
                    wallpaperId: wallpaperId,
                    wallpaperDimPercent: wallpaperDimPercent,
                    colorScheme: colorScheme
                ))
            if #available(iOS 17.0, *) {
                listAware
                    .modifier(NagramSettingsChrome(
                        installsTopFeather: installsTopFeather,
                        enablesTrailingHost: false,
                        usesPageBackgroundFeather: usesPageBackgroundFeather,
                        usesHomeWallpaperFeather: usesHomeWallpaperFeather,
                        usesChatWallpaperTint: chatWallpaperTint
                    ))
                    .presentationBackground { sheetGlassBackdrop }
                    .presentationCornerRadius(LiquidGlassSheetMetrics.cornerRadius)
            } else if #available(iOS 16.4, *) {
                // On iOS 16.4–16.7, a `NavigationStack` inside a `.sheet` paints
                // an opaque `systemBackground` on its inner hosting controller,
                // hiding `.presentationBackground`. Clear the inner navigation
                // stack host backgrounds so the frosted glass shines through.
                listAware
                    .modifier(NagramSettingsChrome(
                        installsTopFeather: installsTopFeather,
                        enablesTrailingHost: false,
                        usesPageBackgroundFeather: usesPageBackgroundFeather,
                        usesHomeWallpaperFeather: usesHomeWallpaperFeather,
                        usesChatWallpaperTint: chatWallpaperTint
                    ))
                    .presentationBackground { sheetGlassBackdrop }
                    .presentationCornerRadius(LiquidGlassSheetMetrics.cornerRadius)
                    .background(LegacySheetGlassBackdropHelper(
                        installsBlurView: false,
                        usesChatWallpaperTint: chatWallpaperTint
                    ))
            } else {
                listAware
                    .modifier(NagramSettingsChrome(
                        installsTopFeather: installsTopFeather,
                        enablesTrailingHost: false,
                        usesPageBackgroundFeather: usesPageBackgroundFeather,
                        usesHomeWallpaperFeather: usesHomeWallpaperFeather,
                        usesChatWallpaperTint: chatWallpaperTint
                    ))
                    .background(LegacySheetGlassBackdropHelper(
                        installsBlurView: true,
                        reduceTransparency: reduceTransparency,
                        usesChatWallpaperTint: chatWallpaperTint
                    ))
            }
        } else {
            erased
        }
    }

    @ViewBuilder
    private var sheetGlassBackdrop: some View {
        let _ = chatThemeId
        let _ = wallpaperId
        let _ = homeWallpaperEnabled
        let theme = themeStore.current
        let isDark = (colorScheme == .dark)
        let wallpaperTint: UIColor? = usesChatWallpaperTint
            ? NagramOpticsThemeBridge.activeWallpaperTintColor(isDark)
            : nil
        ZStack {
            if usesHomeWallpaperFeather && NagramOpticsThemeBridge.hasActiveHomeWallpaper() {
                Color.clear
            } else if let wallpaperTint {
                if reduceTransparency {
                    Color(wallpaperTint.withAlphaComponent(1.0))
                } else {
                    Rectangle().fill(.ultraThinMaterial)
                    Color(wallpaperTint)
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(isDark ? 0.05 : 0.14), location: 0.0),
                            .init(color: .white.opacity(isDark ? 0.01 : 0.03), location: 0.45),
                            .init(color: .white.opacity(isDark ? 0.03 : 0.07), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            } else if reduceTransparency {
                Color(NagramOpticsThemeBridge.groupedPageBackground())
            } else {
                Rectangle().fill(.ultraThinMaterial)
                if !theme.isDefault {
                    theme.groupedPageBg
                        .opacity(isDark ? 0.56 : 0.62)
                }
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(isDark ? 0.08 : 0.32), location: 0.0),
                        .init(color: .white.opacity(isDark ? 0.01 : 0.08), location: 0.45),
                        .init(color: .white.opacity(isDark ? 0.04 : 0.16), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }
}

/// Marks the presented sheet root view so `AppThemeGroupedSurfaceStyler`
/// tints inset-grouped `List` / `Form` cards inside chat-scoped sheets with
/// the active chat wallpaper family across iOS 16–25.
private struct ChatSheetWallpaperSurfaceHelper: UIViewRepresentable {
    var usesChatWallpaperTint: Bool
    var wallpaperId: String
    var wallpaperDimPercent: Int
    var colorScheme: ColorScheme

    final class ProbeView: UIView {
        private weak var markedRoot: UIView?
        private var refreshPending = false
        private var dismantled = false
        var usesChatWallpaperTint = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                clearMark()
            } else {
                scheduleRefresh()
            }
        }

        func scheduleRefresh() {
            guard window != nil, !refreshPending, !dismantled else { return }
            refreshPending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.refreshPending = false
                self.applyMark()
            }
        }

        private func applyMark() {
            guard !dismantled, let window else { return }
            var responder: UIResponder? = next
            while let current = responder {
                if let vc = current as? UIViewController,
                   vc.presentingViewController?.presentedViewController === vc,
                   let root = vc.viewIfLoaded, root.window === window,
                   isDescendant(of: root) {
                    if markedRoot !== root {
                        clearMark()
                        markedRoot = root
                    }
                    AppThemeGroupedSurfaceStyler.setChatWallpaperTintedSheet(usesChatWallpaperTint, on: root)
                    return
                }
                responder = current.next
            }
            clearMark()
        }

        func clearMark() {
            if let root = markedRoot {
                AppThemeGroupedSurfaceStyler.setChatWallpaperTintedSheet(false, on: root)
            }
            markedRoot = nil
        }

        func dismantle() {
            dismantled = true
            clearMark()
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.usesChatWallpaperTint = usesChatWallpaperTint
        view.isHidden = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        _ = wallpaperId
        _ = wallpaperDimPercent
        _ = colorScheme
        view.usesChatWallpaperTint = usesChatWallpaperTint
        view.scheduleRefresh()
    }

    static func dismantleUIView(_ view: ProbeView, coordinator: ()) {
        view.dismantle()
    }
}

/// iOS 16 fallback for translucent glass sheets: clears opaque `UINavigationController`
/// / child `UIHostingController` backgrounds so frosted glass shines through, and
/// installs a `UIVisualEffectView` on iOS 16.0–16.3 where `.presentationBackground`
/// is unavailable.
private struct LegacySheetGlassBackdropHelper: UIViewRepresentable {
    var installsBlurView: Bool
    var reduceTransparency = false
    var usesChatWallpaperTint = false

    final class BackdropProbe: UIView {
        private struct SavedBackground {
            weak var view: UIView?
            let color: UIColor?
        }

        private weak var backdropRoot: UIView?
        private weak var styledSheetPresentation: UISheetPresentationController?
        private var savedSheetCornerRadius: CGFloat?
        private var hasSavedSheetCornerRadius = false
        private var backdrop: UIVisualEffectView?
        private var savedBackgrounds: [ObjectIdentifier: SavedBackground] = [:]
        private var refreshPending = false
        private var dismantled = false
        var installsBlurView = true
        var reduceTransparency = false
        var usesChatWallpaperTint = false {
            didSet {
                guard oldValue != usesChatWallpaperTint else { return }
                scheduleRefresh()
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                restoreBackdrop()
            } else {
                scheduleRefresh()
            }
        }

        func scheduleRefresh() {
            guard window != nil, !refreshPending, !dismantled else { return }
            refreshPending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.refreshPending = false
                self.refreshBackdrop()
            }
        }

        private func refreshBackdrop() {
            guard !dismantled, let window else { return }
            // UIKit children can report an inherited presenting controller.
            // Only use the controller that was itself presented, and never
            // fall back to the app's root if presentation isn't in place yet.
            var responder: UIResponder? = next
            while let current = responder {
                if let vc = current as? UIViewController,
                   vc.presentingViewController?.presentedViewController === vc,
                   let root = vc.viewIfLoaded, root.window === window,
                   isDescendant(of: root) {
                    applyBackdrop(to: vc, root: root)
                    return
                }
                responder = current.next
            }
            restoreBackdrop()
        }

        private func applyBackdrop(to controller: UIViewController, root: UIView) {
            if backdropRoot !== root {
                restoreBackdrop()
                backdropRoot = root
            }
            if let sheet = controller.sheetPresentationController {
                if styledSheetPresentation !== sheet {
                    styledSheetPresentation = sheet
                    savedSheetCornerRadius = sheet.preferredCornerRadius
                    hasSavedSheetCornerRadius = true
                }
                if sheet.preferredCornerRadius != LiquidGlassSheetMetrics.cornerRadius {
                    sheet.preferredCornerRadius = LiquidGlassSheetMetrics.cornerRadius
                }
            }
            clearBackgrounds(in: controller, within: root)
            guard installsBlurView else {
                backdrop?.removeFromSuperview()
                backdrop = nil
                return
            }

            let backing = backdrop ?? UIVisualEffectView(effect: nil)
            if backing.superview !== root {
                backing.frame = root.bounds
                backing.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                backing.isUserInteractionEnabled = false
                backing.accessibilityElementsHidden = true
                root.insertSubview(backing, at: 0)
                backdrop = backing
            }
            let isDark = traitCollection.userInterfaceStyle == .dark
            let wallpaperTint = usesChatWallpaperTint
                ? NagramOpticsThemeBridge.activeWallpaperTintColor(isDark).map { $0.resolvedColor(with: traitCollection) }
                : nil
            if reduceTransparency {
                backing.effect = nil
                backing.backgroundColor = wallpaperTint
                    ?? NagramOpticsThemeBridge.groupedPageBackground().resolvedColor(with: traitCollection)
            } else {
                if let wallpaperTint {
                    backing.backgroundColor = wallpaperTint.withAlphaComponent(isDark ? 0.82 : 0.80)
                } else {
                    backing.backgroundColor = NagramOpticsThemeBridge.isCustomThemeActive()
                        ? NagramOpticsThemeBridge.groupedPageBackground().withAlphaComponent(0.55)
                        : .clear
                }
                if backing.effect == nil {
                    backing.effect = UIBlurEffect(style: .systemUltraThinMaterial)
                }
            }
        }

        private func clearBackgrounds(in controller: UIViewController, within root: UIView) {
            if let view = controller.viewIfLoaded, view === root || view.isDescendant(of: root),
               view.backgroundColor != .clear {
                let key = ObjectIdentifier(view)
                savedBackgrounds[key] = SavedBackground(view: view, color: view.backgroundColor)
                view.backgroundColor = .clear
            }
            for child in controller.children {
                clearBackgrounds(in: child, within: root)
            }
        }

        private func restoreBackdrop() {
            backdrop?.removeFromSuperview()
            backdrop = nil
            if hasSavedSheetCornerRadius, let sheet = styledSheetPresentation {
                sheet.preferredCornerRadius = savedSheetCornerRadius
            }
            styledSheetPresentation = nil
            savedSheetCornerRadius = nil
            hasSavedSheetCornerRadius = false
            for snapshot in savedBackgrounds.values {
                guard let view = snapshot.view, view.backgroundColor == .clear else { continue }
                view.backgroundColor = snapshot.color
            }
            savedBackgrounds.removeAll()
            backdropRoot = nil
        }

        func dismantle() {
            dismantled = true
            restoreBackdrop()
        }
    }

    func makeUIView(context: Context) -> BackdropProbe {
        let view = BackdropProbe()
        view.installsBlurView = installsBlurView
        view.reduceTransparency = reduceTransparency
        view.usesChatWallpaperTint = usesChatWallpaperTint
        view.isHidden = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: BackdropProbe, context: Context) {
        view.installsBlurView = installsBlurView
        view.reduceTransparency = reduceTransparency
        view.usesChatWallpaperTint = usesChatWallpaperTint
        view.scheduleRefresh()
    }

    static func dismantleUIView(_ view: BackdropProbe, coordinator: ()) {
        view.dismantle()
    }
}

// MARK: - Reusable Floating Control Surface (Media Viewers, Banners, HUDs)

/// Drop-in Liquid Glass surface for floating circular/capsule/rounded controls
/// (media viewer buttons, gallery pills, download banners). On iOS 26+ uses
/// native `.glassEffect`; on iOS 16–25 uses `LiquidGlassSurface` when enabled
/// and falls back cleanly to `fallbackMaterial` when disabled.
struct LiquidGlassFloatingSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var style: LiquidGlassStyle = .floatingButton
    var fallbackMaterial: Material = .ultraThinMaterial
    var shadowCornerRadius: CGFloat? = nil
    var interactiveOnModernOS: Bool = true
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true

    func body(content: Content) -> some View {
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            if interactiveOnModernOS {
                erased
                    .glassEffect(.regular.interactive(), in: shape)
                    .contentShape(shape)
            } else {
                erased
                    .glassEffect(.regular, in: shape)
            }
        } else if glassEnabled {
            erased
                .clipShape(shape)
                .modifier(LiquidGlassSurface(
                    shape: shape,
                    style: style,
                    shadowCornerRadius: shadowCornerRadius
                ))
                .contentShape(shape)
                .nagramTouchEffect(enabled: interactiveOnModernOS)
        } else {
            erased
                .background(fallbackMaterial, in: shape)
                .contentShape(shape)
        }
    }
}

// MARK: - Nagram Sheet CTA Pills (50pt) & Floating Action Circles (48pt)

/// Full-width Nagram-style primary pill CTA button (`50pt` height, full `Capsule()`)
/// matching Nagram's bottom prominent sheet action button ("Copy Link" / "Delete").
struct LiquidGlassProminentPillButtonStyle: ButtonStyle {
    var tint: Color = .accentColor
    var foreground: Color = .white
    @Environment(\.isEnabled) private var isEnabled
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true

    private var usesNagramLift: Bool {
        if #available(iOS 26.0, *) { return false }
        return glassEnabled && isEnabled
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: LiquidGlassSheetMetrics.ctaHeight)
            .background {
                Capsule()
                    .fill(tint.gradient)
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.8)
                    }
                    .shadow(color: tint.opacity(0.28), radius: 12, y: 4)
            }
            .contentShape(Capsule())
            .nagramTouchEffect(sizeIncrease: 14, enabled: usesNagramLift)
            .scaleEffect(!usesNagramLift && configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1.0) : 0.45)
            .animation(.spring(response: 0.30, dampingFraction: 0.84), value: configuration.isPressed)
    }
}

/// Full-width Nagram-style secondary glass pill button (`50pt` height, full `Capsule()`)
/// paired beneath a prominent sheet CTA button.
struct LiquidGlassSecondaryPillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""

    private var usesNagramLift: Bool {
        if #available(iOS 26.0, *) { return false }
        return glassEnabled && isEnabled
    }

    func makeBody(configuration: Configuration) -> some View {
        let _ = chatThemeId
        configuration.label
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Color(NagramOpticsThemeBridge.primaryTextColor()))
            .frame(maxWidth: .infinity)
            .frame(height: LiquidGlassSheetMetrics.ctaHeight)
            .modifier(LiquidGlassFloatingSurface(
                shape: Capsule(),
                style: .navBarButton,
                fallbackMaterial: .regularMaterial,
                interactiveOnModernOS: true
            ))
            .contentShape(Capsule())
            .scaleEffect(!usesNagramLift && configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1.0) : 0.45)
            .animation(.spring(response: 0.30, dampingFraction: 0.84), value: configuration.isPressed)
    }
}

/// Independent floating circular Liquid Glass action button (`48×48pt`),
/// matching Nagram's bottom selection & share action bar circles floating
/// directly over page content with no rectangular backing panel.
struct LiquidGlassFloatingActionCircle: View {
    let systemName: String
    var foregroundColor: Color? = nil
    var isDisabled: Bool = false
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""

    var body: some View {
        let _ = chatThemeId
        let resolvedForeground = foregroundColor ?? Color(NagramOpticsThemeBridge.primaryTextColor())
        Image(systemName: systemName)
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(isDisabled ? Color(NagramOpticsThemeBridge.tertiaryTextColor()) : resolvedForeground)
            .frame(
                width: LiquidGlassSheetMetrics.actionCircleDiameter,
                height: LiquidGlassSheetMetrics.actionCircleDiameter
            )
            .modifier(LiquidGlassSurface(shape: Circle(), style: .floatingButton))
            .contentShape(Circle())
            .nagramTouchEffect(enabled: !isDisabled)
            .opacity(isDisabled ? 0.5 : 1.0)
    }
}

// MARK: - Nagram Capsule Segmented Control (Shared across Settings & Forms)

/// Shared Nagram-style capsule segmented control for iOS 16–25 Liquid Glass:
/// Both `.pageHeader` (Backup & Restore, Logs) and `.inline` (Reasoning
/// Intensity, Usage, Import Method) share the sleek `40pt` / `20pt` continuous
/// capsule geometry (`3pt` track padding, `34pt` / `17pt` concentric sliding
/// thumb, `13.5pt` label) so page-level and card-level switchers never look
/// oversized.
struct LiquidGlassSegmentedControl<Option: Hashable>: View {
    enum Size {
        case pageHeader
        case inline

        var trackHeight: CGFloat {
            switch self {
            case .pageHeader: return 40
            case .inline: return 40
            }
        }

        var trackPadding: CGFloat {
            switch self {
            case .pageHeader: return 3
            case .inline: return 3
            }
        }

        var fontSize: CGFloat {
            switch self {
            case .pageHeader: return 13.5
            case .inline: return 13.5
            }
        }
    }

    struct Segment: Identifiable {
        let option: Option
        let title: LocalizedStringKey
        var id: Option { option }
    }

    @Binding var selection: Option
    let segments: [Segment]
    var size: Size = .pageHeader
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var appTheme
    @Environment(\.chatWallpaperTintEnabled) private var chatWallpaperTintEnabled
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false
    @StateObject private var thumbDriver = LiquidGlassSegmentedThumbDriver()
    @State private var optimisticIndex: Int? = nil

    private var selectedIndex: Int? {
        segments.firstIndex(where: { $0.option == selection })
    }

    private var activeIndex: Int? {
        if let optimisticIndex, optimisticIndex >= 0, optimisticIndex < segments.count {
            return optimisticIndex
        }
        return selectedIndex
    }

    var body: some View {
        let _ = wallpaperId
        let _ = homeWallpaperEnabled
        let outerRadius = size.trackHeight * 0.5
        let innerRadius = max(8, outerRadius - size.trackPadding)
        let trackShape = RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
        let isDark = colorScheme == .dark
        let wallpaperTint: UIColor? = chatWallpaperTintEnabled
            ? NagramOpticsThemeBridge.activeWallpaperTintColor(isDark)
            : nil
        // Use translucent glass surfaces in dark & custom themes so both the
        // outer capsule trough and the elevated sliding thumb keep clear
        // separation over `groupedPageBg` AND inside `groupedCardBg` cards
        // (mapping thumb to `groupedCardBg` made it disappear on non-default
        // dark cards such as Night Tinted, while `fieldBg` matched light
        // `groupedPageBg` almost identically).
        let trackFill: Color = {
            if let wp = wallpaperTint {
                return Color(wp).opacity(isDark ? 0.34 : 0.42)
            }
            return isDark
                ? Color.white.opacity(0.10)
                : (appTheme.isDefault
                    ? Color(uiColor: .secondarySystemFill).opacity(0.80)
                    : Color.black.opacity(0.08))
        }()
        let trackStroke: Color = {
            if wallpaperTint != nil {
                return isDark ? Color.white.opacity(0.18) : Color.white.opacity(0.42)
            }
            return isDark
                ? Color.white.opacity(0.15)
                : Color.black.opacity(appTheme.isDefault ? 0.08 : 0.09)
        }()
        let thumbFillUIColor: UIColor = {
            if let wp = wallpaperTint {
                return wp.withAlphaComponent(isDark ? 0.72 : 0.88)
            }
            return isDark
                ? UIColor(white: 1.0, alpha: 0.24)
                : (appTheme.isDefault
                    ? UIColor.secondarySystemGroupedBackground
                    : UIColor(white: 1.0, alpha: 0.94))
        }()
        let thumbStrokeUIColor: UIColor = {
            if wallpaperTint != nil {
                return isDark ? UIColor(white: 1.0, alpha: 0.24) : UIColor(white: 1.0, alpha: 0.55)
            }
            return isDark
                ? UIColor(white: 1.0, alpha: 0.22)
                : UIColor(white: 0.0, alpha: appTheme.isDefault ? 0.07 : 0.08)
        }()
        let thumbShadowUIColor: UIColor = isDark
            ? UIColor(white: 0.0, alpha: 0.34)
            : UIColor(white: 0.0, alpha: appTheme.isDefault ? 0.10 : 0.12)

        ZStack(alignment: .leading) {
            // Pure UIKit render-server GPU sliding thumb (`CASpringAnimation` on
            // `CALayer.position`): runs at locked 120Hz on backboardd, completely
            // immune to main-thread SwiftUI List diffs or store updates.
            LiquidGlassSegmentedThumbView(
                driver: thumbDriver,
                selectedIndex: activeIndex ?? 0,
                segmentCount: max(1, segments.count),
                spacing: size.trackPadding,
                cornerRadius: innerRadius,
                fillColor: thumbFillUIColor,
                strokeColor: thumbStrokeUIColor,
                shadowColor: thumbShadowUIColor,
                isHidden: activeIndex == nil || segments.isEmpty,
                isDark: colorScheme == .dark
            )
            .allowsHitTesting(false)

            HStack(spacing: size.trackPadding) {
                ForEach(Array(segments.enumerated()), id: \.element.id) { index, seg in
                    segmentLabel(seg, index: index, innerRadius: innerRadius)
                }
            }
            .allowsHitTesting(false)

            // Pure UIKit UIControl hit-target: immune to iOS 16 SwiftUI Button
            // gesture-graph wedging during rapid toggling and automatically
            // vetoed (`view is UIControl`) by swipe-back pan recognizers.
            LiquidGlassSegmentedTouchOverlay(
                segmentCount: segments.count,
                onSelectIndex: { index in
                    selectSegment(at: index)
                }
            )
        }
        .padding(size.trackPadding)
        .frame(height: size.trackHeight)
        .background(trackFill, in: trackShape)
        .overlay(trackShape.strokeBorder(trackStroke, lineWidth: 0.5))
        .onChange(of: selection) { _ in
            guard !thumbDriver.hasPendingCommit else { return }
            let nextIdx = selectedIndex
            if optimisticIndex != nextIdx {
                optimisticIndex = nextIdx
                if let nextIdx {
                    thumbDriver.animateTo(index: nextIdx)
                }
            }
        }
    }

    private func selectSegment(at index: Int) {
        guard index >= 0, index < segments.count else { return }
        let targetOption = segments[index].option
        guard activeIndex != index || selection != targetOption else { return }
        // Launch the GPU render-server CASpringAnimation synchronously BEFORE
        // writing the external SwiftUI binding on the next runloop turn, so
        // frame 0 of the thumb glide is never delayed by parent List diffs.
        optimisticIndex = index
        thumbDriver.animateAndDeferCommit(index: index) {
            if selection != targetOption {
                selection = targetOption
            }
        }
    }

    private func segmentLabel(_ segment: Segment, index: Int, innerRadius: CGFloat) -> some View {
        let isSelected = (activeIndex == index)
        let thumbShape = RoundedRectangle(cornerRadius: innerRadius, style: .continuous)

        return Text(segment.title)
            .font(.system(size: size.fontSize, weight: isSelected ? .semibold : .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .foregroundStyle(isSelected ? appTheme.textPrimary : appTheme.textSecondary)
            .transaction { $0.animation = nil }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(thumbShape)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            .accessibilityAction {
                selectSegment(at: index)
            }
    }
}

@MainActor
private final class LiquidGlassSegmentedTouchControl: UIControl {
    var segmentCount: Int = 1
    var onSelectIndex: ((Int) -> Void)?
    private var trackedIndex: Int?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = true
        isMultipleTouchEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func segmentIndex(at point: CGPoint) -> Int? {
        guard segmentCount > 0, bounds.width > 1.0 else { return nil }
        let fraction = max(0.0, min(0.999999, point.x / bounds.width))
        let visual = Int(fraction * CGFloat(segmentCount))
        let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let logical = isRTL ? (segmentCount - 1 - visual) : visual
        return max(0, min(segmentCount - 1, logical))
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let idx = segmentIndex(at: touch.location(in: self))
        trackedIndex = idx
        return idx != nil
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        defer { trackedIndex = nil }
        guard let touch else { return }
        let pt = touch.location(in: self)
        guard bounds.insetBy(dx: -12.0, dy: -20.0).contains(pt) else { return }
        if let idx = segmentIndex(at: pt) ?? trackedIndex {
            onSelectIndex?(idx)
        }
    }

    override func cancelTracking(with event: UIEvent?) {
        trackedIndex = nil
    }
}

private struct LiquidGlassSegmentedTouchOverlay: UIViewRepresentable {
    let segmentCount: Int
    let onSelectIndex: (Int) -> Void

    func makeUIView(context: Context) -> LiquidGlassSegmentedTouchControl {
        let control = LiquidGlassSegmentedTouchControl()
        control.segmentCount = max(1, segmentCount)
        control.onSelectIndex = onSelectIndex
        return control
    }

    func updateUIView(_ uiView: LiquidGlassSegmentedTouchControl, context: Context) {
        uiView.segmentCount = max(1, segmentCount)
        uiView.onSelectIndex = onSelectIndex
    }
}

@MainActor
private final class LiquidGlassSegmentedThumbDriver: ObservableObject {
    weak var hostView: LiquidGlassSegmentedThumbUIView?
    private var commitGeneration: UInt = 0
    private var pendingCommit: (() -> Void)?

    var hasPendingCommit: Bool { pendingCommit != nil }

    func animateTo(index: Int) {
        hostView?.select(index: index, animated: true)
    }

    func animateAndDeferCommit(index: Int, commit: @escaping () -> Void) {
        hostView?.select(index: index, animated: true)
        commitGeneration &+= 1
        let token = commitGeneration
        pendingCommit = commit
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.commitGeneration == token else { return }
                let action = self.pendingCommit
                self.pendingCommit = nil
                action?()
            }
        }
    }
}

private final class LiquidGlassSegmentedThumbUIView: UIView {
    private let thumbLayer = CALayer()
    private var selectedIndex: Int = 0
    private var segmentCount: Int = 1
    private var spacing: CGFloat = 4.0
    private var thumbCornerRadius: CGFloat = 17.0
    private var lastLayoutSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = false

        thumbLayer.cornerCurve = .continuous
        thumbLayer.borderWidth = 0.5
        thumbLayer.shadowOpacity = 1.0
        thumbLayer.shadowRadius = 6.0
        thumbLayer.shadowOffset = CGSize(width: 0, height: 2)
        thumbLayer.actions = [
            "position": NSNull(),
            "bounds": NSNull(),
            "backgroundColor": NSNull(),
            "borderColor": NSNull(),
            "shadowPath": NSNull(),
            "shadowColor": NSNull(),
            "cornerRadius": NSNull(),
            "hidden": NSNull()
        ]
        layer.addSublayer(thumbLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(
        selectedIndex: Int,
        segmentCount: Int,
        spacing: CGFloat,
        cornerRadius: CGFloat,
        fillColor: UIColor,
        strokeColor: UIColor,
        shadowColor: UIColor,
        isHidden: Bool,
        isDark: Bool
    ) {
        let clampedCount = max(1, segmentCount)
        let clampedIndex = max(0, min(clampedCount - 1, selectedIndex))
        let styleTraits = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
        let indexChanged = (self.selectedIndex != clampedIndex)
        let geometryChanged = (self.segmentCount != clampedCount)
            || abs(self.spacing - spacing) > 0.1
            || abs(self.thumbCornerRadius - cornerRadius) > 0.1

        self.segmentCount = clampedCount
        self.spacing = spacing
        self.thumbCornerRadius = cornerRadius

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        thumbLayer.isHidden = isHidden
        thumbLayer.cornerRadius = cornerRadius
        thumbLayer.backgroundColor = fillColor.resolvedColor(with: styleTraits).cgColor
        thumbLayer.borderColor = strokeColor.resolvedColor(with: styleTraits).cgColor
        thumbLayer.shadowColor = shadowColor.resolvedColor(with: styleTraits).cgColor
        CATransaction.commit()

        if indexChanged {
            select(index: clampedIndex, animated: lastLayoutSize.width > 1.0 && !geometryChanged)
        } else if geometryChanged && lastLayoutSize.width > 1.0 {
            applyGeometry(animated: false)
        }
    }

    func select(index: Int, animated: Bool) {
        let clamped = max(0, min(max(1, segmentCount) - 1, index))
        let changed = (selectedIndex != clamped)
        selectedIndex = clamped
        guard bounds.width > 1.0, bounds.height > 1.0 else { return }
        applyGeometry(animated: animated && changed)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1.0, bounds.height > 1.0 else { return }
        let sizeChanged = abs(bounds.width - lastLayoutSize.width) > 0.5
            || abs(bounds.height - lastLayoutSize.height) > 0.5
        if sizeChanged {
            let hadPriorLayout = lastLayoutSize.width > 1.0
            lastLayoutSize = bounds.size
            // Never abort an in-flight GPU spring slide on minor List cell
            // relayout jitter; retarget smoothly from presentation position instead.
            let isSliding = hadPriorLayout && thumbLayer.animation(forKey: "nagramSegmentSlide") != nil
            applyGeometry(animated: isSliding)
        }
    }

    private func targetRect(for index: Int) -> CGRect {
        let count = CGFloat(max(1, segmentCount))
        let totalSpacing = spacing * CGFloat(max(0, segmentCount - 1))
        let segWidth = max(0, (bounds.width - totalSpacing) / count)
        let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let visualIndex = isRTL ? (max(1, segmentCount) - 1 - index) : index
        let x = CGFloat(visualIndex) * (segWidth + spacing)
        return CGRect(x: x, y: 0, width: segWidth, height: bounds.height)
    }

    private func applyGeometry(animated: Bool) {
        let rect = targetRect(for: selectedIndex)
        let targetBounds = CGRect(origin: .zero, size: rect.size)
        let targetPos = CGPoint(x: rect.midX, y: rect.midY)
        let shadowPath = UIBezierPath(roundedRect: targetBounds, cornerRadius: thumbCornerRadius).cgPath

        if animated {
            let fromPos = thumbLayer.presentation()?.position ?? thumbLayer.position
            let anim = CASpringAnimation(keyPath: "position")
            anim.fromValue = NSValue(cgPoint: fromPos)
            anim.toValue = NSValue(cgPoint: targetPos)
            anim.mass = 1.0
            anim.stiffness = 320.0
            anim.damping = 32.0
            anim.initialVelocity = 0.0
            anim.duration = anim.settlingDuration
            anim.fillMode = .backwards
            if #available(iOS 15.0, *) {
                anim.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            thumbLayer.bounds = targetBounds
            thumbLayer.position = targetPos
            thumbLayer.shadowPath = shadowPath
            CATransaction.commit()

            thumbLayer.add(anim, forKey: "nagramSegmentSlide")
        } else {
            thumbLayer.removeAnimation(forKey: "nagramSegmentSlide")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            thumbLayer.bounds = targetBounds
            thumbLayer.position = targetPos
            thumbLayer.shadowPath = shadowPath
            CATransaction.commit()
        }
    }
}

private struct LiquidGlassSegmentedThumbView: UIViewRepresentable {
    let driver: LiquidGlassSegmentedThumbDriver
    let selectedIndex: Int
    let segmentCount: Int
    let spacing: CGFloat
    let cornerRadius: CGFloat
    let fillColor: UIColor
    let strokeColor: UIColor
    let shadowColor: UIColor
    let isHidden: Bool
    let isDark: Bool

    func makeUIView(context: Context) -> LiquidGlassSegmentedThumbUIView {
        let view = LiquidGlassSegmentedThumbUIView()
        driver.hostView = view
        view.configure(
            selectedIndex: selectedIndex,
            segmentCount: segmentCount,
            spacing: spacing,
            cornerRadius: cornerRadius,
            fillColor: fillColor,
            strokeColor: strokeColor,
            shadowColor: shadowColor,
            isHidden: isHidden,
            isDark: isDark
        )
        return view
    }

    func updateUIView(_ uiView: LiquidGlassSegmentedThumbUIView, context: Context) {
        driver.hostView = uiView
        uiView.configure(
            selectedIndex: selectedIndex,
            segmentCount: segmentCount,
            spacing: spacing,
            cornerRadius: cornerRadius,
            fillColor: fillColor,
            strokeColor: strokeColor,
            shadowColor: shadowColor,
            isHidden: isHidden,
            isDark: isDark
        )
    }
}

// MARK: - Composer-Matched Translucent Chat Card Surface (Scrolling Message Cells)

/// Gives inline chat elements (Deep Thinking, UserAsk cards, Tool Call pills,
/// Sub-agent cards) the same translucent frosted Liquid Glass look as the chat
/// composer on iOS 16–25, with both fill and border synchronized in real time
/// to the active ChatTheme (`Default / ChatGPT / Claude / DeepSeek`) and dark /
/// light appearance — without outer shadows that would clip inside scrolling
/// `UICollectionView` cells. Falls back cleanly when Liquid Glass is disabled
/// or on iOS 26+.
struct LiquidGlassChatCardSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let fallbackFill: Color
    let fallbackBorder: Color
    var fallbackBorderWidth: CGFloat = 0.5
    var accentBorder: Color? = nil

    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var usesGlassCard: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassEnabled && !reduceTransparency
    }

    private var activeWallpaperCardTint: UIColor? {
        _ = wallpaperId
        _ = wallpaperDimPercent
        let isDark = (colorScheme == .dark)
        return NagramOpticsThemeBridge.activeWallpaperCardColor(isDark)
            ?? NagramOpticsThemeBridge.activeWallpaperTintColor(isDark)
    }

    func body(content: Content) -> some View {
        let _ = chatThemeId
        let _ = wallpaperId
        let _ = wallpaperDimPercent
        if usesGlassCard {
            let hasWallpaper = (activeWallpaperCardTint != nil)
            content
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(themedTranslucentFill)
                        shape.fill(innerSpecularWash(hasWallpaper: hasWallpaper))
                    }
                }
                .clipShape(shape)
                .overlay {
                    ZStack {
                        shape.strokeBorder(themedBorderStroke, lineWidth: accentBorder != nil ? 0.9 : 0.75)
                        if colorScheme == .light {
                            shape.strokeBorder(
                                Color.white.opacity(hasWallpaper ? 0.24 : 0.45),
                                lineWidth: 0.5
                            )
                            .padding(0.5)
                        }
                    }
                    .allowsHitTesting(false)
                }
        } else if let wallpaperCard = activeWallpaperCardTint {
            content
                .background(nonGlassWallpaperFill(wallpaperCard))
                .clipShape(shape)
                .overlay(shape.strokeBorder(themedBorderStroke, lineWidth: accentBorder != nil ? 0.9 : 0.75))
        } else {
            content
                .background(fallbackFill)
                .clipShape(shape)
                .overlay(shape.strokeBorder(fallbackBorder, lineWidth: fallbackBorderWidth))
        }
    }

    private func nonGlassWallpaperFill(_ wallpaperCard: UIColor) -> Color {
        let isDark = (colorScheme == .dark)
        let targetAlpha: CGFloat = reduceTransparency ? 1.0 : (isDark ? 0.86 : 0.84)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if wallpaperCard.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return Color(UIColor(red: r, green: g, blue: b, alpha: targetAlpha))
        }
        return Color(wallpaperCard.withAlphaComponent(targetAlpha))
    }

    private var themedTranslucentFill: Color {
        let isDark = (colorScheme == .dark)
        if let wallpaperCard = activeWallpaperCardTint {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
            if wallpaperCard.getRed(&r, green: &g, blue: &b, alpha: &a) {
                let targetAlpha = (a >= 0.99) ? 0.82 : a
                return Color(UIColor(red: r, green: g, blue: b, alpha: targetAlpha))
            }
            return Color(wallpaperCard).opacity(0.82)
        }
        if let themeSurface = NagramOpticsThemeBridge.customThemeSurfaceColor(isDark) {
            return Color(themeSurface).opacity(isDark ? 0.74 : 0.72)
        }
        return isDark
            ? Color(UIColor(white: 0.13, alpha: 0.74))
            : Color(UIColor(white: 1.0, alpha: 0.72))
    }

    private var themedBorderStroke: Color {
        let isDark = (colorScheme == .dark)
        if let accentBorder {
            return accentBorder.opacity(isDark ? 0.52 : 0.44)
        }
        if let wallpaperCard = activeWallpaperCardTint {
            let edgeAnchor: UIColor = isDark ? .white : .black
            let tintedEdge = NagramGlassUIView.blend(edgeAnchor, with: wallpaperCard, fraction: 0.60)
            return Color(tintedEdge).opacity(isDark ? 0.28 : 0.26)
        }
        if let themeBorder = NagramOpticsThemeBridge.customThemeInputBorderColor(isDark) {
            return Color(themeBorder).opacity(isDark ? 0.85 : 0.92)
        }
        return isDark
            ? Color.white.opacity(0.16)
            : Color.black.opacity(0.09)
    }

    private func innerSpecularWash(hasWallpaper: Bool) -> LinearGradient {
        if colorScheme == .dark {
            let top: Double = hasWallpaper ? 0.06 : 0.10
            let mid: Double = hasWallpaper ? 0.00 : 0.02
            let bottom: Double = hasWallpaper ? 0.03 : 0.05
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(top), location: 0.0),
                    .init(color: .white.opacity(mid), location: 0.48),
                    .init(color: .white.opacity(bottom), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            let top: Double = hasWallpaper ? 0.10 : 0.42
            let mid: Double = hasWallpaper ? 0.00 : 0.12
            let bottom: Double = hasWallpaper ? 0.04 : 0.22
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(top), location: 0.0),
                    .init(color: .white.opacity(mid), location: 0.50),
                    .init(color: .white.opacity(bottom), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

