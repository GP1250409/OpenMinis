#!/usr/bin/env python3
"""Exercise shipping chat-link routing and attachment menu placement with Swift stubs."""
from pathlib import Path
import subprocess
import tempfile
root=Path(__file__).resolve().parents[1]/'src/ios/Views'
chat=root/'Chat/AIChatView'
links=(chat/'AIChatView+LinkAndDrop.swift').read_text()
body='    func openChatLinkInPrimaryBrowser'+links.split('    func openChatLinkInPrimaryBrowser',1)[1].split('    func handleMinisURLTap',1)[0]
overlay=(root/'ContentView/Support/LiquidGlassPopoverMenu.swift').read_text()
placement=overlay.split('            GeometryReader { geo in\n',1)[1].split('                let scaleAnchor:',1)[0]
assert 'openChatLinkInPrimaryBrowser(url)' in links.split('func handleMinisURLTap',1)[1]
assert 'safariURL' not in body and 'pool.openURL(' not in body.split('        if pool.newTab',1)[1]
assert 'LiquidGlassFrameProbe(box: attachmentMenuAnchor)' in (chat/'AIChatView+InputBar.swift').read_text()
controls=(chat/'AIChatView+ComposerControls.swift').read_text()
assert controls.count('anchorRect: anchor.rect, aboveComposer: true, sourceWindow: anchor.window')==2
assert 'showAttachmentMenu = true' in controls.split('private func presentAttachmentGlassMenu',1)[1].split('private var attachmentMenuIcon',1)[0]
presentation=(chat/'AIChatView.swift').read_text()
assert '.browserReaderSheet(isPresented: $showBrowserSheet' in presentation
assert '.alert(AppLocalized("Tabs"), isPresented: $showChatLinkTabLimit)' in presentation
assert '.position(x: clampedX + panelWidth / 2, y: clampedY + panelEstHeight / 2)' in overlay
assert 'alignment: .bottom)' in overlay
assert 'button.menu = UIMenu(children: children.map' in overlay
assert 'if let children = item.children, !children.isEmpty, item.nativeSubmenu' in overlay
browser=(root.parent/'Agent/BrowserUse/BrowserSheetView.swift').read_text()
assert 'manager.currentURL.isEmpty || manager.currentURL == "about:blank"' in browser
assert 'colorScheme == .dark ? Color(white: 0.09) : Color.white' in browser
swift='''import Foundation
func withAnimation(_ action: () -> Void) { action() }
final class Pool {
    var hasRoom = true
    var requests: [String] = []
    func newTab(url: String) -> (tabId: Int?, unused: Bool) {
        requests.append(url); return (hasRoom ? 1 : nil, false)
    }
}
struct VM { let browserTabPool = Pool() }
final class AIChatView {
    let vm = VM()
    var showBrowserSheet = false
    var showChatLinkTabLimit = false
'''+body+'''}
let chat = AIChatView()
let link = URL(string: "https://example.com/path?a=%E4%B8%AD#read")!
chat.openChatLinkInPrimaryBrowser(link)
precondition(chat.showBrowserSheet && !chat.showChatLinkTabLimit)
precondition(chat.vm.browserTabPool.requests == [link.absoluteString])
chat.vm.browserTabPool.hasRoom = false; chat.showBrowserSheet = false
chat.openChatLinkInPrimaryBrowser(link)
precondition(!chat.showBrowserSheet && chat.showChatLinkTabLimit)
struct Geometry { let size: CGSize }
struct Insets { let top: CGFloat; let bottom: CGFloat }
func place(_ anchorRect: CGRect, _ screen: CGSize, top: CGFloat, bottom: CGFloat, aboveComposer: Bool = true) -> CGRect {
    let geo = Geometry(size: screen)
    let safeInsets = Insets(top: top, bottom: bottom)
    let estimatedPanelHeight: CGFloat = 154
    let previewSnapshot: Int? = nil
'''+placement+'''
    return CGRect(x: clampedX, y: clampedY, width: panelWidth, height: panelEstHeight)
}
for screen in [CGSize(width:390,height:844), CGSize(width:844,height:390), CGSize(width:320,height:640)] {
    for y in [screen.height-170, screen.height-230, 125] {
        let card = CGRect(x: 12, y: y, width: screen.width-24, height: 100)
        let menu = place(card, screen, top: 47, bottom: 34)
        precondition(menu.minX == card.minX && menu.maxY == card.minY - 5 && menu.minY >= 59)
    }
}
let regular = place(CGRect(x:335,y:65,width:44,height:44), CGSize(width:390,height:844), top:47,bottom:34,aboveComposer:false)
precondition(regular.minX == 126 && regular.minY == 107)
print("CHAT_LINK_AND_ATTACHMENT_MENU_OK")
'''
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'main.swift';p.write_text(swift)
    subprocess.run(['swiftc','-swift-version','5',str(p),'-o',str(Path(d)/'check')],cwd='/tmp',check=True)
    subprocess.run([str(Path(d)/'check')],cwd='/tmp',check=True)
