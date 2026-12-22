import SwiftUI
import UIKit

extension ContentView {
    var nativeAccordionSidebar: AnyView {
        let _ = compact40ptChromeEnabled
        let _ = compact40ptIconEnabled
        let groups = capsuleAdjustedGroups(groupedSessionIDs(filteredSessions)).filter { !$0.isUnreadSection || $0.showsUnreadHeader }
        // Normal (non-search) rows have exactly two single-line texts and a
        // 44pt icon. Calculate their invariant height without instantiating
        // thousands of SessionRow views. Search snippets retain the old List.
        let title = UIFont.systemFont(ofSize: accordionFontSettings.scaledApp(16), weight: .semibold).lineHeight
        let subtitle = UIFont.systemFont(ofSize: accordionFontSettings.scaledApp(14)).lineHeight
        let rowHeight = CompactSidebarRowMetrics.sessionHeight(title: title, subtitle: subtitle)
        let folderRowHeight = CompactSidebarRowMetrics.folderMemberHeight(title: title, subtitle: subtitle)
        let items: [AccordionRenderSection] = groups.enumerated().map { index, group in
            var group = group
            group.hiddenMatchCount = group.accordionHiddenCount
            let folder = group.folderId != nil
            var members = folder ? group.accordionMemberIDs : group.ids
            // The extra slot is local to the collection. Never resolve it as a session.
            if group.hiddenMatchCount > 0 || group.unreadHiddenCount > 0 {
                members.append("__mod_more__:" + group.id)
            }
            let hasLabel = folder ? group.showsGroupsHeader
                // [T-sidebar-recent-section] Both labelled date buckets keep
                // their 32pt label slot even when they are the first section —
                // Recent is always index 0, and a zero-height label would drop
                // its clock/title/chevron row entirely.
                : (group.showsUnreadHeader || index > 0 || group.label == "Pinned" || group.label == "Recent")
            return AccordionRenderSection(group: group, members: members,
                geometry: AccordionSectionGeometry(id: group.id, folderID: group.folderId,
                    count: members.count, rowHeight: folder ? folderRowHeight : rowHeight,
                    labelHeight: hasLabel ? CompactSidebarRowMetrics.sectionLabelHeight : 0,
                    headerHeight: folder ? CompactSidebarRowMetrics.folderHeaderHeight : 0,
                    footerHeight: folder ? CompactSidebarRowMetrics.folderFooterGap : 0,
                    rowSpacing: folder ? CompactSidebarRowMetrics.folderMemberSpacing : CompactSidebarRowMetrics.sessionRowSpacing,
                    cardSideInset: CompactSidebarRowMetrics.folderSideInset,
                    cardTopInset: CompactSidebarRowMetrics.folderOuterGap,
                    lastMemberBottomInset: CompactSidebarRowMetrics.memberPreviewInset(compact: true)))
        }
        return AnyView(
            FloatingSidebarSurface {
                NativeAccordionList(
                    sections: items,
                    viewport: accordionViewport,
                    bottomInset: stackBottomClearance,
                    topSearchBarEnabled: sidebarTopSearchBarEnabled && !isSelecting,
                    topSearchActive: showSearchBar,
                    topSearchBridge: sidebarTopSearchBridge,
                    topAccessoryInset: recentPinnedCapsuleInset,
                    topContentPadding: recentPinnedCapsuleInset > 0 ? 0 : CompactSidebarRowMetrics.listTopPadding,
                    ownsLegacyTopFeather: usesIdleNativeSidebar,
                    toggle: { id in toggleFolderCollapsed(id) },
                    render: { group, index, role in
                        nativeAccordionCell(group, index: index, role: role)
                    },
                    onDelete: { sid in menuActions.send(.delete(sid)) },
                    dismissDeleteSwipe: !navigationPath.isEmpty || activeToolSheet != nil || showTerminal
                        || recentPinnedListRoute != nil || sessionToDelete != nil || showSearchBar
                )
                .opacity(didInitialLoad ? 1 : 0)
                .overlay { if didInitialLoad, filteredSessions.isEmpty { emptyState } }
            } controls: {
                EmptyView()
            }
        )
    }

