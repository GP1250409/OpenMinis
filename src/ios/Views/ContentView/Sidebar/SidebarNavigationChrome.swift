import SwiftUI
import UIKit

// MARK: - Nagram Home Top Search Bar Metrics & Zero-Diff Scroll Bridge

/// Exact geometry & collapse curves ported from Nagram-iOS:
/// - `NavigationBarSearchContentNode.swift` (`fieldHeight = 44.0`, `padding = 16.0`)
/// - `SearchBarPlaceholderNode.swift` (inner fade `0.77...1.0`, outer fade `0.0...0.30`)
enum SidebarTopSearchMetrics {
    static func pageAnchorOffset(homeBarBottom: CGFloat?, overlayTop: CGFloat) -> CGFloat {
        guard let homeBarBottom, homeBarBottom.isFinite, overlayTop.isFinite else { return 0 }
        return homeBarBottom - overlayTop
    }

    nonisolated static let defaultsKey = "sidebarTopSearchBarEnabled"
    static var barHeight: CGFloat { LiquidGlassChromeSizeSettings.controlDiameter }
    /// Matches `.searchable` top capsule gap (`NagramGroupedListStyler.searchBarTopCapsuleGap = 14pt`)
    /// so Home's top search bar breathes evenly below `⚙️` / `>_` capsules.
    static let topPadding: CGFloat = 14.0
    /// Plan A spacing (`CompactSidebarRowMetrics.listTopPadding = 4pt` + bottom-weighted
    /// `28pt` label top glyph inset `~10pt` = `~14pt`) already provides the full `14pt`
    /// visual gap below the search pill and stays invariant across pull-down `0...1`.
    static let bottomPadding: CGFloat = 0.0
    /// Top inset when search is active and the Home navigation bar collapses, leaving
    /// `slotHeight - activeTopPadding - barHeight = 9pt` above the SwiftUI search List
    /// (plus the list's first section header inset `~5pt` = `~14pt` visual clearance).
    static let activeTopPadding: CGFloat = 5.0
    static var slotHeight: CGFloat { topPadding + barHeight + bottomPadding }
    static let horizontalInset: CGFloat = 16.0

    static func expansionProgress(forScrolledDistance scrolled: CGFloat) -> CGFloat {
        guard slotHeight > 0 else { return 1.0 }
        return max(0.0, min(1.0, 1.0 - scrolled / slotHeight))
    }

    static func innerContentAlpha(for expansionProgress: CGFloat) -> CGFloat {
        max(0.0, min(1.0, (expansionProgress - 0.77) / 0.23))
    }

    static func outerBackgroundAlpha(for expansionProgress: CGFloat) -> CGFloat {
        max(0.0, min(1.0, expansionProgress / 0.30))
    }
}

/// Lightweight observable owned ONLY by `SidebarTopSearchBar` so per-frame
/// scroll-collapse updates never invalidate `ContentView.body`.
@MainActor
final class SidebarTopSearchBarModel: ObservableObject {
    @Published var expansionProgress: CGFloat = 0.0
    @Published private(set) var homeBarBottom: CGFloat?

    func rememberHomeBarBottom(_ bottom: CGFloat) {
        guard bottom.isFinite, bottom > 0,
              homeBarBottom.map({ abs($0 - bottom) > 0.25 }) ?? true else { return }
        homeBarBottom = bottom
    }
}

/// Reference-type bridge connecting `NativeAccordionController` (UIKit scroll
/// delegate) directly to `SidebarTopSearchBar` and `SidebarNavigationChrome`'s
/// feathered top veil at 120Hz without causing `ContentView` body passes.
@MainActor
final class SidebarTopSearchScrollBridge {
    let barModel = SidebarTopSearchBarModel()
    private(set) var expansionProgress: CGFloat = 0.0
    var onEdgeHeightProgressChanged: ((CGFloat) -> Void)?

    func updateExpansionProgress(_ raw: CGFloat) {
        let clamped = max(0.0, min(1.0, raw))
        guard abs(clamped - expansionProgress) > 0.002 else { return }
        expansionProgress = clamped
        barModel.expansionProgress = clamped
        onEdgeHeightProgressChanged?(clamped)
    }

    func resetCollapsed() {
        updateExpansionProgress(0.0)
    }

    func resetExpanded() {
        updateExpansionProgress(1.0)
    }
}

