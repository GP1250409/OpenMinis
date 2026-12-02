import SwiftUI
import UIKit

/// Navigation chrome belongs to the identity-stable session-list wrapper, not
/// to either its native, search or selection renderer. Keep visibility explicit
/// at this root only; pushed chats and presented tools retain their own policy.
///
/// Kept standalone (literal key + inline top fade) so `minismod_accordion_regression.py`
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
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbar { items }
        } else if liquidGlassEnabled {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar { items }
                .overlay {
                    GeometryReader { geo in
                        // End the veil at the list viewport's top edge. Do
                        // not paint over the first sticky label or relocate the
                        // native navigation items / the section menu anchors.
                        let height = min(geo.safeAreaInsets.top, max(0, geo.frame(in: .global).minY))
                        if height > 0 {
                            NagramTopChromeFade(
                                height: height,
                                feather: min(46, height),
                                background: themedSidebarBackground,
                                reduceTransparency: reduceTransparency
                            )
                            .frame(width: geo.size.width)
                            .offset(y: -height)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
        } else {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbar { items }
        }
    }
}
