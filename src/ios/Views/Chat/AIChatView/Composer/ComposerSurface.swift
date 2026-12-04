//
//  ComposerSurface.swift
//  Minis - chat page (AIChatView)
//
//  Surfaces of the composer and the floating buttons: FloatingCircleButtonSurface
//  (scroll / download buttons, also used by BrowserSheetView), ComposerSurface
//  (the composer's rounded container) and ComposerContextGlow (context-usage
//  glow). The "Swipe-to-Send Hint" note at the end documents SwipeToSendHint,
//  which lives in ChatInputBar.swift.
//
//  Map of the AIChatView files: AIChatView/AIChatView.swift.
//

import AVFoundation
import AVKit
import Combine
import GameController
import PhotosUI
import QuickLook
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - Composer Surface

/// Circular surface for the small floating buttons over the message list
/// (scroll up / down, browser downloads).
///
/// iOS 26+: interactive Liquid Glass circle, matching the glass nav-bar
/// buttons. No hand-rolled stroke or shadow — the material draws its own edge
/// and lift, and stacking the old ones reads as a dark halo (FAB finding).
/// `contentShape(Circle())` is required: `.glassEffect` draws a material but
/// contributes no hit-testable shape, so without it only the glyph's pixels
/// would take taps (see [T-fab-glass-contextmenu-regression]).
///
/// Below iOS 26 the original disc is kept byte-for-byte. The light-mode
/// defaults are the [T-ios-scrollbtn-invisible-lightmode] values: a
/// half-transparent white disc was invisible over plain reply text, so the
/// fill is near-opaque with a readable border and shadow. Callers with their
/// own historical values pass them in.
struct FloatingCircleButtonSurface: ViewModifier {
    var legacyLightOpacity: Double = 0.92
    var legacyStrokeOpacity: Double = 0.35
    var legacyShadowOpacity: Double = 0.18
    var legacyShadowRadius: CGFloat = 5

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject private var wallpaperStore = ChatWallpaperStore.shared
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @AppStorage(LiquidGlassLegacySettings.transparencyModeKey) private var transparencyMode: String = "system"
    @AppStorage(LiquidGlassLegacySettings.transparencyPercentKey) private var transparencyPercent: Int = 100

    /// Glyph style for icons on this surface. Inside a default-styled Button
    /// both resolve against the button tint (accent): `.secondary` is a faded
    /// accent that washes out against the glass material, `.primary` is the
    /// full-strength accent, which stays readable (verified on device).
    /// Sub-26 keeps the original `.secondary` over its opaque disc when
    /// Liquid Glass is disabled.
    static var glyphStyle: HierarchicalShapeStyle {
        if #available(iOS 26.0, *) { return .primary }
        if LiquidGlassLegacySettings.isEnabledNow { return .primary }
        return .secondary
    }

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            let usesClear = LiquidGlassLegacySettings.usesClearGlass(mode: transparencyMode, percent: transparencyPercent)
            let strength = LiquidGlassLegacySettings.tintStrength(mode: transparencyMode, percent: transparencyPercent)
            let glass: Glass = {
                var g: Glass = usesClear ? .clear : .regular
                if let themeTint = ChatColors.glassTintUIColor, strength > 0.001 {
                    g = g.tint(Color(themeTint).opacity(strength))
                }
                return g.interactive()
            }()
            content
                .glassEffect(glass, in: .circle)
                .contentShape(Circle())
        } else if liquidGlassEnabled {
            content
                .modifier(LiquidGlassSurface(shape: Circle(), style: .floatingButton))
                .contentShape(Circle())
                .modifier(NagramGlassTouchEffectModifier(shape: Circle(), pressedScale: 1.12))
        } else if wallpaperStore.hasActiveWallpaper {
            // [MOD wallpaper-classic-surface] 非玻璃 + 壁纸模式：滚屏按钮与输入框、顶栏一致使用 `.regularMaterial` 跟随壁纸
            content
                .background {
                    if reduceTransparency {
                        Circle().fill(ChatColors.inputBg)
                    } else {
                        Circle().fill(.regularMaterial)
                    }
                }
                .clipShape(Circle())
                .overlay(Circle().stroke(ChatWallpaperClassicStyle.hairlineBorder(for: colorScheme), lineWidth: 0.5))
                .shadow(color: ChatWallpaperClassicStyle.shadowColor(for: colorScheme), radius: legacyShadowRadius, y: 2)
        } else {
            // [MOD wallpaper-classic-surface] 非玻璃无壁纸时跟随聊天主题底色与边框（默认主题保持原系统底色）
            content
                .background {
                    (ChatColors.isCustomSurfaceActive ? ChatColors.inputBg : Color(.systemBackground))
                        .opacity(colorScheme == .dark ? 0.90 : legacyLightOpacity)
                        .clipShape(Circle())
                }
                .overlay(
                    Circle().stroke(
                        ChatColors.isCustomSurfaceActive ? ChatColors.inputBorder : Color.gray.opacity(legacyStrokeOpacity),
                        lineWidth: 0.5
                    )
                )
                .shadow(color: .black.opacity(legacyShadowOpacity), radius: legacyShadowRadius, y: 2)
        }
    }
}

