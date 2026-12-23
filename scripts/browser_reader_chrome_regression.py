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
history = (browser / 'BrowserHistory.swift').read_text()
catalog = json.loads((ios / 'Localizable.xcstrings').read_text())['strings']
page = sheet.split('NavigationStack {', 1)[1].split('// Download progress banner', 1)[0]
page_surface = sheet.split('private var readerPage:', 1)[1].split('private var readerControls:', 1)[0]
assert sheet.count('BrowserWebView(') == 2 and sheet.count('.id(ObjectIdentifier(manager.webView))') >= 2 and '.id(ObjectIdentifier(manager.webView))' in page_surface
assert 'readerPage' in page and 'usesFloatingChrome && !readerBusy' in page_surface
assert 'usesReaderPadding: extendsUnderBottom' in page_surface
assert 'topViewportOffset: topViewportOffset' in page_surface and '.padding(.top,' not in page_surface
assert 'webView.clipsToBounds == allowsTopBleed' in bridge and 'scrollView.clipsToBounds == allowsTopBleed' in bridge
assert 'slot.topViewportOffset = allowsTopBleed ? topViewportOffset : 0' in bridge and 'slot.syncBackdropColor(enabled: allowsTopBleed)' in bridge
controls_body = sheet.split('private func readerControls(', 1)[1].split('private func readerHeader(', 1)[0]
assert 'LinearGradient(' not in controls_body and 'foldedVeilHeight' not in controls_body
assert '.ignoresSafeArea(.container, edges: extendsUnderBottom ? .bottom : [])' in page_surface
assert 'pageViewport.size.height - safeViewport.size.height' in page_surface
assert '.overlay {' in page and 'readerControls' in page
assert 'safeAreaInset' not in page + page_surface and 'estimatedProgress' not in page
exit_button = sheet.split('if isFullscreen {\n                Button {', 1)[1].split('} else if let manager {', 1)[0]
assert 'BrowserReaderCircleIcon(symbol: "arrow.down.right.and.arrow.up.left")' in exit_button
assert '.accessibilityLabel(Text("Exit Fullscreen"))' in exit_button
assert 'Label("Exit Fullscreen"' not in exit_button and 'Text("Exit Fullscreen")' not in exit_button.split('.accessibilityLabel', 1)[0]
assert 'BrowserFullscreenPage(pool: pool,' in sheet and 'BrowserAgentActivityCard(activity:' in page
assert 'WebViewPlacement.shared.claim(slot)' in bridge and 'WebViewPlacement.shared.release(slot)' in bridge
assert 'slot.onRelinquish =' in bridge and 'slot.webView.superview === slot' in bridge
assert 'takeoverPending: isTakeoverActive || readerTakeoverRequested' in page and 'requestReaderTakeover' in page
assert 'BrowserDownloadBanner(manager: manager, bottomClearance:' in sheet and 'tab.manager.restoreViewportFrame()' in sheet
assert 'return legacyGlassEnabled' in sheet and 'if #available(iOS 26.0, *) { return true }' in sheet
assert 'dismantleUIView' in bridge and 'enabled: false' in bridge
assert '.delegate =' not in bridge and '.load(' not in bridge
assert 'observe(view, \\.contentOffset)' in bridge and 'observe(view, \\.contentSize)' in bridge
assert 'view.isDragging || view.isDecelerating' in bridge
assert 'if !interacting { stopLink() }' in bridge
assert 'MinisShareSheet(url: url)' in sheet and 'BrowserHistoryView(historyStore: BrowserHistoryStore.shared)' in sheet
assert 'ChatCapsuleReadingProgress' not in bridge + sheet and 'estimatedProgress' not in bridge + sheet
address = sheet.split('private var readerAddressPage:', 1)[1].split('private var readerTabsSheet:', 1)[0]
assert 'readerAddressEditor' not in sheet and 'openReaderHistory' not in sheet
assert address.count('BrowserReaderAddressField(') == 1 and 'BrowserReaderRecentHistory(historyStore: BrowserHistoryStore.shared)' in address
assert address.index('BrowserReaderAddressField(') < address.index('BrowserReaderRecentHistory(')
assert 'self.selectAll(nil)' in sheet and 'field.markedTextRange == nil' in sheet
assert '@State private var readerPresentation' in sheet and '@ObservedObject var presentation' in sheet
assert 'Rectangle().fill(Color.primary.opacity(0.07))' in sheet and 'proxy.size.width * progress' in sheet
assert 'fold >= 0.5' in sheet and sheet.count('accessibilityHidden(fold >= 0.85)') == 2
assert 'usesFloatingChrome && !readerBusy && !isFullscreen && !isEditingReaderAddress && readerPanel == nil' in sheet
assert 'readerAddressTabID == pool.selectedTabId' in sheet
raised = sheet.split('private struct BrowserReaderRaisedPanel', 1)[1].split('// MARK: - Reader chrome', 1)[0]
for connection in ('UnevenRoundedRectangle(', 'topLeadingRadius: metrics.topRadius',
                   'bottomTrailingRadius: metrics.bottomRadius', 'style: .continuous', '.clipShape(outline)',
                   'safeBottom: safe.safeAreaInsets.bottom', 'displayCornerRadius: ComposerGeometry.deviceDisplayCornerRadius',
                   '.frame(height: metrics.topOffset)'):
    assert connection in raised
