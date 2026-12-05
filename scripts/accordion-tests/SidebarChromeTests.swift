import SwiftUI
import UIKit

final class SidebarChromeState: ObservableObject {
    @Published var mode = 0
    @Published var path: [String] = []
    @Published var sheet = false
    let viewport = AccordionViewportState()
    let sections: [AccordionRenderSection]
    init(sections: [AccordionRenderSection]) { self.sections = sections }
}

struct SidebarChromeFixture: View {
    @ObservedObject var state: SidebarChromeState
    var body: some View {
        NavigationStack(path: $state.path) {
            Group {
                if state.mode == 0 {
                    FloatingSidebarSurface {
                        NativeAccordionList(sections: state.sections, viewport: state.viewport,
                            bottomInset: 76, toggle: { _ in }, render: { group, _, role in
                                if case .folder = role {
                                    return AnyView(ProductionFolderHeaderFixture(group: group))
                                }
                                var session = ChatSession()
                                session.title = "朗文词典 English gypq 标题"
                                return AnyView(SessionRow(session: session))
                            })
                    } controls: { Text("Floating controls").frame(height: 76) }
                } else {
                    List { Text(state.mode == 1 ? "Search" : "Selection") }
                }
            }
            .modifier(SidebarNavigationChrome {
                ToolbarItem(placement: .navigationBarLeading) { Button("Settings") {} }
                ToolbarItem(placement: .principal) { Text("minis") }
                ToolbarItem(placement: .navigationBarTrailing) { Button("Terminal") {} }
            })
            .navigationDestination(for: String.self) { _ in
                Text("Chat destination").navigationTitle("Chat")
                    .toolbar(.hidden, for: .navigationBar)
            }
            .sheet(isPresented: $state.sheet) {
                NavigationStack { Text("Tool sheet").navigationTitle("Tool") }
            }
        }
    }
}

extension AccordionTestApp {
    func findNavigation(_ vc: UIViewController) -> UINavigationController? {
        if let nav = vc as? UINavigationController { return nav }
        for child in vc.children { if let nav = findNavigation(child) { return nav } }
        return nil
    }
    func sidebarChromeTest() {
        let state = SidebarChromeState(sections: sections(1, count: 100))
        let host = UIHostingController(rootView: SidebarChromeFixture(state: state))
        window!.rootViewController = host
        host.view.layoutIfNeeded(); pump(0.6)
        guard let nav = findNavigation(host) else {
            check(false, "sidebar has a real UIKit navigation controller"); return
        }
        func verify(_ reason: String) {
            host.view.layoutIfNeeded(); pump(0.12)
            let item = nav.navigationBar.topItem ?? nav.topViewController?.navigationItem
            // iOS 26 may expose toolbar controls as item GROUPS rather than
            // left/rightBarButtonItems. Inspect both public representations.
            let leading = (item?.leftBarButtonItems?.count ?? 0) + (item?.leadingItemGroups.reduce(0) { $0 + $1.barButtonItems.count } ?? 0)
            let trailing = (item?.rightBarButtonItems?.count ?? 0) + (item?.trailingItemGroups.reduce(0) { $0 + $1.barButtonItems.count } ?? 0)
            print("NAV_CHROME \(reason) hidden=\(nav.isNavigationBarHidden) left=\(leading) right=\(trailing) center=\(item?.centerItemGroups.count ?? 0)")
            let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
                host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
            }
            try? image.pngData()?.write(to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("nav-current.png"))
            check(!nav.isNavigationBarHidden && !nav.navigationBar.isHidden, "root navigation bar visible: \(reason)")
            check(leading > 0, "settings menu retained: \(reason)")
            check(trailing > 0, "terminal menu retained: \(reason)")
            check(item?.titleView != nil || !(item?.title?.isEmpty ?? true) || !(item?.centerItemGroups.isEmpty ?? true), "principal title retained: \(reason)")
        }
        verify("initial native")
        if let native = findNative(host) {
            let rowHosts = native.children.compactMap { $0 as? AccordionRowHostingController }
            check(!rowHosts.isEmpty, "native rows are hosted by the isolated row controller")
            check(rowHosts.allSatisfy { $0.navigationController == nil }, "row hosts cannot reach the home navigation controller")
            // Verify home list extends behind the transparent navigation bar just like the chat view,
            // while contentInset.top keeps the initial rest position flush below the bar.
            let viewport = native.collection.convert(native.collection.bounds, to: host.view)
            let navBarFrame = nav.navigationBar.convert(nav.navigationBar.bounds, to: host.view)
            print("NAV_TOP_CHROME viewport=\(viewport) navBar=\(navBarFrame) topInset=\(native.collection.adjustedContentInset.top)")
            check(viewport.minY <= 1.0, "home list viewport extends to screen top behind navigation bar")
            check(abs(native.collection.adjustedContentInset.top - navBarFrame.maxY) <= 2.0,
                  "home list top contentInset matches navigation bar bottom")
            native.probeNavigationBar("test")
            check(CrashBreadcrumbs.recorded.contains { $0.hasPrefix("navbar test hidden=0") }, "navbar diagnostic breadcrumb records visible state")
            for offset: CGFloat in [680, 1360, 2720, 4080, 1360, 0] {
                native.collection.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
                native.collection.layoutIfNeeded(); pump(0.12)
                let visible = native.collection.visibleCells
                check(!visible.isEmpty && visible.count < 35, "production rows remain virtualized after scrolling \(offset)")
                if offset == 680 {
                    let behindBarScreenPoint = CGPoint(x: navBarFrame.midX, y: navBarFrame.midY)
                    let behindBarContentPoint = host.view.convert(behindBarScreenPoint, to: native.collection)
                    let behindPath = native.collection.indexPathForItem(at: behindBarContentPoint)
                    let behindCell = behindPath.flatMap { native.collection.cellForItem(at: $0) }
                    check(behindCell != nil && !(behindCell?.isHidden ?? true),
                          "scrolled session cell renders behind transparent navigation bar")
                }
                let hosts = native.children.compactMap { $0 as? AccordionRowHostingController }
                check(hosts.allSatisfy { $0.navigationController == nil }, "reused production rows remain isolated from navbar")
            }
            verify("production rows scrolled and reused")
        }
        for n in 0..<4 {
            state.mode = 1; pump(0.2); verify("search \(n)")
            state.mode = 2; pump(0.2); verify("selection \(n)")
            state.mode = 0; pump(0.2); verify("native \(n)")
            state.path = ["chat"]; pump(0.45)
            check(nav.isNavigationBarHidden, "destination can independently hide its bar")
            state.path = []; pump(0.45); verify("chat pop \(n)")
            state.sheet = true; pump(0.45)
            check(host.presentedViewController != nil, "tool sheet really presented")
            state.sheet = false; pump(0.55); verify("sheet dismissed \(n)")
        }
        if let native = findNative(host) { native.stop() }
    }
}
