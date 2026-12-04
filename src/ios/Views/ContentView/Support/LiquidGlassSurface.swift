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
    /// Nagram-style glass overlay transparency mode: `"system"` or `"custom"`.
    nonisolated static let transparencyModeKey = "nagramGlassTransparencyMode"
    /// Nagram-style custom glass overlay opacity percentage (`0...100`, default `100`).
    nonisolated static let transparencyPercentKey = "nagramGlassTransparencyPercent"
    /// Nagram-style interactive glass press lift + radial catchlight highlight.
    nonisolated static let controlHighlightKey = "nagramControlHighlightEnabled"
    /// Enables runtime-checked CoreAnimation `CABackdropLayer` + `CAColorMatrix` vibrancy
    /// and `variableBlur` edge veils on iOS 16–25, with automatic fallback to public `Material`.
    nonisolated static let enhancedBackdropKey = "nagramEnhancedGlassBackdropEnabled"
    /// Enables Nagram-style spring send flight animation when sending chat messages.
    nonisolated static let springSendKey = "nagramSpringSendEnabled"
    /// Enables Nagram-style EWMA streaming text reveal pacing.
    nonisolated static let fluidTextPacingKey = "nagramFluidTextPacingEnabled"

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

    nonisolated static var transparencyModeNow: String {
        UserDefaults.standard.string(forKey: transparencyModeKey) ?? "system"
    }

    nonisolated static var transparencyPercentNow: Int {
        if let stored = UserDefaults.standard.object(forKey: transparencyPercentKey) as? Int {
            return min(max(stored, 0), 100)
        }
        return 100
    }

    nonisolated static var followsSystemTransparencyNow: Bool {
        transparencyModeNow != "custom"
    }

    /// Overlay tint / wash / shadow opacity multiplier in `[0.0, 1.0]`.
    /// Never disables blur; follows Nagram's `GlassOverlayTransparencySettings.tintStrength`.
    nonisolated static func tintStrength(mode: String, percent: Int) -> Double {
        guard mode == "custom" else { return 1.0 }
        return Double(min(max(percent, 0), 100)) / 100.0
    }

    nonisolated static var tintStrengthNow: Double {
        tintStrength(mode: transparencyModeNow, percent: transparencyPercentNow)
    }

    /// True when custom transparency is explicitly dialed down to `0%` (clear glass).
    nonisolated static func usesClearGlass(mode: String, percent: Int) -> Bool {
        mode == "custom" && percent <= 0
    }

    nonisolated static var usesClearGlassNow: Bool {
        usesClearGlass(mode: transparencyModeNow, percent: transparencyPercentNow)
    }

    nonisolated static var controlHighlightEnabledNow: Bool {
        if let stored = UserDefaults.standard.object(forKey: controlHighlightKey) as? Bool {
            return stored
        }
        return true
    }

    nonisolated static var enhancedBackdropEnabledNow: Bool {
        if let stored = UserDefaults.standard.object(forKey: enhancedBackdropKey) as? Bool {
            return stored
        }
        return true
    }

    nonisolated static var springSendEnabledNow: Bool {
        if let stored = UserDefaults.standard.object(forKey: springSendKey) as? Bool {
            return stored
        }
        return true
    }

    nonisolated static var fluidTextPacingEnabledNow: Bool {
        if let stored = UserDefaults.standard.object(forKey: fluidTextPacingKey) as? Bool {
            return stored
        }
        return true
    }
}

// MARK: - Decoupled Global Theme Surface Bridge

/// Lightweight closure bridge so standalone harnesses (`minismod_accordion_regression.py`)
/// compile `LiquidGlassSurface`, `SidebarNavigationChrome`, `NativeAccordionList`, and
/// `FolderSurface` without importing `ChatColors.swift`. The main app wires these closures
/// to `ChatColors` at launch in `MinisApp.init()`.
enum NagramGlobalThemeBridge {
    /// Matches `Notification.Name.chatThemeChanged` in `ChatColors.swift`.
    static let didChangeNotification = Notification.Name("minis.chatThemeChanged")

    nonisolated(unsafe) static var isCustomSurfaceActive: () -> Bool = { false }
    nonisolated(unsafe) static var sidebarBackgroundUIColor: () -> UIColor = { .systemBackground }
    nonisolated(unsafe) static var sidebarCardUIColor: () -> UIColor = { .secondarySystemBackground }
    nonisolated(unsafe) static var sidebarCardEdgeUIColor: () -> UIColor = {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 1, alpha: 0.30)
                : UIColor(white: 0, alpha: 0.08)
        }
    }
    nonisolated(unsafe) static var glassTintUIColor: () -> UIColor? = { nil }
    nonisolated(unsafe) static var accentUIColor: () -> UIColor? = { nil }
}

// MARK: - Nagram CoreAnimation Runtime (Safe Reflection + Public Fallback)

/// Runtime-checked wrapper around CoreAnimation's backdrop layer and filters
/// ported from Nagram-iOS (`LegacyGlassView.swift` & `EdgeEffect.swift`).
/// Every lookup is probed at runtime; if any class or filter is unavailable,
/// callers automatically fall back to public SwiftUI `Material` / `UIVisualEffectView`.
enum NagramCAFilterRuntime {
    private static let backdropLayerType: CALayer.Type? = {
        let className = ("CA" as NSString).appendingFormat("BackdropLayer") as String
        return NSClassFromString(className) as? CALayer.Type
    }()

    private static let filterClass: AnyObject? = {
        let className = ("CA" as NSString).appendingFormat("Filter") as String
        return NSClassFromString(className)
    }()

    private static let filterWithTypeSelector = NSSelectorFromString("filterWithType:")
    private static let setScaleSelector = NSSelectorFromString("setScale:")

    static let supportsBackdrop: Bool = {
        guard let layerType = backdropLayerType else { return false }
        let probe = layerType.init()
        return probe.responds(to: setScaleSelector)
    }()

    static let supportsEnhancedGlass: Bool = {
        guard supportsBackdrop else { return false }
        return makeGaussianBlurFilter(radius: 2.0) != nil && makeNagramVibrancyMatrixFilter() != nil
    }()

    static let supportsVariableBlur: Bool = {
        guard supportsBackdrop else { return false }
        return makeFilter(type: "variableBlur") != nil
    }()

    static func makeBackdropLayer(scale: Double) -> CALayer? {
        guard let layerType = backdropLayerType else { return nil }
        let layer = layerType.init()
        if layer.responds(to: setScaleSelector) {
            layer.setValue(scale as NSNumber, forKey: "scale")
        }
        layer.rasterizationScale = CGFloat(scale)
        return layer
    }

    static func makeFilter(type: String) -> NSObject? {
        guard let cls = filterClass as? NSObjectProtocol,
              cls.responds(to: filterWithTypeSelector),
              let result = cls.perform(filterWithTypeSelector, with: type) else {
            return nil
        }
        return result.takeUnretainedValue() as? NSObject
    }

    static func makeGaussianBlurFilter(radius: Double) -> NSObject? {
        guard let filter = makeFilter(type: "gaussianBlur") else { return nil }
        filter.setValue(radius as NSNumber, forKey: "inputRadius")
        filter.setValue(true as NSNumber, forKey: "inputNormalizeEdges")
        return filter
    }

    /// Balanced iOS 26 Liquid Glass vibrancy filter: boosts underlying backdrop
    /// saturation naturally (`1.65×`) without harsh RGB clipping or neon fringes.
    static func makeNagramVibrancyMatrixFilter() -> NSObject? {
        if let saturate = makeFilter(type: "colorSaturate") {
            saturate.setValue(1.65 as NSNumber, forKey: "inputAmount")
            return saturate
        }
        guard let filter = makeFilter(type: "colorMatrix") else { return nil }
        // Fallback perceptual saturation matrix (s = 1.55, subtle +0.025 lift).
        var matrix: [Float32] = [
            1.4328, -0.3934, -0.0394, 0.0, 0.025,
            -0.1172, 1.1566, -0.0394, 0.0, 0.025,
            -0.1172, -0.3934, 1.5106, 0.0, 0.025,
            0.0, 0.0, 0.0, 1.0, 0.0
        ]
        let value = NSValue(bytes: &matrix, objCType: "{CAColorMatrix=ffffffffffffffffffff}")
        filter.setValue(value, forKey: "inputColorMatrix")
        filter.setValue(true as NSNumber, forKey: "inputBackdropAware")
        return filter
    }

    static func makeVariableBlurFilter(radius: CGFloat, maskImage: CGImage) -> NSObject? {
        guard let filter = makeFilter(type: "variableBlur") else { return nil }
        filter.setValue(radius as NSNumber, forKey: "inputRadius")
        filter.setValue(true as NSNumber, forKey: "inputNormalizeEdges")
        filter.setValue(maskImage, forKey: "inputMaskImage")
        return filter
    }
}

private final class NagramNullActionLayerDelegate: NSObject, CALayerDelegate {
    static let shared = NagramNullActionLayerDelegate()
    func action(for layer: CALayer, forKey event: String) -> CAAction? {
        NSNull()
    }
}

/// Live `CABackdropLayer` view reproducing Nagram's `LegacyGlassView` optics:
/// real-time crisp blur (`r = 2.0` normal, `6.0` clear on iOS 16) + vibrancy matrix.
/// Clipped by the caller's SwiftUI shape so corners and capsules match pixel-for-pixel.
struct NagramLegacyGlassBackdropView: UIViewRepresentable {
    let style: LiquidGlassStyle
    let isClear: Bool

    final class BackdropHostView: UIView {
        private var backdropLayer: CALayer?
        private var appliedClear: Bool?
        private var appliedStyle: LiquidGlassStyle?

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = false
            clipsToBounds = false
            if let layer = NagramCAFilterRuntime.makeBackdropLayer(scale: 1.0) {
                layer.delegate = NagramNullActionLayerDelegate.shared
                self.layer.addSublayer(layer)
                self.backdropLayer = layer
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        func configure(style: LiquidGlassStyle, isClear: Bool) {
            guard appliedStyle != style || appliedClear != isClear else { return }
            appliedStyle = style
            appliedClear = isClear
            guard let backdropLayer else { return }

            let blurRadius: Double
            if isClear {
                blurRadius = 6.5
            } else {
                // Calibrated to iOS 26 Liquid Glass optical diffusion so glass
                // surfaces feel genuinely refractive and creamy rather than thin.
                switch style {
                case .floatingButton, .navBarButton, .pill:
                    blurRadius = 11.0
                case .composer:
                    blurRadius = 14.0
                case .popup, .menu:
                    blurRadius = 18.0
                case .bubble:
                    blurRadius = 8.0
                }
            }

            if let blur = NagramCAFilterRuntime.makeGaussianBlurFilter(radius: blurRadius) {
                if !isClear, let matrix = NagramCAFilterRuntime.makeNagramVibrancyMatrixFilter() {
                    backdropLayer.filters = [matrix, blur]
                } else {
                    backdropLayer.filters = [blur]
                }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            backdropLayer?.frame = bounds
        }
    }

    func makeUIView(context: Context) -> BackdropHostView {
        let view = BackdropHostView()
        view.configure(style: style, isClear: isClear)
        return view
    }

    func updateUIView(_ uiView: BackdropHostView, context: Context) {
        uiView.configure(style: style, isClear: isClear)
    }
}

// MARK: - Nagram Variable-Blur Edge Veil (90-Stop Perceptual Curve)

/// Exact 90-stop perceptual decay curve from Nagram's `EdgeEffect.swift`
/// for seamless progressive edge blur behind floating navigation/bottom bars.
enum NagramEdgeBlurCurve {
    static let alphaStops: [CGFloat] = [
        0.8470588235294118, 0.8431372549019608, 0.8392156862745098, 0.8352941176470589,
        0.8313725490196078, 0.8274509803921568, 0.8235294117647058, 0.8196078431372549,
        0.8156862745098039, 0.8117647058823529, 0.807843137254902, 0.803921568627451,
        0.8, 0.7960784313725491, 0.792156862745098, 0.788235294117647,
        0.7843137254901961, 0.7803921568627451, 0.7764705882352941, 0.7725490196078432,
        0.7686274509803921, 0.7647058823529411, 0.7607843137254902, 0.7568627450980392,
        0.7529411764705882, 0.7490196078431373, 0.7450980392156863, 0.7411764705882353,
        0.7372549019607844, 0.7333333333333334, 0.7294117647058824, 0.7254901960784313,
        0.7215686274509804, 0.7176470588235294, 0.7137254901960784, 0.7098039215686274,
        0.7019607843137254, 0.6941176470588235, 0.6862745098039216, 0.6784313725490196,
        0.6705882352941177, 0.6588235294117647, 0.6509803921568628, 0.6431372549019607,
        0.6313725490196078, 0.6235294117647059, 0.615686274509804, 0.603921568627451,
        0.596078431372549, 0.5882352941176471, 0.5764705882352941, 0.5647058823529412,
        0.5529411764705883, 0.5411764705882354, 0.5294117647058824, 0.5176470588235293,
        0.5058823529411764, 0.49411764705882355, 0.4862745098039216, 0.4745098039215686,
        0.4627450980392157, 0.4549019607843138, 0.44313725490196076, 0.43137254901960786,
        0.41960784313725485, 0.4117647058823529, 0.4, 0.388235294117647,
        0.3764705882352941, 0.3647058823529412, 0.3529411764705882, 0.3411764705882353,
        0.3294117647058824, 0.3176470588235294, 0.3058823529411765, 0.2941176470588235,
        0.2823529411764706, 0.2705882352941177, 0.2588235294117647, 0.2431372549019608,
        0.2313725490196078, 0.21568627450980393, 0.19999999999999996, 0.18039215686274512,
        0.16078431372549018, 0.14117647058823535, 0.11764705882352944, 0.09019607843137256,
        0.04705882352941182, 0.0
    ]

