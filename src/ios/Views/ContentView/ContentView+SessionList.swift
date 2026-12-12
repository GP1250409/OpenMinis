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
        ZStack {
            if useNavigationLinks {
                stackList
            } else {
                splitList
            }
        }
        // One stable toolbar owner across native/search/selection renderers.
        // A renderer swap must not remove the root's navigation preferences.
        .modifier(SidebarNavigationChrome(nativeFeather: useNavigationLinks && usesIdleNativeSidebar) { sidebarToolbarContent })
        .environment(
            \.sidebarTopSearchChrome,
            SidebarTopSearchChromeConfig(
                visible: sidebarTopSearchBarEnabled && !isSelecting,
                active: showSearchBar,
                bridge: sidebarTopSearchBridge
            )
        )
        .overlay {
            if sidebarTopSearchBarEnabled && !isSelecting && showSearchBar && searchText.isEmpty {
                Color(NagramOpticsThemeBridge.fallbackPageBackground())
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { dismissSearch() }
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .top) {
            if sidebarTopSearchBarEnabled && !isSelecting {
                SidebarTopSearchPageAnchor(
                    model: sidebarTopSearchBridge.barModel,
                    enabled: useNavigationLinks && usesIdleNativeSidebar
                ) {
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
        .task { await migrationSubtitleLoop() }
        // [T-ios-soul-name-sidebar-stale] Refresh the sidebar title from SOUL.md.
        // Moved here off the churny toolbar `titleLabel` Text (which rebuilds on
        // every canOpenSync/soulName/migrationSubtitle/isSelecting change) for the
        // same reason as the migration timer above: this ZStack's identity is stable
        // across the sidebar's life, so the sink is never torn down mid-transaction
        // and can't drop a .soulMdChanged notification arriving during reconstruction.
        .onReceive(NotificationCenter.default.publisher(for: .soulMdChanged)) { _ in
            let n = SoulStore.cachedMetadata.name
            soulName = n.isEmpty ? "Minis" : n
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

    func stackRow(_ sessionId: String, group: SidebarGroup, compactSidebar: Bool = false) -> SessionStackRow {
        let session = sessionForRow(sessionId) ?? .missingRowPlaceholder(sessionId)
        return SessionStackRow(
            session: session,
            isActive: sessionIsRunning(sessionId),
            isSuspended: sidebarConcurrencyManager.isSuspended(sessionId),
            highlightQuery: isSearching ? searchQuery : nil,
            matchSnippet: isSearching ? searchMatchSnippets[sessionId] : nil,
            isRegeneratingTitle: regeneratingTitleSessionId == sessionId,
            inFolder: group.folderId != nil,
            isLastInFolder: group.isLastMemberRow(sessionId),
            compactSidebar: compactSidebar,
            menuActions: menuActions
        )
    }

    /// [T-home-list-lazy-rows] The iPad / Mac row for one id; see `stackRow`.
    private func splitRow(_ sessionId: String, group: SidebarGroup) -> SessionSplitRow {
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
            isLastInFolder: group.isLastMemberRow(sessionId),
            menuActions: menuActions
        )
    }

    /// [T-search-folder-pages] "Show N more" at the foot of a search-expanded
    /// folder whose matches exceed the pages shown. It is the card's bottom
    /// segment, styled like a member row's subtitle line; each tap adds a page.
    private func searchFolderShowMoreRow(_ group: SidebarGroup) -> some View {
        Button {
            guard let fid = group.folderId else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                searchFolderPages[fid, default: 1] += 1
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                Text("Show \(min(group.hiddenMatchCount, Self.searchFolderPageSize)) more (\(group.hiddenMatchCount) left)")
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

    static let searchFolderPageSize = 20

    // [T-search-folder-pages] How many of a search-expanded folder's `total`
    // matches show after `pages` pages (at least one), and how many remain
    // behind "Show more". 15 → 15/0, 20 → 20/0, 21 → 20/1, 45 → 20/25, then
    // 40/5, then 45/0.
    // Kept byte-identical with MinisTests/Standalone/SearchFolderPagesTests.swift.
    // BEGIN searchFolderPage
    static func searchFolderPage(total: Int, pages: Int, pageSize: Int = searchFolderPageSize)
        -> (shown: Int, remaining: Int) {
        let shown = min(max(0, total), max(1, pages) * max(1, pageSize))
        return (shown, max(0, total) - shown)
    }
    // END searchFolderPage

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

    @ViewBuilder
    private var stackList: some View {
        if !isSelecting && !isSearching {
            nativeAccordionSidebar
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
            let groups = groupedSessionIDs(filteredSessions)
            let _ = stablePinnedTitle.configure(
                ids: groups.first(where: { $0.label == "Pinned" && $0.folderId == nil })?.ids ?? [],
                enabled: !isSelecting && !isSearching)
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
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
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
                        searchFolderShowMoreRow(group)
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
                                .opacity(0.001)
                                .accessibilityHidden(true)
                                .background(PinnedBoundaryProbe(owner: stablePinnedTitle, edge: .header))
                        } else {
                            sectionHeader(index: index, group: group)
                        }
                    } else if group.showsGroupsHeader {
                        Text("Groups")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(NagramOpticsThemeBridge.secondaryTextColor()))
                            .textCase(nil)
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
                enabled: !isSelecting && !isSearching)
        }
        .onDisappear { stablePinnedTitle.stop() }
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
            if sidebarTopSearchBarEnabled && !isSelecting {
                Color.clear
                    .frame(height: SidebarTopSearchMetrics.slotHeight)
                    .allowsHitTesting(false)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if isSelecting { selectionToolbar }
            else if !hidesFABForOnboarding(listIsEmpty: filteredSessions.isEmpty) { fabRow }
        }
        // [T-home-fab-keyboard-inset] Mirror of the voice panel's structural
        // immunity (604a9947 / T-voice-bg-fg-gap): with the inline search bar
        // closed, nothing down here accepts text — any keyboard inset reaching
        // this list is a stale/zombie one (stranded responder, interrupted
        // bg-snapshot dismiss) and must not push the New/Search FABs up. With
        // the search bar open its TextField legitimately rises with the
        // keyboard, so normal avoidance is restored.
        .ignoresSafeArea(.keyboard, edges: (showSearchBar && !sidebarTopSearchBarEnabled) ? [] : .bottom)
        )
    }

    /// Selection-bound List for split (iPad) layout.
    /// ScrollViewReader: same mini-bar jump wiring as stackList.
    private var splitList: some View {
        ScrollViewReader { scrollProxy in
        List(selection: $selectedSessionId) {
            // [T-ios-session-list-equatable-jank] Diff a (label, ids) projection
            // so SwiftUI compares a [String] id list, not a [ChatSession] value
            // array. Rows resolve the model via displaySessionsById.
            // [T-home-list-perf-diag] Times the grouping and opens a pass
            // for the row lookups that follow; see HomeListPerf.
            let perfStart = HomeListPerf.passBegin()
            let groups = groupedSessionIDs(displaySessions)
            let _ = HomeListPerf.passEnd(site: "selection", start: perfStart, groups: groups, sessions: sessions.count,
                                        inputs: homeListPassInputs)
            // [T-ios-foreach-lazyedits-dup-guard] See the sidebar list above.
            // [T-crash-breadcrumbs] Release-safe counts-only breadcrumb.
            let _ = SidebarStructureCrumb.note(groups, site: "selection")
            #if DEBUG
            let _ = SidebarIdentityTracer.note(groups, site: "selection")
            #endif
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                Section {
                    // Folder card as first row — see the sidebar list's
                    // comment: plain-List headers carry platform-specific
                    // chrome and detached the card from its members on
                    // iPad/macOS; row adjacency welds on every platform.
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
                        searchFolderShowMoreRow(group)
                    }
                } header: {
                    // Folder groups render their card as the section's first
                    // ROW (above); the header slot serves the date buckets,
                    // the select-mode select-all, and — on the first folder
                    // group only — the "Groups" divider label.
                    if group.folderId == nil || isSelecting {
                        sectionHeader(index: index, group: group)
                            .padding(.leading, isSelecting ? 0 : 7)
                    } else if group.showsGroupsHeader {
                        Text("Groups")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(NagramOpticsThemeBridge.secondaryTextColor()))
                            .textCase(nil)
                            .padding(.leading, 7)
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
        .navigationSplitViewColumnWidth(min: 340, ideal: 380, max: 500)
        // [T-macos27-liquid-glass-navbar] See MacOS27GlassWorkaround. Applied to
        // the Mac sidebar List only; the iPhone compact list (the other branch
        // of sessionList) is unaffected and does not get it.
        .modifier(MacOS27OpaqueNavigationBar(background: Material.bar))
        .opacity(didInitialLoad ? 1 : 0)
        .overlay { if didInitialLoad, displaySessions.isEmpty, !isSearching { emptyState } }
        .overlay(alignment: .top) { folderMiniBarOverlay(scrollProxy) }
        .safeAreaInset(edge: .top, spacing: 0) {
            if sidebarTopSearchBarEnabled && !isSelecting {
                Color.clear
                    .frame(height: SidebarTopSearchMetrics.slotHeight)
                    .allowsHitTesting(false)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if isSelecting { selectionToolbar }
            else if !hidesFABForOnboarding(listIsEmpty: displaySessions.isEmpty) { fabRow }
        }
        // [T-home-fab-keyboard-inset] Same structural immunity as the compact
        // list above — see that call site for the full rationale. On iPad the
        // sidebar column never hosts a keyboard unless the inline search bar
        // is open (the chat column's composer avoidance is its own subtree).
        .ignoresSafeArea(.keyboard, edges: (showSearchBar && !sidebarTopSearchBarEnabled) ? [] : .bottom)
        }
    }
}
