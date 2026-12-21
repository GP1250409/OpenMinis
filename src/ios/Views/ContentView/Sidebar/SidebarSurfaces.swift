//
//  SidebarSurfaces.swift
//  Minis - home screen (session list, navigation, settings entry)
//
//  View modifiers and backgrounds of the sidebar: selection opt-out, folder
//  header visibility probe, folder card / member-row surfaces (one source of
//  truth for the folder look), and the search bar / FAB glass styling.
//
//  Map of the ContentView files: ContentView/ContentView.swift.
//

import SwiftUI

/// List-selection opt-out with an availability floor. The folder card row
/// must never become the List(selection:)'s selected value — its "tap" is
/// collapse/expand, not navigation — but .selectionDisabled is iOS 17+ and
/// the app floors at 16 (where the plain Button row doesn't self-select).
struct SelectionDisabledIfAvailable: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.selectionDisabled()
        } else {
            content
        }
    }
}

/// Tracks whether an expanded folder's header card has scrolled out above
/// the list's visible top, reporting only on TRANSITIONS (Bool onChange) so
/// scroll frames don't churn ContentView state. Lives in the header row's
/// background — geometry is read in .global and compared against the
/// threshold the mini-bar overlay measured, which sidesteps the known-flaky
/// preference propagation across List cell hosting boundaries entirely.
///
/// `lastMaxY` exists for the CULLING edge: when the List recycles the header
/// cell far offscreen, onDisappear is the only signal left, and it alone
/// can't tell "culled above" from "culled below". The last observed frame
/// disambiguates. onDisappear also fires on collapse and on entering select
/// mode (the header row unmounts) — those reports are harmless because the
/// mini-bar's display guard independently requires an expanded folder
/// outside select mode.
struct FolderHeaderVisibilityProbe: View {
    let folderId: String
    let thresholdY: CGFloat
    let onVisibilityChange: (String, Bool) -> Void

    @State private var lastMaxY: CGFloat = .infinity

    var body: some View {
        GeometryReader { geo in
            let maxY = geo.frame(in: .global).maxY
            let hidden = FolderHeaderVisibility.isHidden(headerMaxY: maxY, thresholdY: thresholdY)
            Color.clear
                .onAppear {
                    lastMaxY = maxY
                    onVisibilityChange(folderId, hidden)
                }
                .onChange(of: maxY) { newValue in
                    lastMaxY = newValue
                }
                .onChange(of: hidden) { newValue in
                    onVisibilityChange(folderId, newValue)
                }
                .onDisappear {
                    onVisibilityChange(folderId, FolderHeaderVisibility.isHidden(headerMaxY: lastMaxY, thresholdY: thresholdY))
                }
        }
    }
}

/// Folder card container: what visually separates a folder from the flat
/// session rows around it. On iOS 26+ this is the system Liquid Glass
/// material (`glassEffect`) in a continuous rounded rect; on earlier systems
/// it degrades to a deliberately plain filled card with a hairline stroke —
/// no custom blur, since `.blur` is an offscreen pass and this list is the
/// site of two archived scroll-perf incidents. The drop-target state draws an
/// accent tint + stroke ON TOP of either material, so drag feedback reads the
/// same on both OS generations.
/// One row's share of the expanded container's OUTER border. The top kind
/// draws the top arc + upper side walls, middle draws side walls only, and
/// bottom draws the lower walls + bottom arc — tiled across the group's rows
/// they form one continuous rounded-rect highlight, with no horizontal lines
/// at the row boundaries (which a per-segment full stroke would create).
private struct FolderSegmentBorder: Shape {
    enum Kind { case lone, top, middle, bottom }
    let kind: Kind
    var radius: CGFloat = CompactSidebarRowMetrics.folderCardCornerRadius

    func path(in rect: CGRect) -> Path {
        var p = Path()
        switch kind {
        case .lone:
            return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
        case .top:
            p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
            p.addArc(center: CGPoint(x: rect.minX + radius, y: rect.minY + radius),
                     radius: radius, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
            p.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
            p.addArc(center: CGPoint(x: rect.maxX - radius, y: rect.minY + radius),
                     radius: radius, startAngle: .degrees(270), endAngle: .degrees(0), clockwise: false)
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        case .middle:
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        case .bottom:
            // Inset the bottom edge by half the stroke width (`0.5pt`) so the
            // full `1pt` centered stroke sits inside `rect.maxY` and is never
            // sliced in half by `AccordionHostingCell.clipsToBounds = true`
            // when `memberPreviewInset(compact: true) == 0`, while keeping the
            // vertical side walls flush at `minX` / `maxX` for a seamless join.
            let bottomY = rect.maxY - CompactSidebarRowMetrics.folderEdgeWidth * 0.5
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX, y: bottomY - radius))
            p.addArc(center: CGPoint(x: rect.minX + radius, y: bottomY - radius),
                     radius: radius, startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
            p.addLine(to: CGPoint(x: rect.maxX - radius, y: bottomY))
            p.addArc(center: CGPoint(x: rect.maxX - radius, y: bottomY - radius),
                     radius: radius, startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
        return p
    }
}

/// Edge highlight for the simulated glass: bright hairline in dark mode
/// (the reference system-folder look), a subtle dark line in light mode
/// (white would vanish on the light page).
private let folderEdgeHighlight = Color(UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.30)
        : UIColor(white: 0, alpha: 0.08)
})

