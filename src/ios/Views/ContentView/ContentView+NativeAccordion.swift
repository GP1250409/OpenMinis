import SwiftUI
import UIKit

extension ContentView {
    var nativeAccordionSidebar: AnyView {
        let groups = groupedSessionIDs(filteredSessions)
        // Normal (non-search) rows have exactly two single-line texts and a
        // 44pt icon. Calculate their invariant height without instantiating
        // thousands of SessionRow views. Search snippets retain the old List.
        let title = UIFont.systemFont(ofSize: accordionFontSettings.scaledApp(16), weight: .semibold).lineHeight
        let subtitle = UIFont.systemFont(ofSize: accordionFontSettings.scaledApp(14)).lineHeight
        let rowHeight = ceil(max(44, title + 4 + subtitle) + 24)
        let items: [AccordionRenderSection] = groups.enumerated().map { index, group in
            let folder = group.folderId != nil
            let members = folder ? group.accordionMemberIDs : group.ids
            let hasLabel = folder ? group.showsGroupsHeader
                // [T-sidebar-recent-section] Both labelled date buckets keep
                // their 32pt label slot even when they are the first section —
                // Recent is always index 0, and a zero-height label would drop
                // its clock/title/chevron row entirely.
                : (index > 0 || group.label == "Pinned" || group.label == "Recent")
            return AccordionRenderSection(group: group, members: members,
                geometry: AccordionSectionGeometry(id: group.id, folderID: group.folderId,
                    count: members.count, rowHeight: rowHeight,
                    labelHeight: hasLabel ? 32 : 0, headerHeight: folder ? 68 : 0,
                    footerHeight: folder ? 4 : 0))
        }
        return AnyView(
            FloatingSidebarSurface {
                NativeAccordionList(sections: items, viewport: accordionViewport, bottomInset: nativeFabInset,
                    toggle: { id in toggleFolderCollapsed(id) },
                    render: { group, index, role in
                        nativeAccordionCell(group, index: index, role: role)
                    })
                .opacity(didInitialLoad ? 1 : 0)
                .overlay { if didInitialLoad, filteredSessions.isEmpty { emptyState } }
            } controls: {
                if !hidesFABForOnboarding(listIsEmpty: filteredSessions.isEmpty) {
                    fabRow
                        .background {
                            GeometryReader { geo in
                                Color.clear
                                    .onAppear { nativeFabInset = geo.size.height }
                                    .onChange(of: geo.size.height) { nativeFabInset = $0 }
                            }
                        }
                }
            }
            .ignoresSafeArea(.keyboard, edges: showSearchBar ? [] : .bottom)
        )
    }

    private func nativeAccordionCell(_ group: SidebarGroup, index: Int, role: AccordionCellRole) -> AnyView {
        switch role {
        case .label:
            return AnyView(
                HStack {
                    if group.folderId != nil {
                        Text("Groups").font(.subheadline.weight(.semibold)).foregroundStyle(Color(UIColor.secondaryLabel))
                    } else {
                        sectionHeader(index: index, group: group)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(StickySectionLabelBackdrop())
            )
        case .folder:
            return AnyView(folderSectionHeader(group, nativeAccordion: true))
        case .member(let row):
            let id = group.ids[row]
            return AnyView(
                // The row paints its own background (inside the context-menu
                // preview); nothing is added around it here.
                // [T-sidebar-recent-section] A read-but-recent Recent row is
                // drawn dim; every other bucket's group has an EMPTY dimmedIds
                // set, so this is opacity 1 there.
                stackRow(id, group: group)
                    .opacity(group.isDimmed(id) ? RecentSectionPlanner.dimOpacity : 1)
            )
        }
    }
}

/// Soft translucent backdrop for sticky date/group labels ("置顶", "最近", "本月", "Groups").
/// Only affects the background behind the label so the foreground label text stays 100% sharp
/// while rows scrolling underneath fade softly instead of being hard-clipped.
private struct StickySectionLabelBackdrop: View {
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let bg = Color(UIColor.systemBackground)
        if #unavailable(iOS 26.0), liquidGlassEnabled, !reduceTransparency {
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.0),
                                .init(color: .black, location: 0.68),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                LinearGradient(
                    stops: [
                        .init(color: bg.opacity(0.84), location: 0.0),
                        .init(color: bg.opacity(0.62), location: 0.65),
                        .init(color: bg.opacity(0.0), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            bg
        }
    }
}
