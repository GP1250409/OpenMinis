#!/usr/bin/env python3
"""Run shipping tab creation/activity/UI-intent methods with Linux Swift stubs.
The stubs do not emulate WebKit, UIKit presentation or real Agent continuations.
Use --revision <sha> to demonstrate the pre-fix failure against its actual methods.
"""
from pathlib import Path
import json
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
rev = sys.argv[2] if len(sys.argv) == 3 and sys.argv[1] == '--revision' else None

def read(path):
    if rev:
        return subprocess.check_output(['git', '-C', str(ROOT), 'show', rev + ':' + path], text=True)
    return (ROOT / path).read_text()

pool = read('src/ios/Agent/BrowserUse/BrowserTabPool.swift')
sheet = read('src/ios/Agent/BrowserUse/BrowserSheetView.swift')

def between(text, a, b):
    return text.split(a, 1)[1].split(b, 1)[0]

new = '    func newTab(' + between(pool, '    func newTab(', '    /// Open a URL in a new tab')
execute = '    func execute(' + between(pool, '    func execute(', '    private func executeInner(')
busy = '    var isAgentBrowsing: Bool {' + between(pool, '    var isAgentBrowsing: Bool {', '\n    /// The manager')
agent_create = between(pool, '        case .newTab:', '        case .closeTab:')
ui_new = '    func newReaderTab() {' + between(sheet, '    private func newReaderTab() {', '\n    private func ').rstrip()
# Newer revision adds a safe, idempotent takeover request before showReaderTabs.
takeover = ''
if '    private func requestReaderTakeover() {' in sheet:
    takeover = '    func requestReaderTakeover() {' + between(sheet, '    private func requestReaderTakeover() {', '\n    private func showReaderTabs()')

prefix = r'''
import Foundation
@propertyWrapper struct Published<Value> { var wrappedValue: Value }
struct BrowserActionResult {
    var text: String
    var tabId: Int? = nil
    var success: Bool = true
    static func error(_ text: String) -> Self { Self(text: text, success: false) }
}
enum Action: String { case newTab, navigate, slow, throwing, failure }
struct BrowserActionInput { var action: Action; var url: String? = nil; var tabId: Int? = nil }
struct SilentLogger { func info(_ message: String) {} }
let logger = SilentLogger()
@MainActor final class BrowserResourceMonitor {
    static let shared = BrowserResourceMonitor()
    var starts = 0
    var ends = 0
    func actionWillStart(action: String, url: String?, tabId: Int?) -> Int { starts += 1; return starts }
    func actionDidFinish(_ id: Int, success: Bool, error: String?) { ends += 1 }
}
@MainActor final class BrowserTabPoolRegistry {
    static let shared = BrowserTabPoolRegistry()
    static let globalTabCap = 12
    var permitted = true
    func requestSlot(for pool: BrowserTabPool) -> Bool { permitted }
}
final class BrowserUseManager { var currentURL = ""; func loadURL(_ url: String) { currentURL = url } }
enum FixtureError: Error { case expected }
@MainActor final class BrowserTabPool {
    struct Tab { var id: Int; var manager: BrowserUseManager; var inUse = false; var lastActivityDate = Date() }
    static let maxTabs = 3
    static let agentTabQuota = 2
    var sessionId = "main"
    var tabs: [Tab] = []
    var selectedTabId = 0
    var tabOwner: [Int: String] = [:]
    var lastTabByOwner: [String: Int] = [:]
    var graceArmed: Set<Int> = []
    var syncCount = 0
    func anchorSyncNow() { syncCount += 1 }
    struct AgentActivity { let id: UInt64; let action: Action; let detail: String?; let tabId: Int? }
    var nextActivityId: UInt64 = 0
    var agentActivities: [AgentActivity] = []
    static func activityDetail(_ input: BrowserActionInput) -> String? { input.url }
    @Published private(set) var activeBrowserActionCount = 0
    var activeManager: BrowserUseManager? { tabs.first { $0.id == selectedTabId }?.manager }
    func effectiveMaxTabs(requestingOwner: String?) -> Int { Self.maxTabs }
    func isPrivileged(_ owner: String?) -> Bool { owner == nil || owner == sessionId }
    func tabIds(ownedBy owner: String) -> [Int] { tabOwner.filter { $0.value == owner }.map(\.key) }
    func makeManager() -> BrowserUseManager { BrowserUseManager() }
    func restoreSavedURL(for id: Int, manager: BrowserUseManager) {}
    func armPostActionGrace(tabId: Int) { graceArmed.insert(tabId) }
'''
inner = r'''
    func executeInner(action input: BrowserActionInput, singleTab: Bool, owner: String?) async throws -> BrowserActionResult {
        if input.action == .newTab { return newTabAction(input: input, owner: owner) }
        if input.action == .throwing { throw FixtureError.expected }
        if input.action == .failure { return .error("expected tool failure") }
        if input.action == .slow { try await Task.sleep(nanoseconds: 30_000_000_000) }
        return BrowserActionResult(text: "OK")
    }
    func newTabAction(input: BrowserActionInput, owner: String?) -> BrowserActionResult {
'''
ui = r'''
@MainActor final class SheetIntentFixture {
    let pool: BrowserTabPool
    var readerTabError: String?
    var usesFloatingChrome = true
    var addressText = "unchanged"
    var addressFocused = false
    var editing = false
    var readerTakeoverRequested = false
    var onTakeover: (() -> Void)?
    var readerBusy: Bool { pool.isAgentBrowsing }
    init(_ pool: BrowserTabPool) { self.pool = pool }
    func dismissReaderAddress() { editing = false }
    func presentReaderAddress() { if !readerBusy && pool.activeManager != nil { editing = true } }
'''

