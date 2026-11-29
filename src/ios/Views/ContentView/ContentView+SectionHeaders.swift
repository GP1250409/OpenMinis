//
//  ContentView+SectionHeaders.swift
//  Minis - home screen (session list, navigation, settings entry)
//
//  ContentView, section headers: the multi-select row, date and folder section
//  headers (folder card, collapse, menu), folder picker items, and folder
//  actions (new chat in a folder, delete a folder with its sessions).
//
//  Map of the ContentView files: ContentView/ContentView.swift.
//

import SwiftUI

/// Folder card long-press menu: uses `LiquidGlassPopoverMenu` on iOS 16–25
/// when legacy Liquid Glass is enabled, and native `.contextMenu` on iOS 26+
/// or when Liquid Glass is OFF.
private struct FolderHeaderContextMenuModifier<NativeMenu: View>: ViewModifier {
    let isExpanded: Bool
    let buildGlassSections: () -> [LiquidGlassMenuSection]
    @ViewBuilder let nativeMenu: () -> NativeMenu
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true

    private var usesLegacyGlassMenu: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassEnabled
    }

    func body(content: Content) -> some View {
        if usesLegacyGlassMenu {
            content
                .modifier(LiquidGlassLongPressMenuModifier(buildSections: buildGlassSections))
        } else {
            content
                .contentShape(.contextMenuPreview, FolderCardPreviewShape(expanded: isExpanded))
                .contextMenu {
                    nativeMenu()
                }
        }
    }
}

extension ContentView {
    // MARK: - Selectable Row