/// Background for the expanded FAB search bar. Liquid Glass capsule on iOS 26+,
/// the original opaque capsule + hand-rolled shadow below it.
///
/// A modifier rather than a background view because the bar's content has to sit
/// INSIDE the glass: `.glassEffect` styles the view it is applied to, so the
/// text field and its icons ride within the material instead of being composited
/// over a separately-drawn shape.
struct SearchBarSurface: ViewModifier {
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @Environment(\.appTheme) private var appTheme

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // No .clipShape needed — glassEffect(in:) already clips to the
            // capsule, and no .shadow: the material carries its own.
            content.glassEffect(.regular, in: .capsule)
        } else {
            content
                .clipShape(Capsule())
                .background {
                    if liquidGlassEnabled {
                        Color.clear.modifier(LiquidGlassSurface(shape: Capsule(), style: .composer))
                    } else {
                        Capsule()
                            .fill(appTheme.secondaryBg)
                            .shadow(color: .black.opacity(0.1), radius: 6, x: 0, y: 2)
                    }
                }
        }
    }
}

/// Tags the search FAB and the expanded search bar with ONE shared
/// `glassEffectID`.
///
/// Currently INERT: `glassEffectID` only does anything inside a
/// `GlassEffectContainer`, and the FAB row no longer has one — that container
/// suppressed the new-chat FAB's context menu, see the note on `fabRow`. The
/// modifier is kept (harmless, and it costs nothing) so that if the container
/// is ever reinstated with the menu problem solved, the morph works again
/// without re-deriving the id plumbing. The row's scale+opacity transition is
/// what actually animates the swap today.
struct FABGlassMorphID: ViewModifier {
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffectID("fabSearch", in: namespace)
        } else {
            content
        }
    }
}

/// THE single source of truth for a folder surface's background — used
/// identically by the collapsed lone card and by every row of an expanded
/// group. Per the user's directive after several rounds of expanded-only
/// material tuning: there is NO expanded-specific material/tint/opacity
/// definition anymore. The only thing that varies by position is the SHAPE
/// (lone / top / middle / bottom corner segmentation) and how the border is
/// tiled; the fill comes from one place.
private struct FolderSurface: ViewModifier {
    enum Kind { case lone, top, middle, bottom }
    let kind: Kind
    @Environment(\.appTheme) private var appTheme
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false
    @AppStorage(LiquidGlassChromeSizeSettings.defaultsKey) private var compact40ptChromeEnabled: Bool = false
    @AppStorage(LiquidGlassChromeSizeSettings.iconDefaultsKey) private var compact40ptIconEnabled: Bool = false

    private var activeHomeWallpaperCardFill: Color? {
        _ = wallpaperId
        _ = wallpaperDimPercent
        _ = homeWallpaperEnabled
        guard NagramOpticsThemeBridge.hasActiveHomeWallpaper() else { return nil }
        let isDark = (colorScheme == .dark)
        if let wpCard = NagramOpticsThemeBridge.activeWallpaperCardColor(isDark) {
            return Color(wpCard).opacity(isDark ? 0.78 : 0.76)
        }
        return isDark
            ? Color(UIColor(white: 0.13, alpha: 0.74))
            : Color(UIColor(white: 1.0, alpha: 0.72))
    }

    private var edgeColor: Color {
        _ = wallpaperId
        _ = wallpaperDimPercent
        _ = homeWallpaperEnabled
        if NagramOpticsThemeBridge.hasActiveHomeWallpaper() {
            let isDark = (colorScheme == .dark)
            if let wpCard = NagramOpticsThemeBridge.activeWallpaperCardColor(isDark) {
                let anchor: UIColor = isDark ? .white : .black
                let blended = NagramGlassUIView.blend(anchor, with: wpCard, fraction: 0.55)
                return Color(blended).opacity(isDark ? 0.28 : 0.20)
            }
            return isDark ? Color.white.opacity(0.24) : Color.black.opacity(0.14)
        }
        if appTheme.isDefault { return folderEdgeHighlight }
        return Color(SidebarFolderPalette.outerEdge(appTheme.cardEdgeUIColor,
                                                    card: appTheme.secondaryBgUIColor,
                                                    page: appTheme.pageBgUIColor))
    }
    private var edgeWidth: CGFloat { CompactSidebarRowMetrics.folderEdgeWidth }