checks = r'''
@main struct Regression {
    @MainActor static func main() async throws {
        var checks = 0
        func expect(_ value: Bool, _ message: String) {
            if !value { print("TEST_FAIL " + message); exit(1) }
            checks += 1
        }
        let p = BrowserTabPool()
        let page = SheetIntentFixture(p)
        page.newReaderTab()
        expect(!p.isAgentBrowsing, "manual newTab must not pretend that an Agent is browsing")
        expect(p.tabs.count == 1 && !p.tabs[0].inUse, "UI tab creation starts idle")
        expect(page.editing, "newReaderTab must immediately show the address/history page")
        page.newReaderTab()
        expect(p.tabs.count == 2 && page.editing, "a second user-created page stays editable")
        let oldSelection = p.selectedTabId
        BrowserTabPoolRegistry.shared.permitted = false
        page.newReaderTab()
        expect(p.tabs.count == 2 && p.selectedTabId == oldSelection, "global cap does not mutate existing tab or select the wrong page")
        expect(page.readerTabError != nil && page.editing, "global cap reports failure and preserves existing editor")
        BrowserTabPoolRegistry.shared.permitted = true
        page.usesFloatingChrome = false
        page.newReaderTab()
        expect(p.tabs.count == 3 && page.addressFocused && page.addressText.isEmpty, "glass-off new tab focuses its original URL field")
        page.newReaderTab()
        expect(p.tabs.count == 3 && !p.isAgentBrowsing, "local cap never leaves a false busy lock")

        let a = BrowserTabPool()
        let result = try await a.execute(action: BrowserActionInput(action: .newTab, url: "https://example.org"), owner: "helper")
        expect(result.success && result.tabId == a.selectedTabId, "tool new_tab still creates a selected tab")
        expect(a.activeManager?.currentURL == "https://example.org", "tool supplied URL is retained")
        expect(a.tabOwner[result.tabId!] == "helper", "agent ownership is retained")
        expect(a.tabs[0].inUse && a.graceArmed.contains(result.tabId!), "tool new_tab has a finite routing grace reservation")
        expect(!a.isAgentBrowsing && a.activeBrowserActionCount == 0, "routing grace does not block manual input")
        expect(a.agentActivities.isEmpty && a.syncCount == 1, "reservation and placement complete")
        let b = BrowserTabPool()
        _ = b.newTab()
        b.tabs[0].inUse = true // pre-fix phantom reservation in a reused pool
        expect(!b.isAgentBrowsing, "old phantom inUse alone cannot lock a reopened browser")
        let normal = try await b.execute(action: BrowserActionInput(action: .navigate))
        expect(normal.success && b.activeBrowserActionCount == 0, "success releases real activity")
        do {
            _ = try await b.execute(action: BrowserActionInput(action: .throwing))
            expect(false, "expected throw")
        } catch FixtureError.expected {}
        expect(b.activeBrowserActionCount == 0 && !b.isAgentBrowsing, "throw releases real activity")
        let failed = try await b.execute(action: BrowserActionInput(action: .failure))
        expect(!failed.success && !b.isAgentBrowsing, "error result releases real activity")
'''
checks += r'''
        let one = Task { @MainActor in try await b.execute(action: BrowserActionInput(action: .slow)) }
        let two = Task { @MainActor in try await b.execute(action: BrowserActionInput(action: .slow)) }
        for _ in 0..<1000 {
            if b.activeBrowserActionCount == 2 { break }
            await Task.yield()
        }
        expect(b.activeBrowserActionCount == 2 && b.isAgentBrowsing, "concurrent actions are counted independently")
        expect(b.agentActivities.count == 2 && Set(b.agentActivities.map(\.id)).count == 2, "concurrent agent cards")
        let intent = SheetIntentFixture(b)
        let countBefore = b.tabs.count
        intent.newReaderTab()
        expect(b.tabs.count == countBefore, "real executing actions still block unsafe manual creation")
        var requests = 0
        intent.onTakeover = { requests += 1 }
        intent.requestReaderTakeover()
        intent.requestReaderTakeover()
        expect(requests == 1 && intent.readerTakeoverRequested, "takeover gives immediate idempotent feedback")
        expect(b.activeBrowserActionCount == 2 && b.tabs[0].inUse, "takeover request does not clear locks under running actions")
        one.cancel()
        _ = await one.result
        expect(b.activeBrowserActionCount == 1 && b.isAgentBrowsing, "cancelling one action does not unlock the other")
        two.cancel()
        _ = await two.result
        expect(b.activeBrowserActionCount == 0 && !b.isAgentBrowsing, "last cancellation unlocks UI even with a reserved tab")
        expect(b.agentActivities.isEmpty, "cancelled agent cards removed")
        expect(BrowserResourceMonitor.shared.starts == BrowserResourceMonitor.shared.ends, "every tool call closes its diagnostic lifecycle")
        print("BROWSER_TAB_UI_LOGIC_OK checks=\(checks)")
    }
}
'''