    func selectableRow(_ session: ChatSession) -> some View {
        Button {
            if selectedIds.contains(session.id) {
                selectedIds.remove(session.id)
            } else {
                selectedIds.insert(session.id)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selectedIds.contains(session.id) ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(selectedIds.contains(session.id) ? Color.accentColor : Color(UIColor.tertiaryLabel))
                SessionRow(session: session)
            }
            .padding(.leading, 16)
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .listRowSeparatorTint(.clear)
    }

    // MARK: - Section Header

    @ViewBuilder
    func sectionHeader(index: Int, group: SidebarGroup) -> some View {
        if isSelecting {
            let groupIds = Set(group.ids)
            let allSelected = !groupIds.isEmpty && groupIds.isSubset(of: selectedIds)
            Button {
                if allSelected {
                    selectedIds.subtract(groupIds)
                } else {
                    selectedIds.formUnion(groupIds)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: allSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18))
                        .foregroundStyle(allSelected ? Color.accentColor : Color(UIColor.tertiaryLabel))
                    // group.label is a stable English key (used for logic like
                    // == "Pinned"); localize only at display via LocalizedStringKey.
                    // Folder names are user data — render verbatim, not as a key.
                    if group.folderId != nil {
                        Text(group.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                    } else {
                        Text(LocalizedStringKey(group.label))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                    }
                }
                .textCase(nil)
            }
            .buttonStyle(.plain)
        } else if index > 0 || group.label == "Pinned" || group.label == "Recent" {
            Group {
                // [T-sidebar-recent-section] "最近": title + unread counter +
                // chevron, laid out exactly like the pinned row's title so both
                // bucket titles keep one shared x (see RecentSectionHeaderRow).
                // [T-sidebar-title-glyph-removal] Neither bucket shows a glyph
                // in front of its title.
                if group.label == "Recent", group.folderId == nil {
                    // [T-sidebar-recent-unread-badge] The badge and "全部已读"
                    // read the SAME live source — the store's unread set
                    // projected onto this bucket's rows — so the number cannot
                    // drift from the rows behind it and drops to zero the
                    // moment they are read. Both stay correct while the bucket
                    // is folded: folding hides the rows, not the ids.
                    RecentSectionHeaderRow(label: group.label,
                                           unreadCount: recentUnreadCount(group),
                                           folds: !isSearching,
                                           markAllRead: { markAllSessionsRead() })
                } else if group.label == "Pinned", group.folderId == nil {
                    // [T-pinned-section-collapse] The first of the two date
                    // buckets that fold (see the Recent row above): pin +
                    // title + chevron, tap anywhere on the row.
                    // Official Minis shows exactly this flat row, so the bucket
                    // stays a header — a card would put a container around
                    // something that is not a folder.
                    PinnedSectionHeaderRow(label: group.label, folds: !isSearching)
                } else {
                    HStack(spacing: 4) {
                        // group.label stays an English key for logic;
                        // LocalizedStringKey resolves the display string.
                        Text(LocalizedStringKey(group.label))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                    }
                    .textCase(nil)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(dropTargetFolderId == "" ? Color.accentColor.opacity(0.18) : Color.clear)
            )
            // Dropping on a date-bucket header moves the sessions OUT of any
            // folder — the drag gesture works both directions, otherwise
            // moving out would still require a trip through the menu.
            .dropDestination(for: String.self) { sessionIds, _ in
                Task { @MainActor in
                    await ChatStore.shared.setFolder(nil, forSessions: sessionIds)
                    refreshSessionList()
                }
                return true
            } isTargeted: { over in
                if over {
                    dropTargetFolderId = ""
                } else if dropTargetFolderId == "" {
                    dropTargetFolderId = nil
                }
            }
        }
    }

    // MARK: - [T-sidebar-recent-unread-badge] 最近 bucket: unread counter + 全部已读

    /// Unread chats shown in this "最近" bucket right now.
    ///
    /// Derived, never stored: the store's LIVE unread set ∩ the bucket's own
    /// ids. That is what makes the header react to every existing mark-read
    /// path (opening a chat removes its `.unread` badge; so does "全部已读")
    /// without a second counter that could disagree with the rows.
    ///
    /// `group.ids` is intact while the bucket is FOLDED (folding removes rows,
    /// not membership), so a collapsed 最近 still reports how many unread
    /// conversations are hidden inside it — which is exactly when the number
    /// matters most.
    func recentUnreadCount(_ group: SidebarGroup) -> Int {
        RecentSectionPlanner.unreadCount(ids: group.ids,
                                         unread: sidebarBadgeStore.unreadSessionIds)
    }

    /// [T-sidebar-recent-unread-badge] "全部已读".
    ///
    /// Uses ONLY the app's existing mark-read primitive — the very call that
    /// runs when a chat is opened (`SessionBadgeStore.remove(.unread,…)`) — on
    /// every session currently carrying the `.unread` hint. It clears a
    /// transient UI badge and nothing else: no message is deleted, no session
    /// body/updatedAt is rewritten, no `.paused` or other queued state is
    /// touched (that would need `clearAll(for:)`, which this deliberately does
    /// NOT use), and nothing is persisted beyond the store's own "unread is
    /// transient" rule.
    ///
    /// Every unread session is cleared, not only the ones the 3/5/10 cap
    /// currently lists: the button says "all", and a capped bucket can hold
    /// fewer rows than there are unread chats. The badge then reads 0 and
    /// disappears together with the button.
    func markAllSessionsRead() {
        let unread = sidebarBadgeStore.unreadSessionIds
        guard !unread.isEmpty else { return }
        for id in unread {
            sidebarBadgeStore.remove(.unread, for: id)
        }
        AppLogger(category: "SessionBadgeStore").info(
            "[BadgeMarkAll] cleared=\(unread.count) source=sidebar-recent-header")
    }

    /// Display aggregates for the Move-to-Group picker rows: the same
    /// composed icon glyphs and member count the home group card shows, plus
    /// the subtitle context — the folder's description when one is set,
    /// otherwise the newest member's title (mirroring the card's summary).
    /// Computed once per sheet presentation, not per row.
    ///
    /// [T-folder-picker-recency] Ordered most recently active first
    /// (`FolderPickerOrder`), so the group a session most likely belongs in is
    /// at the top. Only this picker is reordered; the home list keeps its own
    /// group order.
    func folderPickerItems() -> [FolderPickerSheet.FolderItem] {
        let byFolder = Dictionary(grouping: sessions.filter { $0.folderId != nil },
                                  by: { $0.folderId! })
        var activity: [String: Date] = [:]
        let items = folders.map { folder in
            let m = (byFolder[folder.id] ?? []).sorted { $0.updatedAt > $1.updatedAt }
            activity[folder.id] = FolderPickerOrder.lastActive(
                folderUpdatedAt: folder.updatedAt, folderCreatedAt: folder.createdAt,
                newestMemberUpdatedAt: m.first?.updatedAt)
            // Top-4 member category glyphs by recency — same rule as
            // groupedSessionIDs, so the picker icon matches the home card.
            let glyphs = m.prefix(4).map {
                let icon = sessionCategoryIcon(for: $0.category)
                return FolderGlyph(systemName: icon.systemName, color: icon.color)
            }
            let desc = folder.desc?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return FolderPickerSheet.FolderItem(
                folder: folder,
                glyphs: glyphs,
                count: m.count,
                subtitle: desc.isEmpty ? m.first?.title : desc,
                subtitleSessionId: desc.isEmpty ? m.first?.id : nil)
        }
        return FolderPickerOrder.byRecentActivity(items) { activity[$0.folder.id] ?? .distantPast }
    }

    /// Folder section header: composed icon + name + count + collapse chevron,
    /// with the collapsed-state status passthrough (running / paused / unread).
    ///
    /// The status badges appear ONLY when collapsed: expanded members carry
    /// their own indicators, and duplicating them in the header would leave
    /// the user guessing which row a header "!" refers to. Collapsing is what
    /// hides the members' state — that's exactly when a proxy is needed.
    /// Folder card mirroring SessionRow's frame — same 44pt icon circle, same
    /// title/subtitle stack, same trailing date column — so a folder reads as
    /// the same species of thing as a session. Only the content differs:
    /// composed member-glyph icon, folder name, and a "N chats · latest
    /// title" summary where a session shows its last message.
    /// `scrollProxy` is forwarded to `toggleFolderCollapsed` so an expand can
    /// re-anchor this header after the accordion removes the previously-open
    /// folder's rows ([T-ios-folder-accordion-scroll-anchor]).
    func folderSectionHeader(_ group: SidebarGroup, scrollProxy: ScrollViewProxy? = nil,
                             nativeAccordion: Bool = false) -> some View {
        // Content + onTapGesture instead of a Button: the Button's own
        // long-press handling raced the contextMenu recognizer on some
        // platforms (long-press on the card did not reliably pop the menu).
        // With a bare tap gesture the long-press belongs to the contextMenu
        // alone; the accessibility action keeps the card activatable for
        // AX clients and the debug tap harness.
        HStack(spacing: 8) {
                FolderComposedIcon(glyphs: group.glyphs)
                    // Same overlay corners as SessionRow: spinner ring for
                    // running, bottom-trailing badge for paused, top-trailing
                    // red dot for unread — the symbols the user already knows
                    // from session rows, in the positions they know them.
                    // Collapsed-only: expanded members carry their own
                    // indicators, and a header copy would leave the user
                    // guessing which row it refers to.
                    .overlay {
                        if group.isCollapsed && group.anyActive {
                            FolderSpinningBorder(color: group.glyphs.first?.color ?? .gray)
                                .frame(width: 44, height: 44)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if group.isCollapsed && group.anyPaused {
                            ZStack {
                                Circle().fill(Color(UIColor.systemBackground))
                                    .frame(width: 16, height: 16)
                                Image(systemName: "exclamationmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.orange)
                            }
                            .offset(x: 2, y: 2)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if group.isCollapsed && group.anyUnread {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 8, height: 8)
                                .offset(x: -1, y: 1)
                        }
                    }

                VStack(alignment: .leading, spacing: 4) {
                    // Folder names are user data — verbatim Text, never a
                    // LocalizedStringKey lookup.
                    // [T-search-folder-expand] A folder-name hit is highlighted
                    // like a title hit on a session row.
                    Group {
                        if searchResultsActive,
                           SearchKeywords.firstHit(in: group.label, terms: SearchKeywords.terms(searchQuery)) != nil {
                            Text(SessionRow.highlightedAttributedString(
                                text: group.label, query: searchQuery, baseColor: Color(UIColor.label)))
                        } else {
                            Text(group.label).foregroundStyle(Color(UIColor.label))
                        }
                    }
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    Group {
                        if searchResultsActive {
                            // In a result set the members are the matches.
                            Text("\(group.totalCount) matching chats")
                        } else if let title = group.summaryTitle {
                            FolderSummaryLine(count: group.totalCount, title: title,
                                              sessionId: group.summarySessionId)
                        } else if group.totalCount > 0 {
                            Text("\(group.totalCount) chats")
                        } else {
                            Text("Empty group")
                        }
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(Color(UIColor.secondaryLabel))
                    .lineLimit(1)
                }

                Spacer(minLength: 1)

                VStack(alignment: .trailing, spacing: 6) {
                    if let date = group.latestDate {
                        Text(SessionRow.relativeDateImpl(date))
                            .font(.system(size: 13))
                            .foregroundStyle(Color(UIColor.tertiaryLabel))
                    }
                    HStack(spacing: 4) {
                        if group.isFolderPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(Color(UIColor.tertiaryLabel))
                        }
                        // [T-search-folder-expand] No fold chevron in a result
                        // set: folders stay open there, so it would do nothing.
                        if !searchResultsActive {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color(UIColor.tertiaryLabel))
                                .rotationEffect(.degrees(group.isCollapsed ? -90 : 0))
                        }
                    }
                }
            }
            // Inner 10 + outer 6 = 16pt — the same lead as SessionRow's
            // horizontal padding, so the folder icon's left edge and (via the
            // shared 44pt icon frame + 8pt spacing) the folder TITLE both sit
            // exactly on the session rows' alignment grid.
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .textCase(nil)
            .contentShape(Rectangle())
            // MOD: an EXPANDED header splits its welded card in two. The part
            // inside the context-menu source is the card body only — rounded
            // on all four corners and stopping 4pt above the row's bottom —
            // so the platter snapshot has the same 4pt band on every side as
            // a collapsed card (no flat cut, no card running into the bottom
            // edge: photo_968D96E1 / photo_EEB36A68). The welded top segment
            // that joins the first member row is painted OUTSIDE the source
            // (below, after .contextMenu): in the list both layers share one
            // fill so the group still reads as one continuous card, and while
            // the menu hides the source the group is not carved open.
            .background {
                Group {
                    if !group.isCollapsed && !group.ids.isEmpty {
                        FolderCardFill()
                            .padding(.bottom, FolderCardPreviewShape.gap)
                            .allowsHitTesting(false)
                    }
                }
                .transaction { $0.animation = nil }
            }
            // Mini-bar trigger: only an EXPANDED, populated group needs its
            // header tracked (a collapsed card scrolling away is just a card).
            .background {
                if !nativeAccordion, let fid = group.folderId, !group.isCollapsed, !group.ids.isEmpty {
                    FolderHeaderVisibilityProbe(
                        folderId: fid,
                        thresholdY: folderMiniBarTopY,
                        onVisibilityChange: setFolderHeaderOffscreen)
                }
            }
            .modifier(FolderCardBackground(
                isDropTarget: dropTargetFolderId == group.folderId,
                isExpanded: !group.isCollapsed && !group.ids.isEmpty,
                // Expanded: the welded segment is painted outside the menu
                // source (after .contextMenu below).
                paintsSurface: group.isCollapsed || group.ids.isEmpty))
            // Outer insets float the rounded card inside the list width —
            // the inset frame is what separates it from the full-bleed
            // session rows at a glance. (The glass/pre-26 card is what the
            // pinned header shows while its members scroll under; rows
            // passing through the 12pt gutters is the standard floating-
            // header look, not the ghosting the old opaque background fixed.)
            // 6pt matches the splitList selection highlight's horizontal
            // inset, so the folder container and a selected member row share
            // the same left/right edges instead of the container overhanging.
            .padding(.horizontal, 6)
            .padding(.top, 4)
            // Expanded: no bottom gap — the card welds onto the first member
            // row's container segment.
            .padding(.bottom, (group.isCollapsed || group.ids.isEmpty) ? 4 : 0)
        .onTapGesture {
            guard !LiquidGlassPopoverMenu.wasJustPresented else { return }
            if let fid = group.folderId { toggleFolderCollapsed(fid, scrollProxy: scrollProxy) }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            if let fid = group.folderId { toggleFolderCollapsed(fid, scrollProxy: scrollProxy) }
        }
        // [T-ios-folder-accordion-scroll-anchor] Record this header's on-screen
        // position so the accordion can decide whether a scroll correction is
        // needed. Unlike FolderHeaderVisibilityProbe (mini-bar, expanded folders
        // only) this tracks EVERY header including collapsed ones — the folder
        // about to be expanded is collapsed at the moment of the tap, so its
        // pre-toggle position is exactly what has to be known.
        //
        // A background GeometryReader: it reads the row's own frame without
        // participating in its layout, so no sizing behaviour changes.
        .background {
            if !nativeAccordion, let fid = group.folderId {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { folderHeaderTopY[fid] = geo.frame(in: .global).minY }
                        .onChange(of: geo.frame(in: .global).minY) { folderHeaderTopY[fid] = $0 }
                }
            }
        }
        // ScrollViewReader anchor for the mini-bar's "back to header" jump.
        .id("folderHeader-\(group.folderId ?? "")")
        .listRowInsets(EdgeInsets())
        .dropDestination(for: String.self) { sessionIds, _ in
            guard let fid = group.folderId else { return false }
            Task { @MainActor in
                await ChatStore.shared.setFolder(fid, forSessions: sessionIds)
                refreshSessionList()
            }
            return true
        } isTargeted: { over in
            if over {
                dropTargetFolderId = group.folderId
            } else if dropTargetFolderId == group.folderId {
                dropTargetFolderId = nil
            }
        }
        // The native row host is a fixed 68pt: 6pt side and 4pt top insets
        // but no bottom inset (the 4pt footer gap is layout-only), so the
        // default preview (= host bounds) hugged the card unevenly. Make the
        // preview exactly the card: same insets, card corner shape — and, for
        // an expanded header whose card is welded to its first member row, a
        // 4pt bottom gap with rounded corners instead of the flat cut the
        // mask used to leave there (FolderCardPreviewShape).
        .modifier(FolderHeaderContextMenuModifier(
            isExpanded: !group.isCollapsed && !group.ids.isEmpty,
            buildGlassSections: {
                guard let fid = group.folderId, let folder = folders.first(where: { $0.id == fid }) else {
                    return []
                }
                return [
                    LiquidGlassMenuSection(items: [
                        LiquidGlassMenuItem(
                            title: AppLocalized(folder.isPinned ? "Unpin" : "Pin"),
                            systemImage: folder.isPinned ? "pin.slash" : "pin",
                            action: {
                                Task { @MainActor in
                                    await ChatStore.shared.toggleFolderPin(fid)
                                    refreshSessionList()
                                }
                            }
                        ),
                        LiquidGlassMenuItem(
                            title: AppLocalized("Rename Group"),
                            systemImage: "square.and.pencil",
                            action: {
                                renameFolderText = folder.name
                                renameFolderDesc = folder.desc ?? ""
                                folderToRename = folder
                            }
                        ),
                        LiquidGlassMenuItem(
                            title: AppLocalized("New Chat in Group"),
                            systemImage: "plus.bubble",
                            action: { newChatInFolder(fid) }
                        )
                    ]),
                    LiquidGlassMenuSection(items: [
                        LiquidGlassMenuItem(
                            title: AppLocalized("Dissolve Group"),
                            systemImage: "folder.badge.minus",
                            action: { folderToDissolve = folder }
                        )
                    ]),
                    LiquidGlassMenuSection(items: [
                        LiquidGlassMenuItem(
                            title: String(localized: "Delete Group & \(group.totalCount) Sessions"),
                            systemImage: "trash",
                            isDestructive: true,
                            action: { requestDeleteFolderWithSessions(folder) }
                        )
                    ])
                ]
            },
            nativeMenu: {
                if let fid = group.folderId, let folder = folders.first(where: { $0.id == fid }) {
                    Button {
                        Task { @MainActor in
                            await ChatStore.shared.toggleFolderPin(fid)
                            refreshSessionList()
                        }
                    } label: {
                        Label(LocalizedStringKey(folder.isPinned ? "Unpin" : "Pin"),
                              systemImage: folder.isPinned ? "pin.slash" : "pin")
                    }
                    Button {
                        renameFolderText = folder.name
                        // [T-folder-rename-desc-wipe] Seed the description too.
                        // Both fields are shared @State that outlive the dialog, and
                        // `onRename` ALWAYS passes the desc field through (empty
                        // clears the stored value, by design). Leaving this unseeded
                        // meant the field opened blank — or holding whatever was
                        // typed for a previously renamed folder — so a rename that
                        // only touched the NAME silently wiped that folder's
                        // description. Repeat across folders and every description
                        // disappears, which reads as "renaming one group overwrote
                        // them all".
                        renameFolderDesc = folder.desc ?? ""
                        folderToRename = folder
                    } label: {
                        Label("Rename Group", systemImage: "square.and.pencil")
                    }
                    Button {
                        newChatInFolder(fid)
                    } label: {
                        Label("New Chat in Group", systemImage: "plus.bubble")
                    }
                    Divider()
                    // Dissolve is deliberately NOT destructive-tinted: it touches
                    // no user data (sessions move back to the main list). Tinting
                    // it red would train the eye to read it as the deleting item.
                    Button {
                        folderToDissolve = folder
                    } label: {
                        Label("Dissolve Group", systemImage: "folder.badge.minus")
                    }
                    Divider()
                    // The one destructive item, last, with the count in the title
                    // so the consequence is visible in the menu itself, not only
                    // in the confirmation sheet.
                    Button(role: .destructive) {
                        requestDeleteFolderWithSessions(folder)
                    } label: {
                        Label("Delete Group & \(group.totalCount) Sessions", systemImage: "trash")
                    }
                }
            }
        ))
        // MOD: the welded top segment of an EXPANDED folder (6pt sides, 4pt
        // top, flush to the first member row). Outside the context-menu
        // source on purpose: the menu hides its source while the platter is
        // up and during dismissal, and this keeps the group continuous then.
        .background {
            Group {
                if !group.isCollapsed && !group.ids.isEmpty {
                    Color.clear
                        .modifier(FolderCardBackground(isDropTarget: false, isExpanded: true))
                        .mask {
                            // iOS 26 segments are a translucent material: cut the
                            // card body out so it is not stacked twice. Earlier
                            // systems use one opaque colour, where stacking is
                            // invisible and a cut would only add an AA seam.
                            if #available(iOS 26.0, *) {
                                FolderWeldStrip(bottomGap: FolderCardPreviewShape.gap)
                                    .fill(style: FillStyle(eoFill: true))
                            } else {
                                // Bleed past the frame so the outer half of the
                                // edge hairline survives (see FolderWeldStrip),
                                // while keeping concentric top corners so no
                                // rectangular mask bounds can bleed outside the
                                // 16pt top arcs during collapse/expand.
                                UnevenRoundedRectangle(
                                    topLeadingRadius: 16 + FolderWeldStrip.edgeBleed,
                                    bottomLeadingRadius: 0,
                                    bottomTrailingRadius: 0,
                                    topTrailingRadius: 16 + FolderWeldStrip.edgeBleed,
                                    style: .continuous
                                )
                                .padding(-FolderWeldStrip.edgeBleed)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, 4)
                        .allowsHitTesting(false)
                }
            }
            .transaction { $0.animation = nil }
        }
    }

    /// "New chat in folder": file the just-promoted draft. Separate from the
    /// draft-bookkeeping onReceive (which is gated on isWideLayout) because
    /// this must run on iPhone too. The notification can arrive off-main
    /// (ChatStore actor executor) — all state access happens inside the
    /// MainActor hop. Extracted to a method so the body's modifier chain
    /// stays type-checkable.
    func handleSessionCreatedForPendingFolder(_ note: Notification) {
        guard let newId = note.object as? String else { return }
        let noteDraftId = (note.userInfo as? [String: String])?["draftId"]
        Task { @MainActor in
            guard let pending = pendingFolderDraft else { return }
            guard noteDraftId == pending.draftId else {
                // Some other draft was promoted — ours was abandoned. Drop the
                // intent so it can never mis-file a later unrelated chat.
                if noteDraftId != nil { pendingFolderDraft = nil }
                return
            }
            pendingFolderDraft = nil
            _ = await ChatStore.shared.setFolderIfUnfiled(pending.folderId, forSession: newId)
            refreshSessionList()
        }
    }

    /// Folder-header menu: start a new chat that lands inside the folder.
    /// The folder assignment is deferred to draft promotion (see
    /// pendingFolderDraft); the folder is auto-expanded so the new session
    /// doesn't appear to vanish into a collapsed section.
    private func newChatInFolder(_ folderId: String) {
        if collapsedFolderIds.contains(folderId) { toggleFolderCollapsed(folderId) }
        let draftId = Self.makeNewSessionId()
        pendingFolderDraft = (draftId: draftId, folderId: folderId)
        // [T-nav-ghost-row-link] From the home list: replace, never append.
        switchToSession(draftId)
    }

    /// Folder-header menu: delete the folder AND every member session. Reuses
    /// the multi-select delete chain (computeDeleteInfo → DeleteConfirmSheet →
    /// deleteSelectedSessions) rather than a bespoke path — the delete chain
    /// owns session files, tombstones and sync, and re-implementing it would
    /// mean re-earning its correctness.
    private func requestDeleteFolderWithSessions(_ folder: ChatFolder) {
        let memberIds = Set(sessions.filter { $0.folderId == folder.id }.map(\.id))
        selectedIds = memberIds
        pendingDeleteFolderId = folder.id
        deleteInfo = nil
        isComputingDelete = true
        showDeleteConfirm = true
        Task { @MainActor in
            let info = await Self.computeDeleteInfoExpanded(for: memberIds)
            deleteInfo = info
            isComputingDelete = false
        }
    }
}


/// Context-menu preview mask of a folder header card inside its padded row.
///
/// `.contentShape(.contextMenuPreview, _)` MASKS the platter's snapshot, so
/// this path is the shape the user actually sees while the header is held.
///
/// Collapsed: the card sits 6pt from the row sides and 4pt from top and
/// bottom, so the mask is the card plus the uniform 4pt gap (radius 16 + gap,
/// concentric with the card).
///
/// Expanded: inside the menu source the header only paints its card BODY
/// (FolderCardFill: 4pt above the row's bottom, all corners rounded); the
/// welded segment is painted outside the source. So the expanded mask is the
/// same full-row path as the collapsed one — 4pt band on all four sides,
/// concentric corners — instead of the earlier flat cut (photo_968D96E1) or
/// card-touching-the-bottom (photo_EEB36A68) shapes.
struct FolderCardPreviewShape: Shape {
    let expanded: Bool
    /// Uniform gap between card and preview mask; mask radius = card radius +
    /// gap, so both outlines share the same circle centres.
    static let gap: CGFloat = 4
    static let cornerRadius: CGFloat = 16

    func path(in rect: CGRect) -> Path {
        let g = Self.gap
        let r = CGRect(x: rect.minX + 6 - g, y: rect.minY + 4 - g,
                       width: max(0, rect.width - 12 + 2 * g),
                       height: max(0, rect.height - 2 * (4 - g)))
        return RoundedRectangle(cornerRadius: Self.cornerRadius + g, style: .continuous).path(in: r)
    }
}