    /// Collapsed card fill matching official Minis in dark mode (28/255/28/255/30/255,
    /// i.e. secondarySystemBackground) and clean light surface (252/252/252).
    static let sampledGlassColor = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 28/255.0, green: 28/255.0, blue: 30/255.0, alpha: 1)
            : UIColor(red: 252/255.0, green: 252/255.0, blue: 252/255.0, alpha: 1)
    })

    private var shape: UnevenRoundedRectangle {
        let r = CompactSidebarRowMetrics.folderCardCornerRadius
        switch kind {
        case .lone:
            return UnevenRoundedRectangle(
                topLeadingRadius: r, bottomLeadingRadius: r,
                bottomTrailingRadius: r, topTrailingRadius: r, style: .continuous)
        case .top:
            return UnevenRoundedRectangle(
                topLeadingRadius: r, bottomLeadingRadius: 0,
                bottomTrailingRadius: 0, topTrailingRadius: r, style: .continuous)
        case .middle:
            return UnevenRoundedRectangle(
                topLeadingRadius: 0, bottomLeadingRadius: 0,
                bottomTrailingRadius: 0, topTrailingRadius: 0, style: .continuous)
        case .bottom:
            return UnevenRoundedRectangle(
                topLeadingRadius: 0, bottomLeadingRadius: r,
                bottomTrailingRadius: r, topTrailingRadius: 0, style: .continuous)
        }
    }

    private var borderKind: FolderSegmentBorder.Kind {
        switch kind {
        case .lone: return .lone
        case .top: return .top
        case .middle: return .middle
        case .bottom: return .bottom
        }
    }

    func body(content: Content) -> some View {
        let _ = compact40ptChromeEnabled
        let _ = compact40ptIconEnabled
        content
        .background {
            // Keep the content on one structural path. Only the paint varies.
            ZStack {
                if let wpFill = activeHomeWallpaperCardFill {
                    shape.fill(wpFill)
                } else if !appTheme.isDefault {
                    shape.fill(appTheme.secondaryBg)
                } else if #available(iOS 26.0, *) {
                    if kind == .lone {
                        shape.fill(Self.sampledGlassColor)
                    } else {
                        shape.fill(.regularMaterial)
                    }
                } else {
                    shape.fill(Color(UIColor.secondarySystemBackground))
                }
            }
        }
        .overlay {
            // Single structural border shape across lone and tiled expanded
            // segments so folding never cross-fades two distinct overlay types.
            FolderSegmentBorder(kind: borderKind)
                .stroke(edgeColor, lineWidth: edgeWidth)
        }
        .overlay(alignment: .bottom) {
            if kind == .top {
                Rectangle()
                    .fill((appTheme.isDefault ? Color(UIColor.separator) : appTheme.separator).opacity(0.6))
                    .frame(height: 0.5)
                    .padding(.horizontal, 16)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// [PAR-261022-01] The group card's fill, for what is ringed in it (the
/// collapsed tile's corner badges).
var folderCardFill: Color {
    if #available(iOS 26.0, *) { return FolderSurface.sampledGlassColor }
    return Color(UIColor.secondarySystemBackground)
}

/// [FIX-261026-04] The card's fill as a ring behind a badge on it.
struct FolderCardRing: View {
    @Environment(\.appTheme) private var appTheme
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false

    var body: some View {
        let _ = wallpaperId
        let _ = wallpaperDimPercent
        let _ = homeWallpaperEnabled
        if NagramOpticsThemeBridge.hasActiveHomeWallpaper() {
            let isDark = (colorScheme == .dark)
            let fill: Color = NagramOpticsThemeBridge.activeWallpaperCardColor(isDark)
                .map { Color($0).opacity(isDark ? 0.78 : 0.76) }
                ?? (isDark ? Color(UIColor(white: 0.13, alpha: 0.74)) : Color(UIColor(white: 1.0, alpha: 0.72)))
            Circle().fill(fill)
        } else {
            Circle().fill(appTheme.isDefault ? folderCardFill : appTheme.secondaryBg)
        }
    }
}

/// [FIX-261026-04] The split view's list column in dark mode: an opaque
/// near-black background of its own, one step above the chat's black. The
/// group cards keep the single-column fill (UI-261027-02).
///
/// Left alone, the column shows the system sidebar's material, which in dark
/// mode renders a light, bluish grey (about 60/61/64 on the iPhone Duo) -
/// three to four times brighter than the chat beside it and brighter than the
/// group cards, whose fill was sampled over a black page. Light mode keeps
/// the system's own background: nothing changes there.
struct SplitColumnSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false

    /// #0E0E10: distinguishable from the chat's black without reading grey.
    static let darkBackground = Color(red: 14/255.0, green: 14/255.0, blue: 16/255.0)

    func body(content: Content) -> some View {
        let _ = wallpaperId
        let _ = homeWallpaperEnabled
        let usesHomeWallpaper = NagramOpticsThemeBridge.hasActiveHomeWallpaper()
        let dark = colorScheme == .dark
        content
            .scrollContentBackground((usesHomeWallpaper || dark) ? .hidden : .automatic)
            .background {
                if !usesHomeWallpaper && dark {
                    Self.darkBackground.ignoresSafeArea()
                }
            }
    }
}

struct FolderCardBackground: ViewModifier {
    let isDropTarget: Bool
    let isExpanded: Bool
    /// MOD: false = drop-target overlay only. An expanded header paints its
    /// welded segment outside the context-menu source instead (see
    /// folderSectionHeader), so the segment is never hidden with the source.
    var paintsSurface = true
    @Environment(\.appTheme) private var appTheme

    private var dropShape: UnevenRoundedRectangle {
        let r = CompactSidebarRowMetrics.folderCardCornerRadius
        return isExpanded
            ? UnevenRoundedRectangle(
                topLeadingRadius: r, bottomLeadingRadius: 0,
                bottomTrailingRadius: 0, topTrailingRadius: r, style: .continuous)
            : UnevenRoundedRectangle(
                topLeadingRadius: r, bottomLeadingRadius: r,
                bottomTrailingRadius: r, topTrailingRadius: r, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .background {
                Group {
                    if paintsSurface {
                        Color.clear.modifier(FolderSurface(kind: isExpanded ? .top : .lone))
                    }
                }
                .transaction { $0.animation = nil }
            }
            .overlay {
                if isDropTarget {
                    ZStack {
                        dropShape.fill(appTheme.controlTint.opacity(0.15))
                        FolderSegmentBorder(kind: isExpanded ? .top : .lone)
                            .stroke(appTheme.controlTint, lineWidth: 1.5)
                    }
                    .allowsHitTesting(false)
                }
            }
    }
}

/// Normal compact iPhone home only. Keep the established 16pt icon grid
/// (12pt outer + 4pt inner) while giving both sides of the card equal gutters
/// and concentric outer corners (`16pt` in 44pt mode / `15pt` in 40pt mode).
enum CompactSidebarRowMetrics {
    static var icon: CGFloat { LiquidGlassChromeSizeSettings.iconDiameter }
    static let textGap: CGFloat = 4
    static let normalRowVerticalInset: CGFloat = 4
    static let folderSideInset: CGFloat = 12
    static let folderContentInset: CGFloat = 4
    static let folderOuterGap: CGFloat = 4
    /// Keep the header and its preview unchanged; add 2pt after each card.
    static let folderFooterGap: CGFloat = folderOuterGap + 2
    static var folderCardCornerRadius: CGFloat { LiquidGlassChromeSizeSettings.isCompact40ptIconNow ? 15 : 16 }
    /// Loose session avatars have 20pt between their edges: 4 + 12 + 4.
    static let sessionRowSpacing: CGFloat = 12
    /// Keep the member row height unchanged; the card fills the separate slot.
    /// Folder member avatar clearance: 8 + 4 + 8 = 20pt.
    static let folderMemberVerticalInset: CGFloat = 8
    static let folderMemberSpacing: CGFloat = 4
    static let folderEdgeWidth: CGFloat = 1
    static var folderCardHeight: CGFloat { icon + 2 * folderContentInset }
    static var folderHeaderHeight: CGFloat { folderCardHeight + folderOuterGap }
    /// Home section headers (Groups, Today, Recent, Pinned, etc.) keep clear
    /// breathing room between the label baseline and the first row/folder card.
    static let sectionLabelHeight: CGFloat = 36
    static let sectionLabelBottomPadding: CGFloat = 7
    /// Leading top clearance above section 0 when no floating top capsule sits above
    /// the list, placing the first section's glyph top `4 + ~12 = ~16pt` below
    /// both the navigation bar capsules (search hidden) and the pulled-down search pill.
    static let listTopPadding: CGFloat = 4

    static func sessionHeight(title: CGFloat, subtitle: CGFloat) -> CGFloat {
        ceil(max(icon, title + textGap + subtitle) + 2 * normalRowVerticalInset)
    }

    static func folderMemberHeight(title: CGFloat, subtitle: CGFloat) -> CGFloat {
        ceil(max(icon, title + textGap + subtitle) + 2 * folderMemberVerticalInset)
    }

    static func sideInset(compact: Bool) -> CGFloat { compact ? folderSideInset : 6 }
    static func memberPreviewInset(compact: Bool) -> CGFloat { compact ? 0 : 4 }
    /// Vertical trim for long-press context-menu preview cards on folder member rows
    /// (`8pt - 4pt = 4pt`), so lifted member cards share the exact height (`icon + 8pt`)
    /// and `4pt` icon padding as collapsed folder cards and ungrouped compact rows.
    static let memberContextPreviewVerticalInset: CGFloat = folderMemberVerticalInset - folderContentInset
}

/// Middle/bottom rows of an expanded group: the SAME FolderSurface as the
/// collapsed card, with the corner segmentation and border tiling that
/// multi-row composition needs.
struct FolderMemberRowBackground: View {
    let isLast: Bool
    var compactSidebar = false

    var body: some View {
        Color.clear
            .modifier(FolderSurface(kind: isLast ? .bottom : .middle))
            .padding(.horizontal, CompactSidebarRowMetrics.sideInset(compact: compactSidebar))
            // The native section already has a 4pt footer; keep the full
            // compact last-row interior available to its 44pt avatar.
            .padding(.bottom, isLast ? CompactSidebarRowMetrics.memberPreviewInset(compact: compactSidebar) : 0)
    }
}

/// MOD: the card body an EXPANDED folder header keeps inside its context-menu
/// source — all corners rounded, inset by the edge width so the welded
/// segment's outline stays visible in the list. On iOS 26 the welded segment
/// behind it is masked to the area OUTSIDE this body (FolderWeldStrip).
struct FolderCardFill: View {
    static let edgeInset: CGFloat = CompactSidebarRowMetrics.folderEdgeWidth / 2
    @Environment(\.appTheme) private var appTheme
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false
    @AppStorage(LiquidGlassChromeSizeSettings.defaultsKey) private var compact40ptChromeEnabled: Bool = false
    @AppStorage(LiquidGlassChromeSizeSettings.iconDefaultsKey) private var compact40ptIconEnabled: Bool = false

    var body: some View {
        let _ = wallpaperId
        let _ = wallpaperDimPercent
        let _ = homeWallpaperEnabled
        let _ = compact40ptChromeEnabled
        let _ = compact40ptIconEnabled
        let radius = CompactSidebarRowMetrics.folderCardCornerRadius - Self.edgeInset
        Group {
            if NagramOpticsThemeBridge.hasActiveHomeWallpaper() {
                let isDark = (colorScheme == .dark)
                let fill: Color = NagramOpticsThemeBridge.activeWallpaperCardColor(isDark)
                    .map { Color($0).opacity(isDark ? 0.78 : 0.76) }
                    ?? (isDark ? Color(UIColor(white: 0.13, alpha: 0.74)) : Color(UIColor(white: 1.0, alpha: 0.72)))
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fill)
            } else if !appTheme.isDefault {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(appTheme.secondaryBg)
            } else if #available(iOS 26.0, *) {
                // Solid, like a collapsed card: the platter snapshot has a
                // clear backdrop, where a material would lift washed out.
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(FolderSurface.sampledGlassColor)
            } else {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
            }
        }
        .padding(Self.edgeInset)
    }
}

