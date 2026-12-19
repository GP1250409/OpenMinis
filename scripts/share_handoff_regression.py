"""Source guard for the iOS share presentation / handoff order."""
from pathlib import Path
root = Path(__file__).resolve().parents[1] / 'src/ios'
c = (root/'ShareExtension/ShareViewController.swift').read_text()
a = (root/'MinisApp.swift').read_text()
checks = {
    'wait for presentation': 'override func viewDidAppear' in c and 'processWithLimit' not in c.partition('override func viewDidAppear')[0],
    'one start': 'guard !started, !finished else { return }' in c and c.count('started = true') == 1,
    'one finish': 'guard !finished else { return }' in c and c.count('completeRequest(') == c.count('cancelRequest(') == 1,
    'timeout': 'processingLimit: TimeInterval = 8' in c and 'vm.finalizeItems()' in c,
    'only open after completion': 'completeRequest(returningItems: []) { expired in' in c and 'guard !expired' in c and 'application.perform(' in c.partition('completeRequest(')[2] and 'openHostApp' not in c,
    'fallback on activation': 'shareCoordinator.checkForPendingShare()' in a.partition('switch phase {')[2].partition('case .active:')[2][:650],
    'cancel empty': 'case .cancel:' in c and 'cancelRequest(withError:' in c,
}
for k,v in checks.items(): print('PASS' if v else 'FAIL',k)
assert all(checks.values())
