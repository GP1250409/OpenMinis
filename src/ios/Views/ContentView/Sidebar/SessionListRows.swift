import SwiftUI

// MARK: - [T-home-list-lazy-rows] One concrete row per session id

// Why these are named structs and not inline row builders:
//
// A List only builds the rows on screen if it can count rows WITHOUT running
// their content - which it can when every ForEach element is statically one
// view. The home list's elements were `if let session = sessionForRow(id) { … }`
// (zero or one view) and, on iPhone, an `AnyView` (any number of views), so
// every ContentView body pass ran all ~4,700 row closures to count them. Field
// log 2026-10-03 22:08-22:23 (1.15, 4,722 sessions): "one pass resolved 4707 of
// 4707 rows" on every pass, and a 240-420 ms [MainStall] on 24 of 29 pushes into
// a chat and on returning home - the hitch the user saw on every back swipe.
//
// Each struct is exactly one view of a fixed type, so the ForEach row count is
// `ids.count` and only visible rows are built. The struct is also the type
// boundary that f8012dfa4 needed: the parent's type names only the struct, and
// the 8-modifier chain lives in the struct's own body type, so stackList's
// metadata stays shallow without the AnyView that made rows uncountable.
//
// All inputs are values (no closures capturing ContentView - see
// [T-ios-crash-contextmenu-uaf]); the menu goes through the same
// SessionMenuActionChannel as before.

/// iPhone (compact, `stackList`) row: a tap opens the session through
/// `SessionMenuActionChannel` (`.open`), which replaces the navigation path.
///
/// [T-nav-ghost-row-link] This used to be a hidden `NavigationLink(value:)` in
/// the row's background. After a session had been opened from its row and the
/// user swiped back, the next PROGRAMMATIC push (a new chat from the FAB or a
/// folder card) brought that session back underneath the new chat, so Back had
/// to be pressed twice. The mechanism - the List's value link being re-applied
/// to the path - is inferred from the log below (nothing in the app writes that
/// element; no deferred navigation was pending), not reproduced in isolation. Field log
/// 2026-10-04 12:31-12:33: FD704863 entered from its row (no openSession line),
/// swiped back (nav depth=0), then a new chat logged `nav depth=2` with
/// FD704863's view rebuilt under the draft; new chats whose previous entry was a
/// programmatic push stayed at depth 1. With no value links in the list, every
/// push from the home list goes through the app's own path writes.
struct SessionStackRow: View {
    let session: ChatSession
    let isActive: Bool
    let isSuspended: Bool
    let highlightQuery: String?
    let matchSnippet: String?
    let isRegeneratingTitle: Bool
    let inFolder: Bool
    let isLastInFolder: Bool
    var compactSidebar = false
    /// [FIX-261103-10] A drag is over this row's folder: the member rows
    /// light up with the card, the same area that takes the drop.
    var isDropTarget = false
    /// [FEAT-261024-04] Set for a chat's mirror row in the Unread section:
    /// where the chat lives. nil everywhere else.
    var unreadSource: UnreadPartition.Source? = nil
    /// The chat is unread (the menu offers Mark as Read, else Mark as Unread).
    var isUnread = false
    let menuActions: SessionMenuActionChannel
    var folderSpacingAfter: CGFloat = 0

