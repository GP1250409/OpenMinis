//
//  NagramOptics.swift
//  Minis-mod — Pure UIKit & CoreAnimation Port of Nagram-iOS Optics & Physics
//
//  Ported directly from NextAlone/Nagram-iOS:
//    1. `LegacyGlassView.swift` & `GlassBackgroundComponent.swift`:
//       `CABackdropLayer` (r = 2.0) + exact 2.67x vibrancy `CAColorMatrix` +
//       locally themed panel fill + upstream HSV/A-selected white rim
//       (`0.8pt` panel / `1.6pt` clear, base alpha `0.3` dark / `0.6` light).
//       Rim blend matches the legacy foreground's fill, not the live backdrop;
//       geometry retains synchronized native continuous corners (see helper).
//    2. `TouchEffect.swift`:
//       Simultaneous `UIGestureRecognizer` driving `CASpringAnimation` lift
//       (`mass: 1.36, stiffness: 568, damping: 39.7` on / `2.0, 460, 21.8` off),
//       directional rubber stretch, and a 300pt radial touch highlight.
//    3. `EdgeEffect.swift` & `WallpaperEdgeEffectNodeImpl.swift`:
//       Exact 90-stop perceptual alpha LUT + `variableBlur` (`maxBlurRadius: 1.0`,
//       `scale: 0.5`) + window-coordinate-locked wallpaper clone or 0.78 alpha
//       themed solid fill.
//

import ObjectiveC
import QuartzCore
import SwiftUI
import UIKit

/// Sidebar-only contrast floors. Keep a theme's edge if already legible;
/// otherwise nudge its rendered RGB toward the higher-contrast neutral.
enum SidebarFolderPalette {
    static func outerEdge(_ preferred: UIColor, card: UIColor, page: UIColor) -> UIColor {
        UIColor { traits in
            let backdrop = opaqueCard(card, page: page, traits: traits)
            return adjusted(preferred.resolvedColor(with: traits), over: backdrop, minimum: 1.4)
        }
    }

    static func iconEdge(_ preferred: UIColor, plate: UIColor, card: UIColor,
                         page: UIColor, traits: UITraitCollection) -> UIColor {
        let backdrop = opaqueCard(card, page: page, traits: traits)
        let fill = rgb(plate.resolvedColor(with: traits), over: backdrop) * 0.94
        // Match the 6% black plate overlay, preserving the theme if the plate
        // already separates well enough from the card.
        guard contrast(fill, backdrop) < 1.25 else { return .clear }
        return adjusted(preferred.resolvedColor(with: traits), over: fill, minimum: 1.55)
    }

    private typealias RGB = SIMD3<Double>
    private static func opaqueCard(_ card: UIColor, page: UIColor, traits: UITraitCollection) -> RGB {
        let base: RGB = traits.userInterfaceStyle == .dark ? .zero : RGB(repeating: 1)
        return rgb(card.resolvedColor(with: traits), over: rgb(page.resolvedColor(with: traits), over: base))
    }
    private static func rgb(_ color: UIColor, over bg: RGB) -> RGB {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return bg }
        let fg = RGB(Double(r), Double(g), Double(b))
        return fg * Double(a) + bg * (1 - Double(a))
    }
    private static func contrast(_ a: RGB, _ b: RGB) -> Double {
        func lum(_ c: RGB) -> Double {
            func linear(_ x: Double) -> Double {
                let t = min(1, max(0, x))
                return t <= 0.04045 ? t / 12.92 : pow((t + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(c.x) + 0.7152 * linear(c.y) + 0.0722 * linear(c.z) + 0.05
        }
        let x = lum(a), y = lum(b)
        return max(x, y) / min(x, y)
    }
    private static func adjusted(_ preferred: UIColor, over bg: RGB, minimum: Double) -> UIColor {
        let visible = rgb(preferred, over: bg)
        guard contrast(visible, bg) < minimum else { return preferred }
        let white = RGB(repeating: 1)
        let neutral: RGB = contrast(white, bg) > contrast(.zero, bg) ? white : .zero
        var low = 0.0, high = 1.0
        for _ in 0..<10 {
            let mid = (low + high) / 2
            if contrast(visible + (neutral - visible) * mid, bg) < minimum { low = mid }
            else { high = mid }
        }
        let result = visible + (neutral - visible) * high
        return UIColor(red: CGFloat(result.x), green: CGFloat(result.y), blue: CGFloat(result.z), alpha: 1)
    }
}

// MARK: - Standalone Bridge (keeps NagramOptics zero-dependency in isolated UIKit harnesses)

enum NagramOpticsThemeBridge {
    nonisolated(unsafe) static var isCustomThemeActive: () -> Bool = { false }
    nonisolated(unsafe) static var themeRevision: () -> String = { "" }
    nonisolated(unsafe) static var customThemeSurfaceColor: (_ isDark: Bool) -> UIColor? = { _ in nil }
    nonisolated(unsafe) static var customThemeInputBorderColor: (_ isDark: Bool) -> UIColor? = { _ in nil }
    nonisolated(unsafe) static var customThemeBubbleSurfaceColor: (_ isDark: Bool) -> UIColor? = { _ in nil }
    nonisolated(unsafe) static var fallbackInputBackground: () -> UIColor = { .secondarySystemBackground }
    nonisolated(unsafe) static var fallbackPageBackground: () -> UIColor = { .systemBackground }
    nonisolated(unsafe) static var groupedPageBackground: () -> UIColor = { .systemGroupedBackground }
    nonisolated(unsafe) static var groupedCardBackground: () -> UIColor = { .secondarySystemGroupedBackground }
    nonisolated(unsafe) static var sidebarCardBackground: () -> UIColor = { .secondarySystemBackground }
    nonisolated(unsafe) static var sidebarCardEdgeColor: () -> UIColor = {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 1, alpha: 0.30)
                : UIColor(white: 0, alpha: 0.08)
        }
    }
    nonisolated(unsafe) static var primaryTextColor: () -> UIColor = { .label }
    nonisolated(unsafe) static var secondaryTextColor: () -> UIColor = { .secondaryLabel }
    nonisolated(unsafe) static var tertiaryTextColor: () -> UIColor = { .tertiaryLabel }
    nonisolated(unsafe) static var onAccentTextColor: () -> UIColor = { .white }
    nonisolated(unsafe) static var dangerColor: () -> UIColor = { .systemRed }
    nonisolated(unsafe) static var tintColor: () -> UIColor = { UIColor(named: "AccentColor") ?? .tintColor }
    nonisolated(unsafe) static var controlTintColor: () -> UIColor = { UIColor(named: "AccentColor") ?? .tintColor }
    nonisolated(unsafe) static var borderColor: () -> UIColor = { .separator }
    nonisolated(unsafe) static var activeWallpaperImage: (_ size: CGSize, _ isDark: Bool) -> UIImage? = { _, _ in nil }
    nonisolated(unsafe) static var hasActiveWallpaper: () -> Bool = { false }
    nonisolated(unsafe) static var hasActiveHomeWallpaper: () -> Bool = { false }
    nonisolated(unsafe) static var isCustomImageWallpaper: () -> Bool = { false }
    nonisolated(unsafe) static var activeWallpaperTintColor: (_ isDark: Bool) -> UIColor? = { _ in nil }
    nonisolated(unsafe) static var activeWallpaperCardColor: (_ isDark: Bool) -> UIColor? = { _ in nil }
    nonisolated(unsafe) static var activeWallpaperBubbleColor: (_ isDark: Bool) -> UIColor? = { _ in nil }
    nonisolated(unsafe) static var isChatWallpaperVisibleInWindow: (_ window: UIWindow) -> Bool = { _ in false }
    /// Live Home plain-title provider (wired to `SoulDiag.nameForUI` by
    /// `NagramOpticsBridgeInstaller` so `NagramSettingsChrome` stays decoupled
    /// from `SoulStore` for standalone UIKit harnesses).
    nonisolated(unsafe) static var homePlainTitleProvider: () -> String? = { nil }
    static let wallpaperDidChangeNotification = Notification.Name("NagramChatWallpaperDidChange")
    static let wallpaperStorageKey = "nagramChatWallpaperId"
    static let wallpaperDimStorageKey = "nagramChatWallpaperDimPercent"
    static let homeWallpaperStorageKey = "nagramHomeWallpaperEnabled"
    static let themeDidChangeNotification = Notification.Name("minis.chatThemeChanged")
    static let themeStorageKey = "chatThemeId"
    static let liquidGlassLegacyStorageKey = "liquidGlassLegacyEnabled"
    static let glassTransparencyModeStorageKey = "nagramGlassTransparencyMode"
    static let glassTintStrengthPercentStorageKey = "nagramGlassTransparencyPercent"
    static let glassTintDidChangeNotification = Notification.Name("NagramGlassTintStrengthDidChange")

    /// Current glass transparency mode on iOS 16–25: `"system"` (Follow System)
    /// or `"custom"` (Custom tint strength percentage).
    static var glassTransparencyMode: String {
        UserDefaults.standard.string(forKey: glassTransparencyModeStorageKey) ?? "system"
    }

    /// Clamped custom glass tint strength percentage (`0...100`, default `100`).
    static var glassTintStrengthPercent: Int {
        guard let stored = UserDefaults.standard.object(forKey: glassTintStrengthPercentStorageKey) as? Int else {
            return 100
        }
        return min(max(stored, 0), 100)
    }

    /// Pure optical tint strength multiplier in `[0.0, 1.0]`.
    /// - `"system"` (default): `1.0` (standard Nagram glass panel fill & vibrancy).
    /// - `"custom"`: linear `0.0...1.0` (`0%` = crystal-clear refractive glass).
    static func glassTintStrength(mode: String, percent: Int) -> CGFloat {
        guard mode == "custom" else { return 1.0 }
        let clamped = min(max(percent, 0), 100)
        return CGFloat(clamped) / 100.0
    }

    /// Effective glass tint strength on iOS 16–25; always `1.0` on iOS 26+.
    static var currentGlassTintStrength: CGFloat {
        if #available(iOS 26.0, *) { return 1.0 }
        return glassTintStrength(mode: glassTransparencyMode, percent: glassTintStrengthPercent)
    }

    /// True when custom mode is active and dialed down to `0%` (clear glass).
    static func isClearGlassActive(mode: String, percent: Int) -> Bool {
        mode == "custom" && percent <= 0
    }

    static var isClearGlassActiveNow: Bool {
        if #available(iOS 26.0, *) { return false }
        return isClearGlassActive(mode: glassTransparencyMode, percent: glassTintStrengthPercent)
    }
}

// MARK: - Global AppTheme Snapshot & SwiftUI Environment (Apple HIG Semantic Hierarchy)

/// Immutable, pre-built semantic color snapshot distributed across the entire app
/// via `@Environment(\.appTheme)` and `AppThemeStore.shared`.
///
/// Mirrors Apple HIG's semantic hierarchy (Plain + Grouped surfaces, 4-tier labels,
/// fill/border, safe global controlTint, semantic status) so Default Theme maps 1:1
/// to native iOS semantic colors while custom themes (ChatGPT / Claude / DeepSeek /
/// Nagram presets) synchronize every screen consistently without per-view `@AppStorage` hacks.
struct AppTheme: Equatable, @unchecked Sendable {
    let revision: String
    let isDefault: Bool

    let pageBgUIColor: UIColor
    let secondaryBgUIColor: UIColor
    let groupedPageBgUIColor: UIColor
    let groupedCardBgUIColor: UIColor
    let elevatedBgUIColor: UIColor

    let textPrimaryUIColor: UIColor
    let textSecondaryUIColor: UIColor
    let textTertiaryUIColor: UIColor
    let textOnAccentUIColor: UIColor

    let controlFillUIColor: UIColor
    let separatorUIColor: UIColor
    let cardEdgeUIColor: UIColor

    let accentUIColor: UIColor
    let controlTintUIColor: UIColor
    let linkUIColor: UIColor
    let successUIColor: UIColor
    let warningUIColor: UIColor
    let dangerUIColor: UIColor
    let cautionUIColor: UIColor

    // Pre-built SwiftUI Color mirrors (built once per theme switch to avoid per-frame diff churn).
    let pageBg: Color
    let secondaryBg: Color
    let groupedPageBg: Color
    let groupedCardBg: Color
    let elevatedBg: Color

    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color
    let textOnAccent: Color

    let controlFill: Color
    let separator: Color
    let cardEdge: Color

    let accent: Color
    let controlTint: Color
    let link: Color
    let success: Color
    let warning: Color
    let danger: Color
    let caution: Color

    init(
        revision: String,
        isDefault: Bool,
        pageBg: UIColor,
        secondaryBg: UIColor,
        groupedPageBg: UIColor,
        groupedCardBg: UIColor,
        elevatedBg: UIColor,
        textPrimary: UIColor,
        textSecondary: UIColor,
        textTertiary: UIColor,
        textOnAccent: UIColor,
        controlFill: UIColor,
        separator: UIColor,
        cardEdge: UIColor,
        accent: UIColor,
        controlTint: UIColor,
        link: UIColor,
        success: UIColor,
        warning: UIColor,
        danger: UIColor,
        caution: UIColor
    ) {
        self.revision = revision
        self.isDefault = isDefault

        self.pageBgUIColor = pageBg
        self.secondaryBgUIColor = secondaryBg
        self.groupedPageBgUIColor = groupedPageBg
        self.groupedCardBgUIColor = groupedCardBg
        self.elevatedBgUIColor = elevatedBg
        self.textPrimaryUIColor = textPrimary
        self.textSecondaryUIColor = textSecondary
        self.textTertiaryUIColor = textTertiary
        self.textOnAccentUIColor = textOnAccent
        self.controlFillUIColor = controlFill
        self.separatorUIColor = separator
        self.cardEdgeUIColor = cardEdge
        self.accentUIColor = accent
        self.controlTintUIColor = controlTint
        self.linkUIColor = link
        self.successUIColor = success
        self.warningUIColor = warning
        self.dangerUIColor = danger
        self.cautionUIColor = caution

        self.pageBg = Color(pageBg)
        self.secondaryBg = Color(secondaryBg)
        self.groupedPageBg = Color(groupedPageBg)
        self.groupedCardBg = Color(groupedCardBg)
        self.elevatedBg = Color(elevatedBg)
        self.textPrimary = Color(textPrimary)
        self.textSecondary = Color(textSecondary)
        self.textTertiary = Color(textTertiary)
        self.textOnAccent = Color(textOnAccent)
        self.controlFill = Color(controlFill)
        self.separator = Color(separator)
        self.cardEdge = Color(cardEdge)
        self.accent = isDefault ? Color.accentColor : Color(accent)
        self.controlTint = isDefault ? Color.accentColor : Color(controlTint)
        self.link = Color(link)
        self.success = Color(success)
        self.warning = Color(warning)
        self.danger = Color(danger)
        self.caution = Color(caution)
    }

