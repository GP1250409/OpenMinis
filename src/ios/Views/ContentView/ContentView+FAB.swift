//
//  ContentView+FAB.swift
//  Minis - home screen (session list, navigation, settings entry)
//
//  ContentView, search and new chat: in iPhone Duo's vertical bar the two
//  bottom-bar toolbar items and the search bar search opens at the bottom of
//  the list; everywhere else (two columns, and one column on a horizontal
//  bar) the floating buttons in the list's bottom corners, the search bar
//  expanding beside new chat (Liquid Glass on iOS 26+). Drag / focus state
//  and the glass namespace are stored in ContentView.swift.
//
//  Map of the ContentView files: ContentView/ContentView.swift.
//

import SwiftUI

extension ContentView {
    // MARK: - Search + New Chat (bottom bar)

    // [UI-261025-02] Trial: search and new chat are system toolbar items in
    // the bottom bar in every posture - iPhone Duo's vertical bar (where the
    // system stacks them at the bottom of the column, search above new chat,
    // as Messages does), the inner screen's and every iPhone's horizontal
    // bars - instead of the floating glass buttons of UI-261024-01, which
    // still covered list rows. A real bar item is what the system can move
    // into the vertical bar; a floating view is not. Given up with the
    // floating buttons: dragging them to the other side (`fabOnLeft`,
    // chat.fabOnLeft now has no effect), their tinted glass discs, and the
    // list's bottom inset that made room for them. Kept as one commit so it
    // can be reverted whole.

    // [UI-261025-04] In two columns (regular width: iPad, iPhone Duo's inner
    // screen) the toolbar items of the trial above sat as a pill in the list
    // column's bottom bar, over the last rows, and stayed under the keyboard.
    // There the floating buttons of UI-261024-01 are back (fabRow, below),
    // in the list's bottom safe-area inset, which follows the keyboard; the
    // bottom-bar items stay for one column only (sidebarToolbarContent).