/// MOD: mask for an expanded header's welded segment painted outside the
/// menu source: the whole segment EXCEPT the card body (FolderCardFill
/// geometry, `bottomGap` short of the segment's bottom). Use with eoFill.
///
/// The outer boundary is pushed `edgeBleed` past the segment frame: the
/// outer edge stroke is centred on the frame edge, so a mask clipped AT
/// the frame kept only its inner half and the header's top/side walls read
/// thinner than the member rows' unmasked walls (photo_AFC030AE).
struct FolderWeldStrip: Shape {
    static let edgeBleed: CGFloat = 2
    let bottomGap: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path(rect.insetBy(dx: -Self.edgeBleed, dy: -Self.edgeBleed))
        let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width,
                          height: max(0, rect.height - bottomGap))
            .insetBy(dx: FolderCardFill.edgeInset, dy: FolderCardFill.edgeInset)
        p.addPath(RoundedRectangle(cornerRadius: CompactSidebarRowMetrics.folderCardCornerRadius - FolderCardFill.edgeInset, style: .continuous).path(in: body))
        return p
    }
}

/// [FIX-261103-10] The drop highlight of a member row, in the shape of its
/// FolderMemberRowBackground segment, so the whole card lights up while a
/// drag is over the folder (FolderCardBackground does the header).
struct FolderMemberRowDropTint: View {
    let isLast: Bool
    var compactSidebar = false
    @Environment(\.appTheme) private var appTheme