assert '.fullScreenCover(item: route(raised: true), onDismiss: onDismiss)' in sheet
assert 'legacyGlassEnabled && UIDevice.current.userInterfaceIdiom == .phone && isBrowser(item)' in sheet
assert 'if #available(iOS 26.0, *) { return false }' in sheet
assert 'matchesPanelCorners ? .infinity : 360' in sheet and 'Capsule(style: .circular)' in sheet
bottom_bar = sheet.split('private struct BrowserReaderBottomBar:', 1)[1].split('// MARK: - Address Bar Loading Icon', 1)[0]
assert sheet.count('LiquidGlassReaderBarSurface()') == 1
assert 'if #unavailable(iOS 26.0), matchesPanelCorners, legacyGlassEnabled, !reduceTransparency {' in bottom_bar
assert '@Environment(\\.accessibilityReduceTransparency)' in bottom_bar
assert 'LiquidGlassFloatingSurface(shape: silhouette, fallbackMaterial: .regularMaterial,' in bottom_bar
assert '.allowsHitTesting(false)' in bottom_bar and '.accessibilityHidden(true)' in bottom_bar
assert '.frame(height: BrowserReaderChrome.toolbarHeight)' in bottom_bar
surface = (ios / 'Views/ContentView/Support/LiquidGlassSurface.swift').read_text()
rim = surface.split('struct LiquidGlassReaderBarSurface:', 1)[1].split('// MARK:', 1)[0]
assert 'Capsule(style: .circular)' in rim
assert 'capsule.fill(.ultraThinMaterial)' in rim
assert '.thinMaterial' not in rim
assert 'LiquidGlassHardwareShadow(style: .floatingButton' in rim
assert all(effect not in rim for effect in ('.drawingGroup(', '.compositingGroup(', 'takeSnapshot(', 'CABackdropLayer', 'meshTransform'))
assert 'panelLayout?.topGap ?? BrowserReaderChrome.topPadding' in address
assert 'panelLayout?.bottomGap ?? BrowserReaderChrome.bottomPadding' in sheet
assert 'isBrowser: { $0 == .browser }' in (ios / 'Views/ContentView/ContentView.swift').read_text()
assert 'if case .takeoverBrowser = $0' in (ios / 'Views/Chat/ToolLiveSheet.swift').read_text()
for word in ('Close Tab', 'Enter a valid web address', 'Forward', 'New Tab', 'Recently Visited', 'Show browser controls', 'Show more', 'Tabs'):
    assert all(language in catalog[word]['localizations'] for language in ('zh-Hans', 'zh-Hant'))

