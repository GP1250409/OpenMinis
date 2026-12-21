#!/usr/bin/env python3
"""Check the home-only shadow opt-out and shared popup/tool-strip outline.
Runs the shipping shadow policy on Linux and verifies the actual call sites.
Does not emulate SwiftUI rendering, UIKit hosting or real-device appearance.
"""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
base = ROOT / 'src/ios/Views'
surface = (base / 'ContentView/Support/LiquidGlassSurface.swift').read_text()
home = (base / 'ContentView/ContentView+SidebarToolbar.swift').read_text()
popup = (base / 'Chat/AIChatView/AIChatView+InputPopups.swift').read_text()
tool = (base / 'Chat/ToolLiveSheet.swift').read_text()


def section(text, start, end):
    return text.split(start, 1)[1].split(end, 1)[0]


# Shadow opt-out must remove only the hardware-shadow branch; leave the
# material, fallback, tint, specular wash and rim in the same surface.
glass = section(surface, 'struct LiquidGlassSurface<', '/// Hardware-accelerated shadow')
assert 'var showsShadow = true' in glass
assert 'if style != .bubble && showsShadow {' in glass
for unchanged_layer in ('shape.fill(style.material)', 'else if reduceTransparency',
                        'shape.fill(innerSpecularWash)', 'shape.strokeBorder(specularRimGradient'):
    assert unchanged_layer in glass
icon = section(surface, 'struct LiquidGlassNavBarIconChrome:', '/// Wraps a top navigation bar text button')
assert 'var shadowPolicy: LiquidGlassNavBarShadowPolicy = .standard' in icon
assert 'showsShadow: shadowPolicy.showsShadow(in: colorScheme)' in icon
assert 'if #available(iOS 26.0, *) {' in icon and '} else if glassEnabled {' in icon
assert '.frame(width: diameter, height: diameter)' in icon and '.contentShape(Circle())' in icon
assert home.count('shadowPolicy: .noneInLightMode') == 2
for symbol, stop in [('Image(minisSymbol: "gear")', '\n                }'),
                     ('Image(uiImage: icon)', '\n            }')]:
    site = section(home, symbol, stop)
    assert 'toolbarCapsuleDiameter' in site and 'shadowPolicy: .noneInLightMode' in site
assert 'Image(minisSymbol: "alarm")' in home
alarm = section(home, 'Image(minisSymbol: "alarm")', '\n                }')
assert '.modifier(LiquidGlassNavBarIconChrome())' in alarm

# Only the tool-status OUTLINE changes, not the thumbnail, pager or height.
strip = section(tool, 'private struct ToolStatusBarSurface:', 'private struct ToolStatusBar:')
assert 'RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)' in strip
assert 'shadowCornerRadius: LiquidGlassPopupMetrics.cornerRadius' in strip
assert '.clipShape(shape)' in strip and 'shape\n                        .stroke(' in strip
assert 'cornerRadius: 10' not in strip
assert 'content.glassEffect(.regular, in: shape)' in strip
assert '.background(Color(UIColor' in strip and '.shadow(color:' in strip
status = section(tool, 'private struct ToolStatusBar:', '/// [T-tool-pager-longpress] The one place')
assert '.frame(minHeight: 38)' in status and '.modifier(ToolStatusBarSurface())' in status
assert 'if toolBlocks.count > 1' in status and 'leadingInset > 0 ? leadingInset : 12' in status
assert 'fileprivate static let popupCornerRadius = LiquidGlassPopupMetrics.cornerRadius' in popup
assert 'RoundedRectangle(cornerRadius: AIChatView.popupCornerRadius, style: .continuous)' in popup
assert 'shadowCornerRadius: LiquidGlassPopupMetrics.cornerRadius' in popup
assert 'cornerRadius: AIChatView.popupCornerRadius - AIChatView.popupRowInset' in popup
assert '.padding(.horizontal, 12)' in popup

# Actual production enums, no copied policy expression in the fixture.
metrics = 'enum LiquidGlassPopupMetrics {' + section(surface, 'enum LiquidGlassPopupMetrics {', '\n}\n') + '\n}'
policy = 'enum LiquidGlassNavBarShadowPolicy {' + section(surface, 'enum LiquidGlassNavBarShadowPolicy {', '\n}\n') + '\n}'
nav = 'enum LiquidGlassNavBarMetrics {' + section(surface, 'enum LiquidGlassNavBarMetrics {', '\n}\n') + '\n}'
program = '''
import Foundation
enum ColorScheme { case light, dark }
'''
checks = '''
var checks = 0
func expect(_ condition: Bool, _ message: String) {
    precondition(condition, message)
    checks += 1
}
expect(LiquidGlassNavBarShadowPolicy.standard.showsShadow(in: .light), "other light-mode navigation buttons retain their shadow")
expect(LiquidGlassNavBarShadowPolicy.standard.showsShadow(in: .dark), "other dark-mode navigation buttons retain their shadow")
expect(!LiquidGlassNavBarShadowPolicy.noneInLightMode.showsShadow(in: .light), "home gear and tools have no light-mode shadow")
expect(LiquidGlassNavBarShadowPolicy.noneInLightMode.showsShadow(in: .dark), "home dark-mode depth is unchanged")
expect(LiquidGlassPopupMetrics.cornerRadius == 20, "tool strip adopts the existing popup corner, not vice versa")
expect(LiquidGlassNavBarMetrics.toolbarCapsuleDiameter == 44, "home target size stays 44pt")
expect(LiquidGlassNavBarMetrics.chatCapsuleHeight == 44, "chat title capsule metrics do not change")
print("GLASS_CHROME_POLICIES_OK checks=\\(checks)")
'''
with tempfile.TemporaryDirectory(prefix='glass-chrome-') as folder:
    source = Path(folder) / 'main.swift'
    output = Path(folder) / 'check'
    source.write_text('\n'.join([program, metrics, policy, nav, checks]))
    subprocess.run(['swiftc', '-swift-version', '5', str(source), '-o', str(output)], check=True)
    subprocess.run([str(output)], check=True)
print('GLASS_CHROME_WIRING_OK home-only daylight opt-out; material/rim/44pt preserved; popup and strip share clipping/edge/shadow radius')