    var body: some View {
        let r = CompactSidebarRowMetrics.folderCardCornerRadius
        ZStack {
            UnevenRoundedRectangle(
                topLeadingRadius: 0, bottomLeadingRadius: isLast ? r : 0,
                bottomTrailingRadius: isLast ? r : 0, topTrailingRadius: 0, style: .continuous)
                .fill(appTheme.controlTint.opacity(0.15))
            FolderSegmentBorder(kind: isLast ? .bottom : .middle)
                .stroke(appTheme.controlTint, lineWidth: 1.5)
        }
        .padding(.horizontal, CompactSidebarRowMetrics.sideInset(compact: compactSidebar))
        .padding(.bottom, isLast ? CompactSidebarRowMetrics.memberPreviewInset(compact: compactSidebar) : 0)
        .allowsHitTesting(false)
    }
}

/// Rename + dissolve alerts for the folder-header menu, extracted into a
/// modifier so their inline Binding(get:set:) expressions don't count against

// MARK: - MOD stable pinned-title presentation
// UIKit owns only the title's presentation. No per-frame parent @State writes,
// no replacement List, no row-height animation and no scroll-position changes.
@MainActor
final class StablePinnedTitle: ObservableObject {
    enum Edge { case header, first, last }
    private weak var scroll: UIScrollView?
    private weak var headerProbe: UIView?
    private weak var firstProbe: UIView?
    private weak var lastProbe: UIView?
    private var observations: [NSKeyValueObservation] = []
    private var ids: [String] = []
    private var enabled = false
    private var firstY: CGFloat?
    private var lastY: CGFloat?
    private var headerHeight: CGFloat = 28
    private var labelX: CGFloat = 16
    private let surface = UIView()
    private let label = UILabel()
    /// [T-sidebar-recent-section] No leading glyph on either date-bucket title
    /// ([T-sidebar-title-glyph-removal]): the sticky copy used to paint the
    /// pinned bucket's pin symbol in the gutter to mirror the SwiftUI header,
    /// and it is gone from both, so the handover between the two copies cannot
    /// show a glyph one of them no longer draws.
    /// [T-pinned-section-collapse] The chevron the SwiftUI header draws for a
    /// date bucket. While the section is expanded the sticky overlay is the
    /// only VISIBLE copy of that header (the SwiftUI one is at opacity 0.001
    /// for the probe), so the chevron has to be painted here too or the
    /// expand affordance would disappear exactly when it is needed.
    private let chevron = UIImageView(image: UIImage.minisSymbol("chevron.down"))
    private var chevronAngle: CGFloat = 0
    private var queued = false
    private var themeObserver: NSObjectProtocol?
    private var wallpaperObserver: NSObjectProtocol?

