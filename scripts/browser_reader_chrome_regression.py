#!/usr/bin/env python3
"""Check the shipping reader URL routing and scroll padding (Swift, no UIKit)."""
from pathlib import Path
import json
import subprocess
import tempfile
import textwrap

ROOT = Path(__file__).resolve().parents[1]
ios = ROOT / 'src/ios'
browser = ios / 'Agent/BrowserUse'
sheet = (browser / 'BrowserSheetView.swift').read_text()
bridge = (browser / 'BrowserWebView.swift').read_text()
catalog = json.loads((ios / 'Localizable.xcstrings').read_text())['strings']
page = sheet.split('// Live webview + agent overlay', 1)[1].split('// Download progress banner', 1)[0]
assert page.count('BrowserWebView(') == 1 and '.id(ObjectIdentifier(manager.webView))' in page
assert 'usesReaderPadding: usesFloatingChrome && !readerBusy' in page
assert '.overlay {' in page and 'readerControls' in page
assert 'safeAreaInset' not in page and 'estimatedProgress' not in page
assert 'if !usesFloatingChrome && isFullscreen' in page and 'AgentBrowsingOverlay(onTakeover: onTakeover)' in page
assert 'BrowserDownloadBanner(manager: manager)' in sheet and 'tab.manager.restoreViewportFrame()' in sheet
assert 'return legacyGlassEnabled' in sheet and 'if #available(iOS 26.0, *) { return true }' in sheet
assert 'dismantleUIView' in bridge and 'enabled: false' in bridge
assert '.delegate =' not in bridge and '.load(' not in bridge
assert 'MinisShareSheet(url: url)' in sheet and 'BrowserHistoryView(historyStore: BrowserHistoryStore.shared)' in sheet
assert 'scrollViewDidScroll' not in bridge + sheet and 'ChatCapsuleReadingProgress' not in bridge + sheet
for word in ('Close Tab', 'Enter a valid web address', 'Forward', 'New Tab', 'Tabs'):
    assert all(language in catalog[word]['localizations'] for language in ('zh-Hans', 'zh-Hant'))

coordinator = bridge.split('    final class Coordinator {', 1)[1].split('\n}\n\n/// Shared reader', 1)[0]
coordinator = textwrap.dedent('    final class Coordinator {' + coordinator)
chrome = bridge[bridge.index('enum BrowserReaderChrome {'):]
program = '''
import Foundation
struct UIEdgeInsets: Equatable {
    var top: CGFloat = 0
    var left: CGFloat = 0
    var bottom: CGFloat = 0
    var right: CGFloat = 0
}
// This models scroll inset changes that move an offset as UIKit can. It is
// intentionally not a simulation of WebKit or real view/safe-area layout.
final class UIScrollView {
    var contentInset = UIEdgeInsets(top: 4, left: 1, bottom: 2, right: 3) {
        didSet { contentOffset.y -= contentInset.top - oldValue.top }
    }
    var adjustedContentInset: UIEdgeInsets { contentInset }
    var verticalScrollIndicatorInsets = UIEdgeInsets(top: 5, bottom: 6)
    var contentOffset = CGPoint(x: 2, y: -4)
    var contentSize = CGSize(width: 390, height: 1800)
    var bounds = CGRect(x: 0, y: 0, width: 390, height: 700)
    func setContentOffset(_ value: CGPoint, animated: Bool) {
        precondition(!animated)
        contentOffset = value
    }
}
'''
checks = '''
var checks = 0
func expect(_ pass: Bool, _ message: String) {
    precondition(pass, message)
    checks += 1
}
let d = BrowserReaderChrome.destination
expect(d("  ") == nil, "empty does not navigate")
expect(d("https://www.example.com/path?q=1")?.path == "/path", "explicit HTTPS retains path")
expect(d("HTTP://example.org")?.host == "example.org", "scheme case does not affect routing")
expect(d("example.org/path")?.absoluteString == "https://example.org/path", "domain typed without scheme")
expect(d("example.org:8443")?.port == 8443, "domain and port")
expect(d("localhost:8080/health")?.port == 8080, "development address screen")
expect(d("127.0.0.1:8080")?.host == "127.0.0.1", "IPv4")
expect(d("[::1]:8080")?.port == 8080, "IPv6")
for query in ["知乎小说", "中文 空格 + & # ?", "singleword", "site:example.com test"] {
    let url = d(query)!
    let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
    expect(url.host == "www.google.com", "search endpoint")
    expect(parts.queryItems == [URLQueryItem(name: "q", value: query)], "search escaping is lossless")
}
expect(d("C++")!.absoluteString.hasSuffix("q=C%2B%2B"), "plus isn't decoded as a space")
for value in ["https://", "file:///tmp/site", "mailto:user@example.org", "javascript:alert(1)", "minis://settings"] {
    expect(d(value) == nil, "invalid/non-web scheme: " + value)
}
expect(BrowserReaderChrome.domain(for: "https://www.google.com/search?x=1") == "google.com", "host only")
expect(BrowserReaderChrome.domain(for: "about:blank") == nil, "blank tab uses localized placeholder")
expect(BrowserReaderChrome.webURL("file:///tmp/test") == nil, "fail closed for system share")
expect(BrowserReaderChrome.controlSize == 44, "header targets are 44pt")
let view = UIScrollView()
let coordinator = Coordinator()
let original = view.contentInset
let indicators = view.verticalScrollIndicatorInsets
coordinator.updatePadding(on: view, enabled: false)
expect(view.contentInset == original, "glass disabled means no mutation")
coordinator.updatePadding(on: view, enabled: true)
expect(view.contentInset == UIEdgeInsets(top: 64, left: 1, bottom: 68, right: 3), "chrome clearance")
expect(view.contentOffset.y == -64 && view.contentOffset.x == 2, "top stays top")
let padded = view.contentInset
coordinator.updatePadding(on: view, enabled: true)
expect(view.contentInset == padded, "body refresh never stacks insets")
view.contentOffset.y = 400
coordinator.updatePadding(on: view, enabled: false)
expect(view.contentInset == original && view.verticalScrollIndicatorInsets == indicators, "detach restores both insets")
expect(view.contentOffset.y == 400, "detach doesn't move an already scrolled page")
coordinator.updatePadding(on: view, enabled: true)
expect(view.contentOffset.y == 400, "reattach keeps the scroll position")
view.contentOffset.y = 1140
coordinator.updatePadding(on: view, enabled: false)
expect(view.contentOffset.y == 1102, "old bottom is safely clamped to the shorter resting range")
print("BROWSER_READER_LOGIC_OK checks=\\(checks)")
'''
with tempfile.TemporaryDirectory(prefix='browser-reader-') as folder:
    source = Path(folder) / 'main.swift'
    executable = Path(folder) / 'check'
    source.write_text(program + '\n' + coordinator + '\n' + chrome + '\n' + checks)
    subprocess.run(['swiftc', '-swift-version', '5', str(source), '-o', str(executable)], check=True)
    subprocess.run([str(executable)], check=True)
print('BROWSER_READER_WIRING_OK overlay only; existing manager and controls; original insets restored; no reading progress')
