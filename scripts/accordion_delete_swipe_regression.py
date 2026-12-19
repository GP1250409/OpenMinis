"""Source contracts for the compact sidebar. No UIKit runtime required."""
from pathlib import Path
base = Path(__file__).resolve().parents[1] / 'src/ios/Views/ContentView'
s = (base/'Sidebar/NativeAccordionList.swift').read_text()
w = (base/'ContentView+NativeAccordion.swift').read_text()
def section(a, b):
    return s.split(a, 1)[1].split(b, 1)[0]
checks = {
    'leave': 'closeDeleteSwipes()' in section('override func viewWillDisappear', 'super.viewWillDisappear'),
    'return': 'closeDeleteSwipes()' in section('override func viewWillAppear', 'override func viewDidAppear'),
    'sheet': 'recentPinnedListRoute != nil' in w and 'controller.closeDeleteSwipes()' in s,
    'offscreen': 'closeSwipe(animated: false)' in section('didEndDisplaying cell:', 'private func configure('),
    'same unit axes': 'let direction =' in s and 'abs(t.x) > 4 ? abs(t.x)' not in s,
    'no scroll race': 'otherGestureRecognizer === scrollView.panGestureRecognizer' not in s,
    'no velocity-only full swipe': 'velocity <= -900' not in s and 'translation <= -commitDistance' in s,
    'reversal': 'velocity > 300' in s,
    'interrupted spring': 'presentation()?.transform.m41' in s and 'swipeRevision == revision' in s,
    'abort pan': 'swipePan.isEnabled = false' in section('private func resetSwipe', 'private func animateSwipe'),
    'confirmation': 'menuActions.send(.delete(sid))' in w,
}
cap = (base/'Sidebar/RecentPinnedFloatingCapsule.swift').read_text()
checks.update({
    'video width': 'swipeActionWidth: CGFloat = 74' in s,
    'first tap shield': 'override func hitTest' in s and 'return contentView' in s,
    'translate action': 'bounds.width - swipeInset + swipeOffset' in s,
    'folder inset': 's.geometry.cardSideInset' in s and 'swipeClip' in s,
    'folder last row': 'swipeLastMember ? CompactSidebarRowMetrics.folderCardCornerRadius' in s and '[.bottomLeft, .bottomRight]' in s,
    'fixed back': 'Haptics.impact(.light)\n            onBack()' in (base.parent/'Chat/AIChatView/Toolbar/ChatFixedChromeHost.swift').read_text(),
    'fallback back': 'Haptics.impact(.light); dismiss()' in (base.parent/'Chat/AIChatView/Toolbar/ChatToolbarHost.swift').read_text(),
    'settings entry': 'Haptics.impact(.light)\n        activeToolSheet = .settings' in (base/'ContentView+SidebarToolbar.swift').read_text(),
    'settings pop': (base/'Support/NagramSettingsChrome.swift').read_text().count('if nav.popViewController(animated: true) != nil { Haptics.impact(.light) }') == 2,
    'settings exit': (base.parent/'Settings/SettingsSheet.swift').read_text().count('Haptics.impact(.light); dismiss()') == 2,
    'sheet reveal': 'ListSwipeFeedbackProbe()' in cap and 'feedback.impactOccurred()' in cap,
    'native actions': '.swipeActions(edge: .trailing, allowsFullSwipe: true)' in cap,
})
failed = [k for k, v in checks.items() if not v]
if failed: raise SystemExit('FAIL: ' + ', '.join(failed))
print('ACCORDION_DELETE_SWIPE_SOURCE_PASS', len(checks))
