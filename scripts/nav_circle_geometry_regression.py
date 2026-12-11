#!/usr/bin/env python3
"""Compile the shipping geometry on the host and guard the wiring boundaries."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess

root = Path(__file__).resolve().parents[1]
views = root / 'src/ios/Views'
surface = (views / 'ContentView/Support/LiquidGlassSurface.swift').read_text()
chrome = (views / 'ContentView/Support/NagramSettingsChrome.swift').read_text()
chat = (views / 'Chat/AIChatView/Toolbar/ChatToolbarHost.swift').read_text()
home = (views / 'ContentView/ContentView+SidebarToolbar.swift').read_text()
metrics = surface.split('enum LiquidGlassNavBarMetrics {', 1)[1].split('\n@MainActor', 1)[0]
checks = r'''
let D = LiquidGlassNavBarMetrics.self
precondition(D.toolbarCapsuleDiameter == 44 && D.chatCapsuleHeight == 44)
precondition(D.circularFaceDiameter == 32)
var count = 2
for width: CGFloat in [320, 375, 390, 430, 768] {
    for gutter: CGFloat in [12, 16, 20, 30] {
        let l = CGRect(x: gutter, y: 50, width: 44, height: 44)
        let r = CGRect(x: width - gutter - 44, y: 50, width: 44, height: 44)
        let a = D.circularFace(in: l, edge: .left)
        let b = D.circularFace(in: r, edge: .right)
        precondition(a.minX == gutter && width - b.maxX == gutter)
        precondition(a.midX == l.midX - 6 && b.midX == r.midX + 6)
        precondition(a.midY == l.midY && b.midY == r.midY)
        precondition(a.size == CGSize(width: 32, height: 32) && b.size == a.size)
        precondition(l.contains(a) && r.contains(b))
        precondition(D.slot(forFace: a, edge: .left) == l && D.slot(forFace: b, edge: .right) == r)
        count += 6
    }
    for radius: CGFloat in [24, 38, 44] {
        let origin = CGPoint(x: 11, y: 65)
        let left = CGPoint(x: origin.x + radius, y: origin.y + radius)
        let right = CGPoint(x: origin.x + width - radius, y: origin.y + radius)
        let a = D.circularFace(in: .zero, edge: .left, cornerCenter: left)
        let b = D.circularFace(in: .zero, edge: .right, cornerCenter: right)
        precondition(a.minX - origin.x == radius - 16 && a.minY - origin.y == radius - 16)
        precondition(origin.x + width - b.maxX == radius - 16 && a.minY == b.minY)
        precondition(a.midX == left.x && b.midX == right.x && a.midY == left.y && b.midY == right.y)
        count += 3
    }
}
let centered = D.circularFace(in: CGRect(x: 10, y: 20, width: 44, height: 44), edge: .center)
precondition(centered == CGRect(x: 16, y: 26, width: 32, height: 32))
print("NAV_CIRCLE_GEOMETRY_PASS checks=\(count + 1)")
'''
with TemporaryDirectory(prefix='nav-circle-') as d:
    src = Path(d) / 'main.swift'
    exe = Path(d) / 'run'
    src.write_text('import Foundation\n#if canImport(CoreGraphics)\nimport CoreGraphics\n#endif\nenum LiquidGlassNavBarMetrics {' + metrics + checks)
    subprocess.run(['swiftc', str(src), '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
assert 'leading: true' in home and 'NagramNavBarIconCapsuleButton(' in home
assert 'glassView.frame = face' in chat and 'glassDisc.frame = face' in chat
assert 'return CGSize(width: slot, height: slot)' in chat
assert 'NagramNavCirclePlacement.face(in: backFrameInBar' in chrome
assert 'let slot = LiquidGlassNavBarMetrics.slot(forFace: gear.frameInNav, edge: edge)' in chrome
assert chrome.count('NagramNavCirclePlacement.face(in: CGRect(') == 6
assert 'sheet.preferredCornerRadius' in surface and 'presented.convert(local, to: view)' in surface
assert 'if #available(iOS 26.0, *)' in surface and 'isStandardSlot' in surface
print('NAV_CIRCLE_WIRING_PASS checks=8')
