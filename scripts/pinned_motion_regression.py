#!/usr/bin/env python3
"""Exercise the shipping eligibility, geometry and clock on Linux and Darwin."""
from pathlib import Path
import subprocess, tempfile
root = Path(__file__).resolve().parents[1]
side = root/'src/ios/Views/ContentView/Sidebar'
layout = (side/'AccordionCollectionLayout.swift').read_text()
controller = (side/'NativeAccordionList.swift').read_text()
header = (side/'SidebarSurfaces.swift').read_text().split('struct PinnedSectionHeaderRow: View {')[1].split('struct PinnedBucketRows')[0]
recent_header = (side/'SidebarSurfaces.swift').read_text().split('struct RecentSectionHeaderRow: View {')[1].split('struct RecentBucketRows')[0]
unread_model = (side/'UnreadSectionModel.swift').read_text()
assert 'pinnedDuration' not in controller and 'activeMotionUsesEaseInOut' not in controller, 'Pinned must not have its own clock / easing'
assert 'let p = AccordionMotion.ease(t)' in controller
assert controller.count('canStartReveal(') == 3, 'notification and receive must share the gate'
assert 'sections[i].group.label == "Recent"' in controller and 'sections[i].group.isUnreadSection' in controller, 'Recent tap must share Pinned tracking exemption'
assert 'reuseIdentity: String? = nil' in controller and '.id(reuseIdentity)' in controller and '.transition(.identity)' in controller and '.transaction { $0.animation = nil }' in controller, 'recycled hosting cells must isolate identity and outer animations'
assert 'if listScrollView?.window != nil {' in unread_model, 'accordion path must not wrap Recent toggle in SwiftUI 0.25s withAnimation'
assert '.animation(.easeInOut(duration: 0.25), value: state.isCollapsed)' not in recent_header, 'RecentSectionHeaderRow must mirror PinnedSectionHeaderRow without outer 0.25s animation'
assert 's.clipsMembersFromTop ? 1 : AccordionMotion.rowRevealAlpha(frac)' in layout
assert 'return !s.geometry.clipsMembersFromTop' in controller
assert '.spring(response: 0.36, dampingFraction: 0.96)' in header
assert '.spring(response: 0.36, dampingFraction: 0.96)' in recent_header
assert 'if link != nil' in controller and 'retargetMotion(to: target)' in controller
geom = layout[layout.index('struct AccordionSectionGeometry:'):layout.index('final class AccordionCollectionLayout:')]
motion = layout[layout.index('enum AccordionMotion {'):]
code = '''import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
struct UIEdgeInsets { var top: CGFloat; var bottom: CGFloat }
''' + geom + motion + '''
let pinned = AccordionSectionGeometry(id:"b:Pinned",folderID:nil,count:3,rowHeight:52,labelHeight:32,headerHeight:0,footerHeight:0,rowSpacing:8)
let recent = AccordionSectionGeometry(id:"u:unread",folderID:nil,count:3,rowHeight:52,labelHeight:32,headerHeight:0,footerHeight:0,rowSpacing:8)
let recentLegacy = AccordionSectionGeometry(id:"b:Recent",folderID:nil,count:3,rowHeight:52,labelHeight:32,headerHeight:0,footerHeight:0,rowSpacing:8)
let folder = AccordionSectionGeometry(id:"f:mail",folderID:"mail",count:3,rowHeight:60,labelHeight:32,headerHeight:52,footerHeight:4)
let today = AccordionSectionGeometry(id:"b:Today",folderID:nil,count:2,rowHeight:52,labelHeight:32,headerHeight:0,footerHeight:0)
precondition(pinned.clipsMembersFromTop && recent.clipsMembersFromTop && recentLegacy.clipsMembersFromTop && folder.clipsMembersFromTop && !today.clipsMembersFromTop)
for bits in 0..<32 {
    let pin = bits & 1 != 0, tracking = bits & 2 != 0, dragging = bits & 4 != 0
    let decel = bits & 8 != 0, reduce = bits & 16 != 0
    let result = AccordionMotion.allowsReveal(pinnedTap: pin, tracking: tracking, dragging: dragging, decelerating: decel, reduceMotion: reduce)
    precondition(result == (!reduce && !dragging && !decel && (!tracking || pin)))
}
for reverse in [false,true] {
    var last: CGFloat = reverse ? 1 : 0
    for k in 0...360 {
        let p = AccordionMotion.ease(CGFloat(k)/360)
        let x = reverse ? 1-p : p
        precondition(reverse ? x <= last : x >= last)
        last = x
        let h = pinned.fullHeight * x
        precondition(abs(h / 172 - folder.fullHeight * x / 180) < 0.00001)
        for i in 0..<pinned.count {
            let height = pinned.visibleMemberHeight(row:i,reveal:x)
            precondition(height == min(52,max(0,h-CGFloat(i)*60)))
        }
    }
}
print("PINNED_MOTION_PASS gate=32 samples=722 clipping=2166")
'''
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp)/'main.swift'
    path.write_text(code)
    subprocess.run(['swiftc','-swift-version','5',str(path),'-o','check'],cwd=tmp,check=True)
    subprocess.run(['./check'],cwd=tmp,check=True)
