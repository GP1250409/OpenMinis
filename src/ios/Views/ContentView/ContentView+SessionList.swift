//
//  ContentView+SessionList.swift
//  Minis - home screen (session list, navigation, settings entry)
//
//  ContentView, session list: the List / ScrollView that renders the
//  `[SidebarGroup]` sections - session rows, folder sections and "show more"
//  rows for folder search results - for both layouts.
//
//  Map of the ContentView files: ContentView/ContentView.swift.
//

import SwiftUI

private let sidebarLog = AppLogger(category: "Sidebar")

extension ContentView {
    // MARK: - Session List

    // The normal iPhone list owns its legacy feather in UIKit. The SwiftUI
    // overlay remains the owner for selection, search and the split column.
    var usesIdleNativeSidebar: Bool {
        !isSelecting && !isSearching && !showSearchBar
    }

    @ViewBuilder
    func sessionList(useNavigationLinks: Bool) -> some View {
        // Concrete ZStack (NOT transparent Group): modifiers like
        // `.modifier(SidebarNavigationChrome)` and `.overlay(alignment: .top) { SidebarTopSearchBar(...) }`
        // must stay anchored to ONE identity-stable container so swapping
        // `stackList` between `nativeAccordionSidebar` and `ScrollViewReader`
        // when the user types the 1st search character (`isSearching`: false → true)
        // never destroys the active TextField or dismisses the keyboard.
        let _ = MainStackHeadroom.note("session-list")
        ZStack {
            if useNavigationLinks {
                stackList
            } else {
                splitList
            }
        }
        .modifier(HomeWallpaperTintEnvironmentModifier())
        .background {
            HomeWallpaperBackdrop()
                .ignoresSafeArea()
        }
        // One stable toolbar owner across native/search/selection renderers.
        // A renderer swap must not remove the root's navigation preferences.
        .modifier(SidebarNavigationChrome(nativeFeather: useNavigationLinks && usesIdleNativeSidebar) { sidebarToolbarContent })
        .environment(
            \.sidebarTopSearchChrome,
            SidebarTopSearchChromeConfig(
                visible: sidebarTopSearchBarEnabled && !isSelecting,
                active: showSearchBar,
                bridge: sidebarTopSearchBridge,
                topAccessoryInset: recentPinnedCapsuleInset
            )
        )
        .overlay {
            if sidebarTopSearchBarEnabled && !isSelecting && showSearchBar && searchText.isEmpty {
                HomeSearchEmptyScrim(onTap: dismissSearch)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .top) {
            if !isSelecting && (showsBelowNavNetworkBadges || sidebarTopSearchBarEnabled) {
                SidebarTopSearchPageAnchor(
                    model: sidebarTopSearchBridge.barModel,
                    enabled: useNavigationLinks && usesIdleNativeSidebar
                ) {
                    VStack(spacing: 0) {
                        if showsBelowNavNetworkBadges {
                            NetworkStatusBadges(usesFrostedBackdrop: true)
                                .padding(.top, 5)
                                .padding(.bottom, 3)
                                .frame(maxWidth: .infinity)
                                .frame(height: NetworkStatusBadges.belowNavSlotHeight)
                        }
                        if sidebarTopSearchBarEnabled {
                            SidebarTopSearchBar(
                                model: sidebarTopSearchBridge.barModel,
                                showSearchBar: $showSearchBar,
                                searchText: $searchText,
                                searchFocused: $searchFocused,
                                onActivate: {
                                    withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                                        showSearchBar = true
                                    }
                                    DispatchQueue.main.async { searchFocused = true }
                                },
                                onSearchChanged: { scheduleSearch() },
                                onDismiss: { dismissSearch() }
                            )
                        }
                    }
                }
            }
        }
        // Hardware ⌘F → focus search, available while the session list is on
        // screen (iPad/Mac keyboards). A zero-opacity button carries the
        // shortcut without affecting layout; it lives in the list's view tree so
        // the command only fires when the list is visible, not inside a chat.
        .background {
            Button(action: focusSearch) { EmptyView() }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
        // [T-ios-migration-timer-toolbar-uaf-crash / T-ios-migration-timer-sessionlist-uaf-crash]
        // Own the migration-subtitle refresh driver here, on the stable sidebar list
        // body, instead of on the churny toolbar principal item (see `titleLabel`).
        // This ZStack has identity-stable lifetime across the sidebar's life — the
        // inner if/else only swaps which List renders, the wrapper itself is never
        // torn down — so the driver isn't rebuilt when the list content changes.
        //
        // The driver is a `.task` async loop, NOT a `Timer.publish().autoconnect()`
        // subscribed via `.onReceive`. The earlier `.onReceive(migrationProgressTimer)`
        // form still crashed (build 1.10(1)): a process-lived publisher's sink is a
        // SwiftUI attribute that AttributeGraph re-creates on every `body` transaction,
        // and a 5s tick delivered while that attribute is being torn down/rebuilt
        // releases the dangling sink closure → use-after-free (KERN_PROTECTION_FAILURE
        // in _AppearanceActionModifier.MergedCallbacks.updateValue → swift_release_dealloc).
        // The `.task` loop has no graph-bound publisher: SwiftUI owns the Task's
        // lifetime by view identity and cancels it deterministically on teardown, so
        // there is no sink to release mid-transaction. The loop also parks while the
        // app is backgrounded (the crash reproduced with the app in the background).
        // refreshMigrationSubtitle is idempotent (Task{@MainActor} + diff-before-assign).
        .background(VerticalBarProbe(usesVerticalBar: $homeUsesVerticalBar))
        .onAppear {
            SpeechCapsulePlacement.shared.setBarOwnsControls(homeBarOwnsSpeechControls, owner: "home")
            let activeBadges = NetworkStatusMonitor.shared.hasActiveBadges
            if hasActiveNetworkStatusBadges != activeBadges {
                hasActiveNetworkStatusBadges = activeBadges
            }
        }
        .onChange(of: homeBarOwnsSpeechControls) { owns in
            SpeechCapsulePlacement.shared.setBarOwnsControls(owns, owner: "home")
        }
        .onDisappear { SpeechCapsulePlacement.shared.setBarOwnsControls(false, owner: "home") }
        .task { await migrationSubtitleLoop() }
        // [T-ios-soul-name-sidebar-stale] Refresh the sidebar title from SOUL.md.
        // Moved here off the churny toolbar `titleLabel` Text (which rebuilds on
        // every canOpenSync/soulName/migrationSubtitle/isSelecting change) for the
        // same reason as the migration timer above: this ZStack's identity is stable
        // across the sidebar's life, so the sink is never torn down mid-transaction
        // and can't drop a .soulMdChanged notification arriving during reconstruction.
        .onReceive(NotificationCenter.default.publisher(for: .soulMdChanged)) { _ in
            soulName = SoulDiag.nameForUI("ContentView.onReceive")
        }
        .onReceive(NotificationCenter.default.publisher(for: NetworkStatusMonitor.badgeVisibilityDidChangeNotification)) { _ in
            let activeBadges = NetworkStatusMonitor.shared.hasActiveBadges
            if hasActiveNetworkStatusBadges != activeBadges {
                hasActiveNetworkStatusBadges = activeBadges
            }
        }
    }

    /// Plain List with NavigationLink for stack (iPhone) layout.
    /// ScrollViewReader feeds the mini-bar's "back to header" jump; wrapping
    /// the List is inert otherwise (no layout/behavior change).
    // [T-ios-stacklist-metadata-explosion] Split points for the generic type.
    //
    // Crash 2026-08-25 14:34 (iPhone18,1): a 218,971 ms main-thread hang whose
    // stack is entirely swift_getTypeByMangledName / swift_getTypeByMangledNode
    // under this property. That is the runtime INSTANTIATING TYPE METADATA, not
    // evaluating a body — and the type it was decoding is this one: a single
    // 2,146-character mangled name with 32 nested `QOy` modifier wrappers and
    // 13 generic requirements, because every modifier from `.listRowInsets` out
    // to `.toolbar` folds into one recursive generic. Resolving it walks the
    // whole nest, and the cost explodes with depth.
    //
    // The fix is the same one AIChatView.inputFieldOrWaveform already uses for
    // the identical failure (crash 2026-04-17, `AIChatView.inputBar.getter` via
    // __swift_instantiateConcreteTypeFromMangledNameV2): erase at a few chosen
    // seams so the runtime decodes several shallow types instead of one deep
    // one. `AnyView` costs an allocation and drops static-diff information for
    // that subtree — acceptable here precisely because these are the rows and
    // chrome the List already re-identifies by id, and a 219-second hang is not.
    //
    // Do NOT re-inline these. If you add modifiers to the row or the outer
    // chain, add them INSIDE an existing erased helper rather than lengthening
    // the top-level chain, or the nesting depth grows straight back.

    /// One session row with its full modifier stack, erased.
    ///
    /// This is the deepest sub-chain in the list (equatable → draggable →
    /// overlay → background → listRowInsets → listRowSeparator →
    /// listRowBackground → contextMenu). Erasing here removes the largest
    /// single contributor to the mangled name, and it is also the chain that
    /// gets instantiated once per visible row.
    /// [T-home-list-lazy-rows] The iPhone row for one id, as a concrete
    /// `SessionStackRow` (one view, fixed type). Runs only for rows the List
    /// actually builds, so the lookups below are per visible row, not per
    /// session in the library.
    /// [T-pinned-section-collapse] The pinned bucket is the only date bucket
    /// that folds. Its rows are wrapped in `PinnedBucketRows` on the plain-List
    /// paths; the native accordion animates the same fold through `reveal`.
    private func isPinnedBucket(_ group: SidebarGroup) -> Bool {
        group.folderId == nil && group.label == "Pinned"
    }

    /// [T-sidebar-recent-section] The Recent bucket folds like the pinned one.
    private func isRecentBucket(_ group: SidebarGroup) -> Bool {
        group.folderId == nil && group.label == "Recent"
    }

    func stackRow(_ rowId: String, group: SidebarGroup, compactSidebar: Bool = false) -> SessionStackRow {
        let sessionId = group.isUnreadSection ? UnreadPartition.sessionId(ofRow: rowId) : rowId
        let session = sessionForRow(sessionId) ?? .missingRowPlaceholder(sessionId)
        return SessionStackRow(
            session: session,
            isActive: sessionIsRunning(sessionId),
            isSuspended: sidebarConcurrencyManager.isSuspended(sessionId),
            highlightQuery: isSearching ? searchQuery : nil,
            matchSnippet: isSearching ? searchMatchSnippets[sessionId] : nil,
            isRegeneratingTitle: regeneratingTitleSessionId == sessionId,
            inFolder: group.folderId != nil,
            isLastInFolder: group.isLastMemberRow(rowId),
            compactSidebar: compactSidebar,
            isDropTarget: group.folderId != nil && dropTargetFolderId == group.folderId,
            unreadSource: group.isUnreadSection ? (group.unreadSources[sessionId] ?? UnreadPartition.Source.none) : nil,
            isUnread: sidebarBadgeStore.hasUnread(for: sessionId),
            menuActions: menuActions
        )
    }

    /// [T-home-list-lazy-rows] The iPad / Mac row for one id; see `stackRow`.
    private func splitRow(_ rowId: String, group: SidebarGroup) -> SessionSplitRow {
        let sessionId = group.isUnreadSection ? UnreadPartition.sessionId(ofRow: rowId) : rowId
        let session = sessionForRow(sessionId) ?? .missingRowPlaceholder(sessionId)
        // [T-ios-ipad-new-session-contextmenu-broken / GH#30] A persisted draft
        // row keeps the DRAFT id as its tag; its menu targets the REAL id. A
        // never-sent draft (no realId) has no menu.
        let menuSid = Self.isNewSessionId(session.id) ? newSessionRealId : session.id
        return SessionSplitRow(
            session: session,
            isHighlighted: isSessionHighlighted(session.id),
            isActive: sessionIsRunning(session.id),
            isSuspended: sidebarConcurrencyManager.isSuspended(session.id),
            highlightQuery: isSearching ? searchQuery : nil,
            matchSnippet: isSearching ? searchMatchSnippets[session.id] : nil,
            isRegeneratingTitle: regeneratingTitleSessionId == session.id,
            menuSid: menuSid,
            inFolder: group.folderId != nil,
            isLastInFolder: group.isLastMemberRow(rowId),
            isDropTarget: group.folderId != nil && dropTargetFolderId == group.folderId,
            unreadSource: group.isUnreadSection ? (group.unreadSources[sessionId] ?? UnreadPartition.Source.none) : nil,
            isUnread: sidebarBadgeStore.hasUnread(for: session.id),
            rowTag: group.isUnreadSection ? rowId : nil,
            menuActions: menuActions
        )
    }

    /// [FEAT-261024-06] The split List's selection. A mirror row is tagged
    /// with its own row id (two rows with one tag is not something to hand
    /// `List(selection:)`); selecting it selects the chat itself. Holds only
    /// the projected Binding, never a ContentView copy ([INV-261022-05]).
    ///
    /// [FIX-261026-05] Choosing a chat while the list is a drawer over the
    /// detail closes the drawer, as the sidebar button would (the stored
    /// visibility), so the chat shows. Only taps in the list reach this
    /// setter - every row kind (pinned, dated, group member, search result,
    /// unread) is selected through it, while a group card's tap is a plain
    /// button - so launch restore, deep links and new chats never close it.
    /// The chat is selected first and the drawer closes on the next turn, so
    /// the detail never shows the empty placeholder on its way out.
    static func unreadMirrorSelection(_ selection: Binding<String?>, drawer: Binding<Bool>,
                                      stored: Binding<String>) -> Binding<String?> {
        Binding(get: { selection.wrappedValue },
                set: { row in
                    selection.wrappedValue = row.map(UnreadPartition.sessionId(ofRow:))
                    guard row != nil else { return }
                    closeListDrawer(drawer: drawer, stored: stored, reason: "chat chosen")
                })
    }

    /// [FIX-261026-05] Closes the list column when it is a drawer over the
    /// detail, on the next run loop turn, through the stored visibility (as
    /// the sidebar button does). Does nothing side by side or in one column.
    /// [FIX-261026-09] Shared by a row tap and the new-chat entries.
    static func closeListDrawer(drawer: Binding<Bool>, stored: Binding<String>, reason: String) {
        guard drawer.wrappedValue else { return }
        DispatchQueue.main.async {
            guard drawer.wrappedValue else { return }
            sidebarLog.info("[drawer] \(reason), closing the list drawer")
            withAnimation(.easeOut(duration: 0.3)) {
                columnVisibilityBinding(stored).wrappedValue = .detailOnly
            }
        }
    }

    /// [FIX-261026-09] A new chat opened while the list is a drawer: close it
    /// so the new chat shows. The new-chat entries (list toolbar button and
    /// its group menu, the floating button and its long-press menu, a
    /// folder's "New Chat", the empty state, the in-chat "New Chat" menu
    /// item) select the draft directly, not through the List's selection, so
    /// they never reach unreadMirrorSelection.
    func closeListDrawerForNewChat() {
        Self.closeListDrawer(drawer: $splitListIsDrawer, stored: $storedColumnVisibility, reason: "new chat")
    }

    /// [FEAT-261024-04] The Unread section's header row. It is the section's
    /// first ROW, not its header: the slot's header stays empty, so the
    /// section showing or emptying is rows only ([FIX-261023-02]).
    func unreadHeaderRow(_ group: SidebarGroup) -> UnreadSectionHeaderRow {
        UnreadSectionHeaderRow(unreadCount: group.unreadTotal, isCollapsed: group.isCollapsed)
    }

    /// [T-search-folder-pages] [T-folder-pages] "Show N more" at the foot of
    /// an open folder whose members exceed the pages shown — search matches or
    /// the normal list. It is the card's bottom segment, styled like a member
    /// row's subtitle line; each tap adds a page to the store of the mode on
    /// screen, counted from the pages actually shown (a reveal may have shown
    /// more than were stored).
    ///
    /// [INV-261022-05] The action holds the two projected Bindings, not a
    /// ContentView copy: 1.16(8) on iOS 16.6 crashed in `assignWithTake for
    /// ForEach` releasing a closure context with a ContentView copy, whose
    /// `searchFolderPages` box was already freed (the iOS 16 stale-copy UAF
    /// of ios_objectdestroy_bigview_closure_uaf). `searchResultsActive` is
    /// read when the row is built; the row is rebuilt whenever it changes.
    func folderShowMoreRow(_ group: SidebarGroup) -> some View {
        Button { [searchFolderPages = $searchFolderPages, folderPages = $folderPages, searchResultsActive] in
            guard let fid = group.folderId else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                if searchResultsActive {
                    searchFolderPages.wrappedValue[fid] = group.pagesShown + 1
                } else {
                    folderPages.wrappedValue[fid] = group.pagesShown + 1
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(minisSymbol: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                Text("Show \(min(group.hiddenMatchCount, Self.folderPageSize)) more (\(group.hiddenMatchCount) left)")
                    .font(.system(size: 14, weight: .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color(NagramOpticsThemeBridge.controlTintColor()))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowSeparatorTint(.clear)
        .listRowBackground(FolderMemberRowBackground(isLast: true))
        .modifier(SelectionDisabledIfAvailable())
    }

    static let folderPageSize = 20

    // [T-search-folder-pages] [T-folder-pages] How many of an open folder's
    // `total` members show after `pages` pages (at least one), and how many
    // remain behind "Show more". 15 → 15/0, 20 → 20/0, 21 → 20/1, 45 → 20/25,
    // then 40/5, then 45/0.
    //
    // folderPagesRevealing: the pages to show so the member at display
    // position `index` is on screen — never fewer than `stored`. nil (nothing
    // to reveal in this folder) keeps `stored`.
    // Kept byte-identical with MinisTests/Standalone/SearchFolderPagesTests.swift
    // and MinisTests/Standalone/FolderPagesTests.swift.
    // BEGIN folderPage
    static func folderPage(total: Int, pages: Int, pageSize: Int = folderPageSize)
        -> (shown: Int, remaining: Int) {
        let shown = min(max(0, total), max(1, pages) * max(1, pageSize))
        return (shown, max(0, total) - shown)
    }

    static func folderPagesRevealing(index: Int?, stored: Int, pageSize: Int = folderPageSize) -> Int {
        let floor = max(1, stored)
        guard let index, index >= 0 else { return floor }
        return max(floor, index / max(1, pageSize) + 1)
    }
    // END folderPage

    /// The folder card row, erased — four modifiers plus a custom modifier that
    /// would otherwise ride along in the same nest as everything else.
    private func erasedFolderSectionHeader(_ group: SidebarGroup,
                                           scrollProxy: ScrollViewProxy?) -> AnyView {
        AnyView(
            folderSectionHeader(group, scrollProxy: scrollProxy)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowSeparatorTint(.clear)
                .listRowBackground(Color.clear)
                .modifier(SelectionDisabledIfAvailable())
        )
    }

    private var stackShowsBottomControls: Bool {
        guard !isSelecting else { return false }
        if homeUsesVerticalBar { return showSearchBar && !sidebarTopSearchBarEnabled }
        // An open search always keeps the FAB row, even with no results.
        return !hidesFABForOnboarding(listIsEmpty: sessions.isEmpty)
    }

    /// The native and results renderers can swap on the first/last character.
    /// Keep the focused TextField in a sibling overlay, not in either renderer.
    private var stackList: some View {
        ZStack { stackListRenderer }
            .overlay(alignment: .bottom) {
                stackBottomControls
            }
            // Without an inline field, a stale keyboard inset must not lift
            // the closed FABs. While editing, keep normal keyboard avoidance.
            .ignoresSafeArea(.keyboard, edges: (showSearchBar && !sidebarTopSearchBarEnabled) ? [] : .bottom)
    }

    @ViewBuilder
    private var stackBottomControls: some View {
        if stackShowsBottomControls {
            Group {
                if homeUsesVerticalBar { homeSearchRow }
                else { fabRow }
            }
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { stackBottomControlsHeight = geo.size.height }
                        .onChange(of: geo.size.height) { stackBottomControlsHeight = $0 }
                }
                .allowsHitTesting(false)
            }
        }
    }

    var stackBottomClearance: CGFloat {
        stackShowsBottomControls ? stackBottomControlsHeight : 0
    }

    @ViewBuilder
    private var stackListRenderer: some View {
        if !isSelecting && !isSearching {
            nativeAccordionSidebar
                .background(UnreadListProbe().allowsHitTesting(false))
        } else {
            ScrollViewReader { scrollProxy in
                stackListBody(scrollProxy: scrollProxy)
            }
        }
    }

    /// The list itself. Split from `stackList` so the outer chrome chain
    /// (`safeAreaInset` → `ignoresSafeArea` → `navigationBarTitleDisplayMode` →
    /// `toolbar`) is instantiated separately from the list's own generic tree
    /// rather than wrapping it.
    private func stackListBody(scrollProxy: ScrollViewProxy) -> AnyView {
        AnyView(
        List {
            // [T-ios-session-list-equatable-jank] id-list projection — see splitList.
            // [T-home-list-perf-diag] Times the grouping and opens a pass
            // for the row lookups that follow; see HomeListPerf.
            let perfStart = HomeListPerf.passBegin()
            let groups = capsuleAdjustedGroups(groupedSessionIDs(filteredSessions))
            let _ = stablePinnedTitle.configure(
                ids: groups.first(where: { $0.label == "Pinned" && $0.folderId == nil })?.ids ?? [],
                enabled: !isSelecting && !isSearching && !usesRecentPinnedCapsule)
            let _ = HomeListPerf.passEnd(site: "sidebar", start: perfStart, groups: groups, sessions: sessions.count,
                                        inputs: homeListPassInputs)
            // [T-ios-foreach-lazyedits-dup-guard] Record the identity sequence
            // ForEach is about to diff. DEBUG-only, transition-gated, and the
            // result is discarded so the ViewBuilder's shape is unchanged.
            // [T-crash-breadcrumbs] Release-safe counts-only breadcrumb.
            let _ = SidebarStructureCrumb.note(groups, site: "sidebar")
            #if DEBUG
            let _ = SidebarIdentityTracer.note(groups, site: "sidebar")
            #endif
            // [FIX-261023-02] Sections are keyed by position on iOS 16 - see
            // SidebarSectionSlot.
            ForEach(SidebarSectionSlot.slots(groups)) { slot in
                let index = slot.index
                let group = slot.group
                Section {
                    // Folder card as the section's FIRST ROW, not its header:
                    // plain-List headers carry platform-specific chrome
                    // (spacing/padding differ between iPhone, iPad sidebar and
                    // Catalyst), which visibly detached the card from its
                    // member rows on iPad/macOS. Row-to-row adjacency is a
                    // guaranteed 0pt on every platform, so the container
                    // segments actually weld. (Cost: the card no longer pins
                    // while its members scroll — acceptable, accordion keeps
                    // sections short.)
                    // [FEAT-261024-04] Slot 0 is always the Unread section.
                    if group.showsUnreadHeader, !isSelecting {
                        unreadHeaderRow(group)
                    }
                    if group.folderId != nil, !isSelecting {
                        erasedFolderSectionHeader(group, scrollProxy: scrollProxy)
                    }
                    // [T-home-list-lazy-rows] Every element is exactly ONE view of a
                    // fixed type, so List counts rows from `group.ids` and builds
                    // only the visible ones - see SessionListRows.swift. The mode
                    // is chosen once per section, not inside each row.
                    // [T-ios-session-list-equatable-jank] Rows resolve via the
                    // @State cache (sessionForRow), NOT a captured
                    // [String:ChatSession] — see sessionsByIdCache.
                    if isSelecting {
                        ForEach(group.ids, id: \.self) { sessionId in
                            selectableRow(sessionForRow(sessionId) ?? .missingRowPlaceholder(sessionId))
                                // [T-sidebar-recent-pinned-copy] SECTION-scoped
                                // id: a pinned chat now legitimately sits in
                                // both 最近 and 置顶, and two rows carrying the
                                // same explicit id inside one List is exactly
                                // the duplicate-identity shape this file's
                                // ForEach guards exist for.
                                .id("select-\(group.id)-\(sessionId)")
                                .listRowInsets(EdgeInsets())
                        }
                    } else {
                        // [T-pinned-section-collapse] Folded pinned bucket:
                        // the rows really are gone in a plain List (unlike the
                        // accordion, which animates their height to zero).
                        // [T-sidebar-recent-section] The Recent bucket folds
                        // through the same wrapper — one extra EmptyView-capable
                        // level, no extra spacing of its own.
                        RecentBucketRows(active: isRecentBucket(group)) {
                            PinnedBucketRows(active: isPinnedBucket(group) && !isSearching) {
                                ForEach(group.ids, id: \.self) { sessionId in
                                    stackRow(sessionId, group: group)
                                        // [T-sidebar-recent-section] Read-but-recent
                                        // rows are dim; every other bucket's
                                        // dimmedIds is empty.
                                        .opacity(group.isDimmed(sessionId) ? RecentSectionPlanner.dimOpacity : 1)
                                        .background {
                                            if group.label == "Pinned", group.folderId == nil, !isSearching {
                                                ZStack {
                                                    if sessionId == group.ids.first {
                                                        PinnedBoundaryProbe(owner: stablePinnedTitle, edge: .first)
                                                    }
                                                    if sessionId == group.ids.last {
                                                        PinnedBoundaryProbe(owner: stablePinnedTitle, edge: .last)
                                                    }
                                                }.allowsHitTesting(false)
                                            }
                                        }
                                }
                            }
                        }
                    }
                    if group.hiddenMatchCount > 0, !isSelecting {
                        folderShowMoreRow(group)
                    }
                    if group.unreadHiddenCount > 0, !isSelecting {
                        UnreadShowMoreRow(hiddenCount: group.unreadHiddenCount)
                    }
                } header: {
                    // Folder groups render their card as the section's first
                    // ROW (above); the header slot serves the date buckets,
                    // the select-mode select-all, and — on the first folder
                    // group only — the "Groups" divider label.
                    if group.folderId == nil || isSelecting {
                        // [T-pinned-section-collapse] The sticky UIKit title
                        // only exists while the section is EXPANDED: it needs
                        // first/last member probes, and a collapsed bucket has
                        // no members. Folded, the real SwiftUI header is drawn
                        // instead — that is the row carrying the right-pointing
                        // chevron and the tap that unfolds again.
                        if group.label == "Pinned", !isSelecting, !isSearching,
                           !PinnedSectionState.isCollapsedNow {
                            sectionHeader(index: index, group: group)
                                .padding(.bottom, CompactSidebarRowMetrics.sectionLabelBottomPadding)
                                .opacity(0.001)
                                .accessibilityHidden(true)
                                .background(PinnedBoundaryProbe(owner: stablePinnedTitle, edge: .header))
                        } else {
                            sectionHeader(index: index, group: group)
                                .padding(.bottom, CompactSidebarRowMetrics.sectionLabelBottomPadding)
                        }
                    } else if group.showsGroupsHeader {
                        Text("Groups")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(NagramOpticsThemeBridge.secondaryTextColor()))
                            .textCase(nil)
                            .padding(.bottom, CompactSidebarRowMetrics.sectionLabelBottomPadding)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            // [FIX-261103-10] A drop just above the first card lands
                            // here; the zone fills the header's insets too.
                            .background { FolderDropZone(role: .catcher).padding(FolderDropZone.headerBleed) }
                    }
                }
                .listSectionSeparator(.hidden)
                .listSectionSeparatorTint(.clear)
            }

        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(ThemedSidebarPageBackground().ignoresSafeArea())
        .onAppear {
            stablePinnedTitle.setSurfaceBackgroundColor(NagramOpticsThemeBridge.fallbackPageBackground())
            stablePinnedTitle.configure(
                ids: groupedSessionIDs(filteredSessions).first(where: { $0.label == "Pinned" && $0.folderId == nil })?.ids ?? [],
                enabled: !isSelecting && !isSearching && !usesRecentPinnedCapsule)
        }
        .onDisappear { stablePinnedTitle.stop() }
        // [FEAT-261024-04] Lets the Unread section's coalescer see scrolls and
        // whether the list is on screen.
        .background(UnreadListProbe().allowsHitTesting(false))
        #if DEBUG
        // TEMPORARY scroll-phase markers to bracket the jitter window in the
        // log. Pair with the [ROWH] probe: a [ROWH] line appearing during
        // `decelerating`/`idle` = a self-size correction mid/post-scroll =
        // the visible jump. Remove with the probe. (iOS 18+ only.)
        .modifier(ScrollPhaseProbe())
        #endif
        .opacity(didInitialLoad ? 1 : 0)
        .overlay { if didInitialLoad, filteredSessions.isEmpty, !isSearching { emptyState } }
        .overlay(alignment: .top) { folderMiniBarOverlay(scrollProxy) }
        .safeAreaInset(edge: .top, spacing: 0) {
            if recentPinnedCapsuleInset > 0 {
                Color.clear.frame(height: recentPinnedCapsuleInset).allowsHitTesting(false)
            }
            if sidebarTopSearchBarEnabled && !isSelecting {
                Color.clear
                    .frame(height: SidebarTopSearchMetrics.slotHeight)
                    .allowsHitTesting(false)
            }
        }
        // [FIX-261107-10] iOS 16 only: transaction size into the crash context.
        .modifier(IOS16TransactionProbeModifier())
        .safeAreaInset(edge: .bottom) {
            if isSelecting { selectionToolbar }
            else if stackShowsBottomControls {
                Color.clear.frame(height: stackBottomClearance).allowsHitTesting(false)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        )
    }

    /// Selection-bound List for split (iPad) layout.
    /// ScrollViewReader: same mini-bar jump wiring as stackList.
    private var splitList: some View {
        ScrollViewReader { scrollProxy in
        List(selection: Self.unreadMirrorSelection($selectedSessionId, drawer: $splitListIsDrawer,
                                                         stored: $storedColumnVisibility)) {
            // [T-ios-session-list-equatable-jank] Diff a (label, ids) projection
            // so SwiftUI compares a [String] id list, not a [ChatSession] value
            // array. Rows resolve the model via displaySessionsById.
            // [T-home-list-perf-diag] Times the grouping and opens a pass
            // for the row lookups that follow; see HomeListPerf.
            let perfStart = HomeListPerf.passBegin()
            let groups = capsuleAdjustedGroups(groupedSessionIDs(displaySessions))
            let _ = HomeListPerf.passEnd(site: "selection", start: perfStart, groups: groups, sessions: sessions.count,
                                        inputs: homeListPassInputs)
            // [T-ios-foreach-lazyedits-dup-guard] See the sidebar list above.
            // [T-crash-breadcrumbs] Release-safe counts-only breadcrumb.
            let _ = SidebarStructureCrumb.note(groups, site: "selection")
            #if DEBUG
            let _ = SidebarIdentityTracer.note(groups, site: "selection")
            #endif
            // [FIX-261023-02] Sections are keyed by position on iOS 16 - see
            // SidebarSectionSlot.
            ForEach(SidebarSectionSlot.slots(groups)) { slot in
                let index = slot.index
                let group = slot.group
                Section {
                    // Folder card as first row — see the sidebar list's
                    // comment: plain-List headers carry platform-specific
                    // chrome and detached the card from its members on
                    // iPad/macOS; row adjacency welds on every platform.
                    // [FEAT-261024-04] Slot 0 is always the Unread section.
                    if group.showsUnreadHeader, !isSelecting {
                        unreadHeaderRow(group)
                    }
                    if group.folderId != nil, !isSelecting {
                        folderSectionHeader(group, scrollProxy: scrollProxy)
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                            .listRowSeparatorTint(.clear)
                            .listRowBackground(Color.clear)
                            .modifier(SelectionDisabledIfAvailable())
                    }
                    // [T-home-list-lazy-rows] One fixed-type view per id - see the
                    // sidebar list above and SessionListRows.swift.
                    if isSelecting {
                        ForEach(group.ids, id: \.self) { sessionId in
                            selectableRow(sessionForRow(sessionId) ?? .missingRowPlaceholder(sessionId))
                                // [T-sidebar-recent-pinned-copy] Section-scoped
                                // id — see the compact list above: the same
                                // session can appear in 最近 AND 置顶 now.
                                .id("select-\(group.id)-\(sessionId)")
                                .listRowInsets(EdgeInsets())
                        }
                    } else {
                        // [T-sidebar-recent-section] Same two fold wrappers and
                        // the same dim rule as the compact list.
                        RecentBucketRows(active: isRecentBucket(group)) {
                            PinnedBucketRows(active: isPinnedBucket(group)) {
                                ForEach(group.ids, id: \.self) { sessionId in
                                    splitRow(sessionId, group: group)
                                        .opacity(group.isDimmed(sessionId) ? RecentSectionPlanner.dimOpacity : 1)
                                }
                            }
                        }
                    }
                    if group.hiddenMatchCount > 0, !isSelecting {
                        folderShowMoreRow(group)
                    }
                    if group.unreadHiddenCount > 0, !isSelecting {
                        UnreadShowMoreRow(hiddenCount: group.unreadHiddenCount)
                    }
                } header: {
                    // Folder groups render their card as the section's first
                    // ROW (above); the header slot serves the date buckets,
                    // the select-mode select-all, and — on the first folder
                    // group only — the "Groups" divider label.
                    if group.folderId == nil || isSelecting {
                        sectionHeader(index: index, group: group)
                            .padding(.leading, isSelecting ? 0 : 7)
                            .padding(.bottom, CompactSidebarRowMetrics.sectionLabelBottomPadding)
                    } else if group.showsGroupsHeader {
                        Text("Groups")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(NagramOpticsThemeBridge.secondaryTextColor()))
                            .textCase(nil)
                            .padding(.leading, 7)
                            .padding(.bottom, CompactSidebarRowMetrics.sectionLabelBottomPadding)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            // [FIX-261103-10] A drop just above the first card lands
                            // here; the zone fills the header's insets too.
                            .background { FolderDropZone(role: .catcher).padding(FolderDropZone.headerBleed) }
                    }
                }
                .listSectionSeparator(.hidden)
                .listSectionSeparatorTint(.clear)
            }

        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 44)
        // [FIX-261026-04] Dark mode: the column's own near-black background
        // in place of the system sidebar's grey material.
        .modifier(SplitColumnSurface())
        .background(UnreadListProbe().allowsHitTesting(false))
        // [UI-261025-04] The width the user dragged the boundary to (stored),
        // or the drag's live width; was min 340 / ideal 380 / max 500.
        .navigationSplitViewColumnWidth(SidebarResizeHandle.clamp(sidebarDragWidth ?? CGFloat(sidebarColumnWidth)))
        // [UI-261025-04] The boundary line and its resize grip.
        // [UI-261025-09] Only while the columns are side by side - not over
        // the list as a drawer over the dimmed detail.
        .overlay(alignment: .trailing) {
            if splitColumnsSideBySide {
                SidebarResizeHandle(committed: $sidebarColumnWidth, live: $sidebarDragWidth)
            }
        }
        .background(SplitColumnsProbe(sideBySide: $splitColumnsSideBySide, drawer: $splitListIsDrawer,
                                      presence: listDrawerPresence))
        // [T-macos27-liquid-glass-navbar] See MacOS27GlassWorkaround. Applied to
        // the Mac sidebar List only; the iPhone compact list (the other branch
        // of sessionList) is unaffected and does not get it.
        .modifier(MacOS27OpaqueNavigationBar(background: Material.bar))
        .opacity(didInitialLoad ? 1 : 0)
        .overlay { if didInitialLoad, displaySessions.isEmpty, !isSearching { emptyState } }
        .overlay(alignment: .top) { folderMiniBarOverlay(scrollProxy) }
        .safeAreaInset(edge: .top, spacing: 0) {
            if recentPinnedCapsuleInset > 0 {
                Color.clear.frame(height: recentPinnedCapsuleInset).allowsHitTesting(false)
            }
            if sidebarTopSearchBarEnabled && !isSelecting {
                Color.clear
                    .frame(height: SidebarTopSearchMetrics.slotHeight)
                    .allowsHitTesting(false)
            }
        }
        // [FIX-261107-10] iOS 16 only: transaction size into the crash context.
        .modifier(IOS16TransactionProbeModifier())
        .safeAreaInset(edge: .bottom) {
            if isSelecting { selectionToolbar }
            // [UI-261025-04] Two columns: the floating buttons, in the list
            // column's bottom corner.
            else if !hidesFABForOnboarding(listIsEmpty: displaySessions.isEmpty) { fabRow }
        }
        // [T-home-fab-keyboard-inset] Same structural immunity as the compact
        // list above — see that call site for the full rationale. On iPad the
        // sidebar column never hosts a keyboard unless the inline search bar
        // is open (the chat column's composer avoidance is its own subtree).
        .ignoresSafeArea(.keyboard, edges: (showSearchBar && !sidebarTopSearchBarEnabled) ? [] : .bottom)
        .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct HomeWallpaperBackdrop: View {
    @ObservedObject private var store = ChatWallpaperStore.shared

    var body: some View {
        if store.hasActiveHomeWallpaper {
            ChatWallpaperBackdropView()
        }
    }
}

struct HomeWallpaperTintEnvironmentModifier: ViewModifier {
    @ObservedObject private var store = ChatWallpaperStore.shared

    func body(content: Content) -> some View {
        content.environment(\.chatWallpaperTintEnabled, store.hasActiveHomeWallpaper)
    }
}

private struct HomeSearchEmptyScrim: View {
    let onTap: () -> Void
    @ObservedObject private var store = ChatWallpaperStore.shared

    var body: some View {
        Group {
            if store.hasActiveHomeWallpaper {
                Rectangle().fill(.ultraThinMaterial)
            } else {
                Color(NagramOpticsThemeBridge.fallbackPageBackground())
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}