    static func == (lhs: AppTheme, rhs: AppTheme) -> Bool {
        lhs.revision == rhs.revision && lhs.isDefault == rhs.isDefault
    }

    static let systemDefault = AppTheme(
        revision: "",
        isDefault: true,
        pageBg: .systemBackground,
        secondaryBg: .secondarySystemBackground,
        groupedPageBg: .systemGroupedBackground,
        groupedCardBg: .secondarySystemGroupedBackground,
        elevatedBg: .secondarySystemBackground,
        textPrimary: .label,
        textSecondary: .secondaryLabel,
        textTertiary: .tertiaryLabel,
        textOnAccent: .white,
        controlFill: .tertiarySystemFill,
        separator: .separator,
        cardEdge: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 1, alpha: 0.30)
                : UIColor(white: 0, alpha: 0.08)
        },
        accent: UIColor(named: "AccentColor") ?? .tintColor,
        controlTint: UIColor(named: "AccentColor") ?? .tintColor,
        link: .systemBlue,
        success: .systemGreen,
        warning: .systemOrange,
        danger: .systemRed,
        caution: .systemYellow
    )
}

private struct AppThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue: AppTheme = .systemDefault
}

private struct ChatWallpaperTintEnabledKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct NagramSuppressGlassSurfaceKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeEnvironmentKey.self] }
        set { self[AppThemeEnvironmentKey.self] = newValue }
    }

    /// True inside the Chat screen (`AIChatView`) so floating glass chrome
    /// harmonizes softly with the active chat wallpaper without tinting Home
    /// or Settings surfaces.
    var chatWallpaperTintEnabled: Bool {
        get { self[ChatWallpaperTintEnabledKey.self] }
        set { self[ChatWallpaperTintEnabledKey.self] = newValue }
    }

    /// True inside a content-only platter clone hosted by
    /// `NagramSettingsPlatterTransitionView`, hiding the SwiftUI glass backdrop
    /// while preserving pixel-identical layout geometry for live vector content.
    var nagramSuppressGlassSurface: Bool {
        get { self[NagramSuppressGlassSurfaceKey.self] }
        set { self[NagramSuppressGlassSurfaceKey.self] = newValue }
    }
}

/// Single reactive source of truth for the active `AppTheme` across SwiftUI
/// (`@Environment(\.appTheme)`) and UIKit windows (`UIWindow.tintColor`).
@MainActor
final class AppThemeStore: ObservableObject {
    static let shared = AppThemeStore()

    @Published private(set) var current: AppTheme = .systemDefault

    private init() {}

    func apply(_ theme: AppTheme) {
        if current != theme {
            current = theme
        }
        syncWindowTint()
    }

    func syncWindowTint() {
        let targetTint: UIColor? = current.isDefault ? nil : current.controlTintUIColor
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                if window.tintColor != targetTint {
                    window.tintColor = targetTint
                }
            }
        }
    }
}

// MARK: - CoreAnimation Backdrop & Filter Runtime

enum NagramBackdropRuntime {
    private static let backdropClass: CALayer.Type? = {
        let name = ("CA" as NSString).appendingFormat("BackdropLayer") as String
        return NSClassFromString(name) as? CALayer.Type
    }()

    private static let filterClass: AnyObject? = {
        let name = ("CA" as NSString).appendingFormat("Filter") as String
        return NSClassFromString(name)
    }()

    private static let filterWithTypeSel = NSSelectorFromString("filterWithType:")
    private static let setScaleSel = NSSelectorFromString("setScale:")

    static let supportsGlassBackdrop: Bool = {
        guard backdropClass != nil else { return false }
        return makeBlurFilter(radius: 2.0) != nil && makeNagramColorMatrixFilter() != nil
    }()

    static let supportsVariableBlur: Bool = {
        guard backdropClass != nil else { return false }
        return makeRawFilter(type: "variableBlur") != nil
    }()

    static func makeBackdropLayer(scale: Double) -> CALayer? {
        guard let cls = backdropClass else { return nil }
        let layer = cls.init()
        layer.delegate = NagramNullActionLayerDelegate.shared
        if layer.responds(to: setScaleSel) {
            layer.setValue(scale as NSNumber, forKey: "scale")
        }
        layer.rasterizationScale = CGFloat(scale)
        return layer
    }

    private static func makeRawFilter(type: String) -> NSObject? {
        guard let cls = filterClass as? NSObjectProtocol,
              cls.responds(to: filterWithTypeSel),
              let unmanaged = cls.perform(filterWithTypeSel, with: type) else {
            return nil
        }
        return unmanaged.takeUnretainedValue() as? NSObject
    }

    static func makeBlurFilter(radius: Double, normalizeEdges: Bool = true) -> NSObject? {
        guard let filter = makeRawFilter(type: "gaussianBlur") else { return nil }
        filter.setValue(radius as NSNumber, forKey: "inputRadius")
        filter.setValue(normalizeEdges as NSNumber, forKey: "inputNormalizeEdges")
        return filter
    }

    /// Exact `CAColorMatrix` from Nagram-iOS `LegacyGlassView.swift` (lines 157–164),
    /// interpolated linearly from identity (`strength == 0`) to full vibrancy (`strength == 1`)
    /// so dialing custom glass tint strength from 100% down to 0% is continuous with zero step jump.
    static func makeNagramColorMatrixFilter(strength: CGFloat = 1.0) -> NSObject? {
        guard let filter = makeRawFilter(type: "colorMatrix") else { return nil }
        let t = Float32(min(max(strength, 0.0), 1.0))
        let full: [Float32] = [
            2.6705, -1.1087999, -0.1117, 0.0, 0.049999997,
            -0.3295, 1.8914, -0.111899994, 0.0, 0.049999997,
            -0.3297, -1.1084, 2.8881, 0.0, 0.049999997,
            0.0, 0.0, 0.0, 1.0, 0.0
        ]
        let identity: [Float32] = [
            1.0, 0.0, 0.0, 0.0, 0.0,
            0.0, 1.0, 0.0, 0.0, 0.0,
            0.0, 0.0, 1.0, 0.0, 0.0,
            0.0, 0.0, 0.0, 1.0, 0.0
        ]
        let matrix: [Float32] = (t >= 0.999)
            ? full
            : zip(identity, full).map { idVal, fullVal in idVal + (fullVal - idVal) * t }
        let value: NSValue? = matrix.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return nil }
            return NSValue(bytes: base, objCType: "{CAColorMatrix=ffffffffffffffffffff}")
        }
        guard let value else { return nil }
        filter.setValue(value, forKey: "inputColorMatrix")
        filter.setValue(true as NSNumber, forKey: "inputBackdropAware")
        return filter
    }

    static func makeVariableBlurFilter(radius: CGFloat, maskImage: CGImage) -> NSObject? {
        guard let filter = makeRawFilter(type: "variableBlur") else { return nil }
        filter.setValue(radius as NSNumber, forKey: "inputRadius")
        filter.setValue(true as NSNumber, forKey: "inputNormalizeEdges")
        filter.setValue(maskImage, forKey: "inputMaskImage")
        return filter
    }
}

extension UINavigationBar {
    nonisolated(unsafe) private static var nagramSuppressLightShadowKey: UInt8 = 0