    static let locations: [CGFloat] = [
        0.0, 0.020905923344947737, 0.059233449477351915, 0.08710801393728224,
        0.10801393728222997, 0.12195121951219512, 0.13240418118466898, 0.14285714285714285,
        0.15331010452961671, 0.1602787456445993, 0.17073170731707318, 0.18118466898954705,
        0.1916376306620209, 0.20209059233449478, 0.20905923344947736, 0.21254355400696864,
        0.21951219512195122, 0.2264808362369338, 0.23344947735191637, 0.23693379790940766,
        0.24390243902439024, 0.24738675958188153, 0.25435540069686413, 0.2578397212543554,
        0.2613240418118467, 0.2682926829268293, 0.27177700348432055, 0.27526132404181186,
        0.28222996515679444, 0.2857142857142857, 0.289198606271777, 0.2926829268292683,
        0.2961672473867596, 0.29965156794425085, 0.30313588850174217, 0.30662020905923343,
        0.313588850174216, 0.3205574912891986, 0.32752613240418116, 0.3344947735191638,
        0.34146341463414637, 0.34843205574912894, 0.3554006968641115, 0.3623693379790941,
        0.3693379790940767, 0.37630662020905925, 0.3797909407665505, 0.3867595818815331,
        0.39372822299651566, 0.397212543554007, 0.40418118466898956, 0.41114982578397213,
        0.4181184668989547, 0.4250871080139373, 0.43205574912891986, 0.43902439024390244,
        0.445993031358885, 0.4529616724738676, 0.4564459930313589, 0.4634146341463415,
        0.47038327526132406, 0.4738675958188153, 0.4808362369337979, 0.4878048780487805,
        0.49477351916376305, 0.49825783972125437, 0.5052264808362369, 0.5121951219512195,
        0.519163763066202, 0.5261324041811847, 0.5331010452961672, 0.5400696864111498,
        0.5470383275261324, 0.554006968641115, 0.5609756097560976, 0.5679442508710801,
        0.5749128919860628, 0.5818815331010453, 0.5888501742160279, 0.5993031358885017,
        0.6062717770034843, 0.6167247386759582, 0.627177700348432, 0.6411149825783972,
        0.6585365853658537, 0.6759581881533101, 0.6968641114982579, 0.7282229965156795,
        0.7909407665505227, 1.0
    ]

    static func makeMaskCGImage(height: CGFloat, fromBottom: Bool) -> CGImage? {
        let pixelH = max(16, min(600, Int(height.rounded())))
        let size = CGSize(width: 1, height: pixelH)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let norm = alphaStops.first ?? 1.0
        let cgColors: [CGColor] = alphaStops.map { alpha in
            UIColor(white: 0.0, alpha: min(1.0, max(0.0, alpha / norm))).cgColor
        }
        var locs = locations
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let gradient = CGGradient(colorsSpace: colorSpace, colors: cgColors as CFArray, locations: &locs) else {
            return nil
        }
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let start = fromBottom ? CGPoint(x: 0, y: CGFloat(pixelH)) : CGPoint(x: 0, y: 0)
            let end = fromBottom ? CGPoint(x: 0, y: 0) : CGPoint(x: 0, y: CGFloat(pixelH))
            ctx.cgContext.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        return img.cgImage
    }
}

/// A top transition, not a material toolbar: preserve the same themed
/// backdrop from the scrolling surface, with a very light optional blur.
struct NagramTopChromeFade: View {
    let height: CGFloat
    let feather: CGFloat
    let background: Color
    let reduceTransparency: Bool

    @AppStorage(LiquidGlassLegacySettings.enhancedBackdropKey) private var enhancedBackdrop: Bool = true