    init() {
        surface.isUserInteractionEnabled = false
        label.font = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .semibold)
        label.accessibilityTraits = .header
        chevron.contentMode = .scaleAspectFit
        surface.addSubview(label); surface.addSubview(chevron)
        applyThemeColors()
        themeObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.themeDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyThemeColors() }
        }
        wallpaperObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.wallpaperDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyThemeColors() }
        }
    }

    deinit {
        if let themeObserver {
            NotificationCenter.default.removeObserver(themeObserver)
        }
        if let wallpaperObserver {
            NotificationCenter.default.removeObserver(wallpaperObserver)
        }
    }

    func applyThemeColors() {
        surface.backgroundColor = NagramOpticsThemeBridge.hasActiveHomeWallpaper()
            ? .clear
            : NagramOpticsThemeBridge.fallbackPageBackground()
        label.textColor = NagramOpticsThemeBridge.secondaryTextColor()
        chevron.tintColor = NagramOpticsThemeBridge.tertiaryTextColor()
    }

    func setSurfaceBackgroundColor(_ color: UIColor) {
        surface.backgroundColor = color
    }

    func configure(ids: [String], enabled: Bool) {
        if self.ids != ids {
            self.ids = ids; firstY = nil; lastY = nil
            firstProbe = nil; lastProbe = nil
        }
        self.enabled = enabled && !ids.isEmpty
        requestLayout()
    }

    func stop() {
        enabled = false
        observations.removeAll()
        surface.removeFromSuperview()
        scroll = nil
    }

    func report(_ view: UIView, edge: Edge) {
        guard view.window != nil else { return }
        var parent = view.superview
        while let p = parent, !(p is UIScrollView) { parent = p.superview }
        guard let sv = parent as? UIScrollView else { return }
        if scroll !== sv {
            observations.removeAll(); surface.removeFromSuperview()
            scroll = sv
            sv.addSubview(surface)
            observations = [
                sv.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.layoutTitle() }
                },
                sv.observe(\.contentSize, options: [.new]) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.requestLayout() }
                }
            ]
        }
        switch edge {
        case .header: headerProbe = view
        case .first: firstProbe = view
        case .last: lastProbe = view
        }
        requestLayout()
    }

    private func requestLayout() {
        guard !queued else { return }; queued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }; self.queued = false; self.layoutTitle()
        }
    }

    // Pure clamp: natural flow -> pinned -> pushed out by the section bottom.
    static func titleY(natural: CGFloat, viewport: CGFloat, bottom: CGFloat, height: CGFloat) -> CGFloat {
        min(max(natural, viewport), bottom - height)
    }

    private func layoutTitle() {
        guard let scroll else { return }
        // [T-pinned-section-collapse] A folded bucket has no members, so the
        // first/last probes that give this overlay its bounds are stale at
        // best: hide the sticky copy and let the real SwiftUI header (with
        // its right-pointing chevron) be the visible one.
        guard enabled, !PinnedSectionState.isCollapsedNow else { surface.isHidden = true; return }
        if let h = headerProbe, h.window != nil, h.isDescendant(of: scroll) {
            // Use the supplementary container's height, not just the Text's
            // glyph box: this preserves the native section header spacing.
            var container: UIView = h
            var p = h.superview
            while let v = p, v !== scroll {
                if (v is UICollectionReusableView && !(v is UICollectionViewCell)) || v is UITableViewHeaderFooterView {
                    container = v; break
                }
                p = v.superview
            }
            if container.bounds.height > 0 { headerHeight = container.bounds.height }
            labelX = max(12, h.convert(h.bounds, to: scroll).minX)
        }
        if let v = firstProbe, v.window != nil, v.isDescendant(of: scroll) {
            firstY = v.convert(v.bounds, to: scroll).minY
        }
        if let v = lastProbe, v.window != nil, v.isDescendant(of: scroll) {
            lastY = v.convert(v.bounds, to: scroll).maxY
        }
        // Offscreen probes may be recycled; retain the last CONTENT-space
        // boundary, not a viewport-space snapshot. New rows remeasure it.
        guard let firstY else { surface.isHidden = true; return }
        let viewport = scroll.contentOffset.y + scroll.adjustedContentInset.top
        let y = Self.titleY(natural: firstY - headerHeight, viewport: viewport,
                            bottom: lastY ?? .greatestFiniteMagnitude, height: headerHeight)
        surface.isHidden = y + headerHeight <= viewport || y >= scroll.contentOffset.y + scroll.bounds.height
        surface.frame = CGRect(x: 0, y: y, width: scroll.bounds.width, height: headerHeight)
        label.text = AppLocalized("Pinned")
        let fontSize = UIFont.preferredFont(forTextStyle: .subheadline).pointSize
        label.font = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
        label.frame = CGRect(x: labelX, y: 0, width: max(0, surface.bounds.width - labelX - 16), height: headerHeight)
        // [T-sidebar-title-glyph-removal] The gutter glyph is gone, so the
        // sticky copy draws NOTHING left of `labelX` any more: both bucket
        // titles start exactly at the SwiftUI header's text edge, and the
        // handover between the two copies is a pure cross-fade of the same
        // title at the same x. `label.frame` above was never touched by the
        // glyph (it hung outside the layout flow), which is why removing it
        // moves nothing.
        // [T-pinned-section-collapse] Chevron right after the title, matching
        // the SwiftUI header's 4pt spacing and 11pt glyph.
        let titleWidth = min(label.intrinsicContentSize.width,
                             max(0, surface.bounds.width - labelX - 30))
        let chevronSize: CGFloat = 11
        chevron.frame = CGRect(x: labelX + titleWidth + 4,
                               y: (headerHeight - chevronSize) / 2,
                               width: chevronSize, height: chevronSize)
        chevron.transform = CGAffineTransform(rotationAngle: chevronAngle)
        // Keep the title in front of newly inserted rows; scrollView still
        // receives all taps and drops through this noninteractive surface.
        scroll.bringSubviewToFront(surface)
    }
}

