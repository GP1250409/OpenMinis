import SwiftUI

extension ContentView {
    /// Keep the Recent/Pinned capsule active during search (both empty-query
    /// search bar open and active typing); only multi-select replaces top bar chrome.
    var usesRecentPinnedCapsule: Bool {
        recentPinnedCapsuleEnabled && !isSelecting
    }

    var recentPinnedCapsuleData: RecentPinnedCapsuleData {
        guard recentPinnedCapsuleEnabled else { return RecentPinnedCapsuleData() }
        let snapshot = unreadSection.snapshot
        // Full mirror projection, independent of folding/paging and the old
        // above-fold threshold. Never subtract mirrored ids from dated/folder rows.
        let partition = Self.partitionUnread(
            list: sessions, folders: folders, snapshot: snapshot,
            searchActive: false, enabled: unreadSection.isEnabled,
            maxVisible: unreadSection.maxVisible, collapsed: false, showAll: true)
        let byId = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func item(_ session: ChatSession, source: UnreadPartition.Source,
                  dimmed: Bool = false, running: Bool = false) -> RecentPinnedCapsuleItem {
            RecentPinnedCapsuleItem(
                id: session.id, title: session.title ?? "", subtitle: session.lastMessage,
                category: session.category, isUnread: sidebarBadgeStore.hasUnread(for: session.id),
                isRunning: running || sessionIsRunning(session.id), isDimmed: dimmed,
                source: source, updatedAt: session.updatedAt)
        }
        let recent = (partition.section?.rows ?? []).compactMap { row -> RecentPinnedCapsuleItem? in
            guard let session = byId[row.id], !session.isChild else { return nil }
            return item(session, source: row.source, dimmed: row.isRead, running: row.isRunning)
        }
        let folderById = Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        let pinned = sessions.filter { !$0.isChild && $0.isPinned && seen.insert($0.id).inserted }
            .sorted {
                if $0.pinnedAt != $1.pinnedAt { return ($0.pinnedAt ?? .distantPast) > ($1.pinnedAt ?? .distantPast) }
                return $0.id < $1.id
            }.map { session in
                let source: UnreadPartition.Source
                if let fid = session.folderId, let folder = folderById[fid] {
                    source = .folder(id: fid, name: folder.name)
                } else { source = .pinned }
                return item(session, source: source)
            }
        return RecentPinnedCapsuleData(recentItems: recent, pinnedItems: pinned,
                                       recentUnreadCount: partition.section?.totalUnread ?? 0)
    }

    /// Whether the Home navigation bar's `.principal` slot hosts the
    /// Recent/Pinned capsule in place of the `"Minis"` title.
    var showsNavBarRecentPinnedCapsule: Bool {
        usesRecentPinnedCapsule && didInitialLoad && !recentPinnedCapsuleData.isEmpty
    }

    /// Whether clickable Tailscale / proxy status pills should appear directly
    /// below the Home nav bar (only while the Recent/Pinned capsule occupies
    /// `.principal` and hides the inline title pills).
    var showsBelowNavNetworkBadges: Bool {
        showsNavBarRecentPinnedCapsule && hasActiveNetworkStatusBadges
    }

    var recentPinnedCapsuleInset: CGFloat {
        // The capsule itself lives directly inside the Home navigation bar's
        // `.principal` slot (`slotHeight == 0`). When Tailscale or a routed
        // proxy is active alongside the capsule, reserve a compact strip below
        // the bar so clickable status pills never collide with the list, top
        // pull-search bar, or the floating expanded-folder mini-bar.
        let _ = compact40ptChromeEnabled
        let capsuleSlot = usesRecentPinnedCapsule && !recentPinnedCapsuleData.isEmpty
            ? RecentPinnedCapsuleMetrics.slotHeight : 0
        let networkBadgeSlot = showsBelowNavNetworkBadges
            ? NetworkStatusBadges.belowNavSlotHeight : 0
        return capsuleSlot + networkBadgeSlot
    }

    func capsuleAdjustedGroups(_ groups: [SidebarGroup]) -> [SidebarGroup] {
        // Keep Recent/Pinned buckets hidden when the search bar opens with an
        // empty query, while still surfacing matching standalone Pinned chats
        // once an active search query (`isSearching`) filters the list.
        guard usesRecentPinnedCapsule && !isSearching else { return groups }
        return groups.filter { group in
            !group.isUnreadSection && !(group.folderId == nil && group.label == "Pinned")
        }
    }

    func recentPinnedFullListSheet(route: RecentPinnedListRoute) -> some View {
        let data = recentPinnedCapsuleData
        configureCapsuleMenuActions()
        return NavigationStack {
            RecentPinnedFullListView(
                initialTab: route.initialTab,
                recentItems: data.recentItems, pinnedItems: data.pinnedItems,
                recentUnreadCount: data.recentUnreadCount,
                resolveSession: { sessionForRow($0) },
                onSelectSession: { id in
                    // The sheet's onDismiss owns navigation, not the row's
                    // dismissal animation. This works for stack and split.
                    pendingCapsuleSessionId = id
                    recentPinnedListRoute = nil
                },
                onMarkAllRead: { markAllSessionsRead() },
                menuActions: capsuleMenuActions)
        }
        .modifier(HomeWallpaperTintEnvironmentModifier())
        .modifier(LiquidGlassSheetChrome(
            installsTopFeather: true,
            usesPageBackgroundFeather: true,
            usesHomeWallpaperFeather: true
        ))
    }

    private func configureCapsuleMenuActions() {
        capsuleMenuActions.handler = { [self] action in
            switch action {
            case .editTitle, .moveToFolder, .delete, .exportJSON, .exportText, .select:
                // Defer sheet-presenting or Home-mode actions until this sheet
                // finishes dismissing so UIKit never drops a nested presentation.
                pendingCapsuleMenuAction = action
                recentPinnedListRoute = nil
            default:
                menuActions.send(action)
            }
        }
    }

    func finishRecentPinnedListDismissal() {
        if let action = pendingCapsuleMenuAction {
            pendingCapsuleMenuAction = nil
            menuActions.send(action)
            return
        }
        guard let id = pendingCapsuleSessionId else { return }
        pendingCapsuleSessionId = nil
        guard sessionForRow(id) != nil else { return }
        openSession(id)
        Self.closeListDrawer(drawer: $splitListIsDrawer, stored: $storedColumnVisibility,
                             reason: "capsule chat chosen")
    }
}
