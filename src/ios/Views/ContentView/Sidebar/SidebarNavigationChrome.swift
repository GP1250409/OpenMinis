import SwiftUI
import UIKit

/// Navigation chrome belongs to the identity-stable session-list wrapper, not
/// to either its native, search or selection renderer. Keep visibility explicit
/// at this root only; pushed chats and presented tools retain their own policy.
///
/// Kept standalone (literal keys + inline top fade) so `minismod_accordion_regression.py`
/// can compile this file without pulling in `ContentView/Support/LiquidGlassSurface.swift`.
struct SidebarNavigationChrome<Items: ToolbarContent>: ViewModifier {
    let items: Items
    @AppStorage("liquidGlassLegacyEnabled") private var liquidGlassEnabled: Bool = true
    @AppStorage("chatThemeId") private var chatThemeIdObserver: String = ""
    @AppStorage("nagramDarkSurfaceStyle") private var darkSurfaceStyleObserver: String = "system"
    @AppStorage("nagramBubbleStyle") private var bubbleStyleObserver: String = "standard"
    @AppStorage("nagramAccentColorHex") private var accentHexObserver: String = ""
    @AppStorage("nagramAccentOpacityPercent") private var accentOpacityObserver: Int = 100
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(@ToolbarContentBuilder items: () -> Items) { self.items = items() }

    private var themedSidebarBackground: Color {
        _ = chatThemeIdObserver
        _ = darkSurfaceStyleObserver
        _ = bubbleStyleObserver
        _ = accentHexObserver
        _ = accentOpacityObserver
        return Color(NagramGlobalThemeBridge.sidebarBackgroundUIColor())
    }

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // [T-home-top-chrome-fade] Same transition as the chat page: the
            // list keeps scrolling under the bar and a same-colour fade — not
            // an opaque toolbar — sits on top of it. The fade was previously
            // only installed on the legacy branch, so on iOS 26 the top was
            // the bare glass/background edge and read as a hard seam.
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

    /// [T-home-top-chrome-fade] The themed top transition, replacing the
    /// previous veil that was keyed to `min(safeArea.top, frame.minY)`.
    ///
    /// Geometry: the accordion renderer hosts a FULL-HEIGHT collection and
    /// clears the bar with `contentInset`, so its frame starts at the window
    /// top (`minY == 0`) while the safe area it reserved still describes the
    /// band the rows pass beneath. The old formula took `min(...)`, which
    /// collapsed to 0 in exactly that case — the fade was never drawn. The
    /// band is now the LARGER of the reserved safe area plus the standard 44pt
    /// bar and the list's own offset, so it covers the real chrome in both the
    /// full-height (accordion) and bar-offset (plain List) cases.
    ///
    /// It is anchored to the window top rather than the content edge, so no
    /// view moves: toolbar items, the sticky pinned/group labels and their
    /// menu anchors keep their current positions. The 26pt overhang is the
    /// same as the chat page's veil and only ever reaches the first rows with
    /// a fading, hit-test-transparent gradient — the sticky label keeps its
    /// own opaque themed backdrop below it.
    private var topChromeFade: some View {
        GeometryReader { geo in
            let windowTop = max(0, geo.frame(in: .global).minY)
            // `safeAreaInsets.top` already contains the navigation bar when the
            // hosting content sits under it; when it does not, the list's own
            // window offset is the band. The larger of the two covers both.
            let band = max(geo.safeAreaInsets.top, windowTop)
            let height = band + 26
            if height > 1 {
                NagramTopChromeFade(
                    height: height,
                    feather: 80,
                    background: themedSidebarBackground,
                    reduceTransparency: reduceTransparency
                )
                .frame(width: geo.size.width, height: height)
                // Place the fade's TOP at the window top: content top plus the
                // band it sits under.
                .offset(y: -windowTop)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
