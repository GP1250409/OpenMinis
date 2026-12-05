import SwiftUI
import UIKit

/// Navigation chrome belongs to the identity-stable session-list wrapper, not
/// to either its native, search or selection renderer. Keep visibility explicit
/// at this root only; pushed chats and presented tools retain their own policy.
///
/// Uses `NagramEdgeEffectUIView` (`NagramOptics.swift`) for a seamless 80pt
/// feathered top blur + `.systemBackground` fade without shifting toolbar items
/// or sticky `"置顶"` / `"分组"` headers.
struct SidebarNavigationChrome<Items: ToolbarContent>: ViewModifier {
    let items: Items
    @AppStorage("liquidGlassLegacyEnabled") private var liquidGlassEnabled: Bool = true
    @AppStorage("chatThemeId") private var chatThemeId: String = ""
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(@ToolbarContentBuilder items: () -> Items) { self.items = items() }

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbar { items }
                .overlay { topChromeFade }
        } else if liquidGlassEnabled {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar { items }
                .overlay { topChromeFade }
        } else {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbar { items }
        }
    }

    private var topChromeFade: some View {
        GeometryReader { geo in
            let windowTop = max(0, geo.frame(in: .global).minY)
            let band = max(geo.safeAreaInsets.top, windowTop)
            // With `NagramEdgeEffectUIView`'s `blurH = max(80, height - 24)`,
            // `band + 24` terminates the variable blur flush at `y = band`
            // (exact bottom of the nav bar) so sticky `"置顶"` / `"最近"` text
            // stays 100% crisp while the top nav chrome matches the chat bar's
            // Nagram Option A optics (`maxBlurRadius = 1.0`, `alpha = 0.85`).
            let height = band + 24
            if height > 1 {
                SidebarTopEdgeEffectRepresentable(
                    colorScheme: colorScheme,
                    reduceTransparency: reduceTransparency,
                    chatThemeId: chatThemeId
                )
                .frame(width: geo.size.width, height: height)
                .offset(y: -windowTop)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SidebarTopEdgeEffectRepresentable: UIViewRepresentable {
    let colorScheme: ColorScheme
    let reduceTransparency: Bool
    let chatThemeId: String

    func makeUIView(context: Context) -> NagramEdgeEffectUIView {
        let v = NagramEdgeEffectUIView()
        v.edge = .top
        v.featherHeight = 80
        v.blurEnabled = true
        v.usesChatWallpaper = false
        v.solidColorProvider = { NagramOpticsThemeBridge.fallbackPageBackground() }
        v.refresh()
        return v
    }

    func updateUIView(_ uiView: NagramEdgeEffectUIView, context: Context) {
        _ = colorScheme
        _ = reduceTransparency
        _ = chatThemeId
        uiView.refresh()
    }
}