/// Background + shadow for the composer's outer rounded container.
///
/// **[T-popup-white-patch 7a0e3d62] — the invariant both branches must keep.**
/// The fill is painted INSIDE a rounded shape, never as a rectangular
/// `.background(color)` + `.clipShape(...)` pair. With that older pairing the
/// host CALayer carried a rectangular backing colour which the system
/// text-selection / edit-menu pop animation snapshotted *before* SwiftUI's mask
/// applied, flashing a square of colour around the rounded corners mid-animation.
/// Filling the shape directly leaves the host layer's `backgroundColor` at
/// `.clear`, so the snapshot is already rounded. `clipShape` is still applied so
/// child views (text view, attachment grid) are clipped to the same rect.
///
/// `glassEffect(in:)` composites the material into the shape it is given, for
/// the same reason: it does not set a rectangular layer background, so it
/// preserves the invariant rather than reintroducing the bug. Verified on device
/// by long-pressing composer text to raise the edit menu — see the task notes.
///
/// The two hand-rolled shadows are dropped on the glass path (Liquid Glass
/// renders its own edge and shadow; stacking the old ones reads as a dark halo —
/// the same finding as the FAB conversion). The sub-26 branch keeps the original
/// fill and BOTH shadows byte-for-byte, including the dark-mode-only top shadow
/// that lifts the bar off the message list.
enum ComposerGeometry {
    /// Horizontal margin from screen edge to the composer card (matches iOS Dock: 12pt).
    static let horizontalInset: CGFloat = 12
    /// Bottom margin from the physical screen edge when docked on a rounded-corner
    /// iPhone (keyboard hidden): 12pt = exact iOS Dock symmetry (L = R = B = 12pt).
    static let dockBottomInset: CGFloat = 12
    /// Standard bottom margin above the keyboard or on flat-edge / iPad layouts.
    static let standardBottomInset: CGFloat = 8
    /// Outer top padding above the composer card.
    static let topOuterInset: CGFloat = 8