/// Like Nagram's search content, the idle pill rides the Home page at the
/// position it had before the push. The temporary loss of the shared UIKit
/// bar may change the SwiftUI overlay's origin, not the Home header's anchor.
struct SidebarTopSearchPageAnchor<Content: View>: View {
    @ObservedObject var model: SidebarTopSearchBarModel
    let enabled: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { geo in
            content()
                .offset(y: enabled ? SidebarTopSearchMetrics.pageAnchorOffset(
                    homeBarBottom: model.homeBarBottom,
                    overlayTop: geo.frame(in: .global).minY
                ) : 0)
        }
    }
}

/// Nagram-style home top search bar mounted directly below the home navigation
/// bar: idle `44pt` centered capsule that progressively collapses on upward
/// scroll (`SearchBarPlaceholderNode.swift` curve) and morphs on tap into a
/// Liquid Glass input capsule paired with a `44×44pt` circular glass cancel
/// button (`SearchBarNode.swift`).
struct SidebarTopSearchBar: View {
    @ObservedObject var model: SidebarTopSearchBarModel
    @Binding var showSearchBar: Bool
    @Binding var searchText: String
    var searchFocused: FocusState<Bool>.Binding
    let onActivate: () -> Void
    let onSearchChanged: () -> Void
    let onDismiss: () -> Void

    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @AppStorage(LiquidGlassChromeSizeSettings.defaultsKey) private var compact40ptEnabled: Bool = false
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false
    @Environment(\.appTheme) private var appTheme
    @Environment(\.colorScheme) private var colorScheme

    private var effectiveProgress: CGFloat {
        showSearchBar ? 1.0 : model.expansionProgress
    }

    private var hasActiveHomeWallpaper: Bool {
        _ = wallpaperId
        _ = homeWallpaperEnabled
        return NagramOpticsThemeBridge.hasActiveHomeWallpaper()
    }

    private var idleFillColor: Color {
        if hasActiveHomeWallpaper {
            // Over a Home wallpaper, never paint the dark wallpaper's own low-
            // luminance tint back onto the pill (it blends into the wallpaper
            // with near-zero contrast). Match Nagram's `navigationSearchBar`
            // translucent light lift in dark mode and airy frosted white in
            // light mode so the capsule reads cleanly over any pattern.
            return colorScheme == .dark
                ? Color.white.opacity(0.14)
                : Color.white.opacity(0.54)
        }
        if !appTheme.isDefault {
            return appTheme.controlFill.opacity(colorScheme == .dark ? 0.90 : 0.92)
        }
        return colorScheme == .dark
            ? Color.white.opacity(0.11)
            : Color.black.opacity(0.065)
    }

    private var idleStrokeColor: Color {
        guard hasActiveHomeWallpaper else { return .clear }
        return colorScheme == .dark
            ? Color.white.opacity(0.14)
            : Color.black.opacity(0.08)
    }

    private var idlePlaceholderColor: Color {
        if hasActiveHomeWallpaper && colorScheme == .dark {
            return Color.white.opacity(0.76)
        }
        return appTheme.textSecondary.opacity(colorScheme == .dark ? 0.90 : 0.84)
    }

    var body: some View {
        let _ = compact40ptEnabled
        let progress = effectiveProgress
        let currentHeight = SidebarTopSearchMetrics.barHeight * progress
        let innerAlpha = SidebarTopSearchMetrics.innerContentAlpha(for: progress)
        let outerAlpha = SidebarTopSearchMetrics.outerBackgroundAlpha(for: progress)

        Group {
            if showSearchBar {
                activeBar
            } else {
                idleBar(
                    currentHeight: currentHeight,
                    innerAlpha: innerAlpha,
                    outerAlpha: outerAlpha,
                    interactive: progress > 0.35
                )
            }
        }
        .padding(.horizontal, SidebarTopSearchMetrics.horizontalInset)
        .padding(
            .top,
            showSearchBar
                ? SidebarTopSearchMetrics.activeTopPadding
                : (SidebarTopSearchMetrics.topPadding * progress)
        )
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func idleBar(
        currentHeight: CGFloat,
        innerAlpha: CGFloat,
        outerAlpha: CGFloat,
        interactive: Bool
    ) -> some View {
        Button(action: onActivate) {
            ZStack {
                Capsule(style: .circular)
                    .fill(idleFillColor)
                    .overlay(
                        Capsule(style: .circular)
                            .strokeBorder(idleStrokeColor, lineWidth: 0.5)
                    )
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                    Text(AppLocalized("Search"))
                        .font(.system(size: 17, weight: .regular))
                }
                .foregroundStyle(idlePlaceholderColor)
                .opacity(innerAlpha)
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity)
            .frame(height: max(0.01, currentHeight))
            .clipShape(Capsule(style: .circular))
            .contentShape(Capsule(style: .circular))
            .nagramTouchEffect(enabled: interactive && liquidGlassEnabled)
        }
        .buttonStyle(.plain)
        .opacity(outerAlpha)
        .allowsHitTesting(interactive)
        .accessibilityLabel(AppLocalized("Search"))
    }