    /// Opt-in flag set by `NagramSettingsChrome` so every `NagramGlassUIView`
    /// hosted inside that navigation bar suppresses its light-mode drop shadow
    /// on frame 0 without needing a tight module coupling back to `NagramSettingsChrome`.
    var nagramSuppressesLightModeGlassShadow: Bool {
        get { (objc_getAssociatedObject(self, &Self.nagramSuppressLightShadowKey) as? Bool) ?? false }
        set { objc_setAssociatedObject(self, &Self.nagramSuppressLightShadowKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

final class NagramNullActionLayerDelegate: NSObject, CALayerDelegate {
    static let shared = NagramNullActionLayerDelegate()
    func action(for layer: CALayer, forKey event: String) -> CAAction? {
        NSNull()
    }
}

// MARK: - Pure UIKit Nagram Glass View (LegacyGlassView + GlassBackgroundComponent)

final class NagramGlassUIView: UIView {
    enum CornerMode: Equatable {
        case capsule
        case fixed(CGFloat)
    }

    var cornerMode: CornerMode = .capsule {
        didSet { if oldValue != cornerMode { setNeedsLayout() } }
    }
    var customTintColor: UIColor? = nil {
        didSet { applyColors() }
    }
    var showsShadow: Bool = true {
        didSet { if oldValue != showsShadow { applyShadow() } }
    }
    /// Suppresses the outer drop shadow in light mode (matching Home's clean
    /// `.noneInLightMode` nav-bar capsules on solid/grouped light backgrounds).
    var suppressesShadowInLightMode: Bool = false {
        didSet { if oldValue != suppressesShadowInLightMode { applyShadow() } }
    }
    /// Uses `clear` backdrop (`r = 2.0/6.0`, no heavy panel fill) when true.
    var isClearStyle: Bool = false {
        didSet { if oldValue != isClearStyle { rebuildFilters(); applyColors() } }
    }
    /// Blends the active chat wallpaper's representative hue into the glass
    /// panel fill (scoped to chat chrome & chat-hosted popovers only).
    /// The rim is derived only from that fill using upstream HSV/A rules.
    var usesWallpaperTint: Bool = false {
        didSet { if oldValue != usesWallpaperTint { applyColors() } }
    }

    private let clipContainer = UIView()
    private var backdropLayer: CALayer?
    private var fallbackBlurView: UIVisualEffectView?
    private let fillLayer = CALayer()
    private let innerRimLayer = CALayer()
    private let outerHairlineLayer = CALayer()
    private var resolvedRimColor: UIColor = UIColor(white: 1.0, alpha: 0.3)
    private var lastAppliedRimCacheKey: AsymmetricRimCacheKey?
    private var radialTouchHighlightLayer: CAGradientLayer?
    private(set) var livePressScale: CGFloat = 1.0
    private(set) var livePressGlow: CGFloat = 0.0
    private var livePressUpdatedAt: CFTimeInterval = 0.0
    private nonisolated(unsafe) var themeObserver: NSObjectProtocol?
    private nonisolated(unsafe) var wallpaperObserver: NSObjectProtocol?
    private nonisolated(unsafe) var glassTintObserver: NSObjectProtocol?
    private nonisolated(unsafe) var legacyGlassObserver: NSObjectProtocol?

    var highlightClipContainer: UIView { clipContainer }

    /// Records the live press expansion & glow from `NagramTouchAnimator` /
    /// `NagramTouchEffectModifier` so a navigation transition triggered by
    /// releasing this capsule inherits its live press state 1:1 (matching
    /// `NavigationBarPlatterTransitionView.swift` L623–648).
    func recordLivePressState(scale: CGFloat, glow: CGFloat) {
        livePressScale = max(1.0, scale)
        livePressGlow = max(0.0, min(1.0, glow))
        livePressUpdatedAt = CACurrentMediaTime()
    }

    func activePressStateForTransition() -> (scale: CGFloat, glow: CGFloat) {
        let age = CACurrentMediaTime() - livePressUpdatedAt
        guard age >= 0.0 && age < 0.22 else { return (1.0, 0.0) }
        return (livePressScale, livePressGlow)
    }

    /// 1:1 port of Nagram-iOS `TouchEffect.swift` radial touch sheen (L160–197,
    /// L291–315): 8-stop cubic-bezier radial gradient (300×300pt) clipped inside
    /// `clipContainer`, following the finger with 0.12s easeOut in / 0.22s out.
    func updateRadialTouchHighlight(isTracking: Bool, location: CGPoint?, animated: Bool) {
        let layer: CAGradientLayer
        if let existing = radialTouchHighlightLayer {
            layer = existing
        } else {
            let grad = Self.makeRadialTouchHighlightLayer()
            clipContainer.layer.addSublayer(grad)
            radialTouchHighlightLayer = grad
            layer = grad
        }
        let targetOpacity: Float = isTracking ? 0.12 : 0.0
        let size = CGSize(width: 300.0, height: 300.0)
        if let location {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.bounds = CGRect(origin: .zero, size: size)
            layer.position = location
            CATransaction.commit()
        }
        if animated {
            let anim = CABasicAnimation(keyPath: "opacity")
            anim.fromValue = layer.presentation()?.opacity ?? layer.opacity
            layer.opacity = targetOpacity
            anim.toValue = targetOpacity
            anim.duration = isTracking ? 0.12 : 0.22
            anim.timingFunction = CAMediaTimingFunction(name: isTracking ? .easeOut : .easeInEaseOut)
            layer.add(anim, forKey: "opacity")
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.opacity = targetOpacity
            CATransaction.commit()
        }
    }

    private static func makeRadialTouchHighlightLayer() -> CAGradientLayer {
        func bezierEaseInOut(_ t: CGFloat) -> CGFloat {
            // Cubic bezier (0.42, 0.0, 0.58, 1.0) matching TouchEffect.swift L173
            let u = 1.0 - t
            return 3.0 * u * u * t * 0.0 + 3.0 * u * t * t * 1.0 + t * t * t
        }
        let layer = CAGradientLayer()
        layer.type = .radial
        let baseAlpha: CGFloat = 0.5
        let numSteps = 8
        let firstStep = 1
        let firstLocation: CGFloat = 0.5
        var colors: [CGColor] = []
        var locations: [NSNumber] = []
        for i in 0..<numSteps {
            if i < firstStep {
                colors.append(UIColor(white: 1.0, alpha: 1.0).cgColor)
                locations.append(0.0)
            } else {
                let step = CGFloat(i - firstStep) / CGFloat(numSteps - firstStep - 1)
                let value = 1.0 - bezierEaseInOut(step)
                colors.append(UIColor(white: 1.0, alpha: baseAlpha * value).cgColor)
                locations.append(NSNumber(value: Double(firstLocation + (1.0 - firstLocation) * step)))
            }
        }
        layer.colors = colors
        layer.locations = locations
        layer.startPoint = CGPoint(x: 0.5, y: 0.5)
        layer.endPoint = CGPoint(x: 1.0, y: 1.0)
        layer.opacity = 0.0
        layer.actions = [
            "position": NSNull(),
            "bounds": NSNull(),
            "opacity": NSNull()
        ]
        return layer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = false

        clipContainer.isUserInteractionEnabled = false
        clipContainer.clipsToBounds = true
        addSubview(clipContainer)

        fillLayer.delegate = NagramNullActionLayerDelegate.shared
        innerRimLayer.delegate = NagramNullActionLayerDelegate.shared
        innerRimLayer.backgroundColor = UIColor.clear.cgColor
        innerRimLayer.contentsGravity = .resize
        outerHairlineLayer.delegate = NagramNullActionLayerDelegate.shared
        outerHairlineLayer.backgroundColor = UIColor.clear.cgColor
        // Keep the inert layer in existing shape-animation synchronization;
        // upstream legacy glass has no additional outer hairline.
        outerHairlineLayer.borderWidth = 0.0
        outerHairlineLayer.borderColor = UIColor.clear.cgColor

        if NagramBackdropRuntime.supportsGlassBackdrop,
           let bd = NagramBackdropRuntime.makeBackdropLayer(scale: 1.0) {
            backdropLayer = bd
            clipContainer.layer.addSublayer(bd)
        } else {
            let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
            blur.isUserInteractionEnabled = false
            fallbackBlurView = blur
            clipContainer.addSubview(blur)
        }

        clipContainer.layer.addSublayer(fillLayer)
        clipContainer.layer.addSublayer(innerRimLayer)
        layer.addSublayer(outerHairlineLayer)

        rebuildFilters()
        applyColors()
        applyShadow()

        themeObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.themeDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyColors()
            }
        }
        wallpaperObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.wallpaperDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyColors()
            }
        }
        glassTintObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.glassTintDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyColors()
                self?.setNeedsLayout()
            }
        }
        legacyGlassObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("LiquidGlassLegacySettingsDidChange"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyColors()
                self?.setNeedsLayout()
            }
        }
    }

    /// Forces a synchronous theme-colour refresh (called from SwiftUI `updateUIView`
    /// when `@AppStorage` theme, wallpaper, or glass tint strength changes).
    func refreshTheme() {
        applyColors()
        setNeedsLayout()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let themeObserver { NotificationCenter.default.removeObserver(themeObserver) }
        if let wallpaperObserver { NotificationCenter.default.removeObserver(wallpaperObserver) }
        if let glassTintObserver { NotificationCenter.default.removeObserver(glassTintObserver) }
        if let legacyGlassObserver { NotificationCenter.default.removeObserver(legacyGlassObserver) }
    }

    private func resolvedRadius(for rect: CGRect) -> CGFloat {
        let halfMin = min(rect.width, rect.height) * 0.5
        switch cornerMode {
        case .capsule:
            return halfMin
        case .fixed(let r):
            return min(r, halfMin)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            unclipNavigationBarAncestorsIfNeeded()
            if bounds.width > 0.5 && bounds.height > 0.5 {
                setNeedsLayout()
                layoutIfNeeded()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        unclipNavigationBarAncestorsIfNeeded()
        let b = bounds
        guard b.width > 0.5, b.height > 0.5 else { return }
        let radius = resolvedRadius(for: b)
        let isCapsule = (cornerMode == .capsule) || abs(radius - min(b.width, b.height) * 0.5) < 0.5
        let curve: CALayerCornerCurve = isCapsule ? .circular : .continuous

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        clipContainer.frame = b
        clipContainer.layer.cornerCurve = curve
        clipContainer.layer.cornerRadius = radius

        backdropLayer?.frame = b
        fallbackBlurView?.frame = b
        fillLayer.frame = b

        // Nagram asymmetric diagonal-highlight rim rendered via cached 9-slice
        // `CALayer.contents` (top-left & bottom-right bright `arcRadius`,
        // top-right & bottom-left clipped `smallerRadius`), keeping
        // `innerRimLayer` synchronized with `clipContainer` corner curves and
        // 120Hz render-server bounds/position keyframes.
        innerRimLayer.frame = b
        innerRimLayer.cornerCurve = curve
        innerRimLayer.cornerRadius = radius
        updateAsymmetricRimContents(forRadius: radius)

        outerHairlineLayer.frame = b
        outerHairlineLayer.cornerCurve = curve
        outerHairlineLayer.cornerRadius = radius

        layer.shadowPath = UIBezierPath(roundedRect: b.insetBy(dx: 0.25, dy: 0.25), cornerRadius: radius).cgPath
        CATransaction.commit()
    }

    /// Render-server keyframed shape animation ported from Nagram-iOS
    /// `GlassBackgroundComponent.swift` (`GlassBackgroundView.animateShape`, L2286–2344).
    /// Sets the final model geometry immediately and installs synchronized
    /// `CAKeyframeAnimation`s on `clipContainer`, `backdropLayer`, `fillLayer`,
    /// `innerRimLayer`, `outerHairlineLayer`, and `shadowPath` so live glass
    /// morphs smoothly at 120Hz without per-frame UIKit layout thrashing.
    func animateShape(
        sizes: [CGSize],
        cornerRadii: [CGFloat],
        timing: NagramKeyframeTiming
    ) {
        guard let last = sizes.last, let lastRadius = cornerRadii.last,
              sizes.count == cornerRadii.count, !sizes.isEmpty else {
            return
        }
        let clampedLast = CGSize(width: max(0.5, last.width), height: max(0.5, last.height))
        let lastRect = CGRect(origin: .zero, size: clampedLast)
        let lastCenter = CGPoint(x: clampedLast.width * 0.5, y: clampedLast.height * 0.5)
        let isCapsule = (cornerMode == .capsule) || abs(lastRadius - min(clampedLast.width, clampedLast.height) * 0.5) < 0.5
        let curve: CALayerCornerCurve = isCapsule ? .circular : .continuous

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clipContainer.bounds = lastRect
        clipContainer.center = lastCenter
        clipContainer.layer.cornerCurve = curve
        clipContainer.layer.cornerRadius = lastRadius

        backdropLayer?.bounds = lastRect
        backdropLayer?.position = lastCenter
        fallbackBlurView?.bounds = lastRect
        fallbackBlurView?.center = lastCenter
        fillLayer.bounds = lastRect
        fillLayer.position = lastCenter

        innerRimLayer.bounds = lastRect
        innerRimLayer.position = lastCenter
        innerRimLayer.cornerCurve = curve
        innerRimLayer.cornerRadius = lastRadius
        updateAsymmetricRimContents(forRadius: lastRadius)

        outerHairlineLayer.bounds = lastRect
        outerHairlineLayer.position = lastCenter
        outerHairlineLayer.cornerCurve = curve
        outerHairlineLayer.cornerRadius = lastRadius

        layer.shadowPath = UIBezierPath(
            roundedRect: lastRect.insetBy(dx: 0.25, dy: 0.25),
            cornerRadius: lastRadius
        ).cgPath
        CATransaction.commit()

        let boundsValues: [NSValue] = sizes.map {
            NSValue(cgRect: CGRect(origin: .zero, size: CGSize(width: max(0.5, $0.width), height: max(0.5, $0.height))))
        }
        let centerValues: [NSValue] = sizes.map {
            NSValue(cgPoint: CGPoint(x: max(0.5, $0.width) * 0.5, y: max(0.5, $0.height) * 0.5))
        }
        let radiusValues: [NSNumber] = cornerRadii.map { NSNumber(value: Double(max(0.0, $0))) }

        let shapeLayers: [CALayer] = [
            clipContainer.layer,
            backdropLayer,
            fallbackBlurView?.layer,
            fillLayer,
            innerRimLayer,
            outerHairlineLayer
        ].compactMap { $0 }

        for targetLayer in shapeLayers {
            nagramAddKeyframes(to: targetLayer, key: "nagramGlass.bounds", keyPath: "bounds", values: boundsValues, timing: timing)
            nagramAddKeyframes(to: targetLayer, key: "nagramGlass.position", keyPath: "position", values: centerValues, timing: timing)
        }
        let roundedLayers: [CALayer] = [
            clipContainer.layer,
            innerRimLayer,
            outerHairlineLayer
        ].compactMap { $0 }
        for roundedLayer in roundedLayers {
            nagramAddKeyframes(to: roundedLayer, key: "nagramGlass.cornerRadius", keyPath: "cornerRadius", values: radiusValues, timing: timing)
        }
        if layer.shadowOpacity > 0.001 {
            let shadowPaths: [Any] = zip(sizes, cornerRadii).map { size, r in
                let rect = CGRect(origin: .zero, size: CGSize(width: max(0.5, size.width), height: max(0.5, size.height)))
                return UIBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), cornerRadius: max(0.0, r)).cgPath
            }
            nagramAddKeyframes(to: layer, key: "nagramGlass.shadowPath", keyPath: "shadowPath", values: shadowPaths, timing: timing)
        }
    }

    func clearShapeAnimations() {
        let keys = ["nagramGlass.bounds", "nagramGlass.position", "nagramGlass.cornerRadius", "nagramGlass.shadowPath", "nagramGlass.path"]
        let allLayers: [CALayer] = [
            layer,
            clipContainer.layer,
            backdropLayer,
            fallbackBlurView?.layer,
            fillLayer,
            innerRimLayer,
            outerHairlineLayer
        ].compactMap { $0 }
        for targetLayer in allLayers {
            for key in keys {
                targetLayer.removeAnimation(forKey: key)
            }
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            applyColors()
            applyShadow()
        } else if previousTraitCollection?.displayScale != traitCollection.displayScale,
                  bounds.width > 0.5 && bounds.height > 0.5 {
            updateAsymmetricRimContents(forRadius: resolvedRadius(for: bounds))
        }
    }

    private func rebuildFilters() {
        guard let backdropLayer else { return }
        let reduce = UIAccessibility.isReduceTransparencyEnabled
        if reduce {
            backdropLayer.filters = nil
            backdropLayer.isHidden = true
            return
        }
        backdropLayer.isHidden = false
        let isDark = traitCollection.userInterfaceStyle == .dark
        let hasWallpaperTint = usesWallpaperTint && (NagramOpticsThemeBridge.activeWallpaperTintColor(isDark) != nil)
        let tintStrength = NagramOpticsThemeBridge.currentGlassTintStrength
        // Keep refractive blur active at every tint strength (`2.0pt` at 100% smoothly
        // widening to `3.0pt` at 0% clear glass) while scaling Nagram's vibrancy matrix
        // smoothly to zero so 0% clear glass stays crisp without white-clipping.
        let blurRadius: Double = isClearStyle
            ? 3.0
            : (hasWallpaperTint ? 6.0 : (2.0 + (1.0 - Double(tintStrength)) * 1.0))
        if let blur = NagramBackdropRuntime.makeBlurFilter(radius: blurRadius) {
            if !isClearStyle && !hasWallpaperTint && tintStrength > 0.001,
               let matrix = NagramBackdropRuntime.makeNagramColorMatrixFilter(strength: tintStrength) {
                backdropLayer.filters = [matrix, blur]
            } else {
                backdropLayer.filters = [blur]
            }
        }
    }

    func applyColors() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let reduce = UIAccessibility.isReduceTransparencyEnabled
        rebuildFilters()

        if let fallbackBlurView {
            fallbackBlurView.isHidden = reduce
            fallbackBlurView.effect = reduce ? nil : UIBlurEffect(style: .systemUltraThinMaterial)
        }

        if reduce {
            fillLayer.backgroundColor = NagramOpticsThemeBridge.fallbackInputBackground().resolvedColor(with: traitCollection).cgColor
            lastAppliedRimCacheKey = nil
            innerRimLayer.contents = nil
            innerRimLayer.borderWidth = 0.8
            innerRimLayer.borderColor = NagramOpticsThemeBridge.borderColor().resolvedColor(with: traitCollection).withAlphaComponent(0.35).cgColor
            outerHairlineLayer.borderColor = UIColor.clear.cgColor
            return
        }

        let tintStrength = NagramOpticsThemeBridge.currentGlassTintStrength

        // Locally themed fill retained intentionally (upstream panel defaults
        // are white 0.11 @ 0.85 dark / white 1.0 @ 0.70 light).
        // When a Chat Wallpaper is active on a chat-scoped surface, harmonize
        // the glass fill softly with the wallpaper's representative hue
        // while keeping opacity airier so the pattern breathes through.
        // Otherwise, when a custom ChatTheme is active, blend 34% of the theme's
        // surface hue so warm/tinted themes harmonize naturally.
        let baseFill: UIColor
        let themeSurface = NagramOpticsThemeBridge.customThemeSurfaceColor(isDark)
        let wallpaperTint: UIColor? = usesWallpaperTint
            ? NagramOpticsThemeBridge.activeWallpaperTintColor(isDark)
            : nil
        if isClearStyle {
            if let wallpaperTint {
                baseFill = wallpaperTint.withAlphaComponent(isDark ? 0.42 : 0.34)
            } else if let themeSurface {
                let clearBase = isDark ? UIColor(white: 0.08, alpha: 1.0) : UIColor(white: 1.0, alpha: 1.0)
                baseFill = Self.blend(clearBase, with: themeSurface, fraction: 0.24)
                    .withAlphaComponent(isDark ? 0.36 : 0.24)
            } else {
                baseFill = isDark ? UIColor(white: 0.08, alpha: 0.34) : UIColor(white: 1.0, alpha: 0.22)
            }
        } else if let wallpaperTint {
            // Tier-1 harmonized chrome fill directly derived from wallpaper hue
            // (already normalized for readability in light & dark mode).
            var wr: CGFloat = 0, wg: CGFloat = 0, wb: CGFloat = 0, wa: CGFloat = 1
            if wallpaperTint.getRed(&wr, green: &wg, blue: &wb, alpha: &wa) {
                let targetAlpha = (wa >= 0.99) ? (isDark ? 0.82 : 0.80) : wa
                baseFill = UIColor(red: wr, green: wg, blue: wb, alpha: targetAlpha)
            } else {
                baseFill = wallpaperTint.withAlphaComponent(isDark ? 0.82 : 0.80)
            }
        } else if let themeSurface {
            let nagramPanel = isDark ? UIColor(white: 0.11, alpha: 1.0) : UIColor(white: 1.0, alpha: 1.0)
            baseFill = Self.blend(nagramPanel, with: themeSurface, fraction: 0.34)
                .withAlphaComponent(isDark ? 0.85 : 0.74)
        } else {
            baseFill = isDark
                ? UIColor(white: 0.11, alpha: 0.84)
                : UIColor(white: 1.0, alpha: 0.72)
        }

        let resolvedFill: UIColor
        if let tint = customTintColor?.resolvedColor(with: traitCollection) {
            var tr: CGFloat = 0, tg: CGFloat = 0, tb: CGFloat = 0, ta: CGFloat = 0
            tint.getRed(&tr, green: &tg, blue: &tb, alpha: &ta)
            let tintedRGB = UIColor(red: tr, green: tg, blue: tb, alpha: 1.0)
            let mixFraction = min(max(ta, 0.18), 0.55)
            resolvedFill = Self.blend(baseFill, with: tintedRGB, fraction: mixFraction)
                .withAlphaComponent(isDark ? 0.82 : 0.78)
        } else {
            resolvedFill = baseFill
        }

        var fr: CGFloat = 0, fg: CGFloat = 0, fb: CGFloat = 0, fa: CGFloat = 0
        if resolvedFill.getRed(&fr, green: &fg, blue: &fb, alpha: &fa) {
            fillLayer.backgroundColor = UIColor(red: fr, green: fg, blue: fb, alpha: fa * tintStrength).cgColor
        } else {
            fillLayer.backgroundColor = resolvedFill.withAlphaComponent(tintStrength).cgColor
        }

        // Upstream selects the rim from the effective (transparency-adjusted)
        // fill, not the theme/wallpaper independently. Do not brighten clear glass.
        let effectiveFill = UIColor(cgColor: fillLayer.backgroundColor ?? UIColor.clear.cgColor)
        let rim = Self.legacyRimStyle(fillColor: effectiveFill, isDark: isDark)
        resolvedRimColor = Self.legacyRimSourceColor(rim, over: effectiveFill)
        outerHairlineLayer.borderColor = UIColor.clear.cgColor
        if bounds.width > 0.5 && bounds.height > 0.5 {
            updateAsymmetricRimContents(forRadius: resolvedRadius(for: bounds))
        } else {
            lastAppliedRimCacheKey = nil
            innerRimLayer.borderWidth = 0.0
            innerRimLayer.borderColor = nil
            innerRimLayer.contents = nil
        }
    }

    // NextAlone/Nagram-iOS GlassBackgroundComponent.swift:
    // tint-kind factors at L1043–1074; active rim branches at L1637–1657
    // and L1758–1777 (not the commented-out inner-shadow experiment).
    // Width follows the explicit custom-rounded CGContext.setLineWidth call.
    // The size/circle overload computes the same width for its path insets,
    // but omits setLineWidth before strokePath (CGContext defaults to 1pt).
    private var legacyRimWidth: CGFloat {
        0.8 * (isClearStyle ? 2.0 : 1.0)
    }

    private struct LegacyRimStyle {
        let alpha: CGFloat
        let blendMode: CGBlendMode
    }

    private static func legacyRimStyle(fillColor: UIColor, isDark: Bool) -> LegacyRimStyle {
        var a: CGFloat = 0.0
        var b: CGFloat = 0.0
        var s: CGFloat = 0.0
        fillColor.getHue(nil, saturation: &s, brightness: &b, alpha: &a)
        let baseAlpha: CGFloat = isDark ? 0.3 : 0.6
        if s == 0.0 && abs(a - 0.7) < 0.1 && !isDark {
            return LegacyRimStyle(alpha: baseAlpha, blendMode: .normal)
        } else if s <= 0.3 && !isDark {
            return LegacyRimStyle(alpha: 0.7 * baseAlpha, blendMode: .normal)
        } else if b >= 0.2 {
            let maxAlpha: CGFloat = isDark ? 0.7 : 0.8
            return LegacyRimStyle(alpha: max(0.5, min(1.0, maxAlpha * s)) * baseAlpha, blendMode: .overlay)
        } else {
            return LegacyRimStyle(alpha: 0.5 * baseAlpha, blendMode: .normal)
        }
    }

    /// Upstream renders fill + white stroke into one transparent foreground
    /// image: overlay blends against the *fill*, never the live blurred scene.
    /// For white overlay, B(Cb, 1) = min(1, 2*Cb). Its normal-source equivalent
    /// over a translucent fill is (1-Ab) + Ab*B, with the original stroke alpha.
    /// This reproduces that foreground's color/alpha without a compositingFilter
    /// (which would incorrectly blend against the backdrop as well).
    /// Paired with `generateAsymmetricRimImage` on `innerRimLayer.contents`
    /// (9-slice `contentsCenter`), this matches upstream's asymmetric clipped
    /// diagonal-highlight arcs while staying synchronized with 120Hz
    /// render-server bounds/position/cornerRadius keyframes.
    private static func legacyRimSourceColor(_ rim: LegacyRimStyle, over fill: UIColor) -> UIColor {
        guard rim.blendMode == .overlay else {
            return UIColor(white: 1.0, alpha: rim.alpha)
        }
        var r: CGFloat = 0.0, g: CGFloat = 0.0, b: CGFloat = 0.0, a: CGFloat = 0.0
        guard fill.getRed(&r, green: &g, blue: &b, alpha: &a) else {
            return UIColor(white: 1.0, alpha: rim.alpha)
        }
        func source(_ channel: CGFloat) -> CGFloat {
            (1.0 - a) + a * min(1.0, 2.0 * channel)
        }
        return UIColor(red: source(r), green: source(g), blue: source(b), alpha: rim.alpha)
    }

    private struct AsymmetricRimCacheKey: Hashable {
        let halfPtRadius: Int
        let hundredthLineWidth: Int
        let rgba: UInt32
        let scale: Int
    }

    private static var asymmetricRimCache: [AsymmetricRimCacheKey: UIImage] = [:]

    private var resolvedDisplayScale: CGFloat {
        if traitCollection.displayScale > 0.0 {
            return traitCollection.displayScale
        }
        if let windowScale = window?.windowScene?.screen.scale, windowScale > 0.0 {
            return windowScale
        }
        return 3.0
    }

    private func updateAsymmetricRimContents(forRadius radius: CGFloat) {
        if UIAccessibility.isReduceTransparencyEnabled {
            lastAppliedRimCacheKey = nil
            innerRimLayer.contents = nil
            innerRimLayer.borderWidth = 0.8
            return
        }

        innerRimLayer.borderWidth = 0.0
        innerRimLayer.borderColor = nil

        guard radius >= 2.0 else {
            lastAppliedRimCacheKey = nil
            innerRimLayer.contents = nil
            return
        }

        let quantizedRadius = max(2.0, floor(radius * 2.0) * 0.5)
        let lineWidth = legacyRimWidth
        let scale = resolvedDisplayScale
        let key = AsymmetricRimCacheKey(
            halfPtRadius: Int((quantizedRadius * 2.0).rounded()),
            hundredthLineWidth: Int((lineWidth * 100.0).rounded()),
            rgba: Self.quantizedRGBA(resolvedRimColor),
            scale: Int(scale.rounded())
        )
        if lastAppliedRimCacheKey == key, innerRimLayer.contents != nil {
            return
        }

        let image = Self.asymmetricRimImage(
            for: key,
            radius: quantizedRadius,
            lineWidth: lineWidth,
            color: resolvedRimColor,
            scale: scale
        )
        lastAppliedRimCacheKey = key

        let side = quantizedRadius * 2.0
        let pixelStep = 1.0 / max(1.0, side * scale)
        innerRimLayer.contents = image.cgImage
        innerRimLayer.contentsScale = image.scale
        innerRimLayer.contentsCenter = CGRect(
            x: 0.5 - pixelStep * 0.5,
            y: 0.5 - pixelStep * 0.5,
            width: pixelStep,
            height: pixelStep
        )
    }

    private static func quantizedRGBA(_ color: UIColor) -> UInt32 {
        var r: CGFloat = 1.0, g: CGFloat = 1.0, b: CGFloat = 1.0, a: CGFloat = 0.0
        if !color.getRed(&r, green: &g, blue: &b, alpha: &a) {
            var w: CGFloat = 1.0
            if color.getWhite(&w, alpha: &a) {
                r = w
                g = w
                b = w
            }
        }
        let ri = UInt32(max(0, min(255, Int((r * 255.0).rounded()))))
        let gi = UInt32(max(0, min(255, Int((g * 255.0).rounded()))))
        let bi = UInt32(max(0, min(255, Int((b * 255.0).rounded()))))
        let ai = UInt32(max(0, min(255, Int((a * 255.0).rounded()))))
        return (ri << 24) | (gi << 16) | (bi << 8) | ai
    }

    private static func asymmetricRimImage(
        for key: AsymmetricRimCacheKey,
        radius: CGFloat,
        lineWidth: CGFloat,
        color: UIColor,
        scale: CGFloat
    ) -> UIImage {
        if let cached = asymmetricRimCache[key] {
            return cached
        }
        let rendered = generateAsymmetricRimImage(
            radius: radius,
            lineWidth: lineWidth,
            color: color,
            scale: scale
        )
        if asymmetricRimCache.count >= 64 {
            asymmetricRimCache.removeAll(keepingCapacity: true)
        }
        asymmetricRimCache[key] = rendered
        return rendered
    }

    /// 1:1 port of NextAlone/Nagram-iOS `GlassBackgroundComponent.swift`
    /// `generateLegacyGlassImage` (L1657–1682): clips to the outer circular
    /// silhouette of diameter `2 * radius`, then strokes an inset path whose
    /// top-left and bottom-right corners use `arcRadius` (full bright specular
    /// arc) while top-right and bottom-left use `smallerRadius = max(0,
    /// arcRadius - lineWidth * 1.33)` (pushed past the outer clip so opposite
    /// corners taper cleanly). Rendered stroke-only for 9-slice
    /// `CALayer.contentsCenter` stretching on `innerRimLayer`.
    private static func generateAsymmetricRimImage(
        radius: CGFloat,
        lineWidth: CGFloat,
        color: UIColor,
        scale: CGFloat
    ) -> UIImage {
        let side = max(4.0, radius * 2.0)
        let size = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(1.0, scale)
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let context = ctx.cgContext
            let outerRect = CGRect(origin: .zero, size: size)

            context.addEllipse(in: outerRect)
            context.clip()

            let insetRect = outerRect.insetBy(dx: lineWidth * 0.5, dy: lineWidth * 0.5)
            guard insetRect.width > 0.5, insetRect.height > 0.5 else { return }

            let arcRadius = insetRect.height * 0.5
            let smallerRadius = max(0.0, arcRadius - lineWidth * 1.33)

            context.setLineWidth(lineWidth)
            context.setStrokeColor(color.cgColor)
            context.move(to: CGPoint(x: insetRect.minX, y: insetRect.minY + arcRadius))
            // Top-left corner (regular radius)
            context.addArc(
                tangent1End: CGPoint(x: insetRect.minX, y: insetRect.minY),
                tangent2End: CGPoint(x: insetRect.minX + arcRadius, y: insetRect.minY),
                radius: arcRadius
            )
            context.addLine(to: CGPoint(x: insetRect.maxX - smallerRadius, y: insetRect.minY))
            // Top-right corner (smaller radius)
            context.addArc(
                tangent1End: CGPoint(x: insetRect.maxX, y: insetRect.minY),
                tangent2End: CGPoint(x: insetRect.maxX, y: insetRect.minY + smallerRadius),
                radius: smallerRadius
            )
            context.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.maxY - arcRadius))
            // Bottom-right corner (regular radius)
            context.addArc(
                tangent1End: CGPoint(x: insetRect.maxX, y: insetRect.maxY),
                tangent2End: CGPoint(x: insetRect.maxX - arcRadius, y: insetRect.maxY),
                radius: arcRadius
            )
            context.addLine(to: CGPoint(x: insetRect.minX + smallerRadius, y: insetRect.maxY))
            // Bottom-left corner (smaller radius)
            context.addArc(
                tangent1End: CGPoint(x: insetRect.minX, y: insetRect.maxY),
                tangent2End: CGPoint(x: insetRect.minX, y: insetRect.maxY - smallerRadius),
                radius: smallerRadius
            )
            context.closePath()
            context.strokePath()
        }
    }

    private var navBarSuppressesShadowInLightMode: Bool = false

    private func unclipNavigationBarAncestorsIfNeeded() {
        var chain: [UIView] = []
        var current = superview
        var foundNavBar: UINavigationBar?
        var depth = 0
        while let view = current, depth < 10 {
            if let navBar = view as? UINavigationBar {
                foundNavBar = navBar
                break
            }
            if view is UIScrollView {
                break
            }
            chain.append(view)
            current = view.superview
            depth += 1
        }
        guard let navBar = foundNavBar else {
            if navBarSuppressesShadowInLightMode {
                navBarSuppressesShadowInLightMode = false
                applyShadow()
            }
            return
        }
        let suppress = navBar.nagramSuppressesLightModeGlassShadow
        if navBarSuppressesShadowInLightMode != suppress {
            navBarSuppressesShadowInLightMode = suppress
            applyShadow()
        }
        // Always unclip navigation-bar ancestors (even when light-mode drop shadow
        // is suppressed) so `NagramTouchEffect`'s +20pt liquid press expansion and
        // rubber stretch never clip against `_UIButtonBarButton` / `_UIHostingView`.
        for ancestor in chain {
            if ancestor.clipsToBounds {
                ancestor.clipsToBounds = false
            }
            if ancestor.layer.masksToBounds {
                ancestor.layer.masksToBounds = false
            }
        }
    }

    private func applyShadow() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let suppressLight = suppressesShadowInLightMode || navBarSuppressesShadowInLightMode
        guard showsShadow, !(suppressLight && !isDark) else {
            layer.shadowOpacity = 0
            layer.shadowRadius = 0
            return
        }
        layer.shadowColor = UIColor.black.cgColor
        // Matches Nagram's wide 30pt @ 0.045 + 20pt @ 0.01 ambient float shadow
        // rather than a heavy dark halo.
        layer.shadowOpacity = isDark ? 0.18 : 0.065
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 2)
    }

    nonisolated static func blend(_ a: UIColor, with b: UIColor, fraction t: CGFloat) -> UIColor {
        var r0: CGFloat = 0, g0: CGFloat = 0, b0: CGFloat = 0, a0: CGFloat = 0
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        a.getRed(&r0, green: &g0, blue: &b0, alpha: &a0)
        b.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        let f = min(max(t, 0), 1)
        return UIColor(
            red: r0 + (r1 - r0) * f,
            green: g0 + (g1 - g0) * f,
            blue: b0 + (b1 - b0) * f,
            alpha: a0 + (a1 - a0) * f
        )
    }
}