    var body: some View {
        let _ = HomeListPerf.rowBuilt()
        Button { [menuActions, sid = session.id] in
            guard !LiquidGlassPopoverMenu.wasJustPresented else { return }
            menuActions.send(.open(sid))
        } label: {
            SessionRow(
                session: session,
                compactSidebar: compactSidebar,
                // [T-ios-ipad-sidebar-running-indicator-stale] Running / suspended as
                // VALUES so a flip re-evaluates this row in place.
                isActive: isActive,
                isSuspended: isSuspended,
                highlightQuery: highlightQuery,
                matchSnippet: matchSnippet,
                topInset: SessionRowInsets.top(inFolder: inFolder, compactSidebar: compactSidebar),
                bottomInset: SessionRowInsets.bottom(inFolder: inFolder, isLast: isLastInFolder, compactSidebar: compactSidebar),
                unreadSource: unreadSource
            )
            // [T-ios-session-list-equatable-jank] Gate parent-driven re-eval on
            // SessionRow's cheap custom ==.
            .equatable()
        }
        .background { FolderDropZone(role: dropRole) }
        .buttonStyle(SessionRowPressStyle(inFolder: inFolder, isLast: isLastInFolder, compactSidebar: compactSidebar))
        // Entry D: long-press then move drags the session id; skipped on
        // iOS 16–25 when legacy Liquid Glass is ON so UIDragInteraction does
        // not defer presenting LiquidGlassPopoverMenu until finger release.
        .modifier(SessionRowDraggableModifier(sessionId: session.id))
        .overlay {
            if isRegeneratingTitle {
                ZStack {
                    Color(NagramOpticsThemeBridge.fallbackPageBackground()).opacity(0.7)
                    ProgressView()
                }
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowSeparatorTint(.clear)
        .listRowBackground(Color.clear)
        .modifier(SessionRowContextMenu(
            key: MenuKey(sid: session.id, pinned: session.isPinned, title: session.title, filed: session.isFiled, unread: isUnread, autoFiled: session.isAutoFiled),
            actions: menuActions,
            inFolder: inFolder,
            compactSidebar: compactSidebar,
            sourceFolderId: session.folderId))
            .padding(.bottom, folderSpacingAfter)
            // MOD: the welded group segment sits OUTSIDE the context-menu
            // source. While the menu is up — and during its dismissal — the
            // system hides the source view and animates a platter snapshot.
            // With the segment inside the source, that hid the group around
            // the row and the returning card landed on a white hole
            // (photo_AA0E5536, photo_43A30060: white corners around a lone
            // card). Out here it stays painted the whole time.
            .background {
                if inFolder {
                    FolderMemberRowBackground(isLast: isLastInFolder, compactSidebar: compactSidebar)
                        .overlay { if isDropTarget { FolderMemberRowDropTint(isLast: isLastInFolder, compactSidebar: compactSidebar) } }
                        .allowsHitTesting(false)
                }
            }
        // Swipe left to delete. Also active inside folder member rows in the
        // search/selection fallback List (the idle Home list is the native
        // accordion collection, which implements the same reveal in UIKit).
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                menuActions.send(.delete(session.id))
            } label: {
                Label(AppLocalized("Delete"), minisSymbol: "trash")
            }
        }
    }
}

/// Conditionally attaches `.draggable(sessionId)` so `UIDragInteraction` does
/// not compete with `LiquidGlassLongPressMenuModifier` on iOS 16–25 when legacy
/// Liquid Glass is enabled.
private struct SessionRowDraggableModifier: ViewModifier {
    let sessionId: String
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true

    private var shouldAttachDrag: Bool {
        if #available(iOS 26.0, *) { return true }
        return !liquidGlassEnabled
    }

    func body(content: Content) -> some View {
        if shouldAttachDrag {
            content.draggable(sessionId)
        } else {
            content
        }
    }
}

/// MOD: long-press menu of a stack row.
///
/// Both folder member rows and ungrouped session rows mask the context-menu
/// platter snapshot with `FolderLiftPreviewShape` (12pt compact / 6pt non-compact
/// side insets, matching card height and continuous corner radius 16/15) and
/// render `FolderLiftedCard` behind the row label while pressed, so non-grouped
/// and grouped rows lift with the exact same card surface, hairline edge, corner
/// radius, and full-contrast text. Folder member rows keep their welded segment
/// outside the context-menu source so the group is never carved open while held.
struct SessionRowContextMenu: ViewModifier {
    let key: MenuKey
    let actions: SessionMenuActionChannel
    let inFolder: Bool
    var compactSidebar = false
    var sourceFolderId: String? = nil
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @AppStorage(LiquidGlassChromeSizeSettings.defaultsKey) private var compact40ptEnabled: Bool = false
    @AppStorage(LiquidGlassChromeSizeSettings.iconDefaultsKey) private var compact40ptIconEnabled: Bool = false