    private var activeBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(appTheme.textSecondary)
                TextField(AppLocalized("Search"), text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17))
                    .foregroundStyle(appTheme.textPrimary)
                    .autocorrectionDisabled()
                    .focused(searchFocused)
                    .onChange(of: searchText) { _ in onSearchChanged() }
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        onSearchChanged()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(appTheme.textTertiary)
                            .frame(width: 28, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppLocalized("Clear"))
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, searchText.isEmpty ? 14 : 6)
            .frame(maxWidth: .infinity)
            .frame(height: SidebarTopSearchMetrics.barHeight)
            .modifier(ActiveTopSearchFieldSurface(idleFillColor: idleFillColor))
            .contentShape(Capsule(style: .circular))

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .regular))
                    .modifier(
                        LiquidGlassNavBarIconChrome(
                            diameter: SidebarTopSearchMetrics.barHeight,
                            shadowPolicy: .noneInLightMode,
                            alignsToNavSlotEdge: false
                        )
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppLocalized("Cancel"))
            .transition(.scale(scale: 0.5).combined(with: .opacity))
        }
        .frame(height: SidebarTopSearchMetrics.barHeight)
    }
}

private struct ActiveTopSearchFieldSurface: ViewModifier {
    let idleFillColor: Color
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background {
                if liquidGlassEnabled {
                    Color.clear.modifier(
                        LiquidGlassSurface(
                            shape: Capsule(),
                            style: .navBarButton,
                            showsShadow: colorScheme != .light
                        )
                    )
                } else {
                    Capsule(style: .circular).fill(idleFillColor)
                }
            }
        }
    }
}

/// Environment config bridging `ContentView`'s top-search toggle/active state
/// into `SidebarNavigationChrome` while keeping `SidebarNavigationChrome { ... }`
/// call sites verbatim for `minismod_accordion_regression.py`.
struct SidebarTopSearchChromeConfig {
    var visible: Bool = false
    var active: Bool = false
    var bridge: SidebarTopSearchScrollBridge? = nil
    var topAccessoryInset: CGFloat = 0
}

private struct SidebarTopSearchChromeKey: EnvironmentKey {
    static let defaultValue = SidebarTopSearchChromeConfig()
}

extension EnvironmentValues {
    var sidebarTopSearchChrome: SidebarTopSearchChromeConfig {
        get { self[SidebarTopSearchChromeKey.self] }
        set { self[SidebarTopSearchChromeKey.self] = newValue }
    }
}

/// Navigation chrome belongs to the identity-stable session-list wrapper, not
/// to either its native, search or selection renderer. Keep visibility explicit
/// at this root only; pushed chats and presented tools retain their own policy.
///
/// Uses `NagramEdgeEffectUIView` (`NagramOptics.swift`) for a seamless 80pt
/// feathered top blur + `.systemBackground` fade without shifting toolbar items
/// or sticky `"置顶"` / `"分组"` headers.
struct SidebarNavigationChrome<Items: ToolbarContent>: ViewModifier {
    let items: Items
    let nativeFeather: Bool
    @AppStorage("liquidGlassLegacyEnabled") private var liquidGlassEnabled: Bool = true
    @Environment(\.sidebarTopSearchChrome) private var topSearchChrome
    @Environment(\.appTheme) private var appTheme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    // Callers opt in only when their native list actually paints the feather.
    init(nativeFeather: Bool = false, @ToolbarContentBuilder items: () -> Items) {
        self.nativeFeather = nativeFeather
        self.items = items()
    }

