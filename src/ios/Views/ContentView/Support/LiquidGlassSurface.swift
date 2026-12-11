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
    /// Explicit opt-in for the rounded chat input, not every composer-style surface.
    var allowsIridescentGlow = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.chatWallpaperTintEnabled) private var chatWallpaperTintEnabled
    @Environment(\.nagramSuppressGlassSurface) private var suppressGlassSurface
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0
    @AppStorage(NagramOpticsThemeBridge.iridescentCapsuleGlowStorageKey) private var iridescentCapsuleGlowEnabled: Bool = false

    private var usesNagramOptics: Bool {
        style != .bubble && !reduceTransparency && NagramBackdropRuntime.supportsGlassBackdrop
    }

    private var isIridescentCapsuleFallbackActive: Bool {
        if #available(iOS 26.0, *) { return false }
        let eligibleCapsule = (style == .floatingButton || style == .navBarButton || style == .pill)
            && shadowCornerRadius == nil
        return iridescentCapsuleGlowEnabled
            && !reduceTransparency
            && LiquidGlassLegacySettings.isEnabledNow
            && (eligibleCapsule || allowsIridescentGlow)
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
                            usesWallpaperTint: chatWallpaperTintEnabled,
                            allowsIridescentGlow: allowsIridescentGlow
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
                                }
                            }
                            if let tint {
                                shape.fill(tint)
                            }
                            if isIridescentCapsuleFallbackActive {
                                iridescentFallbackFill
                            } else {
                                shape.fill(innerSpecularWash)
                            }
                        }
                    }
                }
            }
            .overlay {
                if !suppressGlassSurface && !usesNagramOptics {
                    ZStack {
                        if isIridescentCapsuleFallbackActive {
                            shape.strokeBorder(iridescentRimGradient, lineWidth: 1.0)
                        } else {
                            shape.strokeBorder(specularRimGradient, lineWidth: 0.8)
                        }
                        if colorScheme == .light {
                            shape.strokeBorder(Color.black.opacity(lightOuterHairlineOpacity), lineWidth: 0.5)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder
    private var iridescentFallbackFill: some View {
        let isDark = (colorScheme == .dark)
        ZStack {
            shape.fill(
                isDark
                    ? Color(red: 34 / 255.0, green: 38 / 255.0, blue: 62 / 255.0).opacity(0.48)
                    : Color(red: 176 / 255.0, green: 182 / 255.0, blue: 212 / 255.0).opacity(0.16)
            )
            shape.fill(
                RadialGradient(
                    stops: isDark
                        ? [
                            .init(color: Color(red: 116 / 255.0, green: 224 / 255.0, blue: 214 / 255.0).opacity(0.34), location: 0.0),
                            .init(color: Color(red: 132 / 255.0, green: 136 / 255.0, blue: 238 / 255.0).opacity(0.24), location: 0.4859),
                            .init(color: Color(red: 110 / 255.0, green: 116 / 255.0, blue: 204 / 255.0).opacity(0.10), location: 1.0)
                        ]
                        : [
                            .init(color: Color(red: 174 / 255.0, green: 245 / 255.0, blue: 237 / 255.0), location: 0.0),
                            .init(color: Color(red: 184 / 255.0, green: 186 / 255.0, blue: 248 / 255.0).opacity(0.541), location: 0.4859),
                            .init(color: Color(red: 180 / 255.0, green: 184 / 255.0, blue: 236 / 255.0).opacity(0.141), location: 1.0)
                        ],
                    center: .bottom,
                    startRadius: 0,
                    endRadius: 96
                )
            )
            shape.fill(
                RadialGradient(
                    stops: isDark
                        ? [
                            .init(color: Color(red: 112 / 255.0, green: 236 / 255.0, blue: 226 / 255.0).opacity(0.28), location: 0.0),
                            .init(color: .clear, location: 0.6231)
                        ]
                        : [
                            .init(color: Color(red: 162 / 255.0, green: 242 / 255.0, blue: 234 / 255.0).opacity(0.78), location: 0.0),
                            .init(color: .clear, location: 0.6231)
                        ],
                    center: .bottom,
                    startRadius: 0,
                    endRadius: 48
                )
            )
            shape.fill(
                LinearGradient(
                    stops: isDark
                        ? [
                            .init(color: Color(red: 226 / 255.0, green: 250 / 255.0, blue: 250 / 255.0).opacity(0.20), location: 0.0),
                            .init(color: Color(red: 118 / 255.0, green: 120 / 255.0, blue: 232 / 255.0).opacity(0.08), location: 0.48),
                            .init(color: .clear, location: 1.0)
                        ]
                        : [
                            .init(color: Color(red: 255 / 255.0, green: 248 / 255.0, blue: 228 / 255.0).opacity(0.702), location: 0.0),
                            .init(color: Color(red: 255 / 255.0, green: 248 / 255.0, blue: 228 / 255.0).opacity(0.22), location: 0.16),
                            .init(color: Color(red: 118 / 255.0, green: 120 / 255.0, blue: 232 / 255.0).opacity(0.129), location: 0.48),
                            .init(color: .clear, location: 1.0)
                        ],
                    startPoint: .bottom,
                    endPoint: .top
                )
            )
        }
    }

    private var iridescentRimGradient: LinearGradient {
        if colorScheme == .dark {
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 165 / 255.0, green: 169 / 255.0, blue: 245 / 255.0).opacity(0.42), location: 0.0),
                    .init(color: Color(red: 155 / 255.0, green: 205 / 255.0, blue: 245 / 255.0).opacity(0.40), location: 0.2939),
                    .init(color: Color(red: 186 / 255.0, green: 244 / 255.0, blue: 244 / 255.0).opacity(0.46), location: 0.6585),
                    .init(color: Color(red: 245 / 255.0, green: 242 / 255.0, blue: 220 / 255.0).opacity(0.50), location: 0.7723),
                    .init(color: Color(red: 245 / 255.0, green: 242 / 255.0, blue: 220 / 255.0).opacity(0.50), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            stops: [
                .init(color: Color(red: 191 / 255.0, green: 194 / 255.0, blue: 248 / 255.0), location: 0.0),
                .init(color: Color(red: 188 / 255.0, green: 224 / 255.0, blue: 248 / 255.0), location: 0.2939),
                .init(color: Color(red: 226 / 255.0, green: 250 / 255.0, blue: 250 / 255.0), location: 0.6585),
                .init(color: Color(red: 250 / 255.0, green: 247 / 255.0, blue: 230 / 255.0), location: 0.7723),
                .init(color: Color(red: 250 / 255.0, green: 247 / 255.0, blue: 230 / 255.0), location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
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
    /// Retained layout/interaction slot, not the glass face.
    static let toolbarCapsuleDiameter: CGFloat = 44
    static let circularFaceDiameter: CGFloat = 32

    enum Edge { case left, right, center }

    /// Preserve a rectangular page's outside gutter; a rounded page can
    /// explicitly supply its corner center instead (in the slot's coordinates).
    static func circularFace(in slot: CGRect, edge: Edge, cornerCenter: CGPoint? = nil) -> CGRect {
        let d = circularFaceDiameter
        let x: CGFloat
        switch edge {
        case .left: x = slot.minX
        case .right: x = slot.maxX - d
        case .center: x = slot.midX - d / 2
        }
        if let cornerCenter {
            return CGRect(x: cornerCenter.x - d / 2, y: cornerCenter.y - d / 2, width: d, height: d)
        }
        return CGRect(x: x, y: slot.midY - d / 2, width: d, height: d)
    }

    static func slot(forFace face: CGRect, edge: Edge) -> CGRect {
        let size = toolbarCapsuleDiameter
        let local = circularFace(in: CGRect(x: 0, y: 0, width: size, height: size), edge: edge)
        return CGRect(x: face.minX - local.minX, y: face.minY - local.minY, width: size, height: size)
    }

    /// Height/diameter of all three capsules in the compact glass chat bar.
    static let chatCapsuleHeight = toolbarCapsuleDiameter
}

@MainActor
enum NagramNavCirclePlacement {
    static func edge(leading: Bool, in view: UIView) -> LiquidGlassNavBarMetrics.Edge {
        let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        return leading != rtl ? .left : .right
    }

    static func face(in slot: CGRect, edge: LiquidGlassNavBarMetrics.Edge, view: UIView) -> CGRect {
        let corner = sheetCorner(near: slot, edge: edge, view: view)
        return LiquidGlassNavBarMetrics.circularFace(in: slot, edge: edge, cornerCenter: corner)
    }

    private static func sheetCorner(near slot: CGRect, edge: LiquidGlassNavBarMetrics.Edge, view: UIView) -> CGPoint? {
        guard edge != .center, let window = view.window else { return nil }
        var responder: UIResponder? = view
        while let current = responder {
            if let controller = current as? UIViewController {
                var candidate: UIViewController? = controller
                while let owner = candidate {
                    if let sheet = owner.presentationController as? UISheetPresentationController,
                       sheet.presentedViewController === owner,
                       let presented = sheet.presentedView, let radius = sheet.preferredCornerRadius,
                       radius >= LiquidGlassNavBarMetrics.circularFaceDiameter / 2,
                       presented.window === window {
                        // A full-screen adaptation has no visible sheet shoulder.
                        let inWindow = presented.convert(presented.bounds, to: window)
                        if inWindow.minY < window.safeAreaInsets.top - 1 { return nil }
                        let local = CGPoint(x: edge == .left ? presented.bounds.minX + radius : presented.bounds.maxX - radius,
                                            y: presented.bounds.minY + radius)
                        let center = presented.convert(local, to: view)
                        // Only the actual corner slot may own that center; an
                        // adjacent action in a multi-button group must not snap onto it.
                        return abs(center.x - slot.midX) < slot.width / 2
                            && abs(center.y - slot.midY) < slot.height / 2 ? center : nil
                    }
                    candidate = owner.parent
                }
                return nil
            }
            responder = current.next
        }
        return nil
    }
}

/// Measure generic toolbar slots without resizing or widening their hit views.
@MainActor
private struct NagramNavCircleProbe: UIViewRepresentable {
    let update: (CGRect) -> Void

    final class Probe: UIView {
        var update: ((CGRect) -> Void)?
        private var last: CGRect?

        override func layoutSubviews() { super.layoutSubviews(); report() }
        override func didMoveToWindow() { super.didMoveToWindow(); report() }
        override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); report() }

        func report() {
            guard window != nil, bounds.width > 0, bounds.height > 0 else { return }
            var ancestor = superview
            while let view = ancestor, !(view is UINavigationBar) { ancestor = view.superview }
            guard let bar = ancestor else { return }
            let edge: LiquidGlassNavBarMetrics.Edge = convert(bounds, to: bar).midX < bar.bounds.midX ? .left : .right
            let frame = NagramNavCirclePlacement.face(in: bounds, edge: edge, view: self)
            guard frame != last else { return }
            last = frame
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, self.last == frame else { return }
                self.update?(frame)
            }
        }
    }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe(frame: .zero)
        probe.update = update
        probe.isUserInteractionEnabled = false
        probe.accessibilityElementsHidden = true
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.update = update
        probe.report()
    }
}

/// Shared outline for input popups and the tool strip they cover. Keep
/// the material, clipping, edge and shadow radii in sync across both.
enum LiquidGlassPopupMetrics {
    static let cornerRadius: CGFloat = 20
}

/// Shared geometry for Nagram-aligned modal sheets & floating action controls
/// on iOS 16–25 Liquid Glass:
/// - `cornerRadius = 38pt`: matches Nagram `SheetComponent.swift` (`topCornerRadius = 38.0`),
///   concentric with 32pt circular faces at a 22pt inset, inside 44pt interaction slots.
/// - `ctaHeight = 50pt`: full-width primary pill button at the bottom of sheets.
/// - `actionCircleDiameter = 48pt`: independent floating circular action buttons
///   (multi-select / export toolbars) with no rectangular backing bar.
enum LiquidGlassSheetMetrics {
    static let cornerRadius: CGFloat = 38.0
    static let ctaHeight: CGFloat = 50.0
    static let actionCircleDiameter: CGFloat = 48.0

    /// Concentric top safe-area inset added to a modal sheet's root hosting
    /// controller so `44pt` top-corner navigation bar capsules sit at exact
    /// `cornerRadius - capsuleDiameter / 2 = 16pt` from the sheet's top edge
    /// (center `(38, 38)`, concentric with the `38pt` sheet corner).
    /// - Modal sheet nav bar height `56pt` -> button sits `6pt` below bar top -> adds `10pt`.
    /// - Compact/standard nav bar height `44pt` -> button sits `0pt` below bar top -> adds `16pt`.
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
/// A standard slot remains 44pt; only its navigation circle draws at 32pt.
/// Callers using a different size or a non-navigation role may keep the old face.
struct LiquidGlassNavBarIconChrome: ViewModifier {
    var diameter: CGFloat = LiquidGlassNavBarMetrics.toolbarCapsuleDiameter
    var shadowPolicy: LiquidGlassNavBarShadowPolicy = .standard
    var foregroundTint: Color? = nil
    var usesCompactNavFace = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""
    @State private var faceFrame: CGRect?

    private var isStandardSlot: Bool { usesCompactNavFace && diameter == LiquidGlassNavBarMetrics.toolbarCapsuleDiameter }
    private var visualDiameter: CGFloat { isStandardSlot ? LiquidGlassNavBarMetrics.circularFaceDiameter : diameter }

    func body(content: Content) -> some View {
        let _ = chatThemeId
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            erased
        } else if glassEnabled {
            erased
                .foregroundStyle(foregroundTint ?? Color(NagramOpticsThemeBridge.primaryTextColor()))
                .opacity(isEnabled ? 1.0 : 0.38)
                .frame(width: visualDiameter, height: visualDiameter)
                .modifier(LiquidGlassSurface(shape: Circle(), style: .navBarButton,
                                           showsShadow: shadowPolicy.showsShadow(in: colorScheme)))
                .offset(x: (faceFrame?.midX ?? diameter / 2) - diameter / 2,
                        y: (faceFrame?.midY ?? diameter / 2) - diameter / 2)
                .frame(width: diameter, height: diameter)
                .contentShape(isStandardSlot ? AnyShape(Rectangle()) : AnyShape(Circle()))
                .background {
                    if isStandardSlot { NagramNavCircleProbe { faceFrame = $0 } }
                }
                .nagramTouchEffect(enabled: isEnabled)
        } else {
            erased
        }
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
    var leading = false
    var diameter: CGFloat = LiquidGlassNavBarMetrics.toolbarCapsuleDiameter
    var suppressesShadowInLightMode: Bool = true
    var usesWallpaperTint: Bool = false
    var accessibilityId: String? = nil
    var accessibilityText: String? = nil
    let onTap: (UIView) -> Void

    final class CapsuleButton: UIButton {
        private let glassView = NagramGlassUIView()
        private let iconView = UIImageView()
        private var highlightRecognizer: NagramHighlightGestureRecognizer?
        private nonisolated(unsafe) var themeObserver: NSObjectProtocol?
        var diameter: CGFloat = LiquidGlassNavBarMetrics.toolbarCapsuleDiameter
        var leading = false
        var onTap: ((UIView) -> Void)?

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
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        deinit {
            if let themeObserver {
                NotificationCenter.default.removeObserver(themeObserver)
            }
        }

        func configure(
            icon: Icon,
            leading: Bool,
            diameter: CGFloat,
            suppressesShadowInLightMode: Bool,
            usesWallpaperTint: Bool,
            accessibilityId: String?,
            accessibilityText: String?,
            onTap: @escaping (UIView) -> Void
        ) {
            if abs(self.diameter - diameter) > 0.25 {
                self.diameter = diameter
                invalidateIntrinsicContentSize()
            }
            self.leading = leading
            glassView.suppressesShadowInLightMode = suppressesShadowInLightMode
            glassView.usesWallpaperTint = usesWallpaperTint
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
            iconView.tintColor = NagramOpticsThemeBridge.primaryTextColor()
            glassView.applyColors()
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
            CGSize(width: diameter, height: diameter)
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
            let edge = NagramNavCirclePlacement.edge(leading: leading, in: self)
            let face = NagramNavCirclePlacement.face(in: bounds, edge: edge, view: self)
            glassView.frame = face
            iconView.frame = face
        }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            let pad = max(0, (44.0 - min(bounds.width, bounds.height)) * 0.5)
            return bounds.insetBy(dx: -pad, dy: -pad).contains(point)
        }

        @objc private func handleTap() {
            onTap?(self)
        }
    }

    func makeUIView(context: Context) -> CapsuleButton {
        let button = CapsuleButton(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        button.configure(
            icon: icon,
            leading: leading,
            diameter: diameter,
            suppressesShadowInLightMode: suppressesShadowInLightMode,
            usesWallpaperTint: usesWallpaperTint,
            accessibilityId: accessibilityId,
            accessibilityText: accessibilityText,
            onTap: onTap
        )
        return button
    }

    func updateUIView(_ uiView: CapsuleButton, context: Context) {
        uiView.configure(
            icon: icon,
            leading: leading,
            diameter: diameter,
            suppressesShadowInLightMode: suppressesShadowInLightMode,
            usesWallpaperTint: usesWallpaperTint,
            accessibilityId: accessibilityId,
            accessibilityText: accessibilityText,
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
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""

    func body(content: Content) -> some View {
        let _ = chatThemeId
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
            return nav.viewControllers.count > 1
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
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""
    @ObservedObject private var themeStore = AppThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        // Erase the sheet's root `NavigationStack` generic tree ONCE before
        // availability/toggle branching so Release WMO (`-O`) never multiplies
        // huge view hierarchies (e.g. `SettingsSheet`, `UnifiedModelPicker`)
        // across 5 conditional branches and stalls `swift-frontend`.
        let theme = themeStore.current
        let erased = AnyView(
            content
                .environment(\.appTheme, theme)
                .tint(theme.isDefault ? nil : theme.controlTint)
        )
        if #available(iOS 26.0, *) {
            erased
        } else if glassEnabled {
            if #available(iOS 17.0, *) {
                erased
                    .modifier(NagramSettingsChrome(
                        installsTopFeather: installsTopFeather,
                        enablesTrailingHost: false,
                        usesPageBackgroundFeather: usesPageBackgroundFeather
                    ))
                    .presentationBackground { sheetGlassBackdrop }
                    .presentationCornerRadius(LiquidGlassSheetMetrics.cornerRadius)
            } else if #available(iOS 16.4, *) {
                // On iOS 16.4–16.7, a `NavigationStack` inside a `.sheet` paints
                // an opaque `systemBackground` on its inner hosting controller,
                // hiding `.presentationBackground`. Clear the inner navigation
                // stack host backgrounds so the frosted glass shines through.
                erased
                    .modifier(NagramSettingsChrome(
                        installsTopFeather: installsTopFeather,
                        enablesTrailingHost: false,
                        usesPageBackgroundFeather: usesPageBackgroundFeather
                    ))
                    .presentationBackground { sheetGlassBackdrop }
                    .presentationCornerRadius(LiquidGlassSheetMetrics.cornerRadius)
                    .background(LegacySheetGlassBackdropHelper(installsBlurView: false))
            } else {
                erased
                    .modifier(NagramSettingsChrome(
                        installsTopFeather: installsTopFeather,
                        enablesTrailingHost: false,
                        usesPageBackgroundFeather: usesPageBackgroundFeather
                    ))
                    .background(LegacySheetGlassBackdropHelper(installsBlurView: true, reduceTransparency: reduceTransparency))
            }
        } else {
            erased
        }
    }

    @ViewBuilder
    private var sheetGlassBackdrop: some View {
        let _ = chatThemeId
        let theme = themeStore.current
        ZStack {
            if reduceTransparency {
                Color(NagramOpticsThemeBridge.groupedPageBackground())
            } else {
                Rectangle().fill(.ultraThinMaterial)
                if !theme.isDefault {
                    theme.groupedPageBg
                        .opacity(colorScheme == .dark ? 0.56 : 0.62)
                }
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(colorScheme == .dark ? 0.08 : 0.32), location: 0.0),
                        .init(color: .white.opacity(colorScheme == .dark ? 0.01 : 0.08), location: 0.45),
                        .init(color: .white.opacity(colorScheme == .dark ? 0.04 : 0.16), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }
}

/// iOS 16 fallback for translucent glass sheets: clears opaque `UINavigationController`
/// / child `UIHostingController` backgrounds so frosted glass shines through, and
/// installs a `UIVisualEffectView` on iOS 16.0–16.3 where `.presentationBackground`
/// is unavailable.
private struct LegacySheetGlassBackdropHelper: UIViewRepresentable {
    var installsBlurView: Bool
    var reduceTransparency = false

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
            if reduceTransparency {
                backing.effect = nil
                backing.backgroundColor = NagramOpticsThemeBridge.groupedPageBackground()
            } else {
                backing.backgroundColor = NagramOpticsThemeBridge.isCustomThemeActive()
                    ? NagramOpticsThemeBridge.groupedPageBackground().withAlphaComponent(0.55)
                    : .clear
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
        view.isHidden = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: BackdropProbe, context: Context) {
        view.installsBlurView = installsBlurView
        view.reduceTransparency = reduceTransparency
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
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: configuration.isPressed)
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
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: configuration.isPressed)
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
/// - `.pageHeader`: `52pt` height / `26pt` continuous outer radius, `4pt` track padding,
///   `44pt` / `22pt` concentric sliding thumb (used by Backup & Restore and Logs).
/// - `.inline`: `40pt` height / `20pt` continuous outer radius, `3pt` track padding,
///   `34pt` / `17pt` concentric sliding thumb (used by Reasoning Intensity & Import Method).
struct LiquidGlassSegmentedControl<Option: Hashable>: View {
    enum Size {
        case pageHeader
        case inline

        var trackHeight: CGFloat {
            switch self {
            case .pageHeader: return 52
            case .inline: return 40
            }
        }

        var trackPadding: CGFloat {
            switch self {
            case .pageHeader: return 4
            case .inline: return 3
            }
        }

        var fontSize: CGFloat {
            switch self {
            case .pageHeader: return 15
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
        let outerRadius = size.trackHeight * 0.5
        let innerRadius = max(8, outerRadius - size.trackPadding)
        let trackShape = RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
        let trackFill: Color = !appTheme.isDefault
            ? appTheme.controlFill.opacity(colorScheme == .dark ? 0.85 : 0.90)
            : (colorScheme == .dark
                ? Color.white.opacity(0.10)
                : Color(uiColor: .secondarySystemFill).opacity(0.75))
        let trackStroke: Color = !appTheme.isDefault
            ? appTheme.separator.opacity(0.55)
            : (colorScheme == .dark
                ? Color.white.opacity(0.10)
                : Color.black.opacity(0.06))
        let thumbFillUIColor: UIColor = !appTheme.isDefault
            ? appTheme.groupedCardBgUIColor
            : (colorScheme == .dark
                ? UIColor(white: 1.0, alpha: 0.19)
                : UIColor.secondarySystemGroupedBackground)
        let thumbStrokeUIColor: UIColor = !appTheme.isDefault
            ? appTheme.separatorUIColor.withAlphaComponent(0.45)
            : (colorScheme == .dark
                ? UIColor(white: 1.0, alpha: 0.16)
                : UIColor(white: 0.0, alpha: 0.05))
        let thumbShadowUIColor: UIColor = colorScheme == .dark
            ? UIColor(white: 0.0, alpha: 0.28)
            : UIColor(white: 0.0, alpha: 0.08)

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
                    segmentButton(seg, index: index, innerRadius: innerRadius)
                }
            }
        }
        .padding(size.trackPadding)
        .frame(height: size.trackHeight)
        .background(trackFill, in: trackShape)
        .overlay(trackShape.strokeBorder(trackStroke, lineWidth: 0.5))
        .onChange(of: selection) { _ in
            let nextIdx = selectedIndex
            if optimisticIndex != nextIdx {
                optimisticIndex = nextIdx
                if let nextIdx {
                    thumbDriver.animateTo(index: nextIdx)
                }
            }
        }
    }

    private func segmentButton(_ segment: Segment, index: Int, innerRadius: CGFloat) -> some View {
        let isSelected = (activeIndex == index)
        let thumbShape = RoundedRectangle(cornerRadius: innerRadius, style: .continuous)

        return Button {
            guard activeIndex != index else { return }
            // Launch the GPU render-server CASpringAnimation synchronously BEFORE
            // writing the external SwiftUI binding on the next runloop turn, so
            // frame 0 of the thumb glide is never delayed by parent List diffs.
            optimisticIndex = index
            let targetOption = segment.option
            thumbDriver.animateAndDeferCommit(index: index) {
                if selection != targetOption {
                    selection = targetOption
                }
            }
        } label: {
            Text(segment.title)
                .font(.system(size: size.fontSize, weight: isSelected ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .foregroundStyle(isSelected ? appTheme.textPrimary : appTheme.textSecondary)
                .transaction { $0.animation = nil }
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(thumbShape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

@MainActor
private final class LiquidGlassSegmentedThumbDriver: ObservableObject {
    weak var hostView: LiquidGlassSegmentedThumbUIView?
    private var commitGeneration: UInt = 0
    private var pendingCommit: (() -> Void)?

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
            anim.stiffness = 400.0
            anim.damping = 30.0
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
        } else {
            content
                .background(fallbackFill)
                .clipShape(shape)
                .overlay(shape.strokeBorder(fallbackBorder, lineWidth: fallbackBorderWidth))
        }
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