/// [T-pinned-section-collapse] Fold state of the "置顶" bucket.
///
/// A tiny store instead of a `ContentView` @State on purpose. The pinned
/// bucket collapses through the NATIVE ACCORDION's own display-link motion —
/// the same 0.25s reveal a folder card gets — and that motion is driven by
/// `NativeAccordionController`, which can only react to a change it can see.
/// Keeping the flag here means:
///   • the header row re-renders its chevron on its own (`@ObservedObject`),
///   • the accordion observes `didChange` and animates the section height,
///   • `ContentView`'s body never rebuilds its grouping for a pure fold, so
///     the sidebar memo and the row identities stay exactly as they were.
///
/// Persisted like the folder accordion, never synced.
@MainActor
final class PinnedSectionState: ObservableObject {
    static let shared = PinnedSectionState()
    /// Non-isolated because `isCollapsedNow` (below) reads it from code that
    /// must stay callable off the SwiftUI actor path.
    nonisolated static let defaultsKey = "pinnedSectionCollapsed"
    static let didChange = Notification.Name("PinnedSectionStateDidChange")

    @Published private(set) var isCollapsed: Bool

    /// Thread-safe, actor-free read for call sites that are not views (the
    /// accordion's geometry code runs on the main thread anyway, but a plain
    /// `UserDefaults` read keeps those paths free of actor hops).
    nonisolated static var isCollapsedNow: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }

    private init() {
        isCollapsed = Self.isCollapsedNow
    }

    func toggle() {
        let next = !isCollapsed
        isCollapsed = next
        UserDefaults.standard.set(next, forKey: Self.defaultsKey)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}

/// [T-sidebar-recent-section] Fold state of the "最近" bucket.
///
/// A byte-for-byte sibling of `PinnedSectionState`: same tiny store, same
/// persisted-key discipline, same `didChange` contract. Both buckets are date
/// buckets that fold through the native accordion's reveal motion, so the
/// accordion has to be able to observe them WITHOUT rebuilding the grouping —
/// hence a store outside `ContentView`'s @State.
@MainActor
final class RecentSectionState: ObservableObject {
    nonisolated static let defaultsKey = "unreadSectionCollapsed"
    nonisolated static let didChange = Notification.Name("RecentSectionStateDidChange")
    nonisolated static var isCollapsedNow: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }

}

// [T-sidebar-title-glyph-removal] The leading-glyph geometry block used to live
// here: a 10pt symbol (a pin, and for 最近 a clock) drawn in a 14pt leading
// gutter as an out-of-flow overlay. Both date-bucket titles now carry NO
// leading glyph at all — the user asked for exactly that — so the geometry had
// no reader left and was deleted with them. The titles' x is unchanged: the
// glyph was always an overlay at a negative offset, never an HStack member, so
// nothing about the text's own layout depended on it. What remains of each
// header row is exactly [title][chevron], plus the Recent bucket's unread
// counter between them, and the sticky UIKit copy paints the same.

/// The pinned bucket's header row: title, and the chevron that folds the
/// bucket. Its own view so the chevron tracks `PinnedSectionState` without
/// `ContentView` observing the flag.
///
/// [T-sidebar-title-glyph-removal] No leading glyph any more: the pin that used
/// to hang in the gutter is gone, and the title is still the row's first
/// element at the same x it always had.
struct PinnedSectionHeaderRow: View {
    let label: String
    /// False in a result set: the bucket there is the search result list, so
    /// the chevron would fold away exactly what matched (same rule the folder
    /// cards follow — no fold chevron in results).
    var folds: Bool = true
    @ObservedObject private var state = PinnedSectionState.shared
    @Environment(\.appTheme) private var appTheme