    private var usesLegacyGlassMenu: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassEnabled
    }

    func body(content: Content) -> some View {
        let _ = compact40ptEnabled
        let _ = compact40ptIconEnabled
        let side = CompactSidebarRowMetrics.sideInset(compact: compactSidebar)
        let memberVertical = CompactSidebarRowMetrics.memberContextPreviewVerticalInset
        let looseVertical: CGFloat = compactSidebar ? 0 : memberVertical
        let previewVertical = inFolder ? memberVertical : looseVertical
        if usesLegacyGlassMenu {
            content
                .modifier(LiquidGlassLongPressMenuModifier(
                    previewInsets: EdgeInsets(top: previewVertical, leading: side, bottom: previewVertical, trailing: side),
                    previewCornerRadius: CompactSidebarRowMetrics.folderCardCornerRadius,
                    dragPayload: LiquidGlassLongPressDragPayload(sessionId: key.sid, sourceFolderId: sourceFolderId)
                ) {
                    SessionContextMenu.liquidGlassSections(key: key, actions: actions)
                })
        } else {
            content
                .contentShape(.contextMenuPreview, FolderLiftPreviewShape(
                    compactSidebar: compactSidebar,
                    verticalInset: previewVertical
                ))
                .contextMenu {
                    // [T-ios-crash-contextmenu-uaf] Value-only menu view, no closure captures.
                    SessionContextMenu(key: key, actions: actions).equatable()
                }
        }
    }
}

/// iPad / Mac (`splitList`) row: selected through `List(selection:)` + `.tag`.
struct SessionSplitRow: View {
    let session: ChatSession
    let isHighlighted: Bool
    let isActive: Bool
    let isSuspended: Bool
    let highlightQuery: String?
    let matchSnippet: String?
    let isRegeneratingTitle: Bool
    /// The id the context menu acts on: the real id for a persisted draft row,
    /// nil for a never-sent draft (no menu). See [T-ios-ipad-new-session-contextmenu-broken].
    let menuSid: String?
    let inFolder: Bool
    let isLastInFolder: Bool
    /// [FIX-261103-10] A drag is over this row's folder: the member rows
    /// light up with the card, the same area that takes the drop.
    var isDropTarget = false
    /// [FEAT-261024-04] See SessionStackRow.
    var unreadSource: UnreadPartition.Source? = nil
    var isUnread = false
    /// [FEAT-261024-06] A mirror row's own tag ("unread:<sessionId>"); the
    /// List's selection binding maps it back to the chat.
    var rowTag: String? = nil
    let menuActions: SessionMenuActionChannel
    @Environment(\.appTheme) private var appTheme

    private static let highlightFill = Color(red: 183/255.0, green: 175/255.0, blue: 150/255.0).opacity(0.3)

    private var activeHighlightFill: Color {
        appTheme.isDefault ? Self.highlightFill : appTheme.controlTint.opacity(0.18)
    }

    var body: some View {
        let _ = HomeListPerf.rowBuilt()
        SessionRow(
            session: session,
            isHighlighted: isHighlighted,
            isActive: isActive,
            isSuspended: isSuspended,
            highlightQuery: highlightQuery,
            matchSnippet: matchSnippet,
            topInset: SessionRowInsets.top(inFolder: inFolder),
            bottomInset: SessionRowInsets.bottom(inFolder: inFolder, isLast: isLastInFolder),
            unreadSource: unreadSource
        )
        .equatable()
        .background { FolderDropZone(role: dropRole) }
        .modifier(SessionRowDraggableModifier(sessionId: session.id))
        .overlay {
            if isRegeneratingTitle {
                ZStack {
                    Color(NagramOpticsThemeBridge.fallbackPageBackground()).opacity(0.7)
                    ProgressView()
                }
            }
        }
        // [T-ios-selected-session-contextmenu] On the row CONTENT, below the
        // selection layer, so it fires on the selected row too (GH#30).
        .modifier(SessionSplitRowContextMenu(
            menuSid: menuSid,
            pinned: session.isPinned,
            title: session.title,
            filed: session.isFiled,
            unread: isUnread, autoFiled: session.isAutoFiled,
            actions: menuActions,
            inFolder: inFolder,
            sourceFolderId: session.folderId
        ))
        .tag(rowTag ?? session.id)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowSeparatorTint(.clear)
        .listRowBackground(
            ZStack {
                if inFolder {
                    FolderMemberRowBackground(isLast: isLastInFolder)
                        .overlay { if isDropTarget { FolderMemberRowDropTint(isLast: isLastInFolder) } }
                    // Flush selection band inside the group; the last member's
                    // band takes the container's bottom radii.
                    if isHighlighted {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 0,
                            bottomLeadingRadius: isLastInFolder ? 16 : 0,
                            bottomTrailingRadius: isLastInFolder ? 16 : 0,
                            topTrailingRadius: 0,
                            style: .continuous
                        )
                        .fill(activeHighlightFill)
                        .padding(.horizontal, 6)
                        .padding(.bottom, isLastInFolder ? 4 : 0)
                    }
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isHighlighted ? activeHighlightFill : Color.clear)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                }
            }
        )
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if let menuSid {
                Button(role: .destructive) {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    menuActions.send(.delete(menuSid))
                } label: {
                    Label(AppLocalized("Delete"), minisSymbol: "trash")
                }
            }
        }
    }
}

