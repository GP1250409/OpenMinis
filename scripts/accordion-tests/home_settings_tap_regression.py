#!/usr/bin/env python3
"""Execute the shipping first-tap intent; UIKit target runs in AccordionTestApp."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
source = (ROOT / 'src/ios/Views/ContentView/Support/NagramSettingsChrome.swift').read_text()
start = source.index('struct NagramHomeSettingsTapIntent {')
end = source.index('\n/// A touch-only copy', start)
intent = source[start:end]
for fragment in (
    'if handoff.home > 0 { installHomeSettingsTapTarget(in: nav) }',
    'if fixedChromeReleaseMorphView != nil,\n                   let home = coordinator.viewController(forKey: .to)',
    'finishHomeSettingsTap(in: nav, committed: leavesChat)',
    'let hit = nav.view.hitTest',
    'self.homeSettingsTapToken == token',
    'window.addSubview(target)',
):
    assert fragment in source, f'missing first-tap production wiring: {fragment}'
assert 'addTarget(self, action: #selector(tapped), for: .touchUpInside)' in source
assert 'sendActions(for:' not in source[source.index('    // MARK: - First Home Settings tap'):source.index('    // MARK: - Release morph (Chat -> Home')]

checks = '''
var checks = 0
func check(_ condition: Bool, _ name: String) {
    precondition(condition, name)
    checks += 1
}
var before = NagramHomeSettingsTapIntent()
check(!before.touchUpInside(), "UIKit has not landed; keep the touch, do not present")
check(!before.touchUpInside(), "another up cannot enqueue a duplicate")
check(before.finish(committed: true), "successful landing delivers the first touch")
check(before.landed, "tracks actual landing")
check(!before.finish(committed: true), "repeat completion does not present again")
check(!before.touchUpInside(), "already spent")
var crossing = NagramHomeSettingsTapIntent()
check(!crossing.finish(committed: true), "down before and up after landing: down alone does not present")
check(crossing.touchUpInside(), "up after landing is delivered immediately")
check(!crossing.touchUpInside(), "late up delivered only once")
var cancelled = NagramHomeSettingsTapIntent()
check(!cancelled.touchUpInside(), "a pending tap is not an early presentation")
check(!cancelled.finish(committed: false), "cancelled pop never presents settings")
check(!cancelled.touchUpInside(), "stale up after cancellation is discarded")
check(!cancelled.finish(committed: true), "a late UIKit completion after cancellation is discarded")
var withoutTap = NagramHomeSettingsTapIntent()
check(!withoutTap.finish(committed: true), "ordinary pop never opens settings")
check(!withoutTap.finish(committed: true), "ordinary repeated pop callback never opens settings")
print("HOME_SETTINGS_TAP_INTENT_OK checks=\\(checks)")
'''
with tempfile.TemporaryDirectory(prefix='home-settings-tap-', dir='/tmp') as temp:
    main = Path(temp) / 'main.swift'
    exe = Path(temp) / 'tests'
    main.write_text(intent + '\n' + checks)
    subprocess.run(['swiftc', '-swift-version', '5', str(main), '-o', str(exe)], cwd='/tmp', check=True)
    subprocess.run([str(exe)], cwd='/tmp', check=True)
