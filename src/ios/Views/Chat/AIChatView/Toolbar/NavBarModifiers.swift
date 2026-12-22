//
//  NavBarModifiers.swift
//  Minis - chat page (AIChatView)
//
//  Navigation bar modifiers: NavTitleFrameModifier (also used by
//  HelperTranscriptPage) and NavBarStyleModifier (bar appearance and the top
//  safe-area inset the page reads).
//
//  Map of the AIChatView files: AIChatView/AIChatView.swift.
//

import AVFoundation
import AVKit
import Combine
import PhotosUI
import QuickLook
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - Nav Bar Modifiers

// [T-agent-transcript-navbar] Shared with HelperTranscriptPage; logic unchanged.
struct NavTitleFrameModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            // [NavTitleTopClip 2026-07-23] The principal titleView aligns to the
            // liquid-glass navbar's ~44pt band. Give it 46pt centered so tall
            // title glyphs (semibold 16pt + CJK/caps ascenders) render in full.
            //
            // [NavTitleTransitionClip 2026-07-23] Do NOT `.clipped()`. During a
            // push/pop transition the system interpolates the principal item's
            // frame/scale/alpha; a hard clip rectangle cuts the mid-transition
            // frames along the 46pt box far more aggressively than the steady
            // state (users saw the title sliced to half a line during the
            // animation). The 46pt frame only *sizes* the item for band
            // alignment — the 3-row stack's natural height already fits within
            // it at steady state (spacing -2, ~44pt), so there is nothing to clip
            // away, and letting transition frames render uncropped restores the
            // standard system title transition.
            content
                .frame(height: 46, alignment: .center)
        } else {
            content
        }
    }
}

// [T-agent-transcript-navbar] Shared with HelperTranscriptPage; logic unchanged.
struct NavBarStyleModifier: ViewModifier {
    @Binding var topSafeAreaInset: CGFloat
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var nonGlassNavBarBackground: Color {
        let _ = wallpaperId
        let _ = wallpaperDimPercent
        if NagramOpticsThemeBridge.hasActiveWallpaper(),
           let wpTint = NagramOpticsThemeBridge.activeWallpaperTintColor(colorScheme == .dark) {
            return Color(wpTint.withAlphaComponent(1.0))
        }
        return ChatColors.background
    }

    /// [T-agent-transcript-navbar-lost] When false, the iOS 16-18 branch skips
    /// the safe-area measuring overlay entirely.
    ///
    /// That overlay writes `topSafeAreaInset` from an `onGeometryChange`
    /// action. A tool sheet presented from OUTSIDE the page's NavigationStack
    /// (SheetOverlayView, a child VC of the message list) changes the top inset
    /// as it presents and dismisses, so the action fires DURING the dismissal's
    /// view-graph update. On the agent transcript page that update ends with
    /// SwiftUI calling `setNavigationBarHidden(true, animated: false)` -- an
    /// all-SwiftUI call stack, no app frames, once per dismissal,
    /// deterministically -- and the bar never comes back.
    ///
    /// `topSafeAreaInset` has no readers on either page: the one site that
    /// would use it deliberately prefers a constant (see slashPickerTopReserve),
    /// so on the transcript page the overlay is pure cost. The main chat keeps
    /// it (default true) rather than change behaviour that is not implicated.
    var measuresSafeArea: Bool = true
    /// True only on `AIChatView` where `ChatLegacyGlassNavBar` replaces the
    /// compact iOS 16–18 system navigation bar. Kept `false` on
    /// `HelperTranscriptPage` so its native navigation bar stays visible.
    var usesCustomLegacyGlassBar: Bool = false
    /// Total height measured inside `.safeAreaInset(edge: .top)` (capsule slot + any
    /// top banners such as scheduled task, in-chat search, or error banners).
    var topChromeHeight: CGFloat = 0

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            // iOS 26: extend content behind nav bar so liquid-glass has
            // something to show through; the collection view's
            // contentInsetAdjustmentBehavior = .automatic keeps messages
            // starting below the bar.
            content
                .ignoresSafeArea(.container, edges: .top)
                .toolbarBackgroundVisibility(.visible, for: .navigationBar)
                // [T-macos27-liquid-glass-navbar] See MacOS27GlassWorkaround in
                // ContentView. `toolbarBackgroundVisibility(.visible)` only
                // declares "there should be a backdrop"; the material is still
                // produced by glass sampling — which does not render in a
                // foreground window on macOS 27, leaving the bar fully
                // transparent. Pin an opaque colour here instead (the same one
                // the iOS 16–18 branch below uses). The message list is a
                // UIKit-hosted UICollectionView, so the modifier's
                // scrollEdgeEffectHidden is a no-op for it; what does the work
                // here is toolbarBackground. No change needed in
                // MessageListViewController.
                .modifier(MacOS27OpaqueNavigationBar(background: ChatColors.background))
        } else if liquidGlassEnabled {
            // [MOD ios16-liquid-glass] Extend message list behind the transparent
            // navbar with a Telegram-style feathered top edge blur veil behind
            // the floating glass capsules. Attach the veil BEFORE
            // `.ignoresSafeArea(.container, edges: .top)` so it shares y = 0
            // (screen top behind the status bar) with the scrolling message list,
            // while remaining strictly beneath `.safeAreaInset(edge: .top)`.
            content
                .overlay(alignment: .top) {
                    if usesCustomLegacyGlassBar {
                        ChatLegacyTopEdgeBlurVeil(
                            backgroundColor: ChatColors.background,
                            isCompactCustomBar: horizontalSizeClass == .compact,
                            reduceTransparency: reduceTransparency,
                            topChromeHeight: topChromeHeight
                        )
                    }
                }
                .ignoresSafeArea(.container, edges: .top)
                .toolbar(
                    (usesCustomLegacyGlassBar && horizontalSizeClass == .compact) ? .hidden : .visible,
                    for: .navigationBar
                )
                .toolbarBackground(.hidden, for: .navigationBar)
                .overlay(alignment: .top) {
                    if measuresSafeArea {
                        Color.clear
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                proxy.safeAreaInsets.top
                            } action: { topSafeAreaInset = $0 }
                            .ignoresSafeArea()
                            .frame(height: 0)
                    }
                }
        } else {
            // iOS 16–18: opaque navbar background (harmonized with active wallpaper)
            content
                .toolbarBackground(nonGlassNavBarBackground, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .overlay(alignment: .top) {
                    if measuresSafeArea {
                        // [T-ios-geometry-observer-crash] onGeometryChange
                        // replaces the GeometryReader scaffold (async-renderer
                        // SIGTRAP — see the floating-bar site). The proxy
                        // measures the same Color.clear the reader wrapped;
                        // ignoresSafeArea/frame stay outside it exactly as
                        // before, and the action's initial fire covers the old
                        // onAppear seed.
                        Color.clear
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                proxy.safeAreaInsets.top
                            } action: { topSafeAreaInset = $0 }
                            .ignoresSafeArea()
                            .frame(height: 0)
                    }
                }
        }
    }
}

