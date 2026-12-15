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
check(button.count('Capsule().frame(width:') == 3, 'three staggered list strokes')
for symbol in ['clock.arrow.circlepath', 'pin.fill']:
    check(capsule.count('"' + symbol + '"') == 2, 'button and empty icon: ' + symbol)
check('rotationEffect' not in button, 'pin upright')
check('dx < 0 && resolvedTab == .recent' in capsule and 'switchTab(to: .pinned)' in capsule, 'left recent to pinned')
check('dx > 0 && resolvedTab == .pinned' in capsule and 'switchTab(to: .recent)' in capsule, 'right pinned to recent')
check('.updating($horizontalDrag)' in capsule and 'abs(dx) > 44' in capsule, 'tracking and cancel threshold')
check('guard data.hasBothTabs else { return }' in capsule, 'empty categories skipped')
check('isCategoryTransition = true' in capsule and 'isCategoryTransition = false' in capsule, 'two transition modes')
check('insertion: .offset(x:' in capsule and 'insertion: .offset(y:' in capsule, 'horizontal categories vertical sessions')
check('guard currentItems.count > 1 else' in capsule and 'onOpenSession(item.id)' in capsule, 'single opens directly')
check('(safeIndex + 1) % currentItems.count' in capsule, 'cycle wraps')
check('.onLongPressGesture(minimumDuration: 0.35' in capsule, 'hold enters session')
check('SessionRow(' in capsule, 'existing row reused in sheet')
check('lockStore.isVisuallyLocked(item.id)' in capsule, 'locked title not leaked')
check('onDismiss: { finishRecentPinnedListDismissal() }' in content, 'navigation after sheet dismissal')
check(data.index('pendingCapsuleSessionId = id') < data.index('recentPinnedListRoute = nil'), 'queue before dismiss')
check('guard sessionForRow(id) != nil else { return }' in data, 'deleted session guarded')
check('NagramGlassSwiftUIBackdrop(' in capsule, 'shared Nagram glass without extra rim')
check('CAMediaTimingFunction(name: .easeInEaseOut)' in capsule and 'CAMediaTimingFunction(name: .easeInOut)' not in capsule, 'valid CoreAnimation timing function name')
check('reduceMotion' in capsule and 'reduceTransparency' in capsule, 'accessibility fallback')
print(f'RECENT_PINNED_CAPSULE_SOURCE_PASS checks={checks}')