struct NagramGlassSwiftUIBackdrop: UIViewRepresentable {
    let cornerMode: NagramGlassUIView.CornerMode
    var tint: UIColor? = nil
    var showsShadow: Bool = true
    var isClearStyle: Bool = false
    var usesWallpaperTint: Bool = false
    var refreshRevision: Int = 0
    @AppStorage(NagramOpticsThemeBridge.themeStorageKey) private var chatThemeId: String = ""
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0
    @AppStorage(NagramOpticsThemeBridge.glassTransparencyModeStorageKey) private var glassTransparencyMode: String = "system"
    @AppStorage(NagramOpticsThemeBridge.glassTintStrengthPercentStorageKey) private var glassTintStrengthPercent: Int = 100

    func makeUIView(context: Context) -> NagramGlassUIView {
        let v = NagramGlassUIView()
        v.overrideUserInterfaceStyle = (context.environment.colorScheme == .dark) ? .dark : .light
        v.cornerMode = cornerMode
        v.customTintColor = tint
        v.showsShadow = showsShadow
        v.isClearStyle = isClearStyle
        v.usesWallpaperTint = usesWallpaperTint
        v.isHidden = context.environment.nagramSuppressGlassSurface
        return v
    }

    func updateUIView(_ uiView: NagramGlassUIView, context: Context) {
        _ = chatThemeId
        _ = wallpaperId
        _ = homeWallpaperEnabled
        _ = wallpaperDimPercent
        _ = glassTransparencyMode
        _ = glassTintStrengthPercent
        _ = refreshRevision
        let targetStyle: UIUserInterfaceStyle = (context.environment.colorScheme == .dark) ? .dark : .light
        if uiView.overrideUserInterfaceStyle != targetStyle {
            uiView.overrideUserInterfaceStyle = targetStyle
        }
        uiView.cornerMode = cornerMode
        uiView.customTintColor = tint
        uiView.showsShadow = showsShadow
        uiView.isClearStyle = isClearStyle
        uiView.usesWallpaperTint = usesWallpaperTint
        uiView.isHidden = context.environment.nagramSuppressGlassSurface
        uiView.refreshTheme()
    }
}

