#!/usr/bin/env python3
"""Linux-safe source contracts, not a substitute for Swift/UIKit execution."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
V = ROOT / 'src/ios/Views'
checks = 0

def read(path):
    return (V / path).read_text()

def check(condition, name):
    global checks
    assert condition, name
    checks += 1

capsule = read('ContentView/Sidebar/RecentPinnedFloatingCapsule.swift')
data = read('ContentView/ContentView+RecentPinnedCapsule.swift')
content = read('ContentView/ContentView.swift')
toolbar = read('ContentView/ContentView+SidebarToolbar.swift')
listing = read('ContentView/ContentView+SessionList.swift')
native = read('ContentView/ContentView+NativeAccordion.swift')
controller = read('ContentView/Sidebar/NativeAccordionList.swift')
chrome = read('ContentView/Sidebar/SidebarNavigationChrome.swift')
session_row = read('ContentView/Sidebar/SessionRow.swift')
headers = read('ContentView/ContentView+SectionHeaders.swift')
grouping = read('ContentView/ContentView+SidebarGrouping.swift')
surfaces = read('ContentView/Sidebar/SidebarSurfaces.swift')
settings_chrome = read('ContentView/Support/NagramSettingsChrome.swift')
settings = read('Settings/AppearanceSettingsView.swift')

key = '"nagramRecentPinnedCapsuleEnabled"'
for s, name, expr in [(content, 'home', 'RecentPinnedCapsuleSettings.defaultsKey'), (settings, 'settings', key)]:
    check(re.search(r'@AppStorage\(' + re.escape(expr) + r'\) (?:private )?var recentPinnedCapsuleEnabled: Bool = false', s), name + ' opt-in defaults false')
check('static let defaultsKey = ' + key in capsule, 'stable defaults key')
check('RecentPinnedCapsuleSettings' not in settings, 'standalone appearance harness has no capsule type dependency')
check('private struct HomeWallpaperBackdrop' not in listing and 'struct HomeWallpaperBackdrop:' in listing,
      'HomeWallpaperBackdrop is internal for capsule full list')
check('private struct HomeWallpaperTintEnvironmentModifier' not in listing and 'struct HomeWallpaperTintEnvironmentModifier:' in listing,
      'HomeWallpaperTintEnvironmentModifier is internal for capsule full list')
check('recentPinnedCapsuleEnabled && !isSelecting' in data
      and 'guard usesRecentPinnedCapsule && !isSearching else { return groups }' in data,
      'capsule stays active in Home nav bar during search while active search still surfaces pinned hits and select retains original chrome')
check('list: sessions, folders: folders, snapshot: snapshot' in data, 'real complete source including folders')
check('collapsed: false, showAll: true' in data, 'full list ignores collapsed/page state')
check('aboveFoldCount:' not in data, 'capsule not suppressed by traditional above-fold threshold')
check('enabled: unreadSection.isEnabled' in data, 'respects recent visibility setting')
check('partition.section?.rows' in data and 'row.source' in data and 'row.isRead' in data,
      'reuses recent planner ordering, sources and dimming')
check('!$0.isChild && $0.isPinned' in data, 'pinned includes folder members, excludes children')
check('seen.insert($0.id).inserted' in data, 'pin identity dedup')
check('group.folderId == nil && group.label == "Pinned"' in data, 'only standalone pin bucket removed')
check('!group.isUnreadSection' in data, 'mirror bucket removed')
check('mirroredIds' not in data and 'group.ids =' not in data, 'date and folder original rows never removed')
check(listing.count('capsuleAdjustedGroups(groupedSessionIDs(') == 2, 'stack fallback and split group filters')
check('capsuleAdjustedGroups(groupedSessionIDs(filteredSessions))' in native, 'native filter')
check('topAccessoryInset: recentPinnedCapsuleInset' in native, 'native slot wired')
check('topAccessoryInset: recentPinnedCapsuleInset' in listing, 'feather slot wired')
check(listing.count('Color.clear.frame(height: recentPinnedCapsuleInset)') == 2, 'both fallback slots')
check('usesRecentPinnedCapsule && !recentPinnedCapsuleData.isEmpty' in data, 'all empty releases height')
check('static var barHeight: CGFloat { LiquidGlassNavBarMetrics.toolbarCapsuleDiameter }' in capsule,
      'capsule height tracks leading/trailing nav bar capsule diameter (44/40pt)')
check('static var fixedWidth: CGFloat { isCompact ? 216.0 : 228.0 }' in capsule,
      'capsule has fixed width synchronized with 44/40pt chrome setting')
check('static var slotHeight: CGFloat { 0.0 }' in capsule,
      'nav-bar hosted capsule occupies zero vertical slot below nav bar')
check('NavBarCenteredTitle {\n                        RecentPinnedFloatingCapsule(' in toolbar,
      'capsule hosted inside Home nav bar centered principal slot')
check('RecentPinnedFloatingCapsule(' not in listing,
      'old below-nav-bar capsule overlay removed from session list')
check('resolvedNavBarInset() + topAccessoryInset' in controller, 'nav plus accessory rest inset')
check('resolvedRestTopInset() + (topSearchBarEnabled' in controller, 'separate pull-search slot')
check('-resolvedRestTopInset()' in controller, 'default rest respects accessory')
check('updateSearchClearanceMinHeight(navTop: restTop' in controller, 'short-content clearance')
check('y: resolvedRestTopInset() + extraTop + 8' in controller, 'mini bar below capsule')
check('navTop + topAccessoryInset - startY + 24' in controller, 'native feather extends through capsule')
check('topSearchChrome.topAccessoryInset' in chrome, 'SwiftUI feather parity')
check('topSearchBarEnabled || topAccessoryInset > 0' in controller, 'anchor and empty-layout handling without search')
button = capsule[capsule.index('    private func currentCategoryButton'):capsule.index('    private func previewSlidingLine')]
check(button.count('Button {') == 1 and 'tabCircleButton' not in capsule, 'single category control')
check('onOpenFullList(resolvedTab)' in button and 'switchTab' not in button, 'button only opens current list')
check('Circle().fill(activeAccentColor)' not in button and 'activeOnAccentColor' not in capsule, 'borderless floating icon without blue circle fill')
check('struct NagramPinnedListIconShape: Shape' in capsule and 'FillStyle(eoFill: true)' in capsule, 'exact Nagram PinnedList vector shape')
check('struct NagramRecentListIconShape: Shape' in capsule and 'lineWidth: 1.33 * (size / 24.0)' in capsule, 'matched Scheme A RecentList vector shape')
check(capsule.count('RecentPinnedCategoryGlyph(') == 2, 'capsule button and full-list empty state share custom vector glyph')
check('UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)' in capsule and 'override func traitCollectionDidChange(' in capsule, 'dark-mode stripe color resolved explicitly against traitCollection')
check('isDark: colorScheme == .dark' in capsule and 'appTheme.isDefault ? UIColor.white : appTheme.textPrimaryUIColor' in capsule, 'dark-mode active stripe uses bright white')
check('private final class RecentCapsuleGestureUIView: UIView, ChatSwipeBackExcluded' in capsule and 'func chatSwipeBackExcluded(at point: CGPoint) -> Bool' in capsule, 'capsule excludes Home-to-Settings horizontal swipe')
check('evaluateMidDragSwitch(dx: translation.x, dy: translation.y' in capsule and 'abs(dx) >= 24' in capsule and 'hasSwitchedThisDrag = true' in capsule, 'horizontal swipe triggers immediately mid-drag once per gesture')
check('let target: RecentPinnedCapsuleTab = (resolvedTab == .recent) ? .pinned : .recent' in capsule and 'toggleTab(direction: direction)' in capsule, 'bidirectional circular toggle between recent and pinned')
check('guard data.hasBothTabs else { return }' in capsule, 'empty categories skipped')
check('isCategoryTransition = true' in capsule and 'isCategoryTransition = false' in capsule, 'two transition modes')
check('insertion: .offset(x:' in capsule and 'insertion: .offset(y:' in capsule, 'horizontal categories vertical sessions')
check('private func handleBodyTap(item: RecentPinnedCapsuleItem)' in capsule and 'isBodyPressed = false\n        onOpenSession(item.id)' in capsule, 'tap opens the displayed session directly')
check('guard count > 1 else { return }' in capsule and 'let next = ((safeIndex + direction) % count + count) % count' in capsule, 'vertical step wraps inside the current list')
check('case .vertical:' in capsule and 'if abs(dy) >= 24 || (abs(vy) >= 340 && abs(dy) >= 10)' in capsule and 'onMessageStep?(dy < 0 ? 1 : -1)' in capsule, 'swipe up steps next, swipe down previous, same mid-drag threshold')
check('onBodyLongPress' not in capsule and 'didActivateLongPress' not in capsule and 'impactGenerator' not in capsule and 'pressScale' not in capsule and 'Long-press' not in capsule, 'long-press gesture and squeeze entirely removed')
check('UISelectionFeedbackGenerator()' in capsule and 'selectionGenerator.prepare()' in capsule and 'selectionGenerator.selectionChanged()' in capsule, 'pre-warmed selection haptics on tap and swipe detents')
capsule_body = capsule[capsule.index('    private func capsuleBody('):capsule.index('    private func sessionAvatarTile(')]
capsule_inner, capsule_shell = capsule_body.split('.modifier(RecentCapsuleGlassSurface(', 1)
check('onDragOffsetChanged: (CGPoint) -> Void' in capsule
      and '.offset(x: reduceMotion ? 0 : horizontalDrag, y: reduceMotion ? 0 : verticalDrag)\n                .frame(height: barHeight)\n                .clipped()' in capsule_inner
      and '.offset(x: reduceMotion ? 0 : horizontalDrag, y: reduceMotion ? 0 : verticalDrag)' not in capsule_shell,
      'both axes rubber-band only the clipped inner text layer while keeping the capsule shell stationary')
check('SessionRow(' in capsule, 'existing row reused in sheet')
check('lockStore.isVisuallyLocked(item.id)' in capsule, 'locked title not leaked')
check('onDismiss: { finishRecentPinnedListDismissal() }' in content, 'navigation after sheet dismissal')
check(data.index('pendingCapsuleSessionId = id') < data.index('recentPinnedListRoute = nil'), 'queue before dismiss')
check('guard sessionForRow(id) != nil else { return }' in data, 'deleted session guarded')
check('NagramGlassSwiftUIBackdrop(' in capsule and 'usesWallpaperTint: NagramOpticsThemeBridge.hasActiveHomeWallpaper()' in capsule and 'showsShadow: colorScheme != .light' in capsule, 'nav-bar capsule glass matches flanking Home nav bar circles')
check('.accessibilityIdentifier("home.nav.recentPinnedCapsule")' in capsule, 'nav-bar capsule publishes stable accessibility identifier')
check('private func isHomeNavPrincipalCapsule(_ view: UIView, in bar: UINavigationBar) -> Bool' in settings_chrome and '"home.nav.recentPinnedCapsule"' in settings_chrome and 'cachedHomeHasPrincipalCapsule = sawPrincipalCapsule' in settings_chrome, 'nav platter coordinator isolates centered capsule from edge slot capture and chrome hiding')
check('var usesHomeWallpaperSurface = false' in session_row and 'activeHomeWallpaperTileFill' in session_row and 'NagramOpticsThemeBridge.activeWallpaperCardColor(isDark)' in session_row, 'FolderComposedIcon harmonizes squircle tile fill with Home wallpaper card surface')
check('usesHomeWallpaperSurface: true' in headers and 'usesHomeWallpaperSurface: true' in controller and 'usesHomeWallpaperSurface: true' in grouping, 'Home folder cards and mini-bars opt into wallpaper tile harmonization')
check('struct FolderCardRing: View' in surfaces and 'NagramOpticsThemeBridge.hasActiveHomeWallpaper()' in surfaces and 'activeWallpaperCardColor(isDark)' in surfaces, 'FolderCardRing matches Home wallpaper card fill')
check('LiquidGlassSegmentedControl(' in capsule and 'size: .pageHeader' in capsule and 'usesGlassPillSwitcher' in capsule, 'full list header uses Logs-style capsule segmented control')
check('hasActiveHomeWallpaper' in chrome and 'Color.white.opacity(0.14)' in chrome and 'idleStrokeColor' in chrome, 'dark-mode home search bar legible over wallpaper')
check('CAMediaTimingFunction(name: .easeInEaseOut)' in capsule and 'CAMediaTimingFunction(name: .easeInOut)' not in capsule, 'valid CoreAnimation timing function name')
check('reduceMotion' in capsule and 'reduceTransparency' in capsule, 'accessibility fallback')
surface = read('ContentView/Support/LiquidGlassSurface.swift')
notice = read('Chat/AssistantBlockView.swift').split('        case .info:', 1)[1].split('    @ViewBuilder', 1)[0]
check('trailingIconSize: CGFloat { isCompact ? 21.5 : 24.0 }' in capsule,
      'enlarge both trailing glyphs while preserving compact and standard geometry')
check('usesHomeWallpaperFeather: true' in data and 'usesHomeWallpaperFeather: usesHomeWallpaperFeather' in surface
      and 'v.usesChatWallpaperProvider = { NagramOpticsThemeBridge.hasActiveHomeWallpaper() }' in settings_chrome,
      'opt-in full-list top feather samples Home wallpaper')
check('if NagramOpticsThemeBridge.hasActiveHomeWallpaper() {\n                                FolderWeldStrip(' in headers,
      'the translucent wallpaper weld excludes the separate preview body')
check('guard !cachedHomeHasPrincipalCapsule else { return }' not in settings_chrome
      and 'private struct HomePrincipalCapsuleSnapshot' in settings_chrome
      and 'NagramHomePlainTitleRevealView(capsuleImage: capsule.fullImage, rectInNav: clamped)' in settings_chrome
      and 'buildHomeSide(in: nav, includePrincipalCapsule: true)' in settings_chrome
      and 'fixedChromeReleaseMorphHasHomeCenter' in settings_chrome,
      'Home principal capsule can be prepared for the fixed-chrome 3-capsule release morph')
pop_title_frame = settings_chrome.split('private func applyFixedChromeTitleFrame(', 1)[1].split('private func presentationRect(', 1)[0]
release_title, drag_title = pop_title_frame.split('let home = presentationRect(of: homeView, in: navView)', 1)
check('guard !reveal.isPrincipalCapsule else { return }' in release_title
      and release_title.index('guard !reveal.isPrincipalCapsule else { return }') > release_title.index('installHomeSettingsTapTarget(in: nav)')
      and 'reveal.apply(clip: clip, titleRect: title)' in drag_title,
      'drag and cancel never draw the Home capsule snapshot under the fixed Back/title/menu row; plain Home titles still reveal')
check('if fixedChromeReleaseMorphHasHomeCenter || reveal.isPrincipalCapsule {' in release_title
      and 'reveal.alpha = 0' in release_title
      and 'host.isHidden = true' in settings_chrome.split('private func startFixedChromeReleaseMorph(', 1)[1].split('private func stopFixedChromeReleaseMorph(', 1)[0],
      'accepted pop gives the release morph sole ownership of capsule chrome even when the Home center is unavailable')
check('LiquidGlassChatCardSurface(' in notice and 'ChatSearchDisplayText.infoLines(block.content)' in notice,
      'model-switch notice uses themed card chrome without changing searchable reason/result text')
check('("checkmark.circle.fill", Color(red:' in session_row and 'sessionCategoryIcon(for: "productivity")' in read('ContentView/Sheets/SessionEditSheet.swift'),
      'productivity shares the same amber-contrast checkmark tint across rows and picker')
check('NagramChatWallpaperDidChange' in capsule and 'refreshRevision: wallpaperRevision' in capsule,
      'RecentCapsuleGlassSurface refreshes wallpaper tint immediately without restarting the app')
avatar = capsule[capsule.index('    private func sessionAvatarTile('):capsule.index('    @ViewBuilder\n    private func headerTitleLine(')]
header = capsule[capsule.index('    private func headerTitleLine('):capsule.index('    private func currentCategoryButton(')]
check('let tileShape = Circle()' in avatar and 'static var avatarCornerRadius: CGFloat { avatarSize * 0.5 }' in capsule,
      'capsule avatar uses circular shape matching Home session icons')
check('if item.isRunning {\n                FolderLoadingBorder(\n                    cornerRadius: size * 0.5,' in avatar
      and 'color: icon.color' in avatar,
      'running capsule avatar uses circular FolderLoadingBorder tinted with session category color')
check('if item.isRunning {\n                Circle()\n                    .fill(activeAccentColor)' in header,
      'running capsule keeps the header title status dot')
check('let showReducedTransparencyFallback = reduceTransparency && liquidGlassEnabled' in capsule
      and '} else if showReducedTransparencyFallback {' in capsule
      and 'if showReducedTransparencyFallback {' in capsule,
      'non-glass mode omits the capsule fill and border so Recent/Pinned sits flat beside bare nav icons')
check('static func leadingInset(showsCapsuleShell: Bool) -> CGFloat {\n        showsCapsuleShell ? (barHeight * 0.5) : leadingInset\n    }' in capsule
      and 'static func stripeHeight(showsCapsuleShell: Bool) -> CGFloat {\n        showsCapsuleShell ? (barHeight - 14.0) : avatarSize\n    }' in capsule
      and '.frame(width: 2, height: stripeHeight)\n            .padding(.leading, stripeLeadingInset)' in capsule
      and 'private func updateOverflowMask(height h: CGFloat)' in capsule,
      'capsule left stripe clears the semicircular glass arc with inner-border breathing room and stays within avatar height in non-glass mode')
sheet_list = capsule[capsule.index('struct RecentPinnedFullListView:'):capsule.index('private struct OptionalSessionRowContextMenu:')]
check('.buttonStyle(SessionRowPressStyle(inFolder: false, isLast: false, compactSidebar: true))' in sheet_list
      and '.listRowInsets(EdgeInsets())' in sheet_list
      and '.buttonStyle(.plain)' not in sheet_list
      and '.listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))' not in sheet_list,
      'RecentPinnedFullListView sheet rows share Home SessionRowPressStyle and zero listRowInsets for unified long-press lifted cards')
print(f'RECENT_PINNED_CAPSULE_SOURCE_PASS checks={checks}')