coordinator = bridge.split('    final class Coordinator {', 1)[1].split('\n}\n\n/// Observation is additive', 1)[0]
coordinator = textwrap.dedent('    final class Coordinator {' + coordinator)
geometry = bridge[bridge.index('struct BrowserReaderScrollGeometry {'):bridge.index('/// Shared reader dimensions')]
chrome = bridge[bridge.index('enum BrowserReaderChrome {'):]
recent = history[history.index('struct BrowserHistoryEntry:'):history.index('// MARK: - History Store')]
program = '''
import Foundation
final class BrowserReaderScrollProbe {}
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
    var automaticBottom: CGFloat = 0
    var adjustedContentInset: UIEdgeInsets {
        var result = contentInset
        result.bottom += automaticBottom
        return result
    }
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
UserDefaults.standard.removeObject(forKey: "compact40ptChromeEnabled")
let chromeSize = BrowserReaderChrome.controlSize
let barSize = BrowserReaderChrome.toolbarHeight
expect(chromeSize == 44 && barSize == 44, "default standard mode keeps controls at 44pt")
UserDefaults.standard.set(true, forKey: "compact40ptChromeEnabled")
expect(BrowserReaderChrome.controlSize == 40 && BrowserReaderChrome.toolbarHeight == 44, "compact mode shrinks top controls to 40pt while keeping 44pt toolbar")
let compactPanel = BrowserReaderPanelLayout(safeTop: 47, safeBottom: 34, safeLeft: 0, safeRight: 0, displayCornerRadius: 47.33)
expect(compactPanel.topRadius == 36, "compact 40pt panel top corner is strictly concentric 36pt")
UserDefaults.standard.removeObject(forKey: "compact40ptChromeEnabled")
for (width, height, top, bottom, left, right, screenCorner) in [
    (320.0, 568.0, 20.0, 0.0, 0.0, 0.0, 0.0),
    (375.0, 667.0, 20.0, 0.0, 0.0, 0.0, 0.0),
    (390.0, 844.0, 47.0, 34.0, 0.0, 0.0, 47.33),
    (430.0, 932.0, 59.0, 34.0, 0.0, 0.0, 55.0),
    (852.0, 393.0, 0.0, 21.0, 59.0, 47.0, 55.0)
] as [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] {
    let panel = BrowserReaderPanelLayout(safeTop: top, safeBottom: bottom, safeLeft: left, safeRight: right,
                                         displayCornerRadius: screenCorner)
    let trailing = width - panel.sideOffset
    expect(panel.topOffset == max(0, top), "outer edge aligns flush with the top safe area")
    expect(panel.sideOffset >= max(left, right), "landscape clears the notch symmetrically")
    expect(panel.bottomGap >= BrowserReaderChrome.horizontalPadding,
           "bottom controls keep at least horizontalPadding clearance")
    expect(panel.topOffset + panel.topRadius == panel.topOffset + panel.topGap + chromeSize / 2,
           "top arc and circle share their vertical center")
    expect(panel.sideOffset + panel.topRadius == panel.sideOffset + BrowserReaderChrome.horizontalPadding + chromeSize / 2 &&
           trailing - panel.topRadius == trailing - BrowserReaderChrome.horizontalPadding - chromeSize / 2,
           "both top arcs share the circles' horizontal centers")
    if panel.sideOffset == 0 {
        expect(panel.bottomRadius == screenCorner, "portrait lower corners match physical iPhone display radius")
        if screenCorner >= 30 {
            expect(abs((panel.bottomGap + barSize / 2) - screenCorner) < 0.01,
                   "portrait bottom capsule is concentric with the iPhone screen corner")
        }
    } else {
        expect(panel.bottomRadius == panel.bottomGap + barSize / 2, "landscape lower corners stay concentric with bottom bar")
    }
    expect(trailing - panel.sideOffset > 2 * panel.bottomRadius, "bottom bar has room for its two arcs")
    let original = UIEdgeInsets(top: 2, left: 3, bottom: 1, right: 4)
    let padding = panel.padded(original, automaticTop: 4, automaticBottom: bottom)
    expect(padding.top + 4 == original.top + panel.topGap + chromeSize + 8, "top padding compensates once")
    expect(padding.bottom + bottom == original.bottom + panel.bottomGap + barSize + 8, "bottom safe area counts once")
    expect(padding.left == original.left && padding.right == original.right, "page keeps its full width")
    let stickyPadding = panel.padded(original, automaticTop: 0, automaticBottom: bottom,
                                     topViewportOffset: panel.stickyTopClearance)
    expect(panel.stickyTopClearance + stickyPadding.top == original.top + panel.topGap + chromeSize + 8,
           "inner slot topViewportOffset plus remaining top inset preserves resting top clearance")
    expect(panel.stickyTopClearance >= panel.topGap + chromeSize + 8,
           "webpage sticky headers clear both expanded and folded floating capsules")
    expect(BrowserReaderChrome.compactTopClearance >= BrowserReaderChrome.topPadding + chromeSize + 8,
           "native-sheet sticky headers clear the expanded top browser controls")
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
expect(BrowserReaderChrome.controlSize == 44, "header targets default to 44pt")
let view = UIScrollView()
let coordinator = Coordinator()
let original = view.contentInset
let indicators = view.verticalScrollIndicatorInsets
coordinator.updatePadding(on: view, enabled: false)
expect(view.contentInset == original, "glass disabled means no mutation")
expect(BrowserReaderChrome.topPadding == BrowserReaderChrome.horizontalPadding, "native-sheet top padding matches horizontalPadding for concentric 38pt sheet corners")
coordinator.updatePadding(on: view, enabled: true)
expect(view.contentInset == UIEdgeInsets(top: 72, left: 1, bottom: 64, right: 3), "chrome clearance")
expect(view.contentOffset.y == -72 && view.contentOffset.x == 2, "top stays top")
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

for overflow: CGFloat in [0, 21, 34, 50] {
    for automatic: CGFloat in [0, 12, overflow, overflow + 5] {
        let page = UIScrollView()
        page.bounds.size.height += overflow
        page.automaticBottom = automatic
        let padding = Coordinator()
        let baseInsets = page.contentInset
        let baseIndicators = page.verticalScrollIndicatorInsets
        let extra = max(0, overflow - automatic)
        padding.updatePadding(on: page, enabled: true, bottomOverflow: overflow)
        expect(page.contentInset.bottom == baseInsets.bottom + 62 + extra, "compensate only the part not provided by UIKit")
        expect(page.verticalScrollIndicatorInsets.bottom == baseIndicators.bottom + 62 + extra, "scroll thumb stays above bottom controls")
        for _ in 0..<3 { padding.updatePadding(on: page, enabled: true, bottomOverflow: overflow) }
        expect(page.contentInset.bottom == baseInsets.bottom + 62 + extra, "safe-area padding never stacks")
        page.contentOffset.y = 250
        padding.updatePadding(on: page, enabled: true, bottomOverflow: 0)
        expect(page.contentOffset.y == 250 && page.contentInset.bottom == baseInsets.bottom + 62, "download banner or rotation removes only measured overflow")
        padding.updatePadding(on: page, enabled: false, bottomOverflow: overflow)
        expect(page.contentInset == baseInsets && page.verticalScrollIndicatorInsets == baseIndicators, "Agent or glass-off restores exact original insets")
        expect(page.contentOffset.y == 250, "turning off reader padding preserves a scrolled page")
    }
}

func g(_ distanceFromTop: CGFloat, content: CGFloat = 1440, viewport: CGFloat = 700) -> BrowserReaderScrollGeometry {
    BrowserReaderScrollGeometry(offset: distanceFromTop - 60, contentHeight: content,
                               viewportHeight: viewport, topInset: 60, bottomInset: 66)
}
func close(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.00001 }
expect(g(-30).progress == 0, "top overscroll never paints a negative fill")
expect(g(866).progress == 1 && g(900).progress == 1, "bottom and overscroll stop at a full fill")
expect(close(g(433).progress, 0.5), "midpoint includes the fixed inset range")
expect(g(60, content: 700).progress == 0, "padding does not make a short page readable")
expect(g(50, viewport: 0).progress == 0, "waiting for a window does not paint a fill")
expect(g(CGFloat.nan).progress == 0, "nonfinite geometry fails closed")
var fold = BrowserReaderScrollFold()
fold.reset(at: g(30), whileInteracting: false)
var result = fold.sample(g(56), interacting: true)
expect(close(result.fold, 0.5) && !result.snap, "downward scroll progressively narrows the pill")
expect(close(result.progress, 56.0 / 866), "same frame reports reading position")
result = fold.sample(g(68), interacting: true)
expect(close(result.fold, 38.0 / 52), "inertia can continue folding")
result = fold.sample(g(68), interacting: false)
expect(result.fold == 1 && result.snap, "release above halfway snaps closed")
expect(fold.sample(g(48), interacting: true).fold < 1, "upward scroll restores chrome before reaching the top")
expect(fold.sample(g(33), interacting: true).fold < 0.5, "reverse direction restores enough to snap open")
result = fold.sample(g(33), interacting: false)
expect(result.fold == 0 && result.snap, "release below halfway snaps open")
expect(fold.sample(g(330), interacting: false).fold == 0, "programmatic movement does not fold")
expect(fold.sample(g(330), interacting: false).progress > 0, "programmatic movement does update progress")
expect(fold.sample(g(650, viewport: 710), interacting: true).fold == 0, "keyboard or viewport resize is not a scroll delta")
_ = fold.sample(g(690, viewport: 710), interacting: true)
expect(fold.sample(g(0, viewport: 710), interacting: true).fold == 0, "top and pull-down restore the toolbar")
fold.reset(at: g(400), whileInteracting: true)
expect(fold.sample(g(500), interacting: true).fold == 0, "tap to expand stays open through old inertia")
_ = fold.sample(g(500), interacting: false)
expect(fold.sample(g(560), interacting: true).fold == 1, "next gesture can fold again")
expect(fold.sample(g(865), interacting: true).fold == 0, "chrome appears at the far edge")
expect(fold.sample(g(900), interacting: true).fold == 0, "bottom rubber band cannot refold it")
expect(fold.sample(g(40, content: 710, viewport: 710), interacting: true).fold == 0, "short content never folds")
for x in 0...100 {
    let fraction = CGFloat(x) / 100
    expect(close(g(866 * fraction).progress, fraction), "linear progress across the scroll range")
    let width = BrowserReaderChrome.domainWidth(available: 358, fold: fraction, measuredLabel: 76)
    expect(close(width, 250 + (104 - 250) * fraction), "width shrinks smoothly with the same fold fraction")
}
expect(BrowserReaderChrome.domainWidth(available: 358, fold: 1, measuredLabel: 1200) == 220, "long domain clips in compact mode")
expect(BrowserReaderChrome.domainWidth(available: 40, fold: 1, measuredLabel: 30) > 0, "transient narrow layouts remain legal")

let latest = BrowserHistoryEntry(url: "https://a.test/?p=one", title: "Newest")
let older = BrowserHistoryEntry(url: latest.url, title: "Duplicate")
let other = BrowserHistoryEntry(url: "https://a.test/?p=two", title: "Same domain, different page")
let invalid = BrowserHistoryEntry(url: "minis://workspace/private.html", title: "Local")
let entries = BrowserHistoryEntry.readerRecents([latest, invalid, other, older])
expect(entries.map(\\.id) == [latest.id, other.id], "recent view keeps newest URL, preserves distinct paths, and skips non-web URLs")
expect(BrowserHistoryEntry.readerRecents([]).isEmpty, "empty history remains empty")
print("BROWSER_READER_LOGIC_OK checks=\\(checks)")
'''
with tempfile.TemporaryDirectory(prefix='browser-reader-') as folder:
    source = Path(folder) / 'main.swift'
    executable = Path(folder) / 'check'
    source.write_text('\n'.join([program, coordinator, geometry, chrome, recent, checks]))
    subprocess.run(['swiftc', '-swift-version', '5', str(source), '-o', str(executable)], check=True)
    subprocess.run([str(executable)], check=True)
print('BROWSER_READER_WIRING_OK page-only bottom extension; icon-only fullscreen exit; inline recents; fold; reading fill; Agent guards')