    /// Brand fill for the new-chat FAB. On iOS 26 this becomes the glass TINT
    /// rather than an opaque fill, so the button keeps its colour identity while
    /// the system material supplies the depth. Below 26 it stays the flat fill
    /// it has always been.
    private static let newChatBrandColor = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 80/255, green: 76/255, blue: 66/255, alpha: 1)
        : UIColor(red: 183/255, green: 175/255, blue: 150/255, alpha: 1) })

    /// Glass TINT for the new-chat FAB — deliberately NOT `newChatBrandColor`.
    ///
    /// Tinting with the raw brand colour at full strength produced an opaque
    /// disc with no refraction at all (measured on device: ring pixel std 1.1
    /// against ~20 for untinted glass), which is what read as "not glass".
    /// Simply lowering that colour's alpha fixed light mode but vanished in
    /// dark: the dark brand value (80/76/66) sits so close to the near-black
    /// page that 0.15–0.25 alpha yielded a warmth (R−B) of only 1.6–3.1,
    /// indistinguishable from the untinted button.
    ///
    /// So the dark variant is lifted and warmed rather than just faded. At
    /// alpha 0.30 the measured result is better than the old opaque version on
    /// BOTH axes in dark mode — warmth 22.6 vs 14.0 (more brand identity) with
    /// ring std 9.3 vs 1.1 (real show-through) — and light mode keeps a warm
    /// cast (warmth 9.9) while staying visibly translucent.
    /// `Glass.tint` honours the colour's alpha, so the strength is baked in here.
    private static let newChatGlassTint = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 196/255, green: 176/255, blue: 120/255, alpha: 0.30)
        : UIColor(red: 183/255, green: 175/255, blue: 150/255, alpha: 0.30) })

    /// Clear/dismiss control inside the expanded search capsule.
    ///
    /// A bare glyph with NO background of its own, which is what system search
    /// fields do. The alternatives were compared on device: `.buttonStyle(.glass)`
    /// and a small `glassEffect` circle both put a second glass surface INSIDE
    /// the already-glass capsule, and glass-on-glass read as a raised, competing
    /// control — noticeably so in dark mode — for what is only a small clear
    /// action. Letting the capsule stay the single glass surface keeps the row
    /// coherent with the FABs beside it.
    ///
    /// `xmark` rather than the old `xmark.circle.fill`: the filled circle was
    /// itself a solid background, the very thing that clashed with the glass.
    /// Sub-26 keeps the original filled-circle look, where there is no glass for
    /// it to fight with.
    @ViewBuilder
    private var searchClearButton: some View {
        if #available(iOS 26.0, *) {
            Button { dismissSearch() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    // [T-ios-search-bar-glass-hit-hole] The frame alone was not
                    // a tap target: with `.buttonStyle(.plain)` and no fill,
                    // hit-testing follows the DRAWN GLYPH, so only the ~13pt
                    // strokes of the "xmark" were live and the rest of this box
                    // was a hole. Height goes to 44 (Apple's minimum) and
                    // `contentShape` makes the whole box tappable; the glyph is
                    // unchanged, so this is hit area only, no visual change.
                    // The bar is 56pt tall, so 44 fits without growing it.
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            LegacySearchClearButton { dismissSearch() }
        }
    }

    private struct LegacySearchClearButton: View {
        let action: () -> Void
        @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true

        var body: some View {
            Button(action: action) {
                if liquidGlassEnabled {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                } else {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
        }
    }

    /// [UI-261025-02] Search: opens the search bar at the bottom of the list.
    /// Hidden while that bar is open, and while there is nothing to search.
    @ViewBuilder
    var homeSearchToolbarButton: some View {
        if !showSearchBar && !sidebarTopSearchBarEnabled {
            // [T-ios-crash-objectdestroy-fab-uaf] Capture the channel only.
            Button { [fabActions] in
                fabActions.send(.openSearch)
            } label: {
                Label("Search chats...", systemImage: "magnifyingglass")
            }
        }
    }

    /// [UI-261025-02] New chat: a tap opens a new chat (the primary action);
    /// a long press opens the system menu with what the floating button's
    /// long press offered - a new chat with each model group. With no model
    /// groups it is a plain button. The system builds the long press (Menu
    /// primaryAction), so the item stays a real bar item.
    @ViewBuilder
    var homeNewChatToolbarButton: some View {
        let groups = Array(ProviderConfigStore.shared.config.modelGroups.prefix(10))
        // Menu / ForEach store their closures: hand them the channel, not
        // `self` (the stale ContentView copy crash family).
        let actions = fabActions
        if groups.isEmpty {
            Button { [actions] in
                actions.send(.newChat)
            } label: {
                Label("New Chat", systemImage: "square.and.pencil")
            }
        } else {
            Menu {
                Section(AppLocalized("New Chat with Group")) {
                    ForEach(groups) { group in
                        Button { [actions] in
                            actions.send(.newChatInGroup(group.id))
                        } label: {
                            Label(group.name, systemImage: "square.stack.3d.up")
                        }
                    }
                }
            } label: {
                Label("New Chat", systemImage: "square.and.pencil")
            } primaryAction: { [actions] in
                actions.send(.newChat)
            }
        }
    }

    /// [UI-261025-02] The bottom of the list: the search bar while searching,
    /// nothing otherwise (no floating buttons to make room for).
    @ViewBuilder
    var homeSearchRow: some View {
        if showSearchBar && !sidebarTopSearchBarEnabled {
            searchBar
                .padding(.horizontal)
                .padding(.bottom)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// The inline search bar, at the bottom of the list while searching.
    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Search chats...", text: $searchText)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($searchFocused)
                .onChange(of: searchText) { _ in scheduleSearch() }
            searchClearButton
        }
        // [T-ios-search-bar-glass-hit-hole] Trailing padding is trimmed to 8
        // so the X button's 32pt-wide target sits close to the capsule edge;
        // leading keeps 18 for the magnifier.
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity)
        .frame(height: 56)
        .modifier(SearchBarSurface())
        // [T-ios-search-bar-glass-hit-hole] `glassEffect(in:)` renders a
        // capsule but contributes no hit region, and this row sits in a
        // `safeAreaInset` over the List, so taps on the bar's empty parts fell
        // through to the cell underneath. The shape restores the hit region
        // (the enlarged X target in `searchClearButton` is the durable part).
        .contentShape(.capsule)
        .modifier(FABGlassMorphID(namespace: fabGlassNamespace))
        .onAppear { searchBarAppeared() }
    }

    /// Adaptive icon glyph for the new-chat FAB (standalone struct so the
    /// DraggableFAB label closure captures ZERO `ContentView` state).
    private struct NewChatFABIcon: View {
        @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
        @Environment(\.appTheme) private var appTheme

        private static let glassIconColor = Color(UIColor { $0.userInterfaceStyle == .dark
            ? UIColor.white
            : UIColor(white: 0.13, alpha: 1) })

        private var iconColor: Color {
            if !appTheme.isDefault {
                if #available(iOS 26.0, *) { return appTheme.textPrimary }
                return liquidGlassEnabled ? appTheme.textPrimary : appTheme.textOnAccent
            }
            if #available(iOS 26.0, *) { return Self.glassIconColor }
            return liquidGlassEnabled ? Self.glassIconColor : .white
        }

        var body: some View {
            Image(systemName: {
                if #available(iOS 17.0, *) { return "bubble.left.and.text.bubble.right" }
                return "plus.message.fill"
            }())
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(iconColor)
        }
    }

    /// Standalone search FAB glyph (captures ZERO `ContentView` state).
    private struct SearchFABIcon: View {
        @Environment(\.appTheme) private var appTheme

        var body: some View {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(appTheme.textPrimary)
        }
    }

    /// Standalone `< iOS 26` FAB disc that reacts to `liquidGlassLegacyEnabled`
    /// and `@Environment(\.appTheme)` without capturing `ContentView` (`self`).
    private struct LegacyFABCircleSurface<Icon: View>: View {
        let tint: Color?
        let usesAccentFillWhenThemed: Bool
        let fallbackFill: Color
        let fallbackShadowOpacity: Double
        let icon: Icon
        @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
        @Environment(\.appTheme) private var appTheme

        private var resolvedTint: Color? {
            if !appTheme.isDefault, usesAccentFillWhenThemed {
                return appTheme.controlTint.opacity(0.26)
            }
            return tint
        }

        private var resolvedFallbackFill: Color {
            if !appTheme.isDefault {
                return usesAccentFillWhenThemed ? appTheme.accent : appTheme.secondaryBg
            }
            return fallbackFill
        }

        var body: some View {
            if liquidGlassEnabled {
                icon
                    .frame(width: 56, height: 56)
                    .modifier(LiquidGlassSurface(shape: Circle(), style: .floatingButton, tint: resolvedTint))
                    .contentShape(Circle())
                    .contentShape(.contextMenuPreview, Circle())
                    .nagramTouchEffect()
            } else {
                Circle()
                    .fill(resolvedFallbackFill)
                    .overlay { icon }
                    .shadow(color: .black.opacity(fallbackShadowOpacity), radius: 8, x: 0, y: 4)
                    .contentShape(.contextMenuPreview, Circle())
            }
        }
    }

    /// Circular FAB surface wrapping its `icon`.
    ///
    /// The icon has to be passed IN rather than `.overlay`-ed on afterwards:
    /// `.glassEffect` draws the material over the view it modifies, so an
    /// overlay applied to the surface ends up UNDER the glass and disappears
    /// (verified on device — the tinted disc rendered with no glyph, pixel
    /// variance ~1.2 across its centre). Putting the icon inside means the glass
    /// is the background and the glyph rides on top of it.
    ///
    /// iOS 26+: `.glassEffect(.regular[.tint], in: .circle)`. The old manual
    /// `.shadow` is dropped on that path on purpose — Liquid Glass renders its
    /// own shadow/edge, and stacking the hand-rolled one on top reads as a dark
    /// halo rather than depth. Sub-26 keeps the original opaque circle AND its
    /// shadow, unchanged.
    ///
    /// Unlike `FolderSurface`, live glass is safe here: the FAB floats in a
    /// `safeAreaInset` over a stable backdrop and never scrolls past
    /// heterogeneous content, so the flicker that forced that type onto a
    /// sampled constant does not apply.
    @ViewBuilder
    /// [T-ios-crash-objectdestroy-fab-uaf] `static`, deliberately.
    ///
    /// This is a pure function of its parameters — it reads no instance state.
    /// But as an INSTANCE method, calling it from inside `DraggableFAB`'s
    /// stored `label` closure captured `self`, which drags an entire
    /// ContentView struct copy into that closure's heap context. When SwiftUI
    /// tears the graph down it releases the closure, destroying the stale copy
    /// field by field — and its `@State` boxes are already gone. That is the
    /// `objectdestroy.90Tm` crash (owner: ContentView), still arriving on
    /// 1.14(21) after `e3579b381` fixed only the `onTap` half.
    ///
    /// Making it static removes the last `self` capture from `label`: every
    /// other reference in there is `Self.`-qualified, a singleton, or the
    /// `fabActions` channel, and `Namespace.ID` is a value type that copies.
    ///
    /// Keep it static. Adding an instance reference here silently reintroduces
    /// the capture and the crash.
    private static func fabCircleSurface<Icon: View>(
        tint: Color?,
        usesAccentFillWhenThemed: Bool = false,
        fallbackFill: Color,
        fallbackShadowOpacity: Double,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        if #available(iOS 26.0, *) {
            icon()
                .frame(width: 56, height: 56)
                .glassEffect(
                    tint.map { Glass.regular.tint($0) } ?? Glass.regular,
                    in: .circle
                )
                // [T-fab-glass-contextmenu-regression] Without this the long-press
                // menu on the new-chat FAB stops opening.
                //
                // The pre-glass label was `Circle().fill(...)`, a filled shape,
                // so its hit-test region was the whole 56x56 disc and
                // `.contextMenu` (attached to that same view) picked up a
                // long-press anywhere on the button. The glass version's content
                // is a bare `Image` — `.frame` only reserves space, and
                // `.glassEffect` draws a material without contributing a
                // hit-testable shape — so the only interactive pixels left were
                // the glyph's own strokes. A long press on the surrounding
                // (visually filled) area hit nothing and no menu appeared.
                //
                // Tapping still worked, which is what made this look like a
                // gesture-priority fight with glassEffect rather than a hit-test
                // hole: DraggableFAB re-applies `.frame` and `.onTapGesture` at
                // ITS level, one layer out, so taps were being caught there.
                // `.contextMenu` is the only one of the three attached inside.
                //
                // Restoring an explicit circular content shape gives the glass
                // surface the same hit region the filled Circle had. Applied
                // AFTER glassEffect so it covers the rendered disc.
                .contentShape(.circle)
                // …and the same shape again for the context-menu PREVIEW.
                // `.contentShape(_:)` only sets the INTERACTION region; the
                // lifted platter resolves its shape separately and otherwise
                // falls back to the view's rectangular bounds, which is what
                // showed a grey rounded-rect slab peeking out from under the
                // circular button on long press. `ChatMessageRow` already
                // declares the two shapes separately for the same reason.
                .contentShape(.contextMenuPreview, Circle())
        } else {
            LegacyFABCircleSurface(
                tint: tint,
                usesAccentFillWhenThemed: usesAccentFillWhenThemed,
                fallbackFill: fallbackFill,
                fallbackShadowOpacity: fallbackShadowOpacity,
                icon: icon()
            )
        }
    }

    @ViewBuilder
    var fabRow: some View {
        // [T-fab-glass-contextmenu-regression] NO GlassEffectContainer here.
        //
        // The row was briefly wrapped in `GlassEffectContainer(spacing: 10)` so the
        // search FAB and the expanded search bar (which share a `glassEffectID`)
        // would morph into one another like the system Dock. That container is what
        // broke the new-chat FAB's long-press "New Chat with Group" menu.
        //
        // Verified on device by A/B-ing the view tree with the debug inspector, same
        // screen both times, looking for views owning a `UIContextMenuInteraction`:
        //   with the container:  [WKContentView, UpdateCoalescingCollectionView]
        //   without it:          [WKContentView, HostingView, UpdateCoalescingCollectionView]
        // The `HostingView` that hosts this row only gets its context-menu
        // interaction when the container is absent — inside it, SwiftUI never
        // materialises one, so no long press can ever raise the menu no matter how
        // the hit region is shaped. (That is why the earlier `.contentShape(.circle)`
        // fix did not help: it widened a hit region for an interaction that was
        // never created.)
        //
        // Dropping the container costs only the FAB→search-bar morph animation,
        // which falls back to the scale+opacity transition the row already declares.
        // The glass MATERIAL is unaffected — `.glassEffect` does not require a
        // container, and the FABs still render as glass (verified by screenshot).
        fabRowContent
    }

    /// [UI-261024-01] Space between the two buttons of the group, and
    /// between the expanded search bar and the new-chat button.
    @ViewBuilder
    private var fabRowContent: some View {
        ZStack {
            // New chat FAB (draggable)
            DraggableFAB(
                fabOnLeft: $fabOnLeft,
                dragOffset: $fabDragOffset,
                didDrag: $fabDidDrag
            ) { [fabActions] in
                // [T-ios-crash-objectdestroy-fab-uaf] Capture ONLY the channel,
                // never self. The drag guard moved to the receiver, which reads
                // the live @State rather than a captured copy.
                fabActions.send(.newChat)
            } label: {
                Self.fabCircleSurface(
                    tint: Self.newChatGlassTint,
                    usesAccentFillWhenThemed: true,
                    fallbackFill: Self.newChatBrandColor,
                    fallbackShadowOpacity: 0.2
                ) {
                    NewChatFABIcon()
                }
                .modifier(NewChatFABContextMenuModifier(fabActions: fabActions))
            }

            // Search and New Chat share `fabRow` visibility (`!hidesFABForOnboarding`),
            // so both buttons render synchronously on cold launch without waiting for hydration.
            // When the Nagram home top search bar is enabled, hide the bottom search FAB &
            // inline search bar (keeping only the New Chat FAB).
            if !sidebarTopSearchBarEnabled {
            if showSearchBar {
                // Inline search bar — fills space between edges, leaving room for New Chat
                GeometryReader { geo in
                    let fabSize: CGFloat = 56
                    let edgePad: CGFloat = 16
                    let gap: CGFloat = 10
                    let barX: CGFloat = fabOnLeft
                        ? edgePad + fabSize + gap
                        : edgePad
                    let barWidth: CGFloat = geo.size.width - edgePad * 2 - fabSize - gap

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.secondary)
                        TextField("Search chats...", text: $searchText)
                            .textFieldStyle(.plain)
                            .autocorrectionDisabled()
                            .focused($searchFocused)
                            .onChange(of: searchText) { _ in scheduleSearch() }
                        searchClearButton
                    }
                    .padding(.leading, 18)
                    .padding(.trailing, 8)
                    .frame(width: barWidth, height: fabSize)
                    .modifier(SearchBarSurface())
                    .contentShape(.capsule)
                    .modifier(FABGlassMorphID(namespace: fabGlassNamespace))
                    .position(x: barX + barWidth / 2, y: fabSize / 2)
                }
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.85, anchor: fabOnLeft ? .leading : .trailing).combined(with: .opacity),
                    removal: .scale(scale: 0.85, anchor: fabOnLeft ? .leading : .trailing).combined(with: .opacity)
                ))
                .onAppear { searchBarAppeared() }
            } else {
                // Search FAB (draggable, inverted side)
                DraggableFAB(
                    fabOnLeft: $fabOnLeft,
                    dragOffset: $searchDragOffset,
                    didDrag: $searchDidDrag,
                    inverted: true
                ) { [fabActions] in
                    fabActions.send(.openSearch)
                } label: {
                    Self.fabCircleSurface(
                        tint: nil,
                        fallbackFill: Color(UIColor.secondarySystemBackground),
                        fallbackShadowOpacity: 0.15
                    ) {
                        SearchFABIcon()
                    }
                        .modifier(FABGlassMorphID(namespace: fabGlassNamespace))
                }
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.85, anchor: fabOnLeft ? .leading : .trailing).combined(with: .opacity),
                    removal: .scale(scale: 0.85, anchor: fabOnLeft ? .leading : .trailing).combined(with: .opacity)
                ))
            }
            }
        }
        .frame(height: 56)
        .avoidingFold()
        .capsuleProtectedFrame("homeFAB")
        .padding(.bottom, 20)
    }
}

