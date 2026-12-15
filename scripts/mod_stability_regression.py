"""Run the shipping persistence lanes with deterministic delays, without UIKit."""
from pathlib import Path
import tempfile, subprocess
ROOT = Path(__file__).resolve().parents[1]/'src/ios'
def read(p): return (ROOT/p).read_text()
store=read('Providers/ProviderConfigStore.swift')
settings=read('Views/Settings/LogManagementView.swift')
def part(s,a,b):
    i=s.index(a); return s[i:s.index(b,i)]
lanes=part(store,'    private final class JSONWriteCoalescer:', '    /// [review B3]')
tab=part(settings,'    static func resolvedTab(', '    private var usesGlassPillSwitcher')
refresh=part(store,'    func refreshAfterInboundRows()', '    private var needsRowRefresh')
src='''import Foundation
struct ProviderConfig: Codable, Sendable { let id: Int }
struct Logger: Sendable { func error(_ message:String) { fatalError(message) } }
let logger = Logger()
actor MockDB {
    var values:[Int] = []
    func write(_ n:Int) async {
        if n == 0 { try? await Task.sleep(nanoseconds: 35_000_000) }
        values.append(n)
    }
    func dumpProviderConfig() async -> ProviderConfig {
        try? await Task.sleep(nanoseconds: 20_000_000)
        return ProviderConfig(id:-1)
    }
}
@MainActor final class Store {
    let fileURL:URL
    var configRevision:UInt = 0
    let db:MockDB? = MockDB()
    var pendingSyncApply:ProviderConfig?
    var needsRowRefresh=false
    var retries=0
    var applied=0
    func armSyncApplyRetry(){ retries += 1 }
    func applyMergedConfigFromSync(_ v:ProviderConfig){ applied += 1 }
    init(_ path:String){fileURL=URL(fileURLWithPath:path)}
'''+lanes+tab+refresh+'''
    func test() async throws {
        let mock = db!
        jsonWriteQueue.suspend()
        var events:[Int] = []
        for n in 0..<80 {
            enqueueJSON(ProviderConfig(id:n))
            databaseWrites.append {
                await mock.write(n)
                events.append(n)
            }
            databaseWrites.append { events.append(100+n) }
        }
        jsonWriteQueue.resume()
        await flushMirrors()
        let result = try JSONDecoder().decode(ProviderConfig.self,from: Data(contentsOf:fileURL))
        precondition(result.id == 79)
        let got = await mock.values
        precondition(got == Array(0..<80))
        precondition(events == (0..<80).flatMap { [$0,100+$0] })
        databaseWrites.append { self.configRevision += 1 }
        await refreshAfterInboundRows()
        precondition(applied == 0 && retries == 1 && needsRowRefresh)
        await refreshAfterInboundRows()
        precondition(applied == 1)
        for key in ["", "crashes", "logs", "unknown", "config-audit"] {
            precondition(Self.resolvedTab(key) == (key == "config-audit" ? key : "logs"))
        }
    }
}
@main enum Run {
    @MainActor static func main() async throws {
        try await Store(CommandLine.arguments[1]).test()
        print("PASS: 80 snapshots, 160 ordered events, stale/clean readback, 5 log routes")
    }
}
'''
with tempfile.TemporaryDirectory() as tmp:
    p=Path(tmp);(p/'test.swift').write_text(src)
    subprocess.run(['swiftc','-swift-version','6','-parse-as-library','test.swift','-o','test'],cwd=p,check=True)
    subprocess.run([str(p/'test'),str(p/'config.json')],cwd=p,check=True,timeout=30)
assert store.count('enqueueJSON(')==3
assert store.count('await db.bulkReplace(from: snapshot')==3
assert 'preserveLocalOnlyStateIfEmpty: true' in store
assert 'await databaseWrites.append {' in store
assert 'await ProviderConfigStore.shared.refreshAfterInboundRows()' in read('Agent/Sync/V2/ChatStoreSyncHydrators.swift')
audit=read('Views/Settings/ConfigAuditView.swift')
assert '.task(id: isActive ? log.revision : nil)' in audit and 'requested == log.revision' in audit
assert 'Task { await reloadAsync' not in audit
picker=read('Views/Providers/ModelGroupDetailView.swift')
assert 'latest.defaultThinkingLevel == persistedThinking' in picker and 'groupThinkingLevels(latest).contains(clamped)' in picker
assert 'thinkingCommitToken &+= 1' in part(picker,'.onChange(of: persistedLevel)', '.onChange(of: levels)')
for name in ['Views/Chat/AIChatView/AIChatView+Send','Views/Chat/AIChatView/AIChatView+ShareInjection','Agent/Chat/AIChatViewModel+Misc','Agent/Chat/AIChatViewModel+Send','Agent/Chat/AIChatViewModel','Agent/Chat/AIChatViewModel+TitleGeneration']:
    for line in read(name+'.swift').splitlines():
        if 'logger.' in line.lower():
            assert not any(q in line for q in ['inputText.prefix','item.value.prefix','text.prefix(100)',r'\(responseText)',r'\(fallback)','oldValue.prefix',r'\(fileURL.path)']),name
assert 'let preview =' not in read('Agent/Chat/AIChatViewModel+DebugDumps.swift')
print('PASS: persistence, settings, diagnostic call sites')
