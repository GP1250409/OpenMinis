#!/usr/bin/env python3
"""Exercise shipping reclamation paths against stub slots; no UIKit required."""
from pathlib import Path
import subprocess,tempfile
base=Path(__file__).resolve().parents[1]/'src/ios/Agent/BrowserUse'
p=(base/'BrowserTabPool.swift').read_text()
m=(base/'BrowserUseManager.swift').read_text()
s=(base/'BrowserSheetView.swift').read_text()
def block(src,key):
    start=src.index('    '+key)
    return src[start:src.index('\n    }',start)+6]+'\n'
code='''import Foundation
struct Log {func info(_ text:String) {}}
let logger=Log(), registryLogger=Log()
class View {var shown=false}
class WebViewPlacement {static let shared=WebViewPlacement();func isShownInSlot(_ v:View)->Bool {v.shown}}
class Manager {var webView=View();var currentURL="https://example.org";var recoverablePageURL:URL? {URL(string:currentURL)};func stopLoading(){};func loadURL(_ s:String){currentURL=s}}
class BrowserTabPoolRegistry {
 static let shared=BrowserTabPoolRegistry();static let globalTabCap=3
 struct Ref{weak var pool:BrowserTabPool?}; var pools=[ObjectIdentifier:Ref]()
 func compactPools(){};func totalLiveTabs()->Int{pools.values.reduce(0){$0+($1.pool?.tabs.count ?? 0)}}
''' + block(p,'func requestSlot(') + '''}
class BrowserTabPool {
 static let idleTimeout=900.0
 struct Tab {var id:Int;var manager=Manager();var inUse=false;var lastActivityDate=Date(timeIntervalSince1970:0)}
 var tabs=[Tab]();var selectedTabId=0;var savedURLs=[Int:String]();var preemptedTabIds=Set<Int>();func persistURLs(){}
 weak var openingReader:Manager?;var openingUntil:TimeInterval=0
 var activeManager:Manager? {tabs.first{$0.id==selectedTabId}?.manager}
 var readers=Set<UUID>();var reclaimedReaderID:Int?;var isAgentBrowsing=false
 func makeManager()->Manager {Manager()}
'''
for k in ['func prepareReaderPresentation(', 'func beginReader(', 'func endReader(', 'fileprivate func protectsReader(', 'private func rememberReclaimedReader(', 'private func reclaimHiddenIdle(', 'func restoreReclaimedReader(', 'private func evictIdleTabs(', 'func evictAllIdleForMemoryWarning(', 'func evictTabForRegistry(', 'func preemptTabForRegistry(']:
    if '    '+k in p:code+=block(p,k).replace('#if os(iOS)','#if true').replace('private func evictIdleTabs','func evictIdleTabs')
code+='''}
let a=BrowserTabPool(),b=BrowserTabPool(),reg=BrowserTabPoolRegistry.shared
reg.pools[ObjectIdentifier(a)] = .init(pool:a)
a.tabs=[.init(id:0),.init(id:1),.init(id:2,inUse:true)]
a.tabs[0].manager.webView.shown=true
let n=a.evictAllIdleForMemoryWarning()
if n != 1 || a.tabs.map({$0.id}) != [0,2] {print("FAIL: memory warning dropped visible tab");exit(1)}
a.evictIdleTabs();precondition(a.tabs.count==2)
a.tabs[1].manager.webView.shown=true
a.tabs.append(.init(id:3));a.readers.insert(UUID());a.selectedTabId=3
precondition(!reg.requestSlot(for:b));precondition(a.tabs.count==3)
a.evictTabForRegistry(id:0);a.preemptTabForRegistry(id:2);precondition(a.tabs.count==3)
a.readers.removeAll();precondition(reg.requestSlot(for:b));precondition(a.tabs.map{$0.id} == [0,2])
a.selectedTabId=0;a.tabs[0].manager.webView.shown=false;a.evictIdleTabs();precondition(a.tabs.map{$0.id} == [2])
a.tabs=[.init(id:4)];a.selectedTabId=4;precondition(a.evictAllIdleForMemoryWarning()==1)
'''
if 'func restoreReclaimedReader(' in p:
    code+='''a.readers.insert(UUID());a.restoreReclaimedReader();a.restoreReclaimedReader();precondition(a.tabs.map{$0.id} == [4]);precondition(a.savedURLs[4]==nil)
a.tabs=[];a.restoreReclaimedReader();precondition(a.tabs.isEmpty)
a.readers.removeAll();a.tabs=[.init(id:5)];a.selectedTabId=5;a.prepareReaderPresentation()
precondition(a.evictAllIdleForMemoryWarning()==0)
let sheet=UUID(),full=UUID();a.beginReader(sheet);a.beginReader(full);a.endReader(sheet)
precondition(a.evictAllIdleForMemoryWarning()==0);a.endReader(full)
precondition(a.evictAllIdleForMemoryWarning()==1)
a.tabs=[.init(id:6),.init(id:7),.init(id:8,inUse:true)];a.tabs[0].manager.webView.shown=true;a.tabs[1].manager.webView.shown=true
precondition(reg.requestSlot(for:b));precondition(a.preemptedTabIds.contains(8));precondition(a.tabs.count==2)
'''
with tempfile.TemporaryDirectory() as d:
    f=Path(d)/'check.swift';f.write_text(code)
    subprocess.run(['swift','-swift-version','5',str(f)],check=True)
assert 'func protectsReader(' in p and 'func restoreReclaimedReader(' in p
assert s.count('.readerLifetime(pool)')==2 and 'pool.restoreReclaimedReader()' in s
assert 'navigationAction.targetFrame?.isMainFrame == true' in m
assert 'navigationAction.request.httpMethod == "GET"' in m
assert 'guard self.webView === webView' in m and 'self.navigationContinuation == nil' in m
assert 'self.didAutoRecover = true' in m and 'self.didAutoRecover = false' not in m
assert 'self.loadURL(recovery.absoluteString)' in m and 'self.canRecoverReader?() == true' in m
assert 'reclaimedReaderID' not in block(p,'func closeTab(') or 'reclaimedReaderID = nil' in block(p,'func closeTab(')
print('BROWSER_VISIBLE_PASS reclamation, cap, manual close, restore and navigation guards')