    /// Hardware display corner radius of the active iPhone screen (0 on flat-edge / iPad).
    static var deviceDisplayCornerRadius: CGFloat {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return 0 }
        let screen = UIScreen.main
        if screen.responds(to: Selector(("_displayCornerRadius"))),
           let r = screen.value(forKey: "_displayCornerRadius") as? CGFloat,
           r > 0 {
            return r
        }
        let bounds = screen.bounds
        let shortSide = min(bounds.width, bounds.height)
        let longSide = max(bounds.width, bounds.height)
        switch (Int(shortSide.rounded()), Int(longSide.rounded())) {
        case (375, 812): return 41.5   // iPhone X/XS/11 Pro (39) / 12-13 mini (44)
        case (414, 896): return 41.5   // iPhone XR/11/XS Max/11 Pro Max
        case (390, 844): return 47.33  // iPhone 12/13/14/16e
        case (428, 926): return 53.33  // iPhone 12-13 Pro Max/14 Plus
        case (393, 852), (430, 932): return 55.0 // iPhone 14 Pro/15/16
        case (402, 874), (440, 956): return 62.0 // iPhone 16 Pro/Pro Max
        default: return 0
        }
    }

    /// True on rounded-corner Face ID iPhones where Dock-concentric placement applies.
    static var usesDockConcentricGeometry: Bool {
        deviceDisplayCornerRadius >= 30
    }

    /// Current active window's hardware bottom safe area inset (e.g. 34pt portrait /
    /// 21pt landscape on Face ID iPhones; 0 on flat-edge devices).
    static var currentWindowBottomSafeArea: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first
        return keyWindow?.safeAreaInsets.bottom ?? 0
    }

    /// Outer composer corner radius.
    /// On rounded-corner iPhones: concentric with the hardware display corner at
    /// 12pt Dock margins (`R_screen - 12`, capped at 38pt so a 1-line composer
    /// stays well below a semicircle while matching the iOS Dock curve).
    /// On flat-edge iPhones & iPads: keeps the original 25pt (17 + 8).
    static var cornerRadius: CGFloat {
        guard usesDockConcentricGeometry else { return 25 }
        return min(max(deviceDisplayCornerRadius - horizontalInset, 27), 38)
    }

    /// Diameter of the 4 bottom circular buttons (+, /, Mic, Send).
    /// Scales smoothly from 34pt (flat-edge/iPad) to 36–42pt on rounded iPhones
    /// so the concentric edge inset stays balanced (9–17pt, matching iOS Dock).
    static var buttonDiameter: CGFloat {
        guard usesDockConcentricGeometry else { return 34 }
        let ideal = (cornerRadius - 14) * 2
        return min(max((ideal / 2).rounded() * 2, 36), 42)
    }

    /// Uniform horizontal & bottom inset of `inputBottomRow` inside the composer.
    /// Exact concentric invariant: `buttonDiameter / 2 + edgeInset == cornerRadius`.
    static var edgeInset: CGFloat {
        cornerRadius - buttonDiameter / 2
    }

    /// Spacing between adjacent controls in `inputBottomRow`.
    static var bottomRowSpacing: CGFloat {
        usesDockConcentricGeometry ? 10 : 12
    }

    /// Primary icon point size inside the bottom circular buttons (`+`, `/`, `mic`).
    static var buttonIconFontSize: CGFloat {
        buttonDiameter >= 40 ? 19 : 18
    }

    /// Diameter of the 2 top circular buttons in `InlineVoiceInputView`
    /// (expand/collapse at top-left, globe/sparkles at top-right).
    static var voiceTopButtonDiameter: CGFloat {
        guard usesDockConcentricGeometry else { return 30 }
        return max(32, buttonDiameter - 4)
    }

    /// Top inset of the 2 top voice circles. On rounded iPhones, equals
    /// `cornerRadius - voiceTopButtonDiameter / 2` so the top corners are strictly
    /// concentric with the composer outer curve AND share the exact center x-axis
    /// with the bottom `+` and `Send` buttons.
    static var voiceTopButtonTopInset: CGFloat {
        guard usesDockConcentricGeometry else { return 10 }
        return cornerRadius - voiceTopButtonDiameter / 2
    }

    /// Leading / trailing inset of the 2 top voice circles.
    static var voiceTopButtonHorizontalInset: CGFloat {
        guard usesDockConcentricGeometry else { return 12 }
        return cornerRadius - voiceTopButtonDiameter / 2
    }

    /// Horizontal padding for the text editor inside the composer so text stays
    /// cleanly inside the larger Dock top corners.
    static var textFieldHorizontalPadding: CGFloat {
        max(16, edgeInset + 2)
    }
}

