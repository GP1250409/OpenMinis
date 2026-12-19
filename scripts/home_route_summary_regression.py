from pathlib import Path
views = Path(__file__).resolve().parents[1] / 'src/ios/Views'
home = views / 'ContentView'
root = (home / 'ContentView.swift').read_text()
sheet = (home / 'ContentView+RecentPinnedCapsule.swift').read_text()
cap = (home / 'Sidebar/RecentPinnedFloatingCapsule.swift').read_text()
row = (views / 'Chat/AssistantBlockView.swift').read_text().split('struct ToolGroupRowView: View {')[1].split('\n}')[0]
driver = (views / 'Chat/AIChatView/Support/ChatSwipeBackGesture.swift').read_text().split('class ChatSwipeBackDriver:')[1].split('\n}')[0]
checks = {
    'sheet item': 'route in recentPinnedFullListSheet(route: route)' in root,
    'no stale fallback': 'initialTab: route.initialTab' in sheet and 'recentPinnedListRoute?.initialTab' not in sheet,
    'presentation identity': 'let id: UUID' in cap.split('struct RecentPinnedListRoute:')[1].split('}')[0],
    'local selection': '_selectedTab = State(initialValue: initialTab)' in cap,
    'prepare': 'pageFeedback.prepare()' in driver,
    'commit only': 'if commit && !didPlayFeedback' in driver and driver.count('pageFeedback.impactOccurred()') == 1,
    'measure full summary': '.toolCapsuleWidthCap()' not in row and '.background(TailLineMarker())' in row,
    'font': '.font(.system(size: 13))' in row and '.minimumScaleFactor(0.92)' in row,
    'fixed height': 'static let rowHeight: CGFloat = 28' in row,
}
failed = [name for name, ok in checks.items() if not ok]
if failed: raise SystemExit('FAIL: ' + ', '.join(failed))
print('HOME_ROUTE_SUMMARY_SOURCE_PASS', len(checks))