// MARK: - Nagram TouchEffect (1:1 Port of NextAlone/Nagram-iOS TouchEffect.swift)

enum NagramTouchPhysics {
    struct Spring {
        let mass: CGFloat
        let stiffness: CGFloat
        let damping: CGFloat
    }

    // Verbatim Nagram-iOS TouchEffect.Parameters (TouchEffect.swift L141–156)
    static let liftOn = Spring(mass: 1.36, stiffness: 568.0, damping: 39.7)
    static let liftOff = Spring(mass: 2.0, stiffness: 460.0, damping: 21.8)
    static let defaultSizeIncrease: CGFloat = 20.0

    struct EvaluatedTransform: Equatable {
        var scaleX: CGFloat = 1.0
        var scaleY: CGFloat = 1.0
        var offsetX: CGFloat = 0.0
        var offsetY: CGFloat = 0.0

        var transform3D: CATransform3D {
            var t = CATransform3DIdentity
            t.m11 = scaleX
            t.m22 = scaleY
            t.m41 = offsetX
            t.m42 = offsetY
            return t
        }
    }

    /// Exact 1:1 port of `TouchEffect.currentTransform(for:view:)` (TouchEffect.swift L216–278).
    static func evaluate(
        isTracking: Bool,
        size: CGSize,
        stretchVector: CGPoint,
        pressedScale: CGFloat? = nil,
        sizeIncrease: CGFloat = defaultSizeIncrease
    ) -> EvaluatedTransform {
        guard isTracking else { return EvaluatedTransform() }
        let viewWidth = max(1.0, size.width)
        let viewHeight = max(1.0, size.height)
        let aspectRatio = viewWidth / viewHeight

        let baseScaleX: CGFloat
        let baseScaleY: CGFloat
        if let explicit = pressedScale {
            baseScaleX = explicit
            baseScaleY = explicit
        } else if viewWidth < viewHeight {
            let s = 1.0 + sizeIncrease / viewHeight
            baseScaleX = s
            baseScaleY = s
        } else {
            let s = 1.0 + sizeIncrease / viewWidth
            baseScaleX = s
            baseScaleY = s
        }

        let adjustedX = stretchVector.x / aspectRatio
        let length = hypot(adjustedX, stretchVector.y)
        guard length > 0.001 else {
            return EvaluatedTransform(scaleX: baseScaleX, scaleY: baseScaleY, offsetX: 0.0, offsetY: 0.0)
        }

        let nx = adjustedX / length
        let ny = stretchVector.y / length
        let k: CGFloat = -1.0 / ((length / viewHeight) / (5.0 * aspectRatio) + 1.0) + 1.0
        let additionalMaxScale = (viewHeight + 16.0 / aspectRatio) / viewHeight - 1.0
        let t = additionalMaxScale * k * aspectRatio
        let maxOffset: CGFloat = 24.0

        if abs(nx) > abs(ny) {
            let diff = abs(nx) - abs(ny)
            return EvaluatedTransform(
                scaleX: baseScaleX * (1.0 + t * diff),
                scaleY: baseScaleY / (1.0 + t * diff),
                offsetX: nx * maxOffset * k,
                offsetY: ny * maxOffset * k
            )
        } else {
            let diff = abs(ny) - abs(nx)
            return EvaluatedTransform(
                scaleX: baseScaleX / (1.0 + t * diff),
                scaleY: baseScaleY * (1.0 + t * diff),
                offsetX: nx * maxOffset * k,
                offsetY: ny * maxOffset * k
            )
        }
    }
}

final class NagramTouchAnimator {
    static let liftOn = NagramTouchPhysics.liftOn
    static let liftOff = NagramTouchPhysics.liftOff

    private weak var targetView: UIView?
    private weak var glassView: NagramGlassUIView?
    private let pressedScaleOverride: CGFloat?
    private let sizeIncrease: CGFloat
    private var isTracking = false
    private var stretchVector: CGPoint = .zero
    private var touchLocation: CGPoint?

    init(
        targetView: UIView,
        glassView: NagramGlassUIView? = nil,
        pressedScale: CGFloat? = nil,
        sizeIncrease: CGFloat = NagramTouchPhysics.defaultSizeIncrease
    ) {
        self.targetView = targetView
        self.glassView = glassView
        self.pressedScaleOverride = pressedScale
        self.sizeIncrease = sizeIncrease
    }

    var currentPresentationScale: CGFloat {
        guard let view = targetView else { return 1.0 }
        let t = view.layer.presentation()?.sublayerTransform ?? view.layer.sublayerTransform
        let sx = hypot(t.m11, t.m12)
        let sy = hypot(t.m21, t.m22)
        let s = max(sx, sy)
        return s.isFinite && s > 0.01 ? s : 1.0
    }

    func updateTracking(
        _ tracking: Bool,
        stretch: CGPoint = .zero,
        touchLocation: CGPoint? = nil,
        animated: Bool = true
    ) {
        let wasTracking = isTracking
        isTracking = tracking
        stretchVector = tracking ? stretch : .zero
        if let touchLocation {
            self.touchLocation = touchLocation
        }
        guard let view = targetView, !UIAccessibility.isReduceMotionEnabled else { return }

        let evaluated = NagramTouchPhysics.evaluate(
            isTracking: isTracking,
            size: view.bounds.size,
            stretchVector: stretchVector,
            pressedScale: pressedScaleOverride,
            sizeIncrease: sizeIncrease
        )
        let target = evaluated.transform3D

        if tracking {
            glassView?.recordLivePressState(scale: max(evaluated.scaleX, evaluated.scaleY), glow: 1.0)
        } else {
            let liveScale = currentPresentationScale
            glassView?.recordLivePressState(scale: liveScale, glow: liveScale > 1.02 ? 0.8 : 0.0)
        }
        glassView?.updateRadialTouchHighlight(
            isTracking: isTracking,
            location: self.touchLocation,
            animated: animated
        )

        if !animated {
            view.layer.removeAnimation(forKey: "nagramTouchTransform")
            view.layer.sublayerTransform = target
            return
        }

        let spring = (!wasTracking && tracking) ? Self.liftOn : Self.liftOff
        let current = view.layer.presentation()?.sublayerTransform ?? view.layer.sublayerTransform
        let anim = CASpringAnimation(keyPath: "sublayerTransform")
        anim.fromValue = NSValue(caTransform3D: current)
        anim.toValue = NSValue(caTransform3D: target)
        anim.mass = spring.mass
        anim.stiffness = spring.stiffness
        anim.damping = spring.damping
        anim.initialVelocity = 0.0
        anim.duration = anim.settlingDuration
        anim.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        view.layer.sublayerTransform = target
        view.layer.add(anim, forKey: "nagramTouchTransform")
    }
}

/// Non-cancelling simultaneous touch recognizer matching Nagram's `GlassHighlightGestureRecognizer`.
final class NagramHighlightGestureRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var pressedScale: CGFloat? = nil
    var sizeIncrease: CGFloat = NagramTouchPhysics.defaultSizeIncrease
    weak var touchEffectView: UIView?
    weak var glassView: NagramGlassUIView?
    private var animator: NagramTouchAnimator?
    private var initialPoint: CGPoint?

    var currentPresentationScale: CGFloat {
        animator?.currentPresentationScale ?? 1.0
    }

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        delegate = self
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { true }

    override func reset() {
        super.reset()
        animator?.updateTracking(false, animated: true)
        animator = nil
        initialPoint = nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let host = touchEffectView ?? view, let touch = touches.first else { return }
        var cur = host.superview
        var navChain: [UIView] = []
        var foundNavBar: UINavigationBar?
        while let v = cur {
            if let sv = v as? UIScrollView, (sv.isDragging || sv.isDecelerating) {
                state = .failed
                return
            }
            if let navBar = v as? UINavigationBar {
                foundNavBar = navBar
                break
            }
            if navChain.count < 8 {
                navChain.append(v)
            }
            cur = v.superview
        }
        if let navBar = foundNavBar {
            if navBar.clipsToBounds { navBar.clipsToBounds = false }
            for ancestor in navChain {
                if ancestor.clipsToBounds { ancestor.clipsToBounds = false }
                if ancestor.layer.masksToBounds { ancestor.layer.masksToBounds = false }
            }
        }
        if host.clipsToBounds { host.clipsToBounds = false }
        if host.layer.masksToBounds { host.layer.masksToBounds = false }
        let pt = touch.location(in: host)
        initialPoint = pt
        let anim = NagramTouchAnimator(
            targetView: host,
            glassView: glassView,
            pressedScale: pressedScale,
            sizeIncrease: sizeIncrease
        )
        animator = anim
        let glassPt = glassView.map { touch.location(in: $0) } ?? pt
        anim.updateTracking(true, stretch: .zero, touchLocation: glassPt, animated: true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let host = touchEffectView ?? view, let touch = touches.first, let start = initialPoint else { return }
        let pt = touch.location(in: host)
        let delta = CGPoint(x: pt.x - start.x, y: pt.y - start.y)
        let glassPt = glassView.map { touch.location(in: $0) } ?? pt
        animator?.updateTracking(true, stretch: delta, touchLocation: glassPt, animated: false)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        animator?.updateTracking(false, animated: true)
        animator = nil
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        animator?.updateTracking(false, animated: true)
        animator = nil
        state = .cancelled
    }
}

/// Live reactive transform state bridging a real UIKit `NagramHitScopedTouchRecognizer`
/// to SwiftUI glass capsules so BOTH glass backdrop AND SwiftUI icon/text swell,
/// stretch, and glow as one unified liquid body without blocking `Button` or `Menu`.
@MainActor
private final class NagramSwiftUITouchEffectState: ObservableObject {
    @Published var isTracking: Bool = false
    @Published var scaleX: CGFloat = 1.0
    @Published var scaleY: CGFloat = 1.0
    @Published var offsetX: CGFloat = 0.0
    @Published var offsetY: CGFloat = 0.0
    @Published var animationToken: Int = 0
    @Published var animateTransition: Bool = true

    func apply(_ evaluated: NagramTouchPhysics.EvaluatedTransform, tracking: Bool, animated: Bool) {
        let changed = (isTracking != tracking)
            || abs(scaleX - evaluated.scaleX) > 0.0005
            || abs(scaleY - evaluated.scaleY) > 0.0005
            || abs(offsetX - evaluated.offsetX) > 0.1
            || abs(offsetY - evaluated.offsetY) > 0.1
        guard changed else { return }
        isTracking = tracking
        scaleX = evaluated.scaleX
        scaleY = evaluated.scaleY
        offsetX = evaluated.offsetX
        offsetY = evaluated.offsetY
        animateTransition = animated
        animationToken &+= 1
    }
}

/// Non-blocking UIKit recognizer mounted on the nearest interactive ancestor
/// (`_UIHostingView` / `NagramSettingsTrailingHostView` / `UIControl`) and
/// hit-scoped strictly to `probeView.bounds`, solving the iOS 16 SwiftUI bug
/// where `.background(...allowsHitTesting(false))` prevented recognizers on
/// disabled `PlatformViewHost` wrappers from ever receiving touch events.
private final class NagramHitScopedTouchRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    weak var probeView: UIView?
    var pressedScale: CGFloat?
    var sizeIncrease: CGFloat = NagramTouchPhysics.defaultSizeIncrease
    var onUpdate: ((NagramTouchPhysics.EvaluatedTransform, Bool, Bool, CGPoint?) -> Void)?
    private var isTrackingHit: Bool = false
    private var initialPoint: CGPoint?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        delegate = self
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { true }

    override func reset() {
        super.reset()
        if isTrackingHit {
            isTrackingHit = false
            initialPoint = nil
            onUpdate?(NagramTouchPhysics.EvaluatedTransform(), false, true, nil)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let probe = probeView,
              probe.window != nil,
              !probe.isHidden,
              probe.bounds.width > 1.0,
              probe.bounds.height > 1.0,
              let touch = touches.first else {
            state = .failed
            return
        }
        // Check ancestor visibility and skip if an enclosing scroll view is actively scrolling.
        var cur = probe.superview
        while let v = cur {
            if v.isHidden || v.alpha <= 0.01 {
                state = .failed
                return
            }
            if let sv = v as? UIScrollView, (sv.isDragging || sv.isDecelerating) {
                state = .failed
                return
            }
            cur = v.superview
        }
        let localPt = touch.location(in: probe)
        guard probe.bounds.insetBy(dx: -4.0, dy: -4.0).contains(localPt) else {
            state = .failed
            return
        }
        isTrackingHit = true
        initialPoint = localPt
        let evaluated = NagramTouchPhysics.evaluate(
            isTracking: true,
            size: probe.bounds.size,
            stretchVector: .zero,
            pressedScale: pressedScale,
            sizeIncrease: sizeIncrease
        )
        onUpdate?(evaluated, true, true, localPt)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard isTrackingHit, let probe = probeView, let start = initialPoint, let touch = touches.first else {
            return
        }
        let localPt = touch.location(in: probe)
        let delta = CGPoint(x: localPt.x - start.x, y: localPt.y - start.y)
        let evaluated = NagramTouchPhysics.evaluate(
            isTracking: true,
            size: probe.bounds.size,
            stretchVector: delta,
            pressedScale: pressedScale,
            sizeIncrease: sizeIncrease
        )
        onUpdate?(evaluated, true, false, localPt)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if isTrackingHit {
            isTrackingHit = false
            initialPoint = nil
            onUpdate?(NagramTouchPhysics.EvaluatedTransform(), false, true, nil)
        }
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if isTrackingHit {
            isTrackingHit = false
            initialPoint = nil
            onUpdate?(NagramTouchPhysics.EvaluatedTransform(), false, true, nil)
        }
        state = .cancelled
    }
}