struct ComposerSurface: ViewModifier {
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @AppStorage(LiquidGlassLegacySettings.transparencyModeKey) private var transparencyMode: String = "system"
    @AppStorage(LiquidGlassLegacySettings.transparencyPercentKey) private var transparencyPercent: Int = 100
    @ObservedObject private var wallpaperStore = ChatWallpaperStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage("chatThemeId") private var chatThemeIdObserver: String = ""
    @AppStorage("nagramDarkSurfaceStyle") private var darkSurfaceStyleObserver: String = "system"
    @AppStorage("nagramBubbleStyle") private var bubbleStyleObserver: String = "standard"
    @AppStorage("nagramAccentColorHex") private var accentHexObserver: String = ""
    @AppStorage("nagramAccentOpacityPercent") private var accentOpacityObserver: Int = 100

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: ComposerGeometry.cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        let _ = (chatThemeIdObserver, darkSurfaceStyleObserver, bubbleStyleObserver, accentHexObserver, accentOpacityObserver)
        // Nagram philosophy: custom themes coexist with Liquid Glass by injecting a subtle
        // translucent theme tint into the glass surface rather than disabling Liquid Glass.
        if #available(iOS 26.0, *) {
            let usesClear = LiquidGlassLegacySettings.usesClearGlass(mode: transparencyMode, percent: transparencyPercent)
            let strength = LiquidGlassLegacySettings.tintStrength(mode: transparencyMode, percent: transparencyPercent)
            let glass: Glass = {
                var g: Glass = usesClear ? .clear : .regular
                if let themeTint = ChatColors.composerGlassTint, strength > 0.001 {
                    g = g.tint(themeTint.opacity(strength))
                }
                return g
            }()
            content
                .glassEffect(glass, in: shape)
                .clipShape(shape)
        } else if liquidGlassEnabled {
            content
                .clipShape(shape)
                .modifier(LiquidGlassSurface(
                    shape: shape,
                    style: .composer,
                    tint: ChatColors.composerGlassTint,
                    shadowCornerRadius: ComposerGeometry.cornerRadius,
                    subtleCapsuleRim: true
                ))
        } else if wallpaperStore.hasActiveWallpaper {
            // [MOD wallpaper-classic-surface] 非玻璃 + 壁纸模式：输入框与顶部标题栏使用完全一致的
            // 系统 `.regularMaterial` 跟随壁纸（无障碍降透时回退 `ChatColors.inputBg`），
            // 直接填充于 `shape` 内部以保持 `[T-popup-white-patch]` 不变量。
            content
                .background {
                    if reduceTransparency {
                        shape.fill(ChatColors.inputBg)
                    } else {
                        shape.fill(.regularMaterial)
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(ChatWallpaperClassicStyle.hairlineBorder(for: colorScheme), lineWidth: 0.5))
                .shadow(color: ChatWallpaperClassicStyle.shadowColor(for: colorScheme), radius: 10, x: 0, y: 2)
        } else {
            content
                .background(shape.fill(ChatColors.inputBg))
                .clipShape(shape)
                // [MOD theme-tokens] inputBorder: only themes draw it, so the
                // Default Theme keeps its original borderless composer.
                .overlay(shape.strokeBorder(ChatColors.isCustomSurfaceActive ? ChatColors.inputBorder : Color.clear, lineWidth: 0.5))
                .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 2)
                .shadow(color: Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0, alpha: 0.5) : UIColor(white: 0, alpha: 0) }), radius: 8, x: 0, y: -4)
        }
    }
}