    var body: some View {
        let start = max(0, 1 - feather / max(1, height))
        let middle = start + (1 - start) * 0.55
        let peak = reduceTransparency ? 0.95 : 0.45
        ZStack {
            if !reduceTransparency && enhancedBackdrop && NagramCAFilterRuntime.supportsVariableBlur {
                NagramVariableBlurUIView(maxBlurRadius: 1, fromBottom: false)
            }
            LinearGradient(stops: [
                .init(color: background.opacity(peak), location: 0),
                .init(color: background.opacity(peak * 0.78), location: start),
                .init(color: background.opacity(peak * 0.24), location: middle),
                .init(color: background.opacity(0), location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
        .frame(height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Progressive variable-blur veil for top/bottom chrome on iOS 16–25.
/// Uses `CABackdropLayer(scale: 0.5)` + `CAFilter("variableBlur")` driven by Nagram's
/// 90-stop perceptual curve when available, and automatically falls back to a
/// feathered `.ultraThinMaterial` gradient mask otherwise.
struct NagramVariableBlurVeil: View {
    enum Edge { case top, bottom }
    let edge: Edge
    let maxBlurRadius: CGFloat
    let tintColor: Color
    let reduceTransparency: Bool

    @AppStorage(LiquidGlassLegacySettings.enhancedBackdropKey) private var enhancedBackdrop: Bool = true
    @AppStorage(LiquidGlassLegacySettings.transparencyModeKey) private var transparencyMode: String = "system"
    @AppStorage(LiquidGlassLegacySettings.transparencyPercentKey) private var transparencyPercent: Int = 100

    init(edge: Edge = .top, maxBlurRadius: CGFloat = 14.0, tintColor: Color, reduceTransparency: Bool) {
        self.edge = edge
        self.maxBlurRadius = maxBlurRadius
        self.tintColor = tintColor
        self.reduceTransparency = reduceTransparency
    }

    private var tintFactor: Double {
        let strength = LiquidGlassLegacySettings.tintStrength(mode: transparencyMode, percent: transparencyPercent)
        return 0.35 + 0.65 * strength
    }

    var body: some View {
        let startPoint: UnitPoint = edge == .top ? .top : .bottom
        let endPoint: UnitPoint = edge == .top ? .bottom : .top
        ZStack {
            if !reduceTransparency {
                if enhancedBackdrop && NagramCAFilterRuntime.supportsVariableBlur {
                    NagramVariableBlurUIView(maxBlurRadius: maxBlurRadius, fromBottom: edge == .bottom)
                } else {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .mask {
                            LinearGradient(
                                stops: [
                                    .init(color: .black, location: 0.0),
                                    .init(color: .black, location: 0.55),
                                    .init(color: .black.opacity(0.50), location: 0.78),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: startPoint,
                                endPoint: endPoint
                            )
                        }
                }
            }
            LinearGradient(
                stops: [
                    .init(color: tintColor.opacity(reduceTransparency ? 0.96 : 0.72 * tintFactor), location: 0.0),
                    .init(color: tintColor.opacity(reduceTransparency ? 0.78 : 0.32 * tintFactor), location: 0.56),
                    .init(color: tintColor.opacity(0.0), location: 1.0)
                ],
                startPoint: startPoint,
                endPoint: endPoint
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct NagramVariableBlurUIView: UIViewRepresentable {
    let maxBlurRadius: CGFloat
    let fromBottom: Bool

    final class VariableBlurHostView: UIView {
        private var backdropLayer: CALayer?
        private var lastHeight: Int = 0
        private var lastRadius: CGFloat = 0
        private var lastFromBottom: Bool = false

        var maxBlurRadius: CGFloat = 14.0
        var fromBottom: Bool = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = false
            clipsToBounds = true
            if let layer = NagramCAFilterRuntime.makeBackdropLayer(scale: 0.5) {
                layer.delegate = NagramNullActionLayerDelegate.shared
                self.layer.addSublayer(layer)
                self.backdropLayer = layer
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let backdropLayer else { return }
            backdropLayer.frame = bounds
            let h = Int(bounds.height.rounded())
            guard h > 0 else { return }
            if h != lastHeight || abs(maxBlurRadius - lastRadius) > 0.1 || fromBottom != lastFromBottom {
                lastHeight = h
                lastRadius = maxBlurRadius
                lastFromBottom = fromBottom
                if let mask = NagramEdgeBlurCurve.makeMaskCGImage(height: bounds.height, fromBottom: fromBottom),
                   let filter = NagramCAFilterRuntime.makeVariableBlurFilter(radius: maxBlurRadius, maskImage: mask) {
                    backdropLayer.filters = [filter]
                }
            }
        }
    }

    func makeUIView(context: Context) -> VariableBlurHostView {
        let view = VariableBlurHostView()
        view.maxBlurRadius = maxBlurRadius
        view.fromBottom = fromBottom
        return view
    }

    func updateUIView(_ uiView: VariableBlurHostView, context: Context) {
        if abs(uiView.maxBlurRadius - maxBlurRadius) > 0.1 || uiView.fromBottom != fromBottom {
            uiView.maxBlurRadius = maxBlurRadius
            uiView.fromBottom = fromBottom
            uiView.setNeedsLayout()
        }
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
    var softTopChrome = false
    var chatTitleFinish = false
    var subtleCapsuleRim = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(LiquidGlassLegacySettings.transparencyModeKey) private var transparencyMode: String = "system"
    @AppStorage(LiquidGlassLegacySettings.transparencyPercentKey) private var transparencyPercent: Int = 100
    @AppStorage(LiquidGlassLegacySettings.enhancedBackdropKey) private var enhancedBackdrop: Bool = true
    @AppStorage("chatThemeId") private var chatThemeIdObserver: String = ""
    @AppStorage("nagramDarkSurfaceStyle") private var darkSurfaceStyleObserver: String = "system"
    @AppStorage("nagramBubbleStyle") private var bubbleStyleObserver: String = "standard"
    @AppStorage("nagramAccentColorHex") private var accentHexObserver: String = ""
    @AppStorage("nagramAccentOpacityPercent") private var accentOpacityObserver: Int = 100

    private var tintStrength: Double {
        LiquidGlassLegacySettings.tintStrength(mode: transparencyMode, percent: transparencyPercent)
    }

    private var usesClearGlass: Bool {
        LiquidGlassLegacySettings.usesClearGlass(mode: transparencyMode, percent: transparencyPercent)
    }

    private var usesEnhancedCABackdrop: Bool {
        enhancedBackdrop && NagramCAFilterRuntime.supportsEnhancedGlass
    }

    private var resolvedTintColor: Color? {
        _ = chatThemeIdObserver
        _ = darkSurfaceStyleObserver
        _ = bubbleStyleObserver
        _ = accentHexObserver
        _ = accentOpacityObserver
        if let tint {
            return tint.opacity(tintStrength)
        }
        if style != .bubble, let themeTint = NagramGlobalThemeBridge.glassTintUIColor() {
            return Color(themeTint).opacity(tintStrength)
        }
        return nil
    }

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    if style != .bubble && showsShadow {
                        LiquidGlassHardwareShadow(
                            style: style,
                            colorScheme: colorScheme,
                            cornerRadiusOverride: shadowCornerRadius,
                            opacityScale: Float(0.35 + 0.65 * tintStrength)
                        )
                    }
                    if style == .bubble {
                        // Zero-blur glass-styled fill for scrolling message cells:
                        // avoids per-cell CABackdropLayer readbacks on iOS 16–18
                        // while preserving the luminous glass aesthetic and rim.
                        shape.fill(bubbleStaticFillColor)
                    } else if reduceTransparency {
                        shape.fill(opaqueFallbackColor)
                    } else if usesEnhancedCABackdrop {
                        ZStack {
                            NagramLegacyGlassBackdropView(style: style, isClear: usesClearGlass)
                                .clipShape(shape)
                            if tintStrength > 0.001 {
                                shape.fill(enhancedGlassBodyFill)
                            }
                        }
                    } else {
                        shape.fill(style.material)
                    }
                    if !softTopChrome, let resolvedTint = resolvedTintColor {
                        shape.fill(resolvedTint)
                    }
                    if chatTitleFinish {
                        if !reduceTransparency {
                            // Keep a live backdrop, but let less text show through the title.
                            shape.fill(ChatTitleCapsulePalette.body(isDark: colorScheme == .dark))
                        }
                    } else if softTopChrome {
                        if !reduceTransparency {
                            if usesEnhancedCABackdrop {
                                shape.fill(softTopEnhancedSheen)
                            } else {
                                shape.fill(Color.white.opacity(colorScheme == .dark ? 0.025 : 0.045))
                            }
                        }
                    } else {
                        shape.fill(innerSpecularWash)
                        shape.fill(diagonalInnerShade)
                    }
                }
            }
            .overlay {
                ZStack {
                    if chatTitleFinish || softTopChrome || subtleCapsuleRim {
                        shape.strokeBorder(Color(uiColor: ChatTitleCapsulePalette.rim(isDark: colorScheme == .dark)),
                                           lineWidth: ChatTitleCapsulePalette.rimWidth)
                    } else if !softTopChrome {
                        shape.strokeBorder(specularRimGradient, lineWidth: style.rimWidth)
                        if colorScheme == .light {
                            shape.strokeBorder(Color.black.opacity(lightOuterHairlineOpacity * (0.45 + 0.55 * tintStrength)), lineWidth: 0.5)
                        }
                    }
                }
                .allowsHitTesting(false)
            }
    }

    private var enhancedGlassBodyFill: Color {
        let baseAlpha: Double
        if colorScheme == .dark {
            if softTopChrome {
                baseAlpha = 0.44
            } else {
                switch style {
                case .popup, .menu: baseAlpha = 0.66
                case .composer: baseAlpha = 0.56
                case .floatingButton, .navBarButton, .pill, .bubble: baseAlpha = 0.50
                }
            }
            return Color(UIColor(red: 36/255.0, green: 36/255.0, blue: 40/255.0, alpha: 1.0))
                .opacity(baseAlpha * tintStrength)
        } else {
            if softTopChrome {
                baseAlpha = 0.48
            } else {
                switch style {
                case .popup, .menu: baseAlpha = 0.72
                case .composer: baseAlpha = 0.62
                case .floatingButton, .navBarButton, .pill, .bubble: baseAlpha = 0.56
                }
            }
            return Color.white.opacity(baseAlpha * tintStrength)
        }
    }

    /// Subtle iOS 26 curved meniscus catchlight for enhanced top-chrome capsules.
    private var softTopEnhancedSheen: LinearGradient {
        let s = 0.30 + 0.70 * tintStrength
        if colorScheme == .dark {
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.11 * s), location: 0.0),
                    .init(color: .white.opacity(0.02 * s), location: 0.50),
                    .init(color: .white.opacity(0.055 * s), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.24 * s), location: 0.0),
                    .init(color: .white.opacity(0.04 * s), location: 0.50),
                    .init(color: .white.opacity(0.12 * s), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private var bubbleStaticFillColor: Color {
        colorScheme == .dark
            ? Color(UIColor(red: 44/255.0, green: 44/255.0, blue: 46/255.0, alpha: 0.92))
            : Color(UIColor(red: 242/255.0, green: 242/255.0, blue: 247/255.0, alpha: 0.92))
    }

    private var opaqueFallbackColor: Color {
        colorScheme == .dark
            ? Color(UIColor.secondarySystemBackground)
            : Color(UIColor.systemBackground)
    }

    /// Subtle dual-diagonal optical depth inspired by Nagram's `generateForegroundImage`
    /// (`+10/-10` dark & `-10/+10` light inner bevel shading).
    private var diagonalInnerShade: LinearGradient {
        let scale = 0.35 + 0.65 * tintStrength
        if colorScheme == .dark {
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.045 * scale), location: 0.0),
                    .init(color: .clear, location: 0.42),
                    .init(color: .black.opacity(0.08 * scale), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            return LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.14 * scale), location: 0.0),
                    .init(color: .clear, location: 0.45),
                    .init(color: .black.opacity(0.032 * scale), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    /// Directional inner sheen: simulates light refracting across the curved
    /// glass face (bright top catchlight, clearer waist, subtle bottom bounce).
    private var innerSpecularWash: LinearGradient {
        let strength = style == .bubble ? 1.0 : (usesEnhancedCABackdrop ? (0.28 + 0.72 * tintStrength) : (0.18 + 0.82 * tintStrength))
        if colorScheme == .dark {
            let top: Double = ((style == .bubble) ? 0.10 : 0.15) * strength
            let mid: Double = ((style == .bubble) ? 0.02 : 0.03) * strength
            let bottom: Double = ((style == .bubble) ? 0.06 : 0.09) * strength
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
            let top: Double = ((style == .menu) ? 0.28 : ((style == .bubble) ? 0.42 : 0.56)) * strength
            let mid: Double = ((style == .menu) ? 0.06 : ((style == .bubble) ? 0.14 : 0.20)) * strength
            let bottom: Double = ((style == .menu) ? 0.14 : ((style == .bubble) ? 0.24 : 0.32)) * strength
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
    /// bottom-trailing, softer across the sides (calibrated to Nagram's foreground rim).
    private var specularRimGradient: LinearGradient {
        if colorScheme == .dark {
            let peak: Double = (style == .bubble) ? 0.30 : 0.48
            let mid: Double = (style == .bubble) ? 0.06 : 0.09
            let tail: Double = (style == .bubble) ? 0.18 : 0.30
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
            let peak: Double = (style == .bubble) ? 0.80 : 0.96
            let mid: Double = (style == .bubble) ? 0.12 : 0.20
            let tail: Double = (style == .bubble) ? 0.55 : 0.74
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
    var opacityScale: Float = 1.0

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
        let s = max(0, min(1, opacityScale))
        switch style {
        case .bubble:
            v.layer.shadowOpacity = 0
            v.layer.shadowRadius = 0
            v.layer.shadowOffset = .zero
        case .navBarButton:
            v.layer.shadowOpacity = (isDark ? 0.34 : 0.085) * s
            v.layer.shadowRadius = 7
            v.layer.shadowOffset = CGSize(width: 0, height: 2)
        case .floatingButton, .pill:
            v.layer.shadowOpacity = (isDark ? 0.40 : 0.11) * s
            v.layer.shadowRadius = 11
            v.layer.shadowOffset = CGSize(width: 0, height: 4)
        case .composer:
            v.layer.shadowOpacity = (isDark ? 0.42 : 0.10) * s
            v.layer.shadowRadius = 14
            v.layer.shadowOffset = CGSize(width: 0, height: 5)
        case .popup, .menu:
            v.layer.shadowOpacity = (isDark ? 0.46 : 0.13) * s
            v.layer.shadowRadius = 18
            v.layer.shadowOffset = CGSize(width: 0, height: 8)
        }
        v.setNeedsLayout()
    }
}

// MARK: - Legacy raised browser bottom bar

// MARK: - Top Navigation Bar Glass Chrome (iOS < 26)

enum LiquidGlassNavBarMetrics {
    /// Shared diameter for the home settings/tools circles and the chat bar.
    static let toolbarCapsuleDiameter: CGFloat = 44

    /// Height/diameter of all three capsules in the compact glass chat bar.
    static let chatCapsuleHeight = toolbarCapsuleDiameter
}

/// Shared outline for input popups and the tool strip they cover. Keep
/// the material, clipping, edge and shadow radii in sync across both.
enum LiquidGlassPopupMetrics {
    static let cornerRadius: CGFloat = 20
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
struct LiquidGlassNavBarIconChrome: ViewModifier {
    var diameter: CGFloat = 34
    var shadowPolicy: LiquidGlassNavBarShadowPolicy = .standard
    var softTopChrome = false
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true

    func body(content: Content) -> some View {
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            erased
        } else if glassEnabled {
            erased
                .foregroundStyle(Color(UIColor.label))
                .frame(width: diameter, height: diameter)
                .modifier(LiquidGlassSurface(shape: Circle(), style: .navBarButton,
                                           showsShadow: shadowPolicy.showsShadow(in: colorScheme),
                                           softTopChrome: softTopChrome))
                .contentShape(Circle())
                .modifier(NagramGlassTouchEffectModifier(shape: Circle(), pressedScale: 1.12))
                .modifier(LiquidGlassSheetConcentricAlignModifier())
        } else {
            erased
        }
    }
}

/// Wraps a top navigation bar text button (e.g. Cancel, Select All) in a Liquid
/// Glass capsule on iOS < 26 when `liquidGlassLegacyEnabled` is ON.
struct LiquidGlassNavBarPillChrome: ViewModifier {
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true

    func body(content: Content) -> some View {
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            erased
        } else if glassEnabled {
            erased
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color(UIColor.label))
                .padding(.horizontal, 12)
                .frame(height: 34)
                .modifier(LiquidGlassSurface(shape: Capsule(), style: .navBarButton))
                .contentShape(Capsule())
                .modifier(NagramGlassTouchEffectModifier(shape: Capsule(), pressedScale: 1.07))
                .modifier(LiquidGlassSheetConcentricAlignModifier())
        } else {
            erased
        }
    }
}

/// [MOD ios16-nagram-sheet] 将 iOS 16–25 二级/三级设置页默认的 `< 设置` 返回按钮替换为
/// 纯圆形 `<` 液态玻璃按钮（与 iOS 26 / Nagram 及聊天页返回键保持一致），并按需通过
/// `LiquidGlassInteractivePopRestorer` 恢复系统右滑返回手势。
/// iOS 26+ 或关闭液态玻璃时自动透传为系统原生返回键。
struct LiquidGlassNavBackButton: ViewModifier {
    var restoresInteractivePop: Bool = true
    @Environment(\.dismiss) private var dismiss
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true

    private var usesLegacyGlassBack: Bool {
        if #available(iOS 26.0, *) { return false }
        return glassEnabled
    }

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(usesLegacyGlassBack)
            .background {
                if usesLegacyGlassBack && restoresInteractivePop {
                    LiquidGlassInteractivePopRestorer()
                }
            }
            .toolbar {
                if usesLegacyGlassBack {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "chevron.backward")
                                .font(.system(size: 15, weight: .semibold))
                                .modifier(LiquidGlassNavBarIconChrome())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Back"))
                    }
                }
            }
    }
}

/// [MOD ios16-nagram-sheet] Nagram / iOS 26 风格的导航栏多按钮合并液态玻璃胶囊
/// （高度 34pt，与 `LiquidGlassNavBarIconChrome` / `LiquidGlassNavBarPillChrome` 对齐）。
/// 用于右侧同时存在两个操作（如「AI 服务商」的 `[ 编辑 | + ]`）时组成统一玻璃控制组。
struct LiquidGlassNavBarCapsuleGroup<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 0) {
            content
        }
        .frame(height: 34)
        .modifier(LiquidGlassSurface(shape: Capsule(), style: .navBarButton))
        .contentShape(Capsule())
        .modifier(LiquidGlassSheetConcentricAlignModifier())
    }
}

/// [MOD ios16-nagram-sheet] 模态 Sheet 导航栏玻璃按钮与面板顶角实时同心校准器：
/// iOS 16 的 `UINavigationBar` 默认左右留白（~16pt）大于 56pt 导航栏内 34pt 按钮的顶部留白（~11pt），
/// 导致左右按钮圆心向内偏移 ~5pt，与外圆角不同心。
/// 本修饰器在 Sheet 根视图坐标系中实测未偏移的真实 `(Δx, Δy, r)`：
///   1. 将按钮水平微调 `offset(x:)` 使 `Δx == Δy`（左/右/上三向等距，且不影响标题居中与垂直对齐）；
///   2. 同步校准 `sheetPresentationController.preferredCornerRadius = Δy + r`；
///   3. 仅在模态 Sheet 内的边缘按钮生效，跳过 push/pop 过渡态，对首页/聊天页零影响。
private struct LiquidGlassSheetConcentricAlignModifier: ViewModifier {
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @State private var horizontalOffset: CGFloat = 0

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            content
                .offset(x: glassEnabled ? horizontalOffset : 0)
                // `.background` attached AFTER `.offset` measures the un-shifted UIKit layout frame,
                // eliminating any feedback oscillation when `horizontalOffset` updates.
                .background {
                    if glassEnabled {
                        LiquidGlassSheetConcentricProbe { dx in
                            if abs(dx - horizontalOffset) > 0.25 {
                                horizontalOffset = dx
                            }
                        }
                    }
                }
        }
    }
}

private struct LiquidGlassSheetConcentricProbe: UIViewRepresentable {
    let onHorizontalOffset: (CGFloat) -> Void

    final class ProbeView: UIView {
        var onHorizontalOffset: ((CGFloat) -> Void)?
        private var lastReportedOffset: CGFloat?
        private var refreshScheduled = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            scheduleMeasure()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            scheduleMeasure()
        }

        func scheduleMeasure() {
            guard window != nil, !refreshScheduled else { return }
            refreshScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.refreshScheduled = false
                self.measureAndAlign()
            }
        }

        private func measureAndAlign() {
            guard let window, bounds.width > 10, bounds.height > 10 else { return }

            // Find both the enclosing presented modal sheet and any active navigation controller.
            var sheetVC: UIViewController?
            var navController: UINavigationController?
            var responder: UIResponder? = next
            while let current = responder {
                if let vc = current as? UIViewController {
                    if navController == nil {
                        navController = (vc as? UINavigationController) ?? vc.navigationController
                    }
                    if vc.presentingViewController?.presentedViewController === vc,
                       vc.sheetPresentationController != nil {
                        sheetVC = vc
                        break
                    }
                }
                responder = current.next
            }
            guard let sheetVC,
                  let sheetRoot = sheetVC.viewIfLoaded,
                  sheetRoot.window === window,
                  sheetRoot.bounds.width > 120 else {
                report(0)
                return
            }

            // Skip mid-push/pop navigation transitions and re-measure as soon as they settle.
            if let navTransition = navController?.transitionCoordinator {
                navTransition.animate(alongsideTransition: nil) { [weak self] _ in
                    self?.scheduleMeasure()
                }
                return
            }

            let frameInSheet = convert(bounds, to: sheetRoot)
            let topGap = frameInSheet.minY
            guard topGap >= 4, topGap <= 36 else { return }

            let leftGap = frameInSheet.minX
            let rightGap = sheetRoot.bounds.width - frameInSheet.maxX
            let maxEdgeMargin: CGFloat = 36

            let dx: CGFloat
            if leftGap >= 0 && leftGap <= maxEdgeMargin && frameInSheet.midX < sheetRoot.bounds.midX {
                // Leading button: shift horizontally so leftGap == topGap.
                dx = topGap - leftGap
            } else if rightGap >= 0 && rightGap <= maxEdgeMargin && frameInSheet.midX > sheetRoot.bounds.midX {
                // Trailing button/capsule: shift horizontally so rightGap == topGap.
                dx = rightGap - topGap
            } else {
                report(0)
                return
            }

            let clampedDx = max(-12, min(12, (dx * 2).rounded() / 2))
            report(clampedDx)

            // Sync outer sheet top corner radius to exact `topGap + buttonRadius`.
            if let sheet = sheetVC.sheetPresentationController {
                let targetRadius = max(20, min(40, ((topGap + frameInSheet.height * 0.5) * 2).rounded() / 2))
                if abs((sheet.preferredCornerRadius ?? 0) - targetRadius) > 0.25 {
                    sheet.preferredCornerRadius = targetRadius
                }
            }
            NotificationCenter.default.post(name: .liquidGlassSheetDidSettleLayout, object: sheetRoot)
        }

        private func report(_ offset: CGFloat) {
            if let last = lastReportedOffset, abs(last - offset) <= 0.25 {
                return
            }
            lastReportedOffset = offset
            onHorizontalOffset?(offset)
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.isHidden = true
        v.isUserInteractionEnabled = false
        v.onHorizontalOffset = onHorizontalOffset
        return v
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onHorizontalOffset = onHorizontalOffset
        uiView.scheduleMeasure()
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

/// The compact conversation title has its own finish. Other navigation,
/// browser and sheet capsules continue to use their existing treatment.
enum ChatTitleCapsulePalette {
    static func body(isDark: Bool) -> Color {
        (isDark ? Color.black : Color.white).opacity(isDark ? 0.18 : 0.21)
    }

    static let rimWidth: CGFloat = 0.8

    static func rim(isDark: Bool) -> UIColor {
        UIColor(white: isDark ? 1 : 0, alpha: isDark ? 0.16 : 0.12)
    }

    // NG BrowserAddressBarComponent uses navigation primary text at 7% for
    // reading progress. Use the caller's theme text, not a hard-coded blue.
    static func readingProgress(primaryText: Color) -> Color {
        primaryText.opacity(0.07)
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
    var softTopChrome = false
    var chatTitleFinish = false
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true

    func body(content: Content) -> some View {
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            erased.frame(maxWidth: maxWidth)
        } else if glassEnabled {
            MaxWidthHuggingLayout(maxWidth: maxWidth) {
                erased
                    .padding(.horizontal, 8)
                    .frame(height: LiquidGlassNavBarMetrics.chatCapsuleHeight, alignment: .center)
            }
            .background {
                // Between the material and the labels; never changes layout or hits.
                decoration?
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .modifier(LiquidGlassSurface(shape: Capsule(), style: .navBarButton,
                                         softTopChrome: softTopChrome, chatTitleFinish: chatTitleFinish))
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
    private let blurView: UIVisualEffectView
    private let caBackdropContainer = UIView()
    private var caBackdropLayer: CALayer?
    private let bodyTintLayer = CALayer()
    private let washLayer = CAGradientLayer()
    private let rimLayer = CAGradientLayer()
    var softTopChrome = false { didSet { applyAppearance() } }
    private let rimMaskLayer = CAShapeLayer()
    private let outerHairlineLayer = CAShapeLayer()
    private var observers: [NSObjectProtocol] = []

    override init(frame: CGRect) {
        let blur = UIBlurEffect(style: .systemUltraThinMaterial)
        blurView = UIVisualEffectView(effect: blur)
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = false

        caBackdropContainer.isUserInteractionEnabled = false
        caBackdropContainer.clipsToBounds = true
        caBackdropContainer.backgroundColor = .clear
        if let backdrop = NagramCAFilterRuntime.makeBackdropLayer(scale: 1.0) {
            backdrop.delegate = NagramNullActionLayerDelegate.shared
            caBackdropContainer.layer.addSublayer(backdrop)
            caBackdropLayer = backdrop
        }
        addSubview(caBackdropContainer)

        blurView.isUserInteractionEnabled = false
        blurView.clipsToBounds = true
        addSubview(blurView)

        bodyTintLayer.actions = ["backgroundColor": NSNull(), "bounds": NSNull(), "position": NSNull()]
        caBackdropContainer.layer.addSublayer(bodyTintLayer)

        washLayer.startPoint = CGPoint(x: 0.5, y: 0)
        washLayer.endPoint = CGPoint(x: 0.5, y: 1)
        washLayer.locations = [0.0, 0.48, 1.0]
        layer.addSublayer(washLayer)

        rimLayer.startPoint = CGPoint(x: 0, y: 0)
        rimLayer.endPoint = CGPoint(x: 1, y: 1)
        rimMaskLayer.fillColor = UIColor.clear.cgColor
        rimMaskLayer.strokeColor = UIColor.white.cgColor
        rimMaskLayer.lineWidth = 1.0
        rimLayer.mask = rimMaskLayer
        layer.addSublayer(rimLayer)

        outerHairlineLayer.fillColor = UIColor.clear.cgColor
        outerHairlineLayer.lineWidth = 0.5
        layer.addSublayer(outerHairlineLayer)

        applyAppearance()
        for name in [LiquidGlassLegacySettings.didChangeNotification, NagramGlobalThemeBridge.didChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.applyAppearance() }
            })
        }
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius = min(bounds.width, bounds.height) / 2
        caBackdropContainer.frame = bounds
        caBackdropContainer.layer.cornerRadius = radius
        caBackdropLayer?.frame = caBackdropContainer.bounds
        bodyTintLayer.frame = caBackdropContainer.bounds

        blurView.frame = bounds
        blurView.layer.cornerRadius = radius

        washLayer.frame = bounds
        washLayer.cornerRadius = radius
        washLayer.masksToBounds = true
        rimLayer.frame = bounds

        let insetRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let circlePath = UIBezierPath(ovalIn: insetRect).cgPath
        rimMaskLayer.frame = bounds
        rimMaskLayer.path = circlePath

        outerHairlineLayer.frame = bounds
        outerHairlineLayer.path = softTopChrome
            ? UIBezierPath(ovalIn: blurView.bounds.insetBy(dx: ChatTitleCapsulePalette.rimWidth / 2,
                                                         dy: ChatTitleCapsulePalette.rimWidth / 2)).cgPath
            : circlePath

        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            applyAppearance()
        }
    }

    private func applyAppearance() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let reduceTransparency = UIAccessibility.isReduceTransparencyEnabled
        let tintStrength = CGFloat(LiquidGlassLegacySettings.tintStrengthNow)
        let isClear = LiquidGlassLegacySettings.usesClearGlassNow
        let useCA = !reduceTransparency
            && LiquidGlassLegacySettings.enhancedBackdropEnabledNow
            && NagramCAFilterRuntime.supportsEnhancedGlass
            && caBackdropLayer != nil

        if useCA, let backdrop = caBackdropLayer {
            let blurRadius: Double = isClear ? 6.5 : 11.0
            if let blur = NagramCAFilterRuntime.makeGaussianBlurFilter(radius: blurRadius) {
                if !isClear, let matrix = NagramCAFilterRuntime.makeNagramVibrancyMatrixFilter() {
                    backdrop.filters = [matrix, blur]
                } else {
                    backdrop.filters = [blur]
                }
            }
            caBackdropContainer.isHidden = false
            blurView.isHidden = true
            let themeTint = NagramGlobalThemeBridge.glassTintUIColor()?.resolvedColor(with: traitCollection)
            if !softTopChrome, let themeTint {
                bodyTintLayer.backgroundColor = themeTint.withAlphaComponent(themeTint.cgColor.alpha * tintStrength).cgColor
            } else {
                let darkAlpha: CGFloat = softTopChrome ? 0.44 : 0.50
                let lightAlpha: CGFloat = softTopChrome ? 0.48 : 0.56
                bodyTintLayer.backgroundColor = isDark
                    ? UIColor(red: 36/255.0, green: 36/255.0, blue: 40/255.0, alpha: darkAlpha * tintStrength).cgColor
                    : UIColor(white: 1.0, alpha: lightAlpha * tintStrength).cgColor
            }
        } else {
            caBackdropContainer.isHidden = true
            blurView.isHidden = false
            blurView.effect = reduceTransparency ? nil : UIBlurEffect(style: .systemUltraThinMaterial)
            blurView.backgroundColor = reduceTransparency
                ? (isDark ? .secondarySystemBackground : .systemBackground)
                : .clear
        }

        rimLayer.isHidden = softTopChrome
        outerHairlineLayer.isHidden = false
        outerHairlineLayer.lineWidth = softTopChrome ? ChatTitleCapsulePalette.rimWidth : 0.5
        if softTopChrome {
            outerHairlineLayer.strokeColor = ChatTitleCapsulePalette.rim(isDark: isDark).cgColor
            if !useCA {
                bodyTintLayer.backgroundColor = UIColor.clear.cgColor
            }
            if useCA && !reduceTransparency {
                let s = 0.30 + 0.70 * tintStrength
                washLayer.colors = isDark
                    ? [UIColor(white: 1, alpha: 0.11 * s).cgColor,
                       UIColor(white: 1, alpha: 0.02 * s).cgColor,
                       UIColor(white: 1, alpha: 0.055 * s).cgColor]
                    : [UIColor(white: 1, alpha: 0.24 * s).cgColor,
                       UIColor(white: 1, alpha: 0.04 * s).cgColor,
                       UIColor(white: 1, alpha: 0.12 * s).cgColor]
            } else {
                let wash = UIColor(white: 1, alpha: reduceTransparency ? 0 : (isDark ? 0.025 : 0.045)).cgColor
                washLayer.colors = [wash, wash, wash]
            }
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = isDark ? 0.24 : 0.08
            layer.shadowRadius = 6
            layer.shadowOffset = CGSize(width: 0, height: 2)
            return
        }
        let washScale = 0.28 + 0.72 * tintStrength
        let shadowScale = Float(0.35 + 0.65 * tintStrength)
        if isDark {
            washLayer.colors = [
                UIColor(white: 1, alpha: 0.15 * washScale).cgColor,
                UIColor(white: 1, alpha: 0.03 * washScale).cgColor,
                UIColor(white: 1, alpha: 0.09 * washScale).cgColor
            ]
            rimLayer.locations = [0.0, 0.45, 0.62, 1.0]
            rimLayer.colors = [
                UIColor(white: 1, alpha: 0.48).cgColor,
                UIColor(white: 1, alpha: 0.09).cgColor,
                UIColor(white: 1, alpha: 0.06).cgColor,
                UIColor(white: 1, alpha: 0.30).cgColor
            ]
            outerHairlineLayer.strokeColor = UIColor.clear.cgColor
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = 0.34 * shadowScale
            layer.shadowRadius = 7
            layer.shadowOffset = CGSize(width: 0, height: 2)
        } else {
            washLayer.colors = [
                UIColor(white: 1, alpha: 0.56 * washScale).cgColor,
                UIColor(white: 1, alpha: 0.20 * washScale).cgColor,
                UIColor(white: 1, alpha: 0.32 * washScale).cgColor
            ]
            rimLayer.locations = [0.0, 0.45, 1.0]
            rimLayer.colors = [
                UIColor(white: 1, alpha: 0.96).cgColor,
                UIColor(white: 1, alpha: 0.20).cgColor,
                UIColor(white: 1, alpha: 0.74).cgColor
            ]
            outerHairlineLayer.strokeColor = UIColor(white: 0, alpha: 0.075 * (0.45 + 0.55 * tintStrength)).cgColor
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = 0.085 * shadowScale
            layer.shadowRadius = 7
            layer.shadowOffset = CGSize(width: 0, height: 2)
        }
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
        weak var previousDelegate: UIGestureRecognizerDelegate?

        func attach(to view: UIView) {
            var responder: UIResponder? = view.next
            while let r = responder {
                if let vc = r as? UIViewController, let nav = vc.navigationController {
                    guard navController !== nav else { return }
                    navController = nav
                    if let pop = nav.interactivePopGestureRecognizer {
                        previousDelegate = pop.delegate
                        pop.delegate = self
                        pop.isEnabled = true
                    }
                    return
                }
                responder = r.next
            }
        }

        func detach() {
            if let pop = navController?.interactivePopGestureRecognizer, pop.delegate === self {
                pop.delegate = previousDelegate
            }
            navController = nil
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
// [MOD ios16-nagram-sheet] 玻璃面板核心参数与组件总览（grep "ios16-nagram-sheet" 可一键定位全部调参点）：
//   1. Sheet 顶部左右圆角与分组卡片圆角: `LiquidGlassSheetMetrics` (`topCornerRadius = 28pt`, `sectionCardCornerRadius = 26pt`)
//   2. Sheet 磨砂底板、圆角注入与分组卡片/搜索框同步: `LiquidGlassSheetChrome` + `LiquidGlassInsetGroupedCardRounder` + `LegacySheetGlassBackdropHelper`
//   3. 导航栏返回键、右侧组合胶囊与同心对齐: `LiquidGlassNavBackButton` + `LiquidGlassNavBarCapsuleGroup` + `LiquidGlassSheetConcentricAlignModifier`
//   4. Nagram 分组卡片/图标/行/分割线/滚动顶栏: 文件底部 `MARK: - Nagram Settings Sheet Layout & Glass Cards`
//   5. 接入页面: `SettingsSheet.swift`、`TokenUsageSheet.swift`、`UnifiedModelPicker.swift`、`AddProviderView.swift`、`QuotaDetailSheet.swift`、`ProviderInstancesView.swift`、`ModelGroupsView.swift`、`SkillsManagementView.swift`、`MCPIntegrationsView.swift`、`BrowserManagementView.swift` 等

/// [MOD ios16-nagram-sheet] Sheet 顶部左右圆角（28pt）与分组卡片圆角（26pt）。
/// - `topCornerRadius = 28pt`：UIKit modal Sheet 的 `UINavigationBar` 高度固定为 56pt，其中 34pt 圆形/胶囊按钮
///   （半径 17pt）圆心落在距顶部/侧边约 `11 + 17 = 28pt`，配合 `LiquidGlassSheetConcentricAlignModifier` 精确同心。
/// - `sectionCardCornerRadius = 26pt`：对齐 iOS 26+ 原生 `List(.insetGrouped)` 卡片与 Nagram-iOS
///   `PresentationResourcesItemList.cornersImage(glass: true)` (`26.0`)。
enum LiquidGlassSheetMetrics {
    static let topCornerRadius: CGFloat = 28
    static let sectionCardCornerRadius: CGFloat = 26
}

extension Notification.Name {
    static let liquidGlassSheetDidSettleLayout = Notification.Name("LiquidGlassSheetDidSettleLayout")
}

/// Reveal the backing of an opted-in glass sheet without changing row fills,
/// and sync iOS 16–25 inset-grouped `List` section card corners to `26pt` +
/// capsule search bars (matching iOS 26+ / Nagram-iOS without UIKit swizzling).
/// Keep the native list background & `10pt` corners when glass is off, on iOS 26+,
/// or when accessibility requires an opaque surface. Apply this to the list itself.
struct LiquidGlassSheetListBackground: ViewModifier {
    var enabled = true
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else if enabled {
            content
                .scrollContentBackground(glassEnabled && !reduceTransparency ? .hidden : .automatic)
                .onAppear {
                    NotificationCenter.default.post(name: .liquidGlassSheetDidSettleLayout, object: nil)
                }
        } else {
            content
        }
    }
}

/// [MOD ios16-nagram-sheet] 零 swizzling 的玻璃 Sheet 分组卡片圆角与胶囊搜索框同步器（仅 iOS 16–25）。
/// 仅作用域限定在当前模态 Sheet 内的 SwiftUI `UpdateCoalescingCollectionView` 与 `UISearchBar`，
/// 通过公开 KVO（`contentOffset` / `contentSize` / `bounds`）实时将分组卡片首尾行圆角从默认 `10pt`
/// 同步到 iOS 26+ 的 `26pt` 连续圆角（单行自动取 `min(26, height/2)` 胶囊圆角），并将搜索框同步为胶囊形态。
/// 不影响首页侧边栏、聊天消息列表或 `.listRowBackground(Color.clear)` 自定义行；关闭液态玻璃时自动还原为 `10pt`。
private struct LiquidGlassInsetGroupedCardRounder: UIViewRepresentable {
    var enabled: Bool

    final class ObserverView: UIView {
        var enabled = true
        private weak var sheetRoot: UIView?
        private var observations: [ObjectIdentifier: [NSKeyValueObservation]] = [:]
        private var observedCollectionViews: [ObjectIdentifier: WeakCollectionView] = [:]
        private var settleObserver: NSObjectProtocol?
        private var scanPending = false
        private var roundPassPending = false
        private var dismantled = false

        private struct WeakCollectionView {
            weak var value: UICollectionView?
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                teardownObservers()
            } else {
                installSettleObserver()
                scheduleScan()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            scheduleScan()
        }

        func scheduleScan() {
            guard window != nil, !scanPending, !dismantled else { return }
            scanPending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.scanPending = false
                self.refreshSheetLists()
            }
        }

        private func scheduleRoundPass() {
            guard window != nil, !roundPassPending, !dismantled else { return }
            roundPassPending = true
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.dismantled else { return }
                self.roundPassPending = false
                let r: CGFloat = self.enabled ? LiquidGlassSheetMetrics.sectionCardCornerRadius : 10
                for weakCV in self.observedCollectionViews.values {
                    if let cv = weakCV.value {
                        self.roundVisibleCells(in: cv, maxRadius: r)
                    }
                }
                if let root = self.sheetRoot {
                    var cvs: [UICollectionView] = []
                    var sbs: [UISearchBar] = []
                    self.collectTargets(in: root, collectionViews: &cvs, searchBars: &sbs)
                    for sb in sbs {
                        self.roundSearchBar(sb, capsule: self.enabled)
                    }
                }
            }
        }

        private func installSettleObserver() {
            guard settleObserver == nil else { return }
            settleObserver = NotificationCenter.default.addObserver(
                forName: .liquidGlassSheetDidSettleLayout,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let self, !self.dismantled else { return }
                if let target = note.object as? UIView,
                   let root = self.sheetRoot,
                   target !== root {
                    return
                }
                self.scheduleScan()
            }
        }

        private func resolveSheetRoot() -> UIView? {
            guard let window else { return nil }
            var responder: UIResponder? = next
            while let current = responder {
                if let vc = current as? UIViewController,
                   vc.presentingViewController?.presentedViewController === vc,
                   let root = vc.viewIfLoaded,
                   root.window === window,
                   isDescendant(of: root) {
                    return root
                }
                responder = current.next
            }
            return nil
        }

        private func refreshSheetLists() {
            guard !dismantled else { return }
            guard let root = resolveSheetRoot() else {
                teardownObservers()
                return
            }
            if sheetRoot !== root {
                teardownObservers()
                sheetRoot = root
                installSettleObserver()
            }

            var foundCVs: [UICollectionView] = []
            var foundSearchBars: [UISearchBar] = []
            collectTargets(in: root, collectionViews: &foundCVs, searchBars: &foundSearchBars)

            let activeIds = Set(foundCVs.map { ObjectIdentifier($0) })
            for staleId in Array(observations.keys) where !activeIds.contains(staleId) {
                observations.removeValue(forKey: staleId)
                observedCollectionViews.removeValue(forKey: staleId)
            }

            let targetRadius: CGFloat = enabled ? LiquidGlassSheetMetrics.sectionCardCornerRadius : 10

            for cv in foundCVs {
                let key = ObjectIdentifier(cv)
                if observations[key] == nil {
                    observedCollectionViews[key] = WeakCollectionView(value: cv)
                    let offsetObs = cv.observe(\.contentOffset, options: [.new]) { [weak self, weak cv] _, _ in
                        guard let self, let cv, !self.dismantled else { return }
                        MainActor.assumeIsolated {
                            let r: CGFloat = self.enabled ? LiquidGlassSheetMetrics.sectionCardCornerRadius : 10
                            self.roundVisibleCells(in: cv, maxRadius: r)
                            self.scheduleRoundPass()
                        }
                    }
                    let sizeObs = cv.observe(\.contentSize, options: [.new]) { [weak self, weak cv] _, _ in
                        guard let self, let cv, !self.dismantled else { return }
                        MainActor.assumeIsolated {
                            let r: CGFloat = self.enabled ? LiquidGlassSheetMetrics.sectionCardCornerRadius : 10
                            self.roundVisibleCells(in: cv, maxRadius: r)
                            self.scheduleRoundPass()
                        }
                    }
                    let boundsObs = cv.observe(\.bounds, options: [.new]) { [weak self, weak cv] _, _ in
                        guard let self, let cv, !self.dismantled else { return }
                        MainActor.assumeIsolated {
                            let r: CGFloat = self.enabled ? LiquidGlassSheetMetrics.sectionCardCornerRadius : 10
                            self.roundVisibleCells(in: cv, maxRadius: r)
                            self.scheduleRoundPass()
                        }
                    }
                    observations[key] = [offsetObs, sizeObs, boundsObs]
                }
                roundVisibleCells(in: cv, maxRadius: targetRadius)
            }

            for sb in foundSearchBars {
                roundSearchBar(sb, capsule: enabled)
            }
        }

        private func collectTargets(
            in view: UIView,
            collectionViews: inout [UICollectionView],
            searchBars: inout [UISearchBar]
        ) {
            if let cv = view as? UICollectionView {
                // Only target SwiftUI List's backing collection view — never custom UIKit grids/chats.
                if String(describing: type(of: cv)).contains("UpdateCoalescingCollectionView") {
                    collectionViews.append(cv)
                }
            } else if let sb = view as? UISearchBar {
                searchBars.append(sb)
            }
            for sub in view.subviews {
                collectTargets(in: sub, collectionViews: &collectionViews, searchBars: &searchBars)
            }
        }

        private func isGroupedCardCell(_ cell: UICollectionViewCell) -> Bool {
            if let bg = cell.backgroundView {
                if bg.isHidden { return false }
                let name = String(describing: type(of: bg))
                if name.contains("SystemBackground") { return true }
                if bg.layer.cornerRadius >= 6 { return true }
                if bg.subviews.contains(where: { $0.bounds.height > 4 && $0.layer.cornerRadius >= 6 }) {
                    return true
                }
            }
            return cell.layer.cornerRadius >= 6
        }

        private func applyCorners(to layer: CALayer, radius: CGFloat, corners: CACornerMask) {
            if layer.cornerCurve != .continuous {
                layer.cornerCurve = .continuous
            }
            if abs(layer.cornerRadius - radius) > 0.25 {
                layer.cornerRadius = radius
            }
            if layer.maskedCorners != corners {
                layer.maskedCorners = corners
            }
        }

        private func roundVisibleCells(in cv: UICollectionView, maxRadius: CGFloat) {
            for cell in cv.visibleCells {
                guard let indexPath = cv.indexPath(for: cell),
                      indexPath.section < cv.numberOfSections else { continue }
                let count = cv.numberOfItems(inSection: indexPath.section)
                guard count > 0, isGroupedCardCell(cell) else { continue }

                let isFirst = indexPath.item == 0
                let isLast = indexPath.item == count - 1
                var corners: CACornerMask = []
                if isFirst { corners.formUnion([.layerMinXMinYCorner, .layerMaxXMinYCorner]) }
                if isLast  { corners.formUnion([.layerMinXMaxYCorner, .layerMaxXMaxYCorner]) }

                let h = cell.bounds.height
                let radius: CGFloat
                if isFirst && isLast {
                    radius = min(maxRadius, max(10, h * 0.5))
                } else if isFirst || isLast {
                    radius = min(maxRadius, max(10, h))
                } else {
                    radius = 0
                }

                let shouldClip = radius > 0
                if cell.clipsToBounds != shouldClip {
                    cell.clipsToBounds = shouldClip
                }
                applyCorners(to: cell.layer, radius: radius, corners: corners)

                if let bg = cell.backgroundView {
                    if bg.clipsToBounds != shouldClip { bg.clipsToBounds = shouldClip }
                    applyCorners(to: bg.layer, radius: radius, corners: corners)
                    for sub in bg.subviews where sub.bounds.height > 4 && sub.bounds.width > 4 {
                        if sub.layer.cornerRadius > 0 || sub.clipsToBounds || shouldClip {
                            applyCorners(to: sub.layer, radius: radius, corners: corners)
                        }
                    }
                }
                if let selBg = cell.selectedBackgroundView {
                    if selBg.clipsToBounds != shouldClip { selBg.clipsToBounds = shouldClip }
                    applyCorners(to: selBg.layer, radius: radius, corners: corners)
                    for sub in selBg.subviews where sub.bounds.height > 4 && sub.bounds.width > 4 {
                        if sub.layer.cornerRadius > 0 || sub.clipsToBounds || shouldClip {
                            applyCorners(to: sub.layer, radius: radius, corners: corners)
                        }
                    }
                }
            }
        }

        private func roundSearchBar(_ searchBar: UISearchBar, capsule: Bool) {
            let tf = searchBar.searchTextField
            guard tf.bounds.height > 10 else { return }
            let r: CGFloat = capsule ? (tf.bounds.height * 0.5) : 10
            if tf.layer.cornerCurve != .continuous { tf.layer.cornerCurve = .continuous }
            if abs(tf.layer.cornerRadius - r) > 0.25 { tf.layer.cornerRadius = r }
            if !tf.clipsToBounds { tf.clipsToBounds = true }
            for sub in tf.subviews where sub.bounds.height > 10 && sub.bounds.width > 10 && sub.layer.cornerRadius > 0 {
                if sub.layer.cornerCurve != .continuous { sub.layer.cornerCurve = .continuous }
                if abs(sub.layer.cornerRadius - r) > 0.25 { sub.layer.cornerRadius = r }
            }
        }

        private func teardownObservers() {
            if let obs = settleObserver {
                NotificationCenter.default.removeObserver(obs)
                settleObserver = nil
            }
            observations.removeAll()
            observedCollectionViews.removeAll()
            sheetRoot = nil
        }

        func dismantle() {
            dismantled = true
            teardownObservers()
        }
    }

    func makeUIView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.enabled = enabled
        view.isHidden = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ObserverView, context: Context) {
        view.enabled = enabled
        view.scheduleScan()
    }

    static func dismantleUIView(_ view: ObserverView, coordinator: ()) {
        view.dismantle()
    }
}

/// Gives a presented `.sheet` a translucent frosted Liquid Glass backdrop,
/// concentric top corners (`28pt`, dynamically aligned by `LiquidGlassSheetConcentricAlignModifier`),
/// and `26pt` inset-grouped section card corners + capsule search bars on
/// iOS 16–25 when `liquidGlassLegacyEnabled` is ON. Uses `.presentationBackground`
/// + `.presentationCornerRadius` on iOS 16.4+ and a UIKit visual-effect /
/// `sheetPresentationController.preferredCornerRadius` fallback on iOS 16.0–16.3.
/// No-op on iOS 26+ or when Liquid Glass is OFF.
struct LiquidGlassSheetChrome: ViewModifier {
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage(LiquidGlassLegacySettings.transparencyModeKey) private var transparencyMode: String = "system"
    @AppStorage(LiquidGlassLegacySettings.transparencyPercentKey) private var transparencyPercent: Int = 100
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var tintStrength: Double {
        LiquidGlassLegacySettings.tintStrength(mode: transparencyMode, percent: transparencyPercent)
    }