if not rev:
    chat = read('src/ios/Views/Chat/AIChatView/AIChatView.swift')
    tool = read('src/ios/Views/Chat/ToolLiveSheet.swift')
    catalog = json.loads(read('src/ios/Localizable.xcstrings'))['strings']
    assert 'isAgentBusy' not in sheet and 'private var readerBusy: Bool { agentDriving }' in sheet
    assert '@Published private(set) var activeBrowserActionCount = 0' in pool
    assert 'activeBrowserActionCount += 1\n        defer { activeBrowserActionCount -= 1 }' in execute
    assert 'if vm.browserTakeoverActive { vm.resumeFromBrowserTakeover() }' in between(chat, '.browserReaderSheet(isPresented: $showBrowserSheet, onDismiss: {', '}) {')
    assert 'BrowserSheetView(pool: pool, isTakeoverActive: true,' in tool and 'onHandBack: { activeSheet = nil }' in tool
    assert 'readerTabError = created.text' in ui_new and 'guard created.success' in ui_new
    assert 'if takeoverPending {' in sheet and 'isTakeoverActive || readerTakeoverRequested' in sheet and 'readerTakeoverRequested = false' in sheet
    assert 'guard !readerTakeoverRequested, let onTakeover else' in takeover
    assert 'releaseAllTabs' not in takeover
    for key in ('Could Not Open Tab', 'Waiting for current browser action'):
        assert all(x in catalog[key]['localizations'] for x in ('zh-Hans', 'zh-Hant'))

fallback = '    func requestReaderTakeover() { onTakeover?() }'
program = '\n'.join([prefix, new, busy, execute, inner, agent_create, '    }\n}', ui, ui_new, takeover or fallback, '}', checks])
with tempfile.TemporaryDirectory(prefix='browser-tab-ui-') as folder:
    path = Path(folder) / 'main.swift'
    output = Path(folder) / 'check'
    path.write_text(program)
    subprocess.run(['swiftc', '-parse-as-library', '-swift-version', '5', str(path), '-o', str(output)], check=True)
    subprocess.run([str(output)], check=True)
print('BROWSER_TAB_UI_WIRING_OK real activity vs reservations; idle UI creation; cap errors; takeover lifecycle')