/// Long-press context menu for iPad/Mac split rows: delegates to
/// `SessionRowContextMenu` when `menuSid` is present so iOS 16–25 iPad split
/// sidebars match iPhone's Liquid Glass context menu.
private struct SessionSplitRowContextMenu: ViewModifier {
    let menuSid: String?
    let pinned: Bool
    let title: String?
    let filed: Bool
    let unread: Bool
    let autoFiled: Bool
    let actions: SessionMenuActionChannel
    let inFolder: Bool
    var sourceFolderId: String? = nil

    func body(content: Content) -> some View {
        if let menuSid {
            content.modifier(SessionRowContextMenu(
                key: MenuKey(sid: menuSid, pinned: pinned, title: title, filed: filed, unread: unread, autoFiled: autoFiled),
                actions: actions,
                inFolder: inFolder,
                sourceFolderId: sourceFolderId
            ))
        } else {
            content
        }
    }
}

/// [FIX-261103-10] A row's drop zone: part of its folder's card when it is a
/// member row, otherwise a catcher for whatever target is near.
extension SessionStackRow {
    var dropRole: FolderDropRole {
        if inFolder, let fid = session.folderId { return .member(folderId: fid) }
        return .catcher
    }
}

extension SessionSplitRow {
    var dropRole: FolderDropRole {
        if inFolder, let fid = session.folderId { return .member(folderId: fid) }
        return .catcher
    }
}

extension ChatSession {
    /// Stand-in for a row id that resolves to no session. Group ids come from
    /// `sessions` (plus the iPad draft, which sessionForRow resolves), so this
    /// should never render; it exists so a row is always exactly one view.
    /// HomeListPerf counts these as `nil` lookups.
    static func missingRowPlaceholder(_ id: String) -> ChatSession {
        ChatSession(id: id, title: nil, category: nil, modelId: "",
                    createdAt: .distantPast, updatedAt: .distantPast, lastMessage: nil)
    }
}

/// [PAR-261022-01] A row's space above and below the avatar (see
/// `SessionRow.topInset`): keeps inter-avatar vertical spacing identical inside
/// expanded folder cards and outside in ungrouped sections.
enum SessionRowInsets {
    static func top(inFolder: Bool, compactSidebar: Bool = false) -> CGFloat {
        if compactSidebar {
            return inFolder ? CompactSidebarRowMetrics.folderMemberVerticalInset : CompactSidebarRowMetrics.normalRowVerticalInset
        }
        return 12
    }
    /// The last member's 4 extra (non-compact List) is the card's bottom gutter
    /// (`FolderMemberRowBackground` ends 4pt above the row).
    static func bottom(inFolder: Bool, isLast: Bool, compactSidebar: Bool = false) -> CGFloat {
        if compactSidebar {
            return inFolder ? CompactSidebarRowMetrics.folderMemberVerticalInset : CompactSidebarRowMetrics.normalRowVerticalInset
        }
        return inFolder ? (isLast ? 16 : 12) : 12
    }
}

/// [T-nav-ghost-row-link] Press feedback for SessionStackRow's Button: the whole
/// row is the hit area and shows a fill while pressed, standing in for the cell
/// highlight the hidden NavigationLink used to get. A custom style also keeps
/// List from tinting the row's text with the accent colour.
///
/// [PAR-261022-01] The fill has the iPad selection's shape: a loose row's is a
/// rounded rect 6pt in from the sides and 2pt from top and bottom; a group
/// member's is a square band across the card's inner width, the last one
/// rounded by the card's bottom corners - not spilling into the gutters.
struct SessionRowPressStyle: ButtonStyle {
    var inFolder = false
    var isLast = false
    var compactSidebar = false