/// [T-ios-context-usage-hint] Inner glow along the composer's own wall when the
/// context window is filling up: amber from 70%, red from 80%.
///
/// One layer, clipped by the composer's shape so nothing escapes the outline
/// (the acceptance criterion from the on-device review): a 13 pt stroke
/// blurred 7 pt. Half of it and its blur spill lie outside the wall; the clip
/// discards them, so only a soft inward fade survives. There is deliberately
/// NO crisp outline stroke any more — the 00462a9d build had one and the user
/// read the ring as a heavy border; the light should feel like it is in the
/// wall, not drawn on it.
///
/// Blending is what the previous version got wrong. `.screen` over a
/// near-white light-mode surface has almost no colouring power — the
/// 87188e3b build was invisible in light mode, within ~2 RGB steps of the
/// background. So light mode now uses `.normal` (real tint on the pale
/// wall) at a visibly higher opacity; dark mode keeps `.plusLighter`, which
/// adds light and never darkens the material. Warning is amber
/// (systemOrange) rather than systemYellow, which washes out on light
/// surfaces.
///
/// Only opacity ever animates (critical-tier breathing, compositor-side; off
/// under Reduce Motion). No `drawingGroup`, no per-frame re-blur.
/// `allowsHitTesting(false)`; the view's frame equals the composer's, so the
/// contentShape, tap target and geometry observers are untouched. Mounted as
/// an `.overlay` above the material so the Liquid Glass backdrop sampler
/// never sees it.
struct ComposerContextGlow: View {
    let tier: ContextUsage.Tier
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false

    /// Must match ComposerSurface's shape exactly: it is the stroke path and
    /// the clip that keeps the glow inside the wall.
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: ComposerGeometry.cornerRadius, style: .continuous)
    }
    private var color: Color {
        tier == .critical ? ChatColors.danger : ChatColors.warning
    }
    /// Overall visibility of the glow. Light mode needs more: a normal-blend
    /// tint on a pale wall reads weaker than additive light on a dark one.
    /// Brought down ~30% from 00462a9d ("looks a bit heavy").
    private var baseOpacity: Double {
        let dark = colorScheme == .dark
        switch tier {
        case .normal: return 0
        case .warning: return dark ? 0.20 : 0.26
        // Critical sits only a step above warning on purpose: on device the
        // 0.26 / 0.34 red still read as heavy ("a little lighter").
        case .critical: return dark ? 0.16 : 0.22
        }
    }

    var body: some View {
        ZStack {
            // Inserted/removed rather than held at opacity 0: an invisible
            // blurred layer would still be composited whenever the composer
            // re-renders.
            if tier != .normal {
                // Diffuse inner glow only: soft falloff from the wall inward.
                shape
                    .stroke(color, lineWidth: 13)
                    .blur(radius: 7)
                    // The clip is what makes this an INNER glow: the stroke's
                    // outer half and the blur spill are discarded.
                    .clipShape(shape)
                .blendMode(colorScheme == .dark ? .plusLighter : .normal)
                .opacity(breathing ? baseOpacity * 0.6 : baseOpacity)
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.35), value: tier)
        .onAppear { updateBreathing() }
        .onChange(of: tier) { _ in updateBreathing() }
        .onChange(of: reduceMotion) { _ in updateBreathing() }
    }

    private func updateBreathing() {
        if tier == .critical && !reduceMotion {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                breathing = true
            }
        } else {
            withAnimation(.easeInOut(duration: 0.3)) { breathing = false }
        }
    }
}

// MARK: - Swipe-to-Send Hint

/// Floating "send arrow + Release to send" hint shown while the user is
/// dragging the input bar upward. Extracted out of `inputBar` because
/// inlining `.overlay { HStack { … } .offset(…).animation(…) }` deepens
/// SwiftUI's already-fragile generic chain on `inputBar.body` and crashes
/// the runtime type-metadata decoder via deep recursion
/// (`swift_getTypeByMangledName...`). Keeping the overlay as a single named
/// struct lets the parent's generic signature collapse to one slot.
///
/// - `progress` 0...1: drag distance as a fraction of the send threshold.
///   Arrow opacity = `min(1, progress * 1.4)`. Capsule opacity ramps in
///   over `[0.4, 0.8]` so it reaches full opacity exactly at the arming
///   fraction (`kSendSwipeArmFraction = 0.8`), where the haptic tick
///   fires and lifting the finger sends.
/// - `armFraction`: the threshold at which release fires send. Drives the
///   spring "pop" animation so the visual confirmation matches behavior.
/// - `location`: live fingertip position in the input bar's coordinate
///   space. The hint sits ~60pt above the finger (about one thumb-tip).