    func body(content: Content) -> some View {
        // Erase the sheet's root `NavigationStack` generic tree ONCE before
        // availability/toggle branching so Release WMO (`-O`) never multiplies
        // huge view hierarchies (e.g. `SettingsSheet`, `UnifiedModelPicker`)
        // across 5 conditional branches and stalls `swift-frontend`.
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            erased
        } else if #available(iOS 17.0, *) {
            erased
                .presentationBackground {
                    if glassEnabled {
                        sheetGlassBackdrop
                    } else {
                        Color(UIColor.systemGroupedBackground)
                    }
                }
                .presentationCornerRadius(glassEnabled ? LiquidGlassSheetMetrics.topCornerRadius : nil)
                .background(LiquidGlassInsetGroupedCardRounder(enabled: glassEnabled))
        } else if #available(iOS 16.4, *) {
            // Keep one stable structural view identity across `glassEnabled`
            // flips so toggling Liquid Glass in Settings never tears down the
            // NavigationStack / List or resets scroll position to the top.
            erased
                .presentationBackground {
                    if glassEnabled {
                        sheetGlassBackdrop
                    } else {
                        Color(UIColor.systemGroupedBackground)
                    }
                }
                .presentationCornerRadius(glassEnabled ? LiquidGlassSheetMetrics.topCornerRadius : nil)
                .background(LegacySheetGlassBackdropHelper(
                    enabled: glassEnabled,
                    installsBlurView: false,
                    appliesCornerRadius: false,
                    reduceTransparency: reduceTransparency
                ))
                .background(LiquidGlassInsetGroupedCardRounder(enabled: glassEnabled))
        } else {
            erased
                .background(LegacySheetGlassBackdropHelper(
                    enabled: glassEnabled,
                    installsBlurView: true,
                    appliesCornerRadius: true,
                    reduceTransparency: reduceTransparency
                ))
                .background(LiquidGlassInsetGroupedCardRounder(enabled: glassEnabled))
        }
    }

