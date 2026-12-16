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
listing = read('ContentView/ContentView+SessionList.swift')
native = read('ContentView/ContentView+NativeAccordion.swift')
controller = read('ContentView/Sidebar/NativeAccordionList.swift')
chrome = read('ContentView/Sidebar/SidebarNavigationChrome.swift')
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
check('recentPinnedCapsuleEnabled && !isSelecting && !isSearching && !showSearchBar' in data,
      'search/select retain original renderer')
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
check('SidebarTopSearchPageAnchor(' in listing[listing.index('// Sibling of the search overlay'):], 'stable root capsule anchor')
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
check('evaluateMidDragSwitch(dx: dx, vx: vx)' in capsule and 'abs(dx) >= 24' in capsule and 'hasSwitchedThisDrag = true' in capsule, 'horizontal swipe triggers immediately mid-drag once per gesture')
check('let target: RecentPinnedCapsuleTab = (resolvedTab == .recent) ? .pinned : .recent' in capsule and 'toggleTab(direction: direction)' in capsule, 'bidirectional circular toggle between recent and pinned')
check('guard data.hasBothTabs else { return }' in capsule, 'empty categories skipped')
check('isCategoryTransition = true' in capsule and 'isCategoryTransition = false' in capsule, 'two transition modes')
check('insertion: .offset(x:' in capsule and 'insertion: .offset(y:' in capsule, 'horizontal categories vertical sessions')
check('guard currentItems.count > 1 else' in capsule and 'onOpenSession(item.id)' in capsule, 'single opens directly')
check('(safeIndex + 1) % currentItems.count' in capsule, 'cycle wraps')
check('private static let beginDelay: TimeInterval = 0.12' in capsule and 'private static let activationRampDuration: TimeInterval = 0.20' in capsule and 'private static let activationScaleInset: CGFloat = 15.0' in capsule, 'Nagram ContextGesture two-phase 0.12s + 0.20s squeeze timing')
check('UIImpactFeedbackGenerator(style: .medium)' in capsule and 'UISelectionFeedbackGenerator()' in capsule and 'impactGenerator.prepare()' in capsule and 'impactGenerator.impactOccurred()' in capsule and 'selectionGenerator.selectionChanged()' in capsule, 'Nagram pre-warmed medium impact + selection tap haptics')
check('.scaleEffect(reduceMotion ? 1.0 : pressScale)' in capsule and 'static func dismantleUIView(' in capsule, 'capsule press squeeze scale and teardown cleanup')
check('SessionRow(' in capsule, 'existing row reused in sheet')
check('lockStore.isVisuallyLocked(item.id)' in capsule, 'locked title not leaked')
check('onDismiss: { finishRecentPinnedListDismissal() }' in content, 'navigation after sheet dismissal')
check(data.index('pendingCapsuleSessionId = id') < data.index('recentPinnedListRoute = nil'), 'queue before dismiss')
check('guard sessionForRow(id) != nil else { return }' in data, 'deleted session guarded')
check('NagramGlassSwiftUIBackdrop(' in capsule and 'usesWallpaperTint: false' in capsule and 'usesWallpaperTint: true' not in capsule, 'neutral Nagram panel glass without wallpaper tint')
check('LiquidGlassSegmentedControl(' in capsule and 'size: .pageHeader' in capsule and 'usesGlassPillSwitcher' in capsule, 'full list header uses Logs-style capsule segmented control')
check('hasActiveHomeWallpaper' in chrome and 'Color.white.opacity(0.14)' in chrome and 'idleStrokeColor' in chrome, 'dark-mode home search bar legible over wallpaper')
check('CAMediaTimingFunction(name: .easeInEaseOut)' in capsule and 'CAMediaTimingFunction(name: .easeInOut)' not in capsule, 'valid CoreAnimation timing function name')
check('reduceMotion' in capsule and 'reduceTransparency' in capsule, 'accessibility fallback')
print(f'RECENT_PINNED_CAPSULE_SOURCE_PASS checks={checks}')