    func body(content: Content) -> some View {
        let navBarVisibility: Visibility = (topSearchChrome.visible && topSearchChrome.active) ? .hidden : .visible
        if #available(iOS 26.0, *) {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(navBarVisibility, for: .navigationBar)
                .toolbar { items }
                .overlay { topChromeFade }
        } else {
            // Keep ONE identity-stable view/toolbar branch on iOS 16–25 across
            // `liquidGlassEnabled` toggles. Branching `content` + `.toolbar` into
            // separate `if/else` arms destroys and rebuilds Home's navigation bar
            // items while Home is detached behind full-screen Settings, causing
            // iOS 16 SwiftUI SIGSEGV (`far=0x70`/`pc=0`) when Home re-enters the window.
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(navBarVisibility, for: .navigationBar)
                .toolbarBackground(liquidGlassEnabled ? .hidden : .automatic, for: .navigationBar)
                .toolbar { items }
                .overlay {
                    if liquidGlassEnabled {
                        if !nativeFeather { topChromeFade }
                    }
                }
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
            let accessory = max(0, topSearchChrome.topAccessoryInset)
            let maxExtra = topSearchChrome.visible ? SidebarTopSearchMetrics.slotHeight : 0
            let height = band + accessory + maxExtra + 24
            if height > 1 {
                SidebarTopEdgeEffectRepresentable(
                    baseHeight: band + accessory + 24,
                    maxExtraHeight: maxExtra,
                    topSearchActive: topSearchChrome.active,
                    topSearchBridge: topSearchChrome.bridge,
                    colorScheme: colorScheme,
                    reduceTransparency: reduceTransparency,
                    themeRevision: appTheme.revision
                )
                .frame(width: geo.size.width, height: height)
                .offset(y: -windowTop)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One optical configuration for both page-owned and SwiftUI fallback veils.
@MainActor
func makeSidebarTopEdgeEffect() -> NagramEdgeEffectUIView {
    let view = NagramEdgeEffectUIView()
    view.usesChatWallpaper = false
    view.usesChatWallpaperProvider = { NagramOpticsThemeBridge.hasActiveHomeWallpaper() }
    view.accessibilityElementsHidden = true
    return view
}

private struct SidebarTopEdgeEffectRepresentable: UIViewRepresentable {
    let baseHeight: CGFloat
    let maxExtraHeight: CGFloat
    let topSearchActive: Bool
    let topSearchBridge: SidebarTopSearchScrollBridge?
    let colorScheme: ColorScheme
    let reduceTransparency: Bool
    let themeRevision: String

    final class ContainerView: UIView {
        let edgeView = makeSidebarTopEdgeEffect()
        var baseHeight: CGFloat = 0
        var maxExtraHeight: CGFloat = 0
        var topSearchActive: Bool = false
        var currentProgress: CGFloat = 0.0
        weak var bridge: SidebarTopSearchScrollBridge?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
            clipsToBounds = false

            addSubview(edgeView)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        func bind(bridge: SidebarTopSearchScrollBridge?) {
            if self.bridge !== bridge {
                self.bridge?.onEdgeHeightProgressChanged = nil
                self.bridge = bridge
            }
            if let bridge {
                currentProgress = bridge.expansionProgress
                bridge.onEdgeHeightProgressChanged = { [weak self] progress in
                    self?.currentProgress = progress
                    self?.layoutEdgeView()
                }
            } else {
                currentProgress = 0.0
            }
            layoutEdgeView()
        }

        func layoutEdgeView() {
            let extra = maxExtraHeight > 0
                ? maxExtraHeight * (topSearchActive ? 1.0 : currentProgress)
                : 0.0
            let h = max(1.0, baseHeight + extra)
            let target = CGRect(x: 0, y: 0, width: bounds.width, height: h)
            if abs(edgeView.frame.width - target.width) > 0.25
                || abs(edgeView.frame.height - target.height) > 0.25 {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                edgeView.frame = target
                edgeView.layoutIfNeeded()
                CATransaction.commit()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            layoutEdgeView()
        }
    }

    func makeUIView(context: Context) -> ContainerView {
        let v = ContainerView()
        v.baseHeight = baseHeight
        v.maxExtraHeight = maxExtraHeight
        v.topSearchActive = topSearchActive
        v.bind(bridge: topSearchBridge)
        v.edgeView.refresh()
        return v
    }

    func updateUIView(_ uiView: ContainerView, context: Context) {
        _ = colorScheme
        _ = reduceTransparency
        _ = themeRevision
        uiView.baseHeight = baseHeight
        uiView.maxExtraHeight = maxExtraHeight
        uiView.topSearchActive = topSearchActive
        uiView.bind(bridge: topSearchBridge)
        uiView.edgeView.refresh()
    }

    static func dismantleUIView(_ uiView: ContainerView, coordinator: ()) {
        uiView.bridge?.onEdgeHeightProgressChanged = nil
    }
}