private struct NagramTouchAttachmentBridge: UIViewRepresentable {
    let state: NagramSwiftUITouchEffectState
    let pressedScale: CGFloat?
    let sizeIncrease: CGFloat
    let enabled: Bool

    final class ProbeView: UIView {
        weak var state: NagramSwiftUITouchEffectState?
        var pressedScale: CGFloat?
        var sizeIncrease: CGFloat = NagramTouchPhysics.defaultSizeIncrease
        var isEffectEnabled: Bool = true
        private weak var attachedHost: UIView?
        private weak var attachedDirectTarget: UIView?
        private weak var cachedGlassView: NagramGlassUIView?
        private var recognizer: NagramHitScopedTouchRecognizer?
        private var directHighlightRecognizer: NagramHighlightGestureRecognizer?
        private var attachedAsDirectCoreAnimation: Bool = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil && isEffectEnabled {
                attachIfNeeded()
            } else {
                detach()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if window != nil && isEffectEnabled {
                if attachedHost == nil || (!attachedAsDirectCoreAnimation && bounds.width > 1.0) {
                    attachIfNeeded()
                } else if let directRec = directHighlightRecognizer,
                          directRec.glassView == nil,
                          let host = attachedHost {
                    directRec.glassView = resolveMatchingGlassView(in: host)
                }
            }
        }

        private struct HostResolution {
            let host: UIView
            let directTarget: UIView?
        }

        private func resolveHostResolution() -> HostResolution? {
            var firstInteractive: UIView?
            var preferredControl: UIView?
            var directHostingChild: UIView?
            var cur = superview
            var depth = 0
            var chain: [UIView] = []
            var foundNavBar: UINavigationBar?
            while let v = cur, depth < 14 {
                if v is UIScrollView || v is UIWindow {
                    break
                }
                if let navBar = v as? UINavigationBar {
                    foundNavBar = navBar
                    break
                }
                chain.append(v)
                if v.isUserInteractionEnabled && v.bounds.width > 1.0 && v.bounds.height > 1.0 {
                    if firstInteractive == nil {
                        firstInteractive = v
                    }
                    let className = NSStringFromClass(type(of: v))
                    if preferredControl == nil {
                        if v is UIControl || className.contains("ButtonBarButton") || className.contains("TrailingHostView") {
                            preferredControl = v
                        } else if className.contains("HostingView"),
                                  bounds.width > 1.0,
                                  bounds.height > 1.0,
                                  abs(v.bounds.width - bounds.width) <= 10.0,
                                  abs(v.bounds.height - bounds.height) <= 10.0 {
                            directHostingChild = v
                        }
                    }
                }
                // Always continue walking up to `UINavigationBar` so navigation-bar
                // ancestors are unclipped even after matching `_UIButtonBarButton`.
                cur = v.superview
                depth += 1
            }
            if let navBar = foundNavBar {
                if navBar.clipsToBounds { navBar.clipsToBounds = false }
                for ancestor in chain {
                    if ancestor.clipsToBounds { ancestor.clipsToBounds = false }
                    if ancestor.layer.masksToBounds { ancestor.layer.masksToBounds = false }
                }
            }
            guard let host = preferredControl ?? firstInteractive ?? superview else {
                return nil
            }
            var directTarget: UIView?
            if bounds.width > 1.0, bounds.height > 1.0 {
                let hostName = NSStringFromClass(type(of: host))
                let isBarButton = (foundNavBar != nil) && (host is UIControl || hostName.contains("ButtonBarButton"))
                let isSingleTrailingHost = hostName.contains("TrailingHostView")
                if isBarButton,
                   abs(host.bounds.width - bounds.width) <= 28.0,
                   abs(host.bounds.height - bounds.height) <= 24.0 {
                    directTarget = directHostingChild ?? host
                } else if isSingleTrailingHost,
                          abs(host.bounds.width - bounds.width) <= 12.0,
                          abs(host.bounds.height - bounds.height) <= 12.0 {
                    directTarget = host
                }
            }
            return HostResolution(host: host, directTarget: directTarget)
        }

        private func resolveMatchingGlassView(in host: UIView) -> NagramGlassUIView? {
            if let cached = cachedGlassView, cached.window != nil, cached.isDescendant(of: host) {
                return cached
            }
            guard bounds.width > 1.0, bounds.height > 1.0 else { return nil }
            let probeFrame = convert(bounds, to: host)
            let probeCenter = CGPoint(x: probeFrame.midX, y: probeFrame.midY)
            var best: NagramGlassUIView?
            var bestDist = CGFloat.greatestFiniteMagnitude
            var queue: [UIView] = host.subviews
            var idx = 0
            while idx < queue.count {
                let current = queue[idx]
                idx += 1
                if let glass = current as? NagramGlassUIView, !glass.isHidden, glass.bounds.width > 1.0 {
                    let gf = glass.convert(glass.bounds, to: host)
                    let dist = hypot(gf.midX - probeCenter.x, gf.midY - probeCenter.y)
                    if dist < 12.0 && abs(gf.width - probeFrame.width) < 12.0 && dist < bestDist {
                        best = glass
                        bestDist = dist
                    }
                    continue
                }
                queue.append(contentsOf: current.subviews)
            }
            cachedGlassView = best
            return best
        }

        func attachIfNeeded() {
            guard isEffectEnabled else {
                detach()
                return
            }
            guard let resolution = resolveHostResolution() else { return }
            let host = resolution.host
            let wantsDirect = (resolution.directTarget != nil)
            if attachedHost === host,
               attachedAsDirectCoreAnimation == wantsDirect,
               attachedDirectTarget === resolution.directTarget {
                if let directRec = directHighlightRecognizer {
                    directRec.pressedScale = pressedScale
                    directRec.sizeIncrease = sizeIncrease
                    if directRec.glassView == nil {
                        directRec.glassView = resolveMatchingGlassView(in: host)
                    }
                    return
                }
                if let rec = recognizer {
                    rec.pressedScale = pressedScale
                    rec.sizeIncrease = sizeIncrease
                    return
                }
            }
            detach()
            if let directTarget = resolution.directTarget {
                // Single-capsule UIKit bar button (`_UIButtonBarButton` / single
                // `NagramSettingsTrailingHostView`): drive 120fps CoreAnimation
                // `CASpringAnimation(keyPath: "sublayerTransform")` directly,
                // identical to `NagramSettingsBackCapsuleButton` and
                // `ChatTrailingMenuButton.HitPaddedButton`.
                let rec = NagramHighlightGestureRecognizer(target: nil, action: nil)
                rec.touchEffectView = directTarget
                rec.glassView = resolveMatchingGlassView(in: host)
                rec.pressedScale = pressedScale
                rec.sizeIncrease = sizeIncrease
                host.addGestureRecognizer(rec)
                attachedHost = host
                attachedDirectTarget = directTarget
                directHighlightRecognizer = rec
                attachedAsDirectCoreAnimation = true
                state?.apply(NagramTouchPhysics.EvaluatedTransform(), tracking: false, animated: false)
                return
            }
            let rec = NagramHitScopedTouchRecognizer(target: nil, action: nil)
            rec.probeView = self
            rec.pressedScale = pressedScale
            rec.sizeIncrease = sizeIncrease
            rec.onUpdate = { [weak self] evaluated, tracking, animated, localPt in
                guard let self, !UIAccessibility.isReduceMotionEnabled else { return }
                self.state?.apply(evaluated, tracking: tracking, animated: animated)
                if let host = self.attachedHost,
                   let glass = self.resolveMatchingGlassView(in: host) {
                    let scale = max(evaluated.scaleX, evaluated.scaleY)
                    if tracking {
                        glass.recordLivePressState(scale: scale, glow: 1.0)
                    } else {
                        let prev = glass.livePressScale
                        glass.recordLivePressState(scale: prev, glow: prev > 1.02 ? 0.8 : 0.0)
                    }
                    let glassPt = localPt.map { self.convert($0, to: glass) }
                    glass.updateRadialTouchHighlight(isTracking: tracking, location: glassPt, animated: animated)
                }
            }
            host.addGestureRecognizer(rec)
            attachedHost = host
            attachedDirectTarget = nil
            recognizer = rec
            attachedAsDirectCoreAnimation = false
        }

        func detach() {
            if let rec = recognizer, let host = attachedHost {
                host.removeGestureRecognizer(rec)
            }
            if let directRec = directHighlightRecognizer, let host = attachedHost {
                host.removeGestureRecognizer(directRec)
            }
            recognizer = nil
            directHighlightRecognizer = nil
            attachedHost = nil
            attachedDirectTarget = nil
            cachedGlassView = nil
            attachedAsDirectCoreAnimation = false
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.backgroundColor = .clear
        v.isOpaque = false
        v.isUserInteractionEnabled = false
        v.state = state
        v.pressedScale = pressedScale
        v.sizeIncrease = sizeIncrease
        v.isEffectEnabled = enabled
        return v
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.state = state
        uiView.pressedScale = pressedScale
        uiView.sizeIncrease = sizeIncrease
        uiView.isEffectEnabled = enabled
        if !enabled {
            uiView.detach()
        } else if uiView.window != nil {
            uiView.attachIfNeeded()
        }
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.detach()
    }
}

private struct NagramTouchEffectModifier: ViewModifier {
    let pressedScale: CGFloat?
    let sizeIncrease: CGFloat
    let enabled: Bool
    @StateObject private var state = NagramSwiftUITouchEffectState()

    func body(content: Content) -> some View {
        content
            .background(
                NagramTouchAttachmentBridge(
                    state: state,
                    pressedScale: pressedScale,
                    sizeIncrease: sizeIncrease,
                    enabled: enabled
                )
                .allowsHitTesting(false)
            )
            .scaleEffect(x: enabled ? state.scaleX : 1.0, y: enabled ? state.scaleY : 1.0, anchor: .center)
            .offset(x: enabled ? state.offsetX : 0.0, y: enabled ? state.offsetY : 0.0)
            .animation(
                enabled && state.animateTransition
                    ? (state.isTracking
                        ? .interpolatingSpring(
                            mass: NagramTouchPhysics.liftOn.mass,
                            stiffness: NagramTouchPhysics.liftOn.stiffness,
                            damping: NagramTouchPhysics.liftOn.damping,
                            initialVelocity: 0.0
                        )
                        : .interpolatingSpring(
                            mass: NagramTouchPhysics.liftOff.mass,
                            stiffness: NagramTouchPhysics.liftOff.stiffness,
                            damping: NagramTouchPhysics.liftOff.damping,
                            initialVelocity: 0.0
                        ))
                    : nil,
                value: state.animationToken
            )
    }
}

extension View {
    /// Attaches Nagram-iOS's 1:1 liquid press expansion (`pressedSizeIncrease = 20pt`),
    /// directional rubber stretch, and 300pt radial touch highlight (`TouchEffect.swift`)
    /// to an interactive glass button or capsule on iOS < 26.
    @ViewBuilder
    func nagramTouchEffect(
        pressedScale: CGFloat? = nil,
        sizeIncrease: CGFloat = NagramTouchPhysics.defaultSizeIncrease,
        enabled: Bool = true
    ) -> some View {
        if #available(iOS 26.0, *) {
            self
        } else {
            self.modifier(NagramTouchEffectModifier(pressedScale: pressedScale, sizeIncrease: sizeIncrease, enabled: enabled))
        }
    }
}

// MARK: - Nagram EdgeEffect & WallpaperEdgeEffect (Ported from EdgeEffect.swift & WallpaperEdgeEffectNodeImpl.swift)

enum NagramEdgeGradientLUT {
    // Verbatim 90-stop perceptual alpha curve from Nagram-iOS `EdgeEffect.swift`
    static let rawAlphas: [CGFloat] = [
        0.84705882, 0.84313725, 0.83921569, 0.83529412, 0.83137255, 0.82745098, 0.82352941, 0.81960784,
        0.81568627, 0.81176471, 0.80784314, 0.80392157, 0.80000000, 0.79607843, 0.79215686, 0.78823529,
        0.78431373, 0.78039216, 0.77647059, 0.77254902, 0.76862745, 0.76470588, 0.76078431, 0.75686275,
        0.75294118, 0.74901961, 0.74509804, 0.74117647, 0.73725490, 0.73333333, 0.72941176, 0.72549020,
        0.72156863, 0.71764706, 0.71372549, 0.70980392, 0.70196078, 0.69411765, 0.68627451, 0.67843137,
        0.67058824, 0.65882353, 0.65098039, 0.64313725, 0.63137255, 0.62352941, 0.61568627, 0.60392157,
        0.59607843, 0.58823529, 0.57647059, 0.56470588, 0.55294118, 0.54117647, 0.52941176, 0.51764706,
        0.50588235, 0.49411765, 0.48627451, 0.47450980, 0.46274510, 0.45490196, 0.44313725, 0.43137255,
        0.41960784, 0.41176471, 0.40000000, 0.38823529, 0.37647059, 0.36470588, 0.35294118, 0.34117647,
        0.32941176, 0.31764706, 0.30588235, 0.29411765, 0.28235294, 0.27058824, 0.25882353, 0.24313725,
        0.23137255, 0.21568627, 0.20000000, 0.18039216, 0.16078431, 0.14117647, 0.11764706, 0.09019608,
        0.04705882, 0.00000000
    ]

