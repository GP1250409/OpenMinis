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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(@ToolbarContentBuilder items: () -> Items) { self.items = items() }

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
                .overlay(alignment: .top) {
                    GeometryReader { geo in
                        let bg = Color(UIColor.systemBackground)
                        // Feathered top blur + subtle tint veil strictly bounded to
                        // `safeAreaInsets.top` (status bar + navbar) so section
                        // headers like "置顶" directly below are never blurred.
                        ZStack {
                            if !reduceTransparency {
                                Rectangle()
                                    .fill(.ultraThinMaterial)
                                    .mask {
                                        LinearGradient(
                                            stops: [
                                                .init(color: .black, location: 0.0),
                                                .init(color: .black, location: 0.56),
                                                .init(color: .black.opacity(0.55), location: 0.80),
                                                .init(color: .clear, location: 1.0)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    }
                            }
                            LinearGradient(
                                stops: [
                                    .init(color: bg.opacity(reduceTransparency ? 0.95 : 0.45), location: 0.0),
                                    .init(color: bg.opacity(reduceTransparency ? 0.76 : 0.18), location: 0.62),
                                    .init(color: bg.opacity(0.0), location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                        .frame(height: geo.safeAreaInsets.top)
                        .ignoresSafeArea(edges: .top)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                    .frame(height: 0)
                    .allowsHitTesting(false)
                }
        } else {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbar { items }
        }
    }
}