    @ViewBuilder
    private var sheetGlassBackdrop: some View {
        ZStack {
            if reduceTransparency {
                Color(UIColor.systemBackground)
            } else {
                Rectangle().fill(.ultraThinMaterial)
                if let themeTint = NagramGlobalThemeBridge.glassTintUIColor(), tintStrength > 0.001 {
                    Color(themeTint).opacity(tintStrength)
                }
                if tintStrength > 0.001 {
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity((colorScheme == .dark ? 0.08 : 0.32) * tintStrength), location: 0.0),
                            .init(color: .white.opacity((colorScheme == .dark ? 0.01 : 0.08) * tintStrength), location: 0.45),
                            .init(color: .white.opacity((colorScheme == .dark ? 0.04 : 0.16) * tintStrength), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
        }
    }
}

/// iOS 16 fallback for translucent glass sheets: clears opaque `UINavigationController`
/// / child `UIHostingController` backgrounds so frosted glass shines through, and
/// installs a `UIVisualEffectView` + `preferredCornerRadius` on iOS 16.0–16.3 where
/// `.presentationBackground` / `.presentationCornerRadius` are unavailable.
private struct LegacySheetGlassBackdropHelper: UIViewRepresentable {
    var enabled: Bool = true
    var installsBlurView: Bool
    var appliesCornerRadius: Bool = false
    var reduceTransparency = false

    final class BackdropProbe: UIView {
        private struct SavedBackground {
            weak var view: UIView?
            let color: UIColor?
        }

        private weak var backdropRoot: UIView?
        private var backdrop: UIVisualEffectView?
        private weak var styledSheetController: UISheetPresentationController?
        private var savedPreferredCornerRadius: CGFloat?
        private var savedBackgrounds: [ObjectIdentifier: SavedBackground] = [:]
        private var refreshPending = false
        private var dismantled = false
        var enabled = true
        var installsBlurView = true
        var appliesCornerRadius = false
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
            guard enabled else {
                restoreBackdrop()
                return
            }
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
            if appliesCornerRadius, let sheet = controller.sheetPresentationController {
                if styledSheetController !== sheet {
                    restoreCornerRadius()
                    styledSheetController = sheet
                    savedPreferredCornerRadius = sheet.preferredCornerRadius
                }
                sheet.preferredCornerRadius = LiquidGlassSheetMetrics.topCornerRadius
            } else {
                restoreCornerRadius()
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
                backing.backgroundColor = .systemBackground
            } else {
                backing.backgroundColor = .clear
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

        private func restoreCornerRadius() {
            if let sheet = styledSheetController {
                sheet.preferredCornerRadius = savedPreferredCornerRadius
            }
            styledSheetController = nil
            savedPreferredCornerRadius = nil
        }

        private func restoreBackdrop() {
            restoreCornerRadius()
            backdrop?.removeFromSuperview()
            backdrop = nil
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
        view.enabled = enabled
        view.installsBlurView = installsBlurView
        view.appliesCornerRadius = appliesCornerRadius
        view.reduceTransparency = reduceTransparency
        view.isHidden = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: BackdropProbe, context: Context) {
        view.enabled = enabled
        view.installsBlurView = installsBlurView
        view.appliesCornerRadius = appliesCornerRadius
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
    var softTopChrome = false
    var chatTitleFinish = false
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage(LiquidGlassLegacySettings.transparencyModeKey) private var transparencyMode: String = "system"
    @AppStorage(LiquidGlassLegacySettings.transparencyPercentKey) private var transparencyPercent: Int = 100

    private var tintStrength: Double {
        LiquidGlassLegacySettings.tintStrength(mode: transparencyMode, percent: transparencyPercent)
    }

    private var usesClearGlass: Bool {
        LiquidGlassLegacySettings.usesClearGlass(mode: transparencyMode, percent: transparencyPercent)
    }

    func body(content: Content) -> some View {
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            let baseGlass: Glass = {
                var g: Glass = usesClearGlass ? .clear : .regular
                if let themeTint = NagramGlobalThemeBridge.glassTintUIColor(), tintStrength > 0.001 {
                    g = g.tint(Color(themeTint).opacity(tintStrength))
                }
                return interactiveOnModernOS ? g.interactive() : g
            }()
            if interactiveOnModernOS {
                erased
                    .glassEffect(baseGlass, in: shape)
                    .contentShape(shape)
            } else {
                erased
                    .glassEffect(baseGlass, in: shape)
            }
        } else if glassEnabled {
            let surface = erased
                .clipShape(shape)
                .modifier(LiquidGlassSurface(
                    shape: shape,
                    style: style,
                    shadowCornerRadius: shadowCornerRadius,
                    softTopChrome: softTopChrome,
                    chatTitleFinish: chatTitleFinish
                ))
                .contentShape(shape)
            if interactiveOnModernOS {
                surface.modifier(NagramGlassTouchEffectModifier(shape: shape))
            } else {
                surface
            }
        } else {
            erased
                .background(fallbackMaterial, in: shape)
                .contentShape(shape)
        }
    }
}

// MARK: - Nagram Interactive Glass Touch Physics (TouchEffect.swift port)

/// Exact spring & stretch geometry computed by Nagram's `TouchEffect.swift`:
/// - `liftOn`:  mass 1.36, stiffness 568.0, damping 39.7
/// - `liftOff`: mass 2.00, stiffness 460.0, damping 21.8
/// - Area-preserving directional drag stretch (`m11 = s*(1+t*diff)`, `m22 = s/(1+t*diff)`,
///   `maxOffset = 24pt`, hyperbolic resistance `k = 1 - 1 / ((len/H)/(5*AR) + 1)`).
/// - Clipped `300×300pt` 8-stop cubic-bezier radial white `CAGradientLayer` catchlight
///   (`opacity 0 → 0.10` over `0.12s easeOut`, `0.10 → 0` over `0.22s easeInEaseOut`).
struct NagramTouchTransform: Equatable {
    var scaleX: CGFloat = 1.0
    var scaleY: CGFloat = 1.0
    var offsetX: CGFloat = 0.0
    var offsetY: CGFloat = 0.0
    var isTracking: Bool = false

    static let identity = NagramTouchTransform()

    static func compute(
        isTracking: Bool,
        stretchVector: CGPoint,
        boundsSize: CGSize,
        pressedScale: CGFloat?,
        pressedSizeIncrease: CGFloat = 14.0
    ) -> NagramTouchTransform {
        guard isTracking else { return .identity }
        let viewWidth = max(1.0, boundsSize.width)
        let viewHeight = max(1.0, boundsSize.height)
        let aspectRatio = viewWidth / viewHeight

        let baseScale: CGFloat
        if let pressedScale {
            baseScale = pressedScale
        } else if viewWidth < viewHeight {
            baseScale = min(1.18, 1.0 + pressedSizeIncrease / viewHeight)
        } else {
            baseScale = min(1.18, 1.0 + pressedSizeIncrease / viewWidth)
        }

        let adjustedX = stretchVector.x / aspectRatio
        let length = hypot(adjustedX, stretchVector.y)
        guard length > 0.5 else {
            return NagramTouchTransform(scaleX: baseScale, scaleY: baseScale, offsetX: 0, offsetY: 0, isTracking: true)
        }

        let normal = CGPoint(x: adjustedX / length, y: stretchVector.y / length)
        let k: CGFloat = 1.0 - 1.0 / ((length / viewHeight) / (5.0 * aspectRatio) + 1.0)
        let additionalMaxScale = (viewHeight + 16.0 / aspectRatio) / viewHeight - 1.0
        let t = additionalMaxScale * k * aspectRatio
        let maxOffset: CGFloat = min(24.0, max(6.0, min(viewWidth, viewHeight) * 0.25))

        if abs(normal.x) > abs(normal.y) {
            let diff = abs(normal.x) - abs(normal.y)
            return NagramTouchTransform(
                scaleX: baseScale * (1.0 + t * diff),
                scaleY: baseScale / (1.0 + t * diff),
                offsetX: normal.x * maxOffset * k,
                offsetY: normal.y * maxOffset * k,
                isTracking: true
            )
        } else {
            let diff = abs(normal.y) - abs(normal.x)
            return NagramTouchTransform(
                scaleX: baseScale / (1.0 + t * diff),
                scaleY: baseScale * (1.0 + t * diff),
                offsetX: normal.x * maxOffset * k,
                offsetY: normal.y * maxOffset * k,
                isTracking: true
            )
        }
    }
}

/// Non-interfering `UIGestureRecognizer` ported from Nagram's `GlassHighlightGestureRecognizer`.
/// Never prevents or cancels `Button` taps, `Menu` triggers, `DraggableFAB` drags, or `UIScrollView` panning.
private final class NagramGlassHighlightGestureRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    weak var probeView: UIView?
    var onTouchBegan: ((CGPoint, CGSize) -> Void)?
    var onTouchMoved: ((CGPoint, CGPoint, CGSize) -> Void)?
    var onTouchEnded: (() -> Void)?

    private var initialLocation: CGPoint?
    private var isTrackingTouch = false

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
    ) -> Bool {
        true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let probe = probeView, !probe.isHidden, probe.window != nil, probe.alpha > 0.01 else {
            return false
        }
        // Skip while an enclosing scroll view is actively dragging or decelerating.
        var ancestor = probe.superview
        while let v = ancestor {
            if let sv = v as? UIScrollView, sv.isDragging || sv.isDecelerating {
                return false
            }
            ancestor = v.superview
        }
        return probe.bounds.contains(touch.location(in: probe))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let probe = probeView, let touch = touches.first else { return }
        let pt = touch.location(in: probe)
        guard probe.bounds.contains(pt) else { return }
        initialLocation = pt
        isTrackingTouch = true
        onTouchBegan?(pt, probe.bounds.size)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard isTrackingTouch, let probe = probeView, let touch = touches.first, let start = initialLocation else { return }
        let pt = touch.location(in: probe)
        let stretch = CGPoint(x: pt.x - start.x, y: pt.y - start.y)
        onTouchMoved?(pt, stretch, probe.bounds.size)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        finishTracking()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        finishTracking()
    }

    override func reset() {
        super.reset()
        finishTracking()
    }

    private func finishTracking() {
        guard isTrackingTouch else { return }
        isTrackingTouch = false
        initialLocation = nil
        onTouchEnded?()
    }
}

private struct NagramGlassTouchBridge: UIViewRepresentable {
    let enabled: Bool
    let pressedScale: CGFloat?
    let onTransformChange: (NagramTouchTransform) -> Void

    @MainActor
    final class Coordinator {
        var enabled: Bool
        var pressedScale: CGFloat?
        var onTransformChange: (NagramTouchTransform) -> Void
        weak var probeView: RadialHighlightProbeView?
        weak var attachedHost: UIView?
        var recognizer: NagramGlassHighlightGestureRecognizer?

        init(enabled: Bool, pressedScale: CGFloat?, onTransformChange: @escaping (NagramTouchTransform) -> Void) {
            self.enabled = enabled
            self.pressedScale = pressedScale
            self.onTransformChange = onTransformChange
        }

        private func findHostView(from probe: UIView) -> UIView? {
            var r: UIResponder? = probe.next
            while let current = r {
                if let vc = current as? UIViewController, let v = vc.view {
                    return v
                }
                r = current.next
            }
            return probe.window
        }

        func attach(to probe: RadialHighlightProbeView) {
            probeView = probe
            guard enabled else {
                detach()
                return
            }
            guard let host = findHostView(from: probe) else { return }
            if attachedHost === host, recognizer != nil { return }
            detach()

            let gr = NagramGlassHighlightGestureRecognizer(target: nil, action: nil)
            gr.probeView = probe
            gr.onTouchBegan = { [weak self, weak probe] pt, size in
                guard let self, self.enabled, let probe else { return }
                probe.setHighlight(location: pt, visible: true, animated: true)
                let next = NagramTouchTransform.compute(
                    isTracking: true,
                    stretchVector: .zero,
                    boundsSize: size,
                    pressedScale: self.pressedScale
                )
                self.onTransformChange(next)
            }
            gr.onTouchMoved = { [weak self, weak probe] pt, stretch, size in
                guard let self, self.enabled, let probe else { return }
                probe.setHighlight(location: pt, visible: true, animated: false)
                let next = NagramTouchTransform.compute(
                    isTracking: true,
                    stretchVector: stretch,
                    boundsSize: size,
                    pressedScale: self.pressedScale
                )
                self.onTransformChange(next)
            }
            gr.onTouchEnded = { [weak self, weak probe] in
                guard let self else { return }
                probe?.setHighlight(location: nil, visible: false, animated: true)
                self.onTransformChange(.identity)
            }
            host.addGestureRecognizer(gr)
            attachedHost = host
            recognizer = gr
        }

        func detach() {
            if let gr = recognizer, let host = attachedHost {
                host.removeGestureRecognizer(gr)
            }
            recognizer = nil
            attachedHost = nil
            probeView?.setHighlight(location: nil, visible: false, animated: false)
        }
    }

    final class RadialHighlightProbeView: UIView {
        var onAttach: ((RadialHighlightProbeView) -> Void)?
        var onDetach: (() -> Void)?

        /// Exact Nagram `TouchEffect.swift` 8-stop cubic-bezier radial white catchlight.
        private let radialLayer: CAGradientLayer = {
            let layer = CAGradientLayer()
            layer.type = .radial
            let baseGradientAlpha: CGFloat = 0.5
            let numSteps = 8
            let firstStep = 1
            let firstLocation: CGFloat = 0.5
            let colors: [CGColor] = (0 ..< numSteps).map { i in
                if i < firstStep {
                    return UIColor(white: 1.0, alpha: 1.0).cgColor
                } else {
                    let step = CGFloat(i - firstStep) / CGFloat(numSteps - firstStep - 1)
                    // Cubic ease-in-out bezier(0.42, 0.0, 0.58, 1.0) matching Nagram TouchEffect
                    let t = step
                    let eased = t * t * (3.0 - 2.0 * t)
                    let value = 1.0 - eased
                    return UIColor(white: 1.0, alpha: baseGradientAlpha * value).cgColor
                }
            }
            let locations: [NSNumber] = (0 ..< numSteps).map { i in
                if i < firstStep { return 0.0 }
                let step = CGFloat(i - firstStep) / CGFloat(numSteps - firstStep - 1)
                return NSNumber(value: Double(firstLocation + (1.0 - firstLocation) * step))
            }
            layer.colors = colors
            layer.locations = locations
            layer.startPoint = CGPoint(x: 0.5, y: 0.5)
            layer.endPoint = CGPoint(x: 1.0, y: 1.0)
            layer.opacity = 0.0
            layer.bounds = CGRect(x: 0, y: 0, width: 300.0, height: 300.0)
            layer.actions = [
                "position": NSNull(),
                "bounds": NSNull(),
                "opacity": NSNull()
            ]
            return layer
        }()

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = false
            clipsToBounds = true
            layer.addSublayer(radialLayer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { onAttach?(self) } else { onDetach?() }
        }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            if window != nil && superview != nil { onAttach?(self) }
        }

        func setHighlight(location: CGPoint?, visible: Bool, animated: Bool) {
            if let location {
                radialLayer.position = location
            }
            let targetOpacity: Float = visible ? 0.14 : 0.0
            if animated {
                let anim = CABasicAnimation(keyPath: "opacity")
                anim.fromValue = radialLayer.presentation()?.opacity ?? radialLayer.opacity
                radialLayer.opacity = targetOpacity
                anim.toValue = targetOpacity
                anim.duration = visible ? 0.12 : 0.22
                anim.timingFunction = CAMediaTimingFunction(name: visible ? .easeOut : .easeInEaseOut)
                radialLayer.add(anim, forKey: "nagramRadialOpacity")
            } else {
                radialLayer.removeAnimation(forKey: "nagramRadialOpacity")
                radialLayer.opacity = targetOpacity
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(enabled: enabled, pressedScale: pressedScale, onTransformChange: onTransformChange)
    }

    func makeUIView(context: Context) -> RadialHighlightProbeView {
        let view = RadialHighlightProbeView()
        view.onAttach = { [weak coord = context.coordinator] v in coord?.attach(to: v) }
        view.onDetach = { [weak coord = context.coordinator] in coord?.detach() }
        return view
    }

    func updateUIView(_ uiView: RadialHighlightProbeView, context: Context) {
        context.coordinator.enabled = enabled
        context.coordinator.pressedScale = pressedScale
        context.coordinator.onTransformChange = onTransformChange
        if uiView.window != nil {
            context.coordinator.attach(to: uiView)
        }
    }

    static func dismantleUIView(_ uiView: RadialHighlightProbeView, coordinator: Coordinator) {
        coordinator.detach()
    }
}

/// Attaches Nagram's `TouchEffect` (spring lift + area-preserving drag stretch + clipped
/// 300×300pt radial catchlight) to any SwiftUI glass control without disturbing taps or scrolls.
struct NagramGlassTouchEffectModifier<S: Shape>: ViewModifier {
    let shape: S
    var pressedScale: CGFloat? = nil
    @AppStorage(LiquidGlassLegacySettings.controlHighlightKey) private var controlHighlightEnabled: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fx: NagramTouchTransform = .identity

    private var isActive: Bool {
        controlHighlightEnabled && !reduceMotion
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if isActive {
                    NagramGlassTouchBridge(
                        enabled: isActive,
                        pressedScale: pressedScale
                    ) { next in
                        let anim: Animation = next.isTracking
                            ? .interpolatingSpring(mass: 1.36, stiffness: 568.0, damping: 39.7, initialVelocity: 0.0)
                            : .interpolatingSpring(mass: 2.0, stiffness: 460.0, damping: 21.8, initialVelocity: 0.0)
                        withAnimation(anim) {
                            fx = next
                        }
                    }
                    .clipShape(shape)
                    .allowsHitTesting(false)
                }
            }
            .scaleEffect(x: isActive ? fx.scaleX : 1.0, y: isActive ? fx.scaleY : 1.0)
            .offset(x: isActive ? fx.offsetX : 0.0, y: isActive ? fx.offsetY : 0.0)
    }
}

// MARK: - Nagram Navigation Motion & 120Hz Morph Boost

/// Exact spring timing constants ported from Nagram's `NavigationBarGlassAnimation.swift`.
enum NagramNavigationMotion {
    static let frameMorphDuration: Double = 0.416
    static let frameMorphBounce: Double = 0.25
    static let materializeDuration: Double = 0.416
    static let materializeBlurRadius: CGFloat = 10.0
    static let scalePulseMaxScale: CGFloat = 1.2
    static let scalePulseHeightDelay: Double = 0.113
    static let scalePulseWidthDelay: Double = 0.142

    static var frameMorphSpring: Animation {
        if #available(iOS 17.0, *) {
            return .spring(duration: frameMorphDuration, bounce: frameMorphBounce)
        }
        return .spring(response: frameMorphDuration, dampingFraction: 1.0 - frameMorphBounce)
    }

    static var pressReleaseSpring: Animation {
        .spring(response: 0.4, dampingFraction: 0.375)
    }

    static var tintCrossfadeSpring: Animation {
        .spring(response: 0.3, dampingFraction: 1.0)
    }
}

/// Anisotropic `ScalePulse` ported from Nagram's `NavigationBarGlassAnimation.swift`:
/// pulses to `maxScale` (`0.292s`, bounce `0.5`), then releases height (`0.113s` delay)
/// slightly before width (`0.142s` delay) for a tactile liquid jelly settle.
struct NagramScalePulseModifier<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    var maxScale: CGFloat = 1.14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scaleX: CGFloat = 1.0
    @State private var scaleY: CGFloat = 1.0
    @State private var pulseToken: Int = 0

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: scaleX, y: scaleY)
            .onChange(of: trigger) { _ in
                guard !reduceMotion else { return }
                pulseToken &+= 1
                let token = pulseToken
                withAnimation(.spring(response: 0.292, dampingFraction: 0.50)) {
                    scaleX = maxScale
                    scaleY = maxScale
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + NagramNavigationMotion.scalePulseHeightDelay) {
                    guard pulseToken == token else { return }
                    withAnimation(.spring(response: 0.416, dampingFraction: 0.584)) {
                        scaleY = 1.0
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + NagramNavigationMotion.scalePulseWidthDelay) {
                    guard pulseToken == token else { return }
                    withAnimation(.spring(response: 0.416, dampingFraction: 0.50)) {
                        scaleX = 1.0
                    }
                }
            }
    }
}

