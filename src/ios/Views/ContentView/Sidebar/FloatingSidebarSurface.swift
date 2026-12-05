import SwiftUI

/// The scrolling surface and floating controls are siblings. A safeAreaInset
/// reduces the proposed viewport of a UIViewControllerRepresentable; content
/// insets cannot make pixels draw outside that clipped viewport.
/// When Liquid Glass is active (iOS 26+ or legacy backport), the scrolling
/// sibling extends behind both the top navigation chrome and the bottom home
/// indicator so rows scroll through the feathered top blur veil just like the
/// chat view. The controls keep their normal safe-area position and have no
/// backing panel.
struct FloatingSidebarSurface<Content: View, Controls: View>: View {
    let content: Content
    let controls: Controls
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true

    init(@ViewBuilder content: () -> Content, @ViewBuilder controls: () -> Controls) {
        self.content = content()
        self.controls = controls()
    }

    private var extendsBehindTopBar: Bool {
        if #available(iOS 26.0, *) { return true }
        return liquidGlassEnabled
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            content.ignoresSafeArea(.container, edges: extendsBehindTopBar ? [.top, .bottom] : .bottom)
            controls
        }
    }
}