    static let locations: [CGFloat] = [
        0.00000000, 0.02090592, 0.05923345, 0.08710801, 0.10801394, 0.12195122, 0.13240418, 0.14285714,
        0.15331010, 0.16027875, 0.17073171, 0.18118467, 0.19163763, 0.20209059, 0.20905923, 0.21254355,
        0.21951220, 0.22648084, 0.23344948, 0.23693380, 0.24390244, 0.24738676, 0.25435540, 0.25783972,
        0.26132404, 0.26829268, 0.27177700, 0.27526132, 0.28222997, 0.28571429, 0.28919861, 0.29268293,
        0.29616725, 0.29965157, 0.30313589, 0.30662021, 0.31358885, 0.32055749, 0.32752613, 0.33449477,
        0.34146341, 0.34843206, 0.35540070, 0.36236934, 0.36933798, 0.37630662, 0.37979094, 0.38675958,
        0.39372822, 0.39721254, 0.40418118, 0.41114983, 0.41811847, 0.42508711, 0.43205575, 0.43902439,
        0.44599303, 0.45296167, 0.45644599, 0.46341463, 0.47038328, 0.47386760, 0.48083624, 0.48780488,
        0.49477352, 0.49825784, 0.50522648, 0.51219512, 0.51916376, 0.52613240, 0.53310105, 0.54006969,
        0.54703833, 0.55400697, 0.56097561, 0.56794425, 0.57491289, 0.58188153, 0.58885017, 0.59930314,
        0.60627178, 0.61672474, 0.62717770, 0.64111498, 0.65853659, 0.67595819, 0.69686411, 0.72822300,
        0.79094077, 1.00000000
    ]

    /// Generates an alpha mask image of total `totalHeight` with a solid black
    /// constant band (`totalHeight - featherHeight`) and the 90-stop feathered tail.
    static func makeMaskCGImage(totalHeight: CGFloat, featherHeight: CGFloat, isBottom: Bool) -> CGImage? {
        let cs = CGColorSpaceCreateDeviceRGB()

        // Using UIGraphicsImageRenderer guarantees top-down orientation for both
        // UIImageView.mask and CAFilter("variableBlur") inputMaskImage on iOS.
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2.0
        fmt.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: 1.0, height: max(2.0, totalHeight)), format: fmt).image { rctx in
            let cg = rctx.cgContext
            let fullH = max(2.0, totalHeight)
            let fH = min(fullH, max(1.0, featherHeight))
            let cH = max(0.0, fullH - fH)
            let norm = rawAlphas.first ?? 0.84705882
            let colors = rawAlphas.map { UIColor(white: 0.0, alpha: min(1.0, $0 / norm)).cgColor } as CFArray
            var locs = locations
            guard let grad = CGGradient(colorsSpace: cs, colors: colors, locations: &locs) else { return }

            cg.setFillColor(UIColor.black.cgColor)
            if isBottom {
                // Top of view (y = 0) = transparent inner tail -> fades to solid at bottom (y = fullH)
                if cH > 0 {
                    cg.fill(CGRect(x: 0, y: fH, width: 1.0, height: cH))
                }
                cg.drawLinearGradient(
                    grad,
                    start: CGPoint(x: 0, y: fH),
                    end: CGPoint(x: 0, y: 0),
                    options: []
                )
            } else {
                // Top of view (y = 0) = solid constant region -> fades to transparent at bottom (y = fullH)
                if cH > 0 {
                    cg.fill(CGRect(x: 0, y: 0, width: 1.0, height: cH))
                }
                cg.drawLinearGradient(
                    grad,
                    start: CGPoint(x: 0, y: cH),
                    end: CGPoint(x: 0, y: fullH),
                    options: []
                )
            }
        }
        return img.cgImage
    }
}

/// Ported from Nagram `EdgeEffect.swift` (`VariableBlurView`):
/// `CABackdropLayer(scale: 0.5)` + `CAFilter("variableBlur")` (`maxBlurRadius: 1.0`).
final class NagramVariableBlurUIView: UIView {
    private var backdropLayer: CALayer?
    private var lastMaskKey: String = ""
    var maxBlurRadius: CGFloat = 1.0
    var featherHeight: CGFloat = 80.0
    var isBottom: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        if NagramBackdropRuntime.supportsVariableBlur,
           let bd = NagramBackdropRuntime.makeBackdropLayer(scale: 0.5) {
            backdropLayer = bd
            layer.addSublayer(bd)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let backdropLayer else { return }
        let b = bounds
        guard b.width > 1, b.height > 1 else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdropLayer.frame = b
        let key = "\(Int(b.height * 2))_\(Int(featherHeight * 2))_\(isBottom)_\(maxBlurRadius)"
        if key != lastMaskKey {
            lastMaskKey = key
            if let cgMask = NagramEdgeGradientLUT.makeMaskCGImage(
                totalHeight: b.height,
                featherHeight: featherHeight,
                isBottom: isBottom
            ), let filter = NagramBackdropRuntime.makeVariableBlurFilter(radius: maxBlurRadius, maskImage: cgMask) {
                backdropLayer.filters = [filter]
            }
        }
        CATransaction.commit()
    }
}

/// Unified Nagram top/bottom edge transition (`EdgeEffectView` + `WallpaperEdgeEffectNodeImpl`).
/// - Over Wallpaper: renders a window-coordinate-aligned wallpaper clone masked by the
///   90-stop LUT + `NagramVariableBlurUIView` (when `blur == true`), producing zero seam!
/// - Over Solid Theme: renders `NagramVariableBlurUIView` + `solidColor @ alpha` masked
///   by the same 90-stop LUT.
final class NagramEdgeEffectUIView: UIView {
    enum Edge {
        case top
        case bottom
    }

    var edge: Edge = .top { didSet { refresh() } }
    var featherHeight: CGFloat = 80.0 { didSet { refresh() } }
    var blurEnabled: Bool = true { didSet { refresh() } }
    var usesChatWallpaper: Bool = true { didSet { refresh() } }
    /// Optional dynamic override evaluated on every `refresh()` so surfaces
    /// like the Home top edge veil can live-toggle wallpaper feathering when
    /// the user enables or disables "Apply Wallpaper to Home".
    var usesChatWallpaperProvider: (() -> Bool)? = nil { didSet { refresh() } }
    /// Trims `4pt` off `variableBlur`'s feather height (`EdgeEffectView` convention for
    /// non-chat nav/search veils). Set `false` for chat edge effects to match Nagram
    /// `WallpaperEdgeEffectNodeImpl` (`constantHeight: edge.size`, full `80pt`).
    var trimsBlurFeather: Bool = true { didSet { refresh() } }
    /// Optional alpha override for top solid-color veils (e.g., search-bar
    /// navigation bars where scrolled list rows should fade cleanly below the
    /// search capsule rather than bleeding behind search placeholder text).
    var solidTopAlphaOverride: CGFloat? = nil { didSet { refresh() } }
    var solidColorProvider: () -> UIColor = { NagramOpticsThemeBridge.fallbackPageBackground() }

    private var variableBlurView: NagramVariableBlurUIView?
    private let maskedContainer = UIView()
    private let solidFillView = UIView()
    private let wallpaperCloneView = UIImageView()
    private let maskImageView = UIImageView()
    private var lastMaskGeometry: String = ""
    private nonisolated(unsafe) var wallpaperObserver: NSObjectProtocol?
    private nonisolated(unsafe) var themeObserver: NSObjectProtocol?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = true

        maskedContainer.isUserInteractionEnabled = false
        maskedContainer.clipsToBounds = true
        maskedContainer.mask = maskImageView
        addSubview(maskedContainer)

        solidFillView.isUserInteractionEnabled = false
        maskedContainer.addSubview(solidFillView)

        wallpaperCloneView.isUserInteractionEnabled = false
        wallpaperCloneView.contentMode = .scaleAspectFill
        maskedContainer.addSubview(wallpaperCloneView)

        wallpaperObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.wallpaperDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
        themeObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.themeDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let wallpaperObserver { NotificationCenter.default.removeObserver(wallpaperObserver) }
        if let themeObserver { NotificationCenter.default.removeObserver(themeObserver) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refresh()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            refresh()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        guard b.width > 1, b.height > 1 else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if let vb = variableBlurView {
            let blurH = min(b.height, max(featherHeight, b.height - 24.0))
            let blurY: CGFloat = (edge == .bottom) ? (b.height - blurH) : 0.0
            vb.featherHeight = trimsBlurFeather ? max(1.0, featherHeight - 4.0) : max(1.0, featherHeight)
            vb.isBottom = (edge == .bottom)
            vb.frame = CGRect(x: 0, y: blurY, width: b.width, height: blurH)
            vb.layoutIfNeeded()
        }

        maskedContainer.frame = b
        solidFillView.frame = b

        // Coordinate-lock the cloned wallpaper vertically (so bottom edge effects above
        // the keyboard stay aligned with the backdrop) while anchoring `x = 0` to this
        // page's own bounds so horizontal UINavigationController push/pop parallax never
        // shifts the top/bottom feather wallpaper off the leading edge.
        if let window {
            let winInLocal = maskedContainer.convert(window.bounds, from: window)
            let targetHeight = max(b.height, winInLocal.height)
            let targetY: CGFloat = (edge == .top) ? 0.0 : winInLocal.origin.y
            wallpaperCloneView.frame = CGRect(
                x: 0.0,
                y: targetY,
                width: b.width,
                height: targetHeight
            )
        } else {
            wallpaperCloneView.frame = b
        }

        maskImageView.frame = b
        let geomKey = "\(Int(b.height * 2))_\(Int(featherHeight * 2))_\(edge == .bottom)"
        if geomKey != lastMaskGeometry {
            lastMaskGeometry = geomKey
            if let cgMask = NagramEdgeGradientLUT.makeMaskCGImage(
                totalHeight: b.height,
                featherHeight: featherHeight,
                isBottom: (edge == .bottom)
            ) {
                maskImageView.image = UIImage(cgImage: cgMask)
            }
        }

        CATransaction.commit()
    }

    @MainActor
    func refresh() {
        let reduce = UIAccessibility.isReduceTransparencyEnabled
        let shouldBlur = blurEnabled && !reduce

        if shouldBlur {
            if variableBlurView == nil {
                let vb = NagramVariableBlurUIView()
                vb.maxBlurRadius = 1.0
                insertSubview(vb, at: 0)
                variableBlurView = vb
            }
        } else if let vb = variableBlurView {
            vb.removeFromSuperview()
            variableBlurView = nil
        }

        let isDark = traitCollection.userInterfaceStyle == .dark
        let allowsWallpaper = usesChatWallpaperProvider?() ?? usesChatWallpaper
        if allowsWallpaper && NagramOpticsThemeBridge.hasActiveWallpaper() {
            let refSize = window?.bounds.size ?? (bounds.width > 1 ? CGSize(width: bounds.width, height: UIScreen.main.bounds.height) : UIScreen.main.bounds.size)
            wallpaperCloneView.image = NagramOpticsThemeBridge.activeWallpaperImage(refSize, isDark)
            wallpaperCloneView.isHidden = false
            solidFillView.isHidden = true
            // Match Nagram `ChatControllerNode` wallpaper edge-effect alpha:
            // `0.70` for image wallpapers (`.image`), `0.75` for preset gradient/pattern wallpapers.
            let wallpaperAlpha: CGFloat = NagramOpticsThemeBridge.isCustomImageWallpaper() ? 0.70 : 0.75
            maskedContainer.alpha = reduce ? 0.96 : wallpaperAlpha
        } else {
            wallpaperCloneView.image = nil
            wallpaperCloneView.isHidden = true
            solidFillView.isHidden = false
            solidFillView.backgroundColor = solidColorProvider().resolvedColor(with: traitCollection)
            // Match Nagram `ChatControllerNode` solid-color edge-effect alpha (0.85 at top, 0.94 at bottom).
            if reduce {
                maskedContainer.alpha = 0.96
            } else if edge == .top, let override = solidTopAlphaOverride {
                maskedContainer.alpha = override
            } else {
                maskedContainer.alpha = (edge == .top) ? 0.85 : 0.94
            }
        }
        setNeedsLayout()
    }
}

// MARK: - Nagram Navigation Transition Springs & Keyframe Baking
// Ported directly from NextAlone/Nagram-iOS:
//   - `NavigationTransitionSpring.swift` (analytical damped oscillator)
//   - `NavigationBarGlassAnimation.swift` (SwiftUICore glass platter constants,
//     ScalePulse, TranslationKick, matched delay, nearest-partner resolver)

/// Analytical damped harmonic oscillator ported verbatim from Nagram-iOS
/// `NavigationTransitionSpring.swift`.
struct NagramNavigationSpring: Equatable, Sendable {
    let dampingRatio: CGFloat
    let response: CGFloat

    init(dampingRatio: CGFloat, response: CGFloat) {
        self.dampingRatio = dampingRatio
        self.response = response
    }

    /// SwiftUI's `Spring(duration:bounce:)` mapping (`NavigationTransitionSpring.swift` L19–26).
    init(duration: CGFloat, bounce: CGFloat) {
        self.response = duration
        if bounce >= 0.0 {
            self.dampingRatio = bounce == 0.0 ? 1.0 : 1.0 - bounce
        } else {
            self.dampingRatio = 1.0 / (1.0 + bounce)
        }
    }

    static let noninteractive = NagramNavigationSpring(dampingRatio: 1.0, response: 0.3)
    static let interactive = NagramNavigationSpring(dampingRatio: 0.85, response: 0.3)
    static let tracking = NagramNavigationSpring(dampingRatio: 0.85, response: 0.08)

    func advance(value: CGFloat, velocity: CGFloat, target: CGFloat, time: CGFloat) -> (value: CGFloat, velocity: CGFloat) {
        guard time > 0.0, response > 0.0001 else {
            return (value, velocity)
        }
        let omega = 2.0 * CGFloat.pi / response
        let x0 = value - target
        if dampingRatio < 1.0 {
            let zeta = dampingRatio
            let omegaD = omega * max(0.0001, (1.0 - zeta * zeta)).squareRoot()
            let decay = exp(-zeta * omega * time)
            let a = x0
            let b = (velocity + zeta * omega * x0) / omegaD
            let cosine = cos(omegaD * time)
            let sine = sin(omegaD * time)
            let x = decay * (a * cosine + b * sine)
            let v = decay * ((b * omegaD - zeta * omega * a) * cosine - (a * omegaD + zeta * omega * b) * sine)
            return (target + x, v)
        } else {
            let decay = exp(-omega * time)
            let a = x0
            let b = velocity + omega * x0
            return (target + (a + b * time) * decay, (b - omega * (a + b * time)) * decay)
        }
    }
}