    // The context-menu preview is a snapshot of THIS view only, so the row
    // paints its own background here (listRowBackground is ignored by the
    // native accordion host).
    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if inFolder {
            // MOD: the welded segment is painted in EVERY state, and the
            // lifted card is drawn ON TOP of it while the menu holds the row.
            //
            // The old style replaced the segment with a lone card while
            // pressed. The context menu hides the source row and shows a
            // platter snapshot of it, so the group behind the platter was
            // carved open at that row (no segment in the 6pt side strips or
            // the 4pt bands); when the menu was cancelled the returning
            // platter crossed that hole and read as a rounded card left lying
            // over the group (video_B6D9D356.mp4, 3.4-4.0 s). Keeping the
            // segment means the group is continuous the whole time and the
            // platter lands on the same surface it left.
            //
            // The card stays (not just a tint): the platter's snapshot has a
            // transparent backdrop, and a member segment is a material on
            // iOS 26 — the lifted card must be the solid folder surface to
            // keep the accepted look (6pt/4pt gaps, radius 16, card colour).
            configuration.label
                .contentShape(Rectangle())
                // The welded segment is painted by SessionStackRow OUTSIDE
                // the context-menu source; only the lifted card lives here.
                .background {
                    if configuration.isPressed {
                        FolderLiftedCard(
                            bottomInset: CompactSidebarRowMetrics.memberContextPreviewVerticalInset,
                            compactSidebar: compactSidebar
                        ).allowsHitTesting(false)
                    }
                }
        } else {
            let looseVertical: CGFloat = compactSidebar ? 0 : CompactSidebarRowMetrics.memberContextPreviewVerticalInset
            configuration.label
                .contentShape(Rectangle())
                .background {
                    ThemedSidebarPageBackground()
                    if configuration.isPressed {
                        FolderLiftedCard(
                            topInset: looseVertical,
                            bottomInset: looseVertical,
                            compactSidebar: compactSidebar
                        ).allowsHitTesting(false)
                    }
                }
        }
    }
}

/// Theme-aware page background for sidebar lists and non-folder rows.
/// Uses `NagramOpticsThemeBridge` so sidebar views stay decoupled from
/// `ChatColors` in isolated regression harnesses while matching the selected
/// `ChatTheme` (ChatGPT / Claude / DeepSeek / Default) uniformly in production.
struct ThemedSidebarPageBackground: View {
    @Environment(\.appTheme) private var appTheme
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false

    var body: some View {
        let _ = wallpaperId
        let _ = homeWallpaperEnabled
        if NagramOpticsThemeBridge.hasActiveHomeWallpaper() {
            Color.clear
        } else if appTheme.isDefault {
            Color(NagramOpticsThemeBridge.fallbackPageBackground())
        } else {
            appTheme.pageBg
        }
    }
}

/// MOD: the lone folder card surface a session row draws behind its content
/// while pressed / held by the context menu: matching `FolderSurface(kind: .lone)`
/// fill, hairline edge, continuous corner radius, and horizontal side insets.
/// Solid on purpose — it is what the platter's snapshot shows, and a segment
/// is a material on iOS 26.
struct FolderLiftedCard: View {
    var isDropTarget = false
    var topInset: CGFloat = CompactSidebarRowMetrics.memberContextPreviewVerticalInset
    let bottomInset: CGFloat
    var compactSidebar = false
    var body: some View {
        Color.clear
            .modifier(FolderCardBackground(isDropTarget: isDropTarget, isExpanded: false))
            .padding(.horizontal, CompactSidebarRowMetrics.sideInset(compact: compactSidebar))
            .padding(.top, topInset)
            .padding(.bottom, bottomInset)
    }
}

/// MOD: context-menu preview mask for a session row: the lone folder card
/// exactly — 12pt compact / 6pt non-compact side insets, `verticalInset`
/// top/bottom (4pt for member rows, 0pt for compact ungrouped rows), and
/// continuous corner radius matching `FolderCardBackground`.
///
/// `.contentShape(.contextMenuPreview, _)` masks the platter's snapshot, so
/// both grouped and ungrouped held rows appear in the exact card drawn by
/// `FolderLiftedCard`, with nothing outside the rounded card bleeding into the lift.
struct FolderLiftPreviewShape: Shape {
    var compactSidebar = false
    var verticalInset: CGFloat = CompactSidebarRowMetrics.memberContextPreviewVerticalInset
    static var cornerRadius: CGFloat { CompactSidebarRowMetrics.folderCardCornerRadius }

    func path(in rect: CGRect) -> Path {
        RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
            .path(in: rect.insetBy(
                dx: CompactSidebarRowMetrics.sideInset(compact: compactSidebar),
                dy: verticalInset
            ))
    }
}