    var body: some View {
        HStack(spacing: 4) {
            // Bucket labels are English keys; localize at display only.
            Text(LocalizedStringKey(label))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(appTheme.textSecondary)
            if folds {
                // Same chevron language as the folder cards: down while the
                // chats are on screen, pointing right once they are folded.
                // Scope the animation strictly to the chevron glyph so the
                // header title never participates in layout/position/opacity
                // transitions during expand or collapse.
                Image(minisSymbol: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(appTheme.textTertiary)
                    .rotationEffect(.degrees(state.isCollapsed ? -90 : 0))
                    .animation(.spring(response: 0.36, dampingFraction: 0.96), value: state.isCollapsed)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { if folds { state.toggle() } }
        .textCase(nil)
        .accessibilityAddTraits(folds ? .isButton : [])
    }
}

/// Rows of the pinned bucket for the plain-List paths (search results,
/// multi-select, iPad/Mac sidebar). The native accordion animates its own
/// collapse, but a `List` has no reveal concept — there the rows simply have
/// to stop being rows — and the fold flag lives outside `ContentView`, so the
/// decision needs an observing wrapper of its own.
struct PinnedBucketRows<Rows: View>: View {
    @ObservedObject private var state = PinnedSectionState.shared
    /// True only for the pinned bucket, and only where folding applies.
    let active: Bool
    @ViewBuilder var rows: () -> Rows

    var body: some View {
        if active && state.isCollapsed {
            EmptyView()
        } else {
            rows()
        }
    }
}

/// [T-sidebar-recent-unread-badge] The red counter beside the "最近" title —
/// the official header reads 最近 (1).
///
/// A COUNT, not a dot: it is the number of unread chats the bucket currently
/// lists, computed by the caller from `SessionBadgeStore.unreadSessionIds` and
/// the bucket's own ids (`RecentSectionPlanner.unreadCount`). Nothing here
/// remembers a number, so opening one chat (the existing mark-read path) or
/// "全部已读" moves it on the next pass. Zero never reaches this view — the
/// caller hides it.
struct RecentUnreadBadge: View {
    let count: Int
    @Environment(\.appTheme) private var appTheme

    var body: some View {
        // `verbatim`: this is a number, not a translatable sentence.
        Text(verbatim: count > 99 ? "99+" : "\(count)")
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            // One digit reads as a circle (18pt), three as a pill — the
            // official shape, and it keeps the header's height at 18pt either
            // way so a 32pt label slot never grows.
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Capsule().fill(appTheme.isDefault ? Color.red : appTheme.danger))
            // Non-localized on purpose: the visible text is the number, and
            // the header is announced with it.
            .accessibilityLabel(Text(verbatim: "\(count) unread"))
    }
}

/// [T-sidebar-recent-section] The "最近" bucket's header row: the title, the
/// unread counter, the fold chevron, and "全部已读" on the right.
///
/// [T-sidebar-title-glyph-removal] No leading glyph: the clock that used to
/// hang in the gutter is gone, and the title is still the row's first element
/// at the same x — it was never an HStack member, so nothing moved.
///
/// Deliberately a TWIN of `PinnedSectionHeaderRow`: same title `Text`, same
/// `.subheadline.weight(.semibold)`, same 4pt gap, same 11pt chevron, same
/// 0.25s fold animation — so "最近" and "置顶" share one text edge by
/// construction rather than by eye.
struct RecentSectionHeaderRow: View {
    let label: String
    /// [T-sidebar-recent-unread-badge] Unread chats currently listed in the
    /// bucket. 0 hides BOTH the badge and "全部已读": there is nothing to mark
    /// read, and a control that looks live but does nothing is worse than no
    /// control. Fed from the store every pass — this view owns no counter.
    var unreadCount: Int = 0
    /// False in a result set (see `PinnedSectionHeaderRow.folds`).
    var folds: Bool = true
    /// "全部已读". Optional so a caller with nothing to clear (and the UIKit
    /// fixture) renders the header without the button.
    var markAllRead: (() -> Void)? = nil
    @ObservedObject private var state = UnreadSectionModel.shared
    @Environment(\.appTheme) private var appTheme

    var body: some View {
        HStack(spacing: 4) {
            // THE FOLD TAP AREA: title + badge + chevron, stretched over all
            // the width left of the button. The tap lives on this CHILD rather
            // than on the whole row precisely so it cannot overlap "全部已读":
            // the button is a SIBLING, not something inside the tappable
            // region, so neither control has to win a gesture race.
            HStack(spacing: 4) {
                // Bucket labels are English keys; localize at display only.
                Text(LocalizedStringKey(label))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(appTheme.textSecondary)
                if unreadCount > 0 {
                    RecentUnreadBadge(count: unreadCount)
                }
                if folds {
                    Image(minisSymbol: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(appTheme.textTertiary)
                        .rotationEffect(.degrees(state.isCollapsed ? -90 : 0))
                        .animation(.spring(response: 0.36, dampingFraction: 0.96), value: state.isCollapsed)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { if folds { state.toggleCollapsed() } }

            if let markAllRead, unreadCount > 0 {
                Button(action: markAllRead) {
                    Text("Mark All as Read")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(appTheme.controlTint)
                        .lineLimit(1)
                        // NO vertical padding on purpose: the row's height must
                        // stay the title's own (~20pt), or "最近" would be a
                        // few points taller than "置顶" everywhere the header is
                        // laid out by content (the iPad split list) instead of
                        // by the accordion's fixed 32pt slot. `contentShape`
                        // still makes the whole word tappable.
                        .padding(.leading, 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Mark All as Read"))
            }
        }
        .textCase(nil)
        .accessibilityAddTraits(folds ? .isButton : [])
    }
}

/// [T-sidebar-recent-section] Rows of the Recent bucket for the plain-List
/// paths — same contract as `PinnedBucketRows`, different flag.
struct RecentBucketRows<Rows: View>: View {
    @ObservedObject private var state = UnreadSectionModel.shared
    let active: Bool
    @ViewBuilder var rows: () -> Rows

    var body: some View {
        if active && state.isCollapsed {
            EmptyView()
        } else {
            rows()
        }
    }
}

struct PinnedBoundaryProbe: UIViewRepresentable {
    let owner: StablePinnedTitle
    let edge: StablePinnedTitle.Edge?
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ v: Probe, context: Context) {
        v.owner = owner; v.edge = edge; v.report()
    }
    final class Probe: UIView {
        weak var owner: StablePinnedTitle?
        var edge: StablePinnedTitle.Edge?
        override func didMoveToWindow() { super.didMoveToWindow(); report() }
        override func layoutSubviews() { super.layoutSubviews(); report() }
        func report() { if let edge { owner?.report(self, edge: edge) } }
    }
}