/// Exact toolbar glass animation parameters from Nagram-iOS `NavigationBarGlassAnimation.swift`.
enum NagramNavigationGlassSettings {
    static let transition = NagramNavigationSpring(duration: 0.416, bounce: 0.25)
    static let materialize = NagramNavigationSpring(duration: 0.416, bounce: 0.0)
    static let blurRadius: CGFloat = 10.0
    static let matchScale: CGFloat = 0.2
    static let pulseUp = NagramNavigationSpring(duration: 0.292, bounce: 0.5)
    static let pulseDownHeight = NagramNavigationSpring(duration: 0.416, bounce: 0.416)
    static let pulseDownHeightDelay: Double = 0.113
    static let pulseDownWidth = NagramNavigationSpring(duration: 0.416, bounce: 0.5)
    static let pulseDownWidthDelay: Double = 0.142
    static let pulseMaxScale: CGFloat = 1.2
    static let pressRelease = NagramNavigationSpring(dampingRatio: 0.375, response: 0.4)
    static let pressGlowRelease = NagramNavigationSpring(dampingRatio: 1.0, response: 0.5)
    static let tintCrossFade = NagramNavigationSpring(dampingRatio: 1.0, response: 0.3)
    static let matchedMinDelay: Double = 0.083
    static let matchedMaxDelay: Double = 0.166
    static let matchedDelayFactor: Double = 0.33
    static let platterContainerHeight: CGFloat = 54.0
    static let kickFactor: CGFloat = 6.0
    static let kickOffset = NagramNavigationSpring(duration: 0.25, bounce: 0.0)
    static let kickOffsetDelay: Double = 0.05
    static let kickReturn = NagramNavigationSpring(duration: 0.5, bounce: 0.166)
    static let kickReturnDelay: Double = 0.15

    static func materializeScale(size: CGSize) -> CGSize {
        func axis(_ length: CGFloat) -> CGFloat {
            guard length > 0.0 else { return 1.0 }
            return min(1.2, (length + 16.0) / length)
        }
        return CGSize(width: axis(size.width), height: axis(size.height))
    }

    static func transitionAnchor(partner: CGRect, container: CGRect) -> CGPoint {
        func axis(_ value: CGFloat, _ middle: CGFloat) -> CGFloat {
            if abs(value - middle) < 0.001 { return 0.5 }
            return value < middle ? 0.0 : 1.0
        }
        return CGPoint(x: axis(partner.midX, container.midX), y: axis(partner.midY, container.midY))
    }

    static func matchedDelay(offset: CGSize, containerWidth: CGFloat) -> Double {
        let diagonal = Double(hypot(containerWidth, platterContainerHeight))
        guard diagonal > 0.0 else { return matchedMinDelay }
        let distance = Double(hypot(offset.width, offset.height))
        return matchedMinDelay + min(matchedMaxDelay, distance / diagonal * matchedDelayFactor)
    }

    static func nearestPartner(of frame: CGRect, among candidates: [CGRect]) -> Int? {
        func gap(_ a: CGRect, _ b: CGRect) -> CGFloat {
            let dx = max(0.0, max(a.minX - b.maxX, b.minX - a.maxX))
            let dy = max(0.0, max(a.minY - b.maxY, b.minY - a.maxY))
            return (dx * dx + dy * dy).squareRoot()
        }
        func centres(_ a: CGRect, _ b: CGRect) -> CGFloat {
            hypot(a.midX - b.midX, a.midY - b.midY)
        }
        return candidates.indices.min { lhs, rhs in
            (gap(frame, candidates[lhs]), centres(frame, candidates[lhs]))
                < (gap(frame, candidates[rhs]), centres(frame, candidates[rhs]))
        }
    }
}

/// Analytical spring curve supporting interruption (`retargeted(at:)`) and
/// clock rebasing (`rebased(by:)`) without per-frame `CADisplayLink` mutation.
struct NagramSpringCurve: Equatable, Sendable {
    let startTime: Double
    let from: CGFloat
    let initialVelocity: CGFloat
    let target: CGFloat
    let spring: NagramNavigationSpring
    let restThreshold: CGFloat
    let restTime: Double

    static func constant(_ value: CGFloat, restThreshold: CGFloat = 0.001) -> NagramSpringCurve {
        NagramSpringCurve(
            startTime: 0.0,
            from: value,
            velocity: 0.0,
            target: value,
            spring: NagramNavigationGlassSettings.transition,
            restThreshold: restThreshold
        )
    }

    init(
        startTime: Double,
        from: CGFloat,
        velocity: CGFloat = 0.0,
        target: CGFloat,
        spring: NagramNavigationSpring,
        restThreshold: CGFloat = 0.001
    ) {
        self.startTime = startTime
        self.from = from
        self.initialVelocity = velocity
        self.target = target
        self.spring = spring
        self.restThreshold = restThreshold
        self.restTime = Self.computeRestTime(
            startTime: startTime,
            from: from,
            velocity: velocity,
            target: target,
            spring: spring,
            restThreshold: restThreshold
        )
    }

    private static func computeRestTime(
        startTime: Double,
        from: CGFloat,
        velocity: CGFloat,
        target: CGFloat,
        spring: NagramNavigationSpring,
        restThreshold: CGFloat
    ) -> Double {
        if abs(from - target) < restThreshold && abs(velocity) < restThreshold * 10.0 {
            return startTime
        }
        let step: Double = 1.0 / 60.0
        let maxDuration: Double = 1.4
        var t: Double = step
        var consecutiveAtRest = 0
        while t <= maxDuration {
            let state = spring.advance(value: from, velocity: velocity, target: target, time: CGFloat(t))
            if abs(state.value - target) < restThreshold && abs(state.velocity) < restThreshold * 10.0 {
                consecutiveAtRest += 1
                if consecutiveAtRest >= 2 {
                    return startTime + t
                }
            } else {
                consecutiveAtRest = 0
            }
            t += step
        }
        return startTime + maxDuration
    }

    func value(at time: Double) -> CGFloat {
        if time <= startTime { return from }
        if time >= restTime { return target }
        return spring.advance(value: from, velocity: initialVelocity, target: target, time: CGFloat(time - startTime)).value
    }

    func velocity(at time: Double) -> CGFloat {
        if time <= startTime { return initialVelocity }
        if time >= restTime { return 0.0 }
        return spring.advance(value: from, velocity: initialVelocity, target: target, time: CGFloat(time - startTime)).velocity
    }

    func retargeted(at time: Double, to newTarget: CGFloat, spring newSpring: NagramNavigationSpring) -> NagramSpringCurve {
        let v = value(at: time)
        let vel = velocity(at: time)
        return NagramSpringCurve(
            startTime: time,
            from: v,
            velocity: vel,
            target: newTarget,
            spring: newSpring,
            restThreshold: restThreshold
        )
    }

    func rebased(by offset: Double) -> NagramSpringCurve {
        guard offset > 0.0 else { return self }
        if offset >= restTime {
            return .constant(target, restThreshold: restThreshold)
        }
        if offset <= startTime {
            return NagramSpringCurve(
                startTime: startTime - offset,
                from: from,
                velocity: initialVelocity,
                target: target,
                spring: spring,
                restThreshold: restThreshold
            )
        }
        return NagramSpringCurve(
            startTime: 0.0,
            from: value(at: offset),
            velocity: velocity(at: offset),
            target: target,
            spring: spring,
            restThreshold: restThreshold
        )
    }
}

/// Port of `NavigationBarGlassPulseCurve` (`NavigationBarGlassAnimation.swift` L259–302).
struct NagramGlassPulseCurve: Equatable, Sendable {
    let m: CGSize
    let rising: NagramSpringCurve
    let fallingHeight: NagramSpringCurve
    let fallingWidth: NagramSpringCurve
    let anchor: CGPoint

    init(size: CGSize, startTime: Double, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5)) {
        self.anchor = anchor
        func factor(_ length: CGFloat) -> CGFloat {
            length > 0.0 ? min((length + 16.0) / length, NagramNavigationGlassSettings.pulseMaxScale).squareRoot() : 1.0
        }
        self.m = CGSize(width: factor(size.width), height: factor(size.height))
        self.rising = NagramSpringCurve(
            startTime: startTime,
            from: 0.0,
            target: 1.0,
            spring: NagramNavigationGlassSettings.pulseUp,
            restThreshold: 0.001
        )
        self.fallingHeight = NagramSpringCurve(
            startTime: startTime + NagramNavigationGlassSettings.pulseDownHeightDelay,
            from: 1.0,
            target: 0.0,
            spring: NagramNavigationGlassSettings.pulseDownHeight,
            restThreshold: 0.001
        )
        self.fallingWidth = NagramSpringCurve(
            startTime: startTime + NagramNavigationGlassSettings.pulseDownWidthDelay,
            from: 1.0,
            target: 0.0,
            spring: NagramNavigationGlassSettings.pulseDownWidth,
            restThreshold: 0.001
        )
    }

    private init(m: CGSize, rising: NagramSpringCurve, fallingHeight: NagramSpringCurve, fallingWidth: NagramSpringCurve, anchor: CGPoint) {
        self.m = m
        self.rising = rising
        self.fallingHeight = fallingHeight
        self.fallingWidth = fallingWidth
        self.anchor = anchor
    }

    var restTime: Double {
        max(rising.restTime, fallingHeight.restTime, fallingWidth.restTime)
    }

    func scale(at time: Double) -> CGSize {
        func f(_ p: CGFloat, _ mVal: CGFloat) -> CGFloat {
            1.0 / mVal + (mVal - 1.0 / mVal) * p
        }
        let r = rising.value(at: time)
        return CGSize(
            width: f(r, m.width) * f(fallingWidth.value(at: time), m.width),
            height: f(r, m.height) * f(fallingHeight.value(at: time), m.height)
        )
    }

    func rebased(by offset: Double) -> NagramGlassPulseCurve {
        NagramGlassPulseCurve(
            m: m,
            rising: rising.rebased(by: offset),
            fallingHeight: fallingHeight.rebased(by: offset),
            fallingWidth: fallingWidth.rebased(by: offset),
            anchor: anchor
        )
    }
}

/// Port of `NavigationBarKickCurve` (`NavigationBarGlassAnimation.swift` L135–167).
struct NagramKickCurve: Equatable, Sendable {
    let offset: CGSize
    let out: NagramSpringCurve
    let back: NagramSpringCurve

    init(offset: CGSize, startTime: Double) {
        let outCurve = NagramSpringCurve(
            startTime: startTime + NagramNavigationGlassSettings.kickOffsetDelay,
            from: 0.0,
            target: 1.0,
            spring: NagramNavigationGlassSettings.kickOffset,
            restThreshold: 0.001
        )
        self.offset = offset
        self.out = outCurve
        self.back = outCurve.retargeted(
            at: startTime + NagramNavigationGlassSettings.kickReturnDelay,
            to: 0.0,
            spring: NagramNavigationGlassSettings.kickReturn
        )
    }

    private init(offset: CGSize, out: NagramSpringCurve, back: NagramSpringCurve) {
        self.offset = offset
        self.out = out
        self.back = back
    }

    func translation(at time: Double) -> CGSize {
        let progress = time < back.startTime ? out.value(at: time) : back.value(at: time)
        return CGSize(width: offset.width * progress, height: offset.height * progress)
    }

    var restTime: Double { back.restTime }

    func rebased(by offset: Double) -> NagramKickCurve {
        NagramKickCurve(offset: self.offset, out: out.rebased(by: offset), back: back.rebased(by: offset))
    }
}

/// Sampled keyframe timeline for Render-Server `CAKeyframeAnimation` baking.
struct NagramKeyframeTiming {
    let duration: Double
    let sampleTimes: [Double]
    let keyTimes: [NSNumber]

    init(duration: Double, fps: Double = 120.0) {
        let clamped = max(0.016, min(duration, 1.5))
        self.duration = clamped
        let count = max(2, min(180, Int(ceil(clamped * fps)) + 1))
        var times: [Double] = []
        var keys: [NSNumber] = []
        times.reserveCapacity(count)
        keys.reserveCapacity(count)
        let denom = Double(count - 1)
        for idx in 0..<count {
            let frac = Double(idx) / denom
            times.append(frac * clamped)
            keys.append(NSNumber(value: frac))
        }
        self.sampleTimes = times
        self.keyTimes = keys
    }
}

@MainActor
func nagramAddKeyframes(
    to layer: CALayer,
    key: String,
    keyPath: String,
    values: [Any],
    timing: NagramKeyframeTiming
) {
    guard values.count == timing.keyTimes.count else { return }
    let anim = CAKeyframeAnimation(keyPath: keyPath)
    anim.values = values
    anim.keyTimes = timing.keyTimes
    anim.duration = timing.duration
    anim.calculationMode = .linear
    anim.isRemovedOnCompletion = true
    anim.fillMode = .backwards
    anim.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    layer.add(anim, forKey: key)
}

@MainActor
func nagramAddBlurKeyframes(
    to layer: CALayer,
    radii: [CGFloat],
    timing: NagramKeyframeTiming,
    keyPrefix: String = "nagramPlatter."
) {
    let key = keyPrefix + "blur"
    guard radii.contains(where: { $0 > 0.01 }) else {
        layer.removeAnimation(forKey: key)
        if layer.filters != nil {
            layer.filters = nil
        }
        return
    }
    let finalRadius = max(0.0, radii.last ?? 0.0)
    if let existing = layer.filters,
       existing.contains(where: { ($0 as? NSObject)?.description.contains("gaussianBlur") == true }) {
        layer.setValue(finalRadius as NSNumber, forKeyPath: "filters.gaussianBlur.inputRadius")
    } else if let filter = NagramBackdropRuntime.makeBlurFilter(radius: Double(finalRadius), normalizeEdges: false) {
        layer.filters = [filter]
    } else {
        return
    }
    nagramAddKeyframes(
        to: layer,
        key: key,
        keyPath: "filters.gaussianBlur.inputRadius",
        values: radii.map { NSNumber(value: Double(max(0.0, $0))) },
        timing: timing
    )
}