/// Pins ProMotion displays to 120Hz during interactive morph/popover flights with a
/// hard `1.0s` auto-release safety deadline (ported from Nagram's `LiquidMorphTransition.swift`).
@MainActor
final class NagramFrameRateBoost {
    final class Claim {
        private var ended = false
        fileprivate init() {}
        @MainActor func end() {
            guard !ended else { return }
            ended = true
            NagramFrameRateBoost.shared.release()
        }
    }

    private final class TickTarget: NSObject {
        @objc func tick() {}
    }

    static let shared = NagramFrameRateBoost()
    private static let maxDuration: Double = 1.0

    private var displayLink: CADisplayLink?
    private var activeCount = 0

    private init() {}

    func claim(screen: UIScreen? = nil) -> Claim {
        activeCount += 1
        let targetScreen = screen ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.screen
        if displayLink == nil, let targetScreen, targetScreen.maximumFramesPerSecond >= 120 {
            let link = CADisplayLink(target: TickTarget(), selector: #selector(TickTarget.tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 120, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        let claim = Claim()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.maxDuration) {
            claim.end()
        }
        return claim
    }

    private func release() {
        activeCount = max(0, activeCount - 1)
        if activeCount == 0, let link = displayLink {
            displayLink = nil
            link.invalidate()
        }
    }
}

// MARK: - Nagram Settings Sheet Layout & Glass Cards
// [MOD ios16-nagram-sheet] Nagram-iOS 风格设置/用量面板可调参数索引（基于 iOS 16 真机实验）：
//   - 图标徽章配色/尺寸/圆角: `NagramSettingsIconPalette` / `NagramSettingsIconBadge` (30×30pt, r=8pt)
//   - 行高/左右内边距/图标文字间距: `NagramSettingsRowLabel` (minHeight=52pt, paddingH=16pt, spacing=14pt)
//   - 卡片内部分割线缩进: `NagramSettingsDivider` (leading=60pt 对齐标题, trailing=16pt)
//   - 分组卡片圆角/半透明底色/微光描边: `NagramGlassSection` (玻璃 r=26pt / 传统 r=12pt)
//   - 列表左右边距/组间距/顶部雾幕: `NagramSheetScrollView` (paddingH=16pt, spacing=22pt, NagramTopChromeFade)

/// [MOD ios16-nagram-sheet] Nagram-iOS 设置项图标徽章色板，对应 `PresentationResourcesSettings.swift`。
enum NagramSettingsIconPalette {
    case blue
    case lightBlue
    case violet
    case purple
    case pink
    case teal
    case green
    case orange
    case red
    case gray
    case custom(Color)