/// Telegram-style feathered frosted-glass veil for the chat top bar on iOS 16–25.
/// Sits inside `NavBarStyleModifier`'s overlay (above the scrolling message list
/// and strictly below `ChatLegacyGlassNavBar` / `topBanners` in Z-order).
private struct ChatLegacyTopEdgeBlurVeil: View {
    let backgroundColor: Color
    let isCompactCustomBar: Bool
    let reduceTransparency: Bool
    let topChromeHeight: CGFloat
    @AppStorage(LiquidGlassChromeSizeSettings.defaultsKey) private var compact40ptEnabled: Bool = false
    @State private var topSafeArea: CGFloat = Self.currentWindowTopInset()

    /// Matches Nagram `ChatControllerNode` visual proportion (`veilHeight = topSafeArea + 84`
    /// for 44pt capsules / `+ 80` for 40pt capsules, keeping `36pt` below the capsule row
    /// when there are no banners, extending dynamically beneath any active `topBanners`,
    /// and enforcing Nagram's `100pt` minimum floor with `blurHeight = veilHeight - 24`,
    /// `maxBlurRadius = 1.0`, and full 80pt 90-stop LUT).
    private var veilHeight: CGFloat {
        let baseBarAndFeather: CGFloat = isCompactCustomBar
            ? (LiquidGlassNavBarMetrics.chatCapsuleHeight + 40)
            : 74
        let extraBannerHeight: CGFloat = isCompactCustomBar
            ? max(0, topChromeHeight - NagramChatFixedChromeMetrics.rowHeight)
            : topChromeHeight
        return max(100.0, topSafeArea + baseBarAndFeather + extraBannerHeight)
    }

    var body: some View {
        let _ = backgroundColor
        let _ = reduceTransparency
        let _ = compact40ptEnabled
        NagramChatEdgeEffect(edge: .top, featherHeight: 80, blur: true, trimsBlurFeather: false)
            .frame(height: veilHeight)
            .background {
                WindowTopInsetProbe { next in
                    if abs(next - topSafeArea) > 0.5 {
                        topSafeArea = next
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private static func currentWindowTopInset() -> CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        return activeScene?.windows.first(where: \.isKeyWindow)?.safeAreaInsets.top
            ?? activeScene?.windows.first?.safeAreaInsets.top
            ?? 47
    }
}

private struct WindowTopInsetProbe: UIViewRepresentable {
    let onChange: (CGFloat) -> Void

    final class ProbeView: UIView {
        var onChange: ((CGFloat) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }
        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }
        private func report() {
            guard let window else { return }
            let top = window.safeAreaInsets.top
            DispatchQueue.main.async { [weak self] in
                self?.onChange?(top)
            }
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.isHidden = true
        v.isUserInteractionEnabled = false
        v.onChange = onChange
        return v
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onChange = onChange
    }
}