    private func nativeAccordionCell(_ group: SidebarGroup, index: Int, role: AccordionCellRole) -> AnyView {
        switch role {
        case .label:
            return AnyView(
                HStack {
                    if group.isUnreadSection && UnreadPartition.mode == .recent {
                        RecentSectionHeaderRow(label: "Recent", unreadCount: group.unreadTotal,
                                               markAllRead: { markAllSessionsRead() })
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(dropTargetFolderId == Self.dateHeaderDropKey("Recent") ? Color(NagramOpticsThemeBridge.controlTintColor()).opacity(0.18) : Color.clear)
                            )
                            .background {
                                FolderDropZone(role: .dateHeader(key: Self.dateHeaderDropKey("Recent")))
                                    .padding(FolderDropZone.headerBleed)
                            }
                    } else if group.isUnreadSection {
                        unreadHeaderRow(group)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(dropTargetFolderId == Self.dateHeaderDropKey("Recent") ? Color(NagramOpticsThemeBridge.controlTintColor()).opacity(0.18) : Color.clear)
                            )
                            .background {
                                FolderDropZone(role: .dateHeader(key: Self.dateHeaderDropKey("Recent")))
                                    .padding(FolderDropZone.headerBleed)
                            }
                    } else if group.folderId != nil {
                        Text("Groups").font(.subheadline.weight(.semibold)).foregroundStyle(Color(NagramOpticsThemeBridge.secondaryTextColor()))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background { FolderDropZone(role: .catcher).padding(FolderDropZone.headerBleed) }
                    } else {
                        sectionHeader(index: index, group: group)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 22)
                .padding(.trailing, 16)
                .padding(.bottom, CompactSidebarRowMetrics.sectionLabelBottomPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .background(StickySectionLabelBackdrop())
            )
        case .folder:
            return AnyView(folderSectionHeader(group, nativeAccordion: true))
        case .member(let row):
            guard group.ids.indices.contains(row) else { return AnyView(EmptyView()) }
            let id = group.ids[row]
            if row == group.ids.count - 1, id == "__mod_more__:" + group.id {
                if group.unreadHiddenCount > 0 { return AnyView(UnreadShowMoreRow(hiddenCount: group.unreadHiddenCount)) }
                if group.hiddenMatchCount > 0 {
                    return AnyView(folderShowMoreRow(group).background(FolderMemberRowBackground(isLast: true, compactSidebar: true)))
                }
            }
            return AnyView(
                // The row paints its own background (inside the context-menu
                // preview); nothing is added around it here.
                // [T-sidebar-recent-section] A read-but-recent Recent row is
                // drawn dim; every other bucket's group has an EMPTY dimmedIds
                // set, so this is opacity 1 there.
                accordionSessionRow(id, group: group, row: row)
                    .opacity(group.isDimmed(id) ? RecentSectionPlanner.dimOpacity : 1)
            )
        }
    }

    private func accordionSessionRow(_ id: String, group: SidebarGroup, row: Int) -> SessionStackRow {
        var session = stackRow(id, group: group, compactSidebar: true)
        if group.folderId != nil && row < group.ids.count - 1 {
            session.folderSpacingAfter = CompactSidebarRowMetrics.folderMemberSpacing
        }
        return session
    }
}

/// Transparent backdrop for sticky date/group labels ("置顶", "最近", "本月", "Groups")
/// under Liquid Glass so scrolling session rows pass visibly beneath and into the
/// feathered top navigation bar without a gray or opaque divider strip. Falls back
/// to the active theme page background when Liquid Glass is disabled or Reduce
/// Transparency is enabled.
private struct StickySectionLabelBackdrop: View {
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0
    @Environment(\.appTheme) private var appTheme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var usesTransparentStickyLabel: Bool {
        if NagramOpticsThemeBridge.hasActiveHomeWallpaper() { return true }
        guard !reduceTransparency else { return false }
        if #available(iOS 26.0, *) { return true }
        return liquidGlassEnabled
    }

    var body: some View {
        let _ = colorScheme
        let _ = wallpaperId
        let _ = homeWallpaperEnabled
        let _ = wallpaperDimPercent
        (usesTransparentStickyLabel
            ? Color.clear
            : (appTheme.isDefault ? Color(NagramOpticsThemeBridge.fallbackPageBackground()) : appTheme.pageBg))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