    var gradientColors: [Color] {
        switch self {
        case .blue:
            return [Color(red: 0.25, green: 0.64, blue: 1.0), Color(red: 0.04, green: 0.52, blue: 1.0)]
        case .lightBlue:
            return [Color(red: 0.36, green: 0.79, blue: 0.98), Color(red: 0.20, green: 0.68, blue: 0.90)]
        case .violet:
            return [Color(red: 0.49, green: 0.48, blue: 0.98), Color(red: 0.37, green: 0.36, blue: 0.90)]
        case .purple:
            return [Color(red: 0.78, green: 0.45, blue: 0.95), Color(red: 0.69, green: 0.32, blue: 0.87)]
        case .pink:
            return [Color(red: 1.0, green: 0.39, blue: 0.51), Color(red: 1.0, green: 0.22, blue: 0.37)]
        case .teal:
            return [Color(red: 0.19, green: 0.84, blue: 0.79), Color(red: 0.0, green: 0.78, blue: 0.75)]
        case .green:
            return [Color(red: 0.32, green: 0.85, blue: 0.46), Color(red: 0.20, green: 0.78, blue: 0.35)]
        case .orange:
            return [Color(red: 1.0, green: 0.70, blue: 0.25), Color(red: 1.0, green: 0.62, blue: 0.04)]
        case .red:
            return [Color(red: 1.0, green: 0.41, blue: 0.38), Color(red: 1.0, green: 0.27, blue: 0.23)]
        case .gray:
            return [Color(red: 0.68, green: 0.68, blue: 0.70), Color(red: 0.56, green: 0.56, blue: 0.58)]
        case .custom(let color):
            return [color.opacity(0.86), color]
        }
    }
}

/// Nagram-iOS `30×30pt` rounded-square (`8pt` continuous) gradient icon badge.
struct NagramSettingsIconBadge: View {
    private let systemName: String?
    private let customImage: Image?
    private let palette: NagramSettingsIconPalette