/// Long-press "New Chat with Group" menu on the new-chat FAB. Uses
/// `LiquidGlassPopoverMenu` on iOS 16–25 when legacy Liquid Glass is enabled,
/// and native `.contextMenu` on iOS 26+ or when Liquid Glass is OFF.
private struct NewChatFABContextMenuModifier: ViewModifier {
    let fabActions: FABActionChannel
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true

    private var usesLegacyGlassMenu: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassEnabled
    }

    func body(content: Content) -> some View {
        if usesLegacyGlassMenu {
            content
                .modifier(LiquidGlassLongPressMenuModifier(
                    previewInsets: EdgeInsets(),
                    previewCornerRadius: 28
                ) { [fabActions] in
                    let groups = Array(ProviderConfigStore.shared.config.modelGroups.prefix(10))
                    guard !groups.isEmpty else { return [] }
                    return [
                        LiquidGlassMenuSection(
                            headerTitle: AppLocalized("New Chat with Group"),
                            items: groups.map { group in
                                LiquidGlassMenuItem(
                                    title: group.name,
                                    systemImage: "square.stack.3d.up",
                                    action: { fabActions.send(.newChatInGroup(group.id)) }
                                )
                            }
                        )
                    ]
                })
        } else {
            content
                .contextMenu {
                    let groups = Array(ProviderConfigStore.shared.config.modelGroups.prefix(10))
                    if !groups.isEmpty {
                        Section(AppLocalized("New Chat with Group")) {
                            ForEach(groups) { group in
                                Button { [fabActions] in
                                    fabActions.send(.newChatInGroup(group.id))
                                } label: {
                                    Label(group.name, systemImage: "square.stack.3d.up")
                                }
                            }
                        }
                    }
                }
        }
    }
}