    init(systemName: String, palette: NagramSettingsIconPalette) {
        self.systemName = systemName
        self.customImage = nil
        self.palette = palette
    }

    init(customImage: Image, palette: NagramSettingsIconPalette) {
        self.systemName = nil
        self.customImage = customImage
        self.palette = palette
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        ZStack {
            shape
                .fill(
                    LinearGradient(
                        colors: palette.gradientColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            shape
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), Color.white.opacity(0.0)],
                        startPoint: .topLeading,
                        endPoint: .center
                    )
                )
            if let customImage {
                customImage
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.white)
            } else if let systemName {
                Image(systemName: systemName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 30, height: 30)
        .overlay(
            shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
        )
    }
}

/// Full-width press highlight matching Nagram-iOS `itemHighlightedBackgroundColor`.
struct NagramSettingsRowButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                configuration.isPressed
                    ? (colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06))
                    : Color.clear
            )
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Dual-inset hairline separator matching Nagram-iOS `.glass` `ItemListDisclosureItem`
/// (`leading = 60pt` aligned to row label after `16 + 30 + 14`, `trailing = 16pt`).
struct NagramSettingsDivider: View {
    var leadingInset: CGFloat = 60
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(Color(UIColor.separator).opacity(0.55))
            .frame(height: 1.0 / max(1, displayScale))
            .padding(.leading, leadingInset)
            .padding(.trailing, 16)
    }
}

/// Nagram-iOS Settings row layout (`52pt` min height, `30×30` icon badge,
/// `14pt` icon-label gap, optional trailing value text and disclosure chevron).
struct NagramSettingsRowLabel: View {
    private let localizedTitle: LocalizedStringKey?
    private let verbatimTitle: String?
    private let systemIcon: String?
    private let customIcon: Image?
    private let palette: NagramSettingsIconPalette
    private let detail: String?
    private let showsChevron: Bool

    init(
        _ title: LocalizedStringKey,
        systemIcon: String,
        palette: NagramSettingsIconPalette,
        detail: String? = nil,
        showsChevron: Bool = true
    ) {
        self.localizedTitle = title
        self.verbatimTitle = nil
        self.systemIcon = systemIcon
        self.customIcon = nil
        self.palette = palette
        self.detail = detail
        self.showsChevron = showsChevron
    }

    init(
        verbatim title: String,
        systemIcon: String,
        palette: NagramSettingsIconPalette,
        detail: String? = nil,
        showsChevron: Bool = true
    ) {
        self.localizedTitle = nil
        self.verbatimTitle = title
        self.systemIcon = systemIcon
        self.customIcon = nil
        self.palette = palette
        self.detail = detail
        self.showsChevron = showsChevron
    }

    init(
        _ title: LocalizedStringKey,
        customIcon: Image,
        palette: NagramSettingsIconPalette,
        detail: String? = nil,
        showsChevron: Bool = true
    ) {
        self.localizedTitle = title
        self.verbatimTitle = nil
        self.systemIcon = nil
        self.customIcon = customIcon
        self.palette = palette
        self.detail = detail
        self.showsChevron = showsChevron
    }

    var body: some View {
        HStack(spacing: 14) {
            if let customIcon {
                NagramSettingsIconBadge(customImage: customIcon, palette: palette)
            } else if let systemIcon {
                NagramSettingsIconBadge(systemName: systemIcon, palette: palette)
            }
            Group {
                if let localizedTitle {
                    Text(localizedTitle)
                } else if let verbatimTitle {
                    Text(verbatim: verbatimTitle)
                }
            }
            .font(.body)
            .foregroundStyle(Color(UIColor.label))
            .multilineTextAlignment(.leading)

            Spacer(minLength: 8)

            if let detail {
                Text(detail)
                    .font(.body)
                    .foregroundStyle(Color(UIColor.secondaryLabel))
                    .monospacedDigit()
            }

            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(UIColor.tertiaryLabel))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

/// [MOD ios16-nagram-sheet] Nagram-iOS 分组卡片容器（玻璃模式 r=26pt，对齐
/// `PresentationResourcesItemList.cornersImage(glass: true)`；关闭玻璃退回 r=12pt）。
/// 调卡片透明度/描边亮度可直接修改下方 `cardFill` 与 `cardRimColor`。
struct NagramGlassSection<Content: View>: View {
    let header: LocalizedStringKey?
    let footer: LocalizedStringKey?
    let content: Content

    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage("chatThemeId") private var chatThemeIdObserver: String = ""
    @AppStorage("nagramDarkSurfaceStyle") private var darkSurfaceStyleObserver: String = "system"
    @AppStorage("nagramAccentColorHex") private var accentHexObserver: String = ""
    @AppStorage("nagramAccentOpacityPercent") private var accentOpacityObserver: Int = 100
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(
        header: LocalizedStringKey? = nil,
        footer: LocalizedStringKey? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.header = header
        self.footer = footer
        self.content = content()
    }

    private var usesGlassGeometry: Bool {
        if #available(iOS 26.0, *) { return true }
        return glassEnabled
    }

    private var usesTranslucentLegacyCard: Bool {
        if #available(iOS 26.0, *) { return false }
        return glassEnabled && !reduceTransparency
    }

    private var cardRadius: CGFloat {
        usesGlassGeometry ? 26 : 12
    }

    private var cardFill: Color {
        _ = chatThemeIdObserver
        _ = darkSurfaceStyleObserver
        _ = accentHexObserver
        _ = accentOpacityObserver
        if usesTranslucentLegacyCard {
            if NagramGlobalThemeBridge.isCustomSurfaceActive() {
                return Color(NagramGlobalThemeBridge.sidebarCardUIColor())
                    .opacity(colorScheme == .dark ? 0.78 : 0.82)
            }
            return colorScheme == .dark
                ? Color(UIColor(red: 28 / 255.0, green: 28 / 255.0, blue: 30 / 255.0, alpha: 0.74))
                : Color.white.opacity(0.76)
        }
        if NagramGlobalThemeBridge.isCustomSurfaceActive() {
            return Color(NagramGlobalThemeBridge.sidebarCardUIColor())
        }
        return Color(UIColor.secondarySystemGroupedBackground)
    }

    private var cardRimColor: Color {
        if usesTranslucentLegacyCard {
            return colorScheme == .dark
                ? Color.white.opacity(0.11)
                : Color.white.opacity(0.68)
        }
        return Color.clear
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if let header {
                Text(header)
                    .font(.footnote)
                    .textCase(.uppercase)
                    .foregroundStyle(Color(UIColor.secondaryLabel))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 7)
            }

            VStack(spacing: 0) {
                content
            }
            .background(cardFill, in: shape)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(cardRimColor, lineWidth: 0.5)
            )

            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(Color(UIColor.secondaryLabel))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.top, 7)
            }
        }
    }
}

/// [MOD ios16-nagram-sheet] Nagram-iOS 面板滚动容器（左右边距 16pt、组间距 22pt）；
/// iOS 16–25 玻璃模式下隐藏原生导航栏硬分割线，并在顶栏叠加 `NagramTopChromeFade` 柔化雾幕。
struct NagramSheetScrollView<Content: View>: View {
    let content: Content

    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true
    @AppStorage("chatThemeId") private var chatThemeIdObserver: String = ""
    @AppStorage("nagramDarkSurfaceStyle") private var darkSurfaceStyleObserver: String = "system"
    @AppStorage("nagramAccentColorHex") private var accentHexObserver: String = ""
    @AppStorage("nagramAccentOpacityPercent") private var accentOpacityObserver: Int = 100
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    private var usesLegacyGlassChrome: Bool {
        if #available(iOS 26.0, *) { return false }
        return glassEnabled
    }

    private var canvasBackground: Color {
        _ = chatThemeIdObserver
        _ = darkSurfaceStyleObserver
        _ = accentHexObserver
        _ = accentOpacityObserver
        if usesLegacyGlassChrome && !reduceTransparency {
            return .clear
        }
        if NagramGlobalThemeBridge.isCustomSurfaceActive() {
            return Color(NagramGlobalThemeBridge.sidebarBackgroundUIColor())
        }
        return Color(UIColor.systemGroupedBackground)
    }

    private var topFadeColor: Color {
        colorScheme == .dark
            ? Color(UIColor(red: 18 / 255.0, green: 18 / 255.0, blue: 20 / 255.0, alpha: 1))
            : Color(UIColor(red: 245 / 255.0, green: 245 / 255.0, blue: 248 / 255.0, alpha: 1))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(canvasBackground.ignoresSafeArea())
        .toolbarBackground(usesLegacyGlassChrome ? .hidden : .automatic, for: .navigationBar)
        .overlay(alignment: .top) {
            if usesLegacyGlassChrome {
                GeometryReader { geo in
                    let topInset = geo.safeAreaInsets.top
                    if topInset > 1 {
                        let height = topInset + 18
                        NagramTopChromeFade(
                            height: height,
                            feather: 42,
                            background: topFadeColor,
                            reduceTransparency: reduceTransparency
                        )
                        .frame(width: geo.size.width, height: height)
                        .offset(y: -topInset)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}
