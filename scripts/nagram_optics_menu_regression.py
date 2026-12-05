#!/usr/bin/env python3
"""
Nagram Optics, Edge Feathering & Pure UIKit Context Menu Regression Gate.
Runs on Linux & macOS (Tier 1 static parse + Tier 2 executable Swift logic & wiring contracts).
"""
from pathlib import Path
import os
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / 'src/ios'


def read(rel: str) -> str:
    return (IOS / rel).read_text(encoding='utf-8')


def slice_between(text: str, start: str, end: str, label: str) -> str:
    i = text.find(start)
    assert i >= 0, f'missing start marker for {label}: {start}'
    j = text.find(end, i + len(start))
    assert j >= 0, f'missing end marker for {label}: {end}'
    return text[i + len(start):j]


def check_wiring_contracts():
    optics = read('Views/ContentView/Support/NagramOptics.swift')
    wallpaper = read('Views/Chat/AIChatView/Support/ChatWallpaper.swift')
    popover = read('Views/ContentView/Support/LiquidGlassPopoverMenu.swift')
    surface = read('Views/ContentView/Support/LiquidGlassSurface.swift')
    nav_mod = read('Views/Chat/AIChatView/Toolbar/NavBarModifiers.swift')
    input_bar = read('Views/Chat/AIChatView/AIChatView+InputBar.swift')
    input_popups = read('Views/Chat/AIChatView/AIChatView+InputPopups.swift')
    ai_chat = read('Views/Chat/AIChatView/AIChatView.swift')
    link_drop = read('Views/Chat/AIChatView/AIChatView+LinkAndDrop.swift')
    minis_app = read('MinisApp.swift')
    browser_mgr = read('Agent/BrowserUse/BrowserUseManager.swift')
    sidebar_chrome = read('Views/ContentView/Sidebar/SidebarNavigationChrome.swift')
    floating_surface = read('Views/ContentView/Sidebar/FloatingSidebarSurface.swift')
    native_accordion = read('Views/ContentView/ContentView+NativeAccordion.swift')
    accordion = read('Views/ContentView/Sidebar/NativeAccordionList.swift')
    accordion_layout = read('Views/ContentView/Sidebar/AccordionCollectionLayout.swift')
    rows = read('Views/ContentView/Sidebar/SessionListRows.swift')
    fab = read('Views/ContentView/ContentView+FAB.swift')
    infra = read('Agent/MessageList/MessageListInfrastructure.swift')

    checks = [
        # 1. Nagram Optics runtime & parameters
        ('CABackdropLayer' in optics and 'gaussianBlur' in optics and 'colorMatrix' in optics and 'variableBlur' in optics,
         'NagramOptics declares CABackdropLayer + gaussianBlur + colorMatrix + variableBlur'),
        ('2.6705' in optics or '2.67' in optics, 'NagramOptics uses Nagram saturation colorMatrix'),
        ('NagramOpticsThemeBridge' in optics, 'NagramOptics stays zero-dependency via NagramOpticsThemeBridge'),
        ('NagramOpticsBridgeInstaller.installIfNeeded()' in minis_app,
         'MinisApp installs NagramOpticsThemeBridge on launch'),
        # 2. Seamless wallpaper & edge feathering (Option A Nagram proportions)
        ('ChatWallpaperBackdropView()' in ai_chat, 'AIChatView mounts ChatWallpaperBackdropView'),
        ('NagramChatEdgeEffect' in nav_mod and 'edge: .top' in nav_mod and 'chatCapsuleHeight + 40' in nav_mod,
         'NavBarModifiers uses NagramChatEdgeEffect(.top) with Option A veilHeight (topSafeArea + 84)'),
        ('b.height - 24.0' in optics and 'maxBlurRadius: CGFloat = 1.0' in optics and 'vb.maxBlurRadius = 1.0' in optics,
         'NagramEdgeEffectUIView uses Option A blurHeight (height - 24) and maxBlurRadius = 1.0'),
        ('reduce ? 0.96 : 0.75' in optics and '(edge == .top) ? 0.85 : 0.94' in optics,
         'NagramEdgeEffectUIView uses Option A top alphas (0.75 wallpaper / 0.85 solid)'),
        ('NagramChatEdgeEffect' in input_bar and 'edge: .bottom' in input_bar,
         'AIChatView+InputBar uses NagramChatEdgeEffect(.bottom)'),
        ('NagramEdgeEffectUIView' in sidebar_chrome and 'fallbackPageBackground()' in sidebar_chrome and 'band + 24' in sidebar_chrome,
         'SidebarNavigationChrome uses NagramEdgeEffectUIView with bridged theme color and band + 24 flush blur'),
        ('[.top, .bottom]' in floating_surface and 'LiquidGlassLegacySettings.defaultsKey' in floating_surface,
         'FloatingSidebarSurface extends native session list behind top navigation chrome when Liquid Glass is active'),
        ('resolvedTopInset()' in accordion and 'viewSafeAreaInsetsDidChange()' in accordion and 'lastKnownNavBarBottom' in accordion,
         'NativeAccordionController resolves nav-bar top inset safely without push/pop jump'),
        ('.ultraThinMaterial' not in native_accordion and 'Color.clear' in native_accordion and 'fallbackPageBackground()' in native_accordion,
         'StickySectionLabelBackdrop uses transparent Color.clear under Liquid Glass without gray strip'),
        ('min(max(y, top), ends[indexPath.section] + translation - s.labelHeight)' in accordion_layout,
         'AccordionCollectionLayout keeps section labels sticky below the navigation bar'),
        # 3. Pure UIKit window-hosted context menu (no modal VC stealing keyboard)
        ('NagramContextMenuOverlayView' in popover and 'sourceWindow' in popover,
         'LiquidGlassPopoverMenu hosts overlay directly in UIWindow'),
        ('present(vc' not in popover and '.present(controller' not in popover,
         'LiquidGlassPopoverMenu never presents a modal VC that drops the keyboard'),
        ('NagramGlassUIView' in popover, 'LiquidGlassPopoverMenu uses real NagramGlassUIView'),
        ('NagramGlassSwiftUIBackdrop' in surface, 'LiquidGlassSurface routes to NagramGlassSwiftUIBackdrop'),
        ('NagramKeyboardTracker.shared.start()' in popover and 'UIResponder.keyboardWillChangeFrameNotification' in popover,
         'NagramKeyboardTracker observes keyboard frame notifications globally'),
        ('expandedItemID' in popover and 'toggleSubmenu' in popover and 'pageStack' not in popover,
         'NagramMenuPageView uses inline submenu expansion without page-push jump'),
        ('maxWidth - 26' not in popover and 'reserveLeadingGutter' in popover,
         'Leading disclosure chevron sits in left gutter aligned with sibling titles'),
        ('showsVerticalScrollIndicator = scrollable' in popover and 'alwaysBounceVertical = scrollable' in popover,
         'Overflowing menus enable vertical bounce and scroll indicators'),
        ('composerAnchorProbe' in ai_chat and 'LiquidGlassAnchorProbeView(probe: composerAnchorProbe)' in input_bar,
         'Composer card exposes live LiquidGlassAnchorProbe for + attachment menu'),
        ('CADisplayLink' in popover and 'liveWindowFrame' in popover,
         'Anchored popovers track live anchor view frames smoothly across keyboard animations'),
        # 4. Input popups live backdrop (no compositingGroup flattening)
        (re.search(r'^\s*\.compositingGroup\(\)', input_popups, re.M) is None,
         'AIChatView+InputPopups does not flatten CABackdropLayer'),
        # 5. Chat links open primary BrowserSheetView + Browser KVO for back/forward
        ('openChatLinkInPrimaryBrowser' in link_drop, 'Chat links open primary BrowserSheetView'),
        (r'\.canGoBack' in browser_mgr and r'\.canGoForward' in browser_mgr,
         'BrowserUseManager observes WKWebView.canGoBack and .canGoForward via KVO'),
        # 6. Home sidebar theme consistency + synchronous Search FAB
        ('ThemedSidebarPageBackground' in rows, 'SessionListRows uses ThemedSidebarPageBackground'),
        ('applyThemeBackground()' in accordion, 'NativeAccordionList syncs background with active ChatTheme'),
        ('if !sessions.isEmpty' not in fab, 'Search FAB renders synchronously alongside New Chat FAB'),
        # 7. Send flight cell reuse hygiene
        ('"nagramSendTransform"' in infra and '"nagramSendOpacity"' in infra,
         'SelfSizingCell.prepareForReuse clears send-flight animations'),
    ]

    for ok, msg in checks:
        assert ok, f'CONTRACT_FAIL: {msg}'
    print(f'NAGRAM_WIRING_CONTRACTS_OK checks={len(checks)}')


def run_executable_swift_tests():
    optics = read('Views/ContentView/Support/NagramOptics.swift')
    popover = read('Views/ContentView/Support/LiquidGlassPopoverMenu.swift')

    # Extract rawAlphas & locations verbatim from NagramOptics.swift
    lut_block = slice_between(
        optics,
        'enum NagramEdgeGradientLUT {',
        '/// Generates an alpha mask image',
        'NagramEdgeGradientLUT',
    )
    placement_block = slice_between(
        popover,
        '// BEGIN NagramContextMenuPlacement',
        '// END NagramContextMenuPlacement',
        'NagramContextMenuPlacement',
    )

    harness = f'''import Foundation

#if canImport(CoreGraphics)
import CoreGraphics
#else
public struct CGPoint: Equatable {{
    public var x: Double
    public var y: Double
    public static let zero = CGPoint(x: 0, y: 0)
    public init(x: Double, y: Double) {{ self.x = x; self.y = y }}
}}
public struct CGSize: Equatable {{
    public var width: Double
    public var height: Double
    public static let zero = CGSize(width: 0, height: 0)
    public init(width: Double, height: Double) {{ self.width = width; self.height = height }}
}}
public struct CGRect: Equatable {{
    public var origin: CGPoint
    public var size: CGSize
    public static let zero = CGRect(x: 0, y: 0, width: 0, height: 0)
    public init(x: Double, y: Double, width: Double, height: Double) {{
        self.origin = CGPoint(x: x, y: y)
        self.size = CGSize(width: width, height: height)
    }}
    public init(origin: CGPoint, size: CGSize) {{
        self.origin = origin
        self.size = size
    }}
    public var minX: Double {{ origin.x }}
    public var midX: Double {{ origin.x + size.width * 0.5 }}
    public var maxX: Double {{ origin.x + size.width }}
    public var minY: Double {{ origin.y }}
    public var maxY: Double {{ origin.y + size.height }}
    public var width: Double {{ size.width }}
    public var height: Double {{ size.height }}
    public func intersects(_ other: CGRect) -> Bool {{
        return minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY
    }}
}}
public typealias CGFloat = Double
#endif

enum NagramEdgeGradientLUT {{
{lut_block}
}}

{placement_block}

var passed = 0
func check(_ cond: Bool, _ name: String) {{
    guard cond else {{
        fputs("FAIL: \\(name)\\n", stderr)
        exit(1)
    }}
    passed += 1
}}

// 1. NagramEdgeGradientLUT invariants
check(NagramEdgeGradientLUT.rawAlphas.count == 90, "LUT has 90 alpha stops")
check(NagramEdgeGradientLUT.locations.count == 90, "LUT has 90 location stops")
check(abs(NagramEdgeGradientLUT.rawAlphas.first! - 0.84705882) < 1e-6, "LUT starts at Nagram peak alpha")
check(NagramEdgeGradientLUT.rawAlphas.last! == 0.0, "LUT ends at 0.0 alpha")
check(NagramEdgeGradientLUT.locations.first! == 0.0, "LUT location starts at 0.0")
check(NagramEdgeGradientLUT.locations.last! == 1.0, "LUT location ends at 1.0")
for i in 1..<90 {{
    check(NagramEdgeGradientLUT.rawAlphas[i] <= NagramEdgeGradientLUT.rawAlphas[i - 1], "LUT alphas monotonic non-increasing at \\(i)")
    check(NagramEdgeGradientLUT.locations[i] > NagramEdgeGradientLUT.locations[i - 1], "LUT locations strictly increasing at \\(i)")
}}

// 2. Collision-free long-press placement sweep across screen sizes, row heights, and menu heights
let screens: [(CGSize, CGFloat, CGFloat)] = [
    (CGSize(width: 375, height: 667), 20, 0),    // iPhone SE
    (CGSize(width: 393, height: 852), 59, 34),   // iPhone 15/16 Pro
    (CGSize(width: 430, height: 932), 59, 34),   // iPhone Pro Max
    (CGSize(width: 320, height: 568), 20, 0),    // Narrow compact
]

for (screen, safeTop, safeBottom) in screens {{
    let minTop = max(safeTop + 8, 52)
    let maxBottom = screen.height - max(safeBottom + 8, 16)
    for rowH in [56.0, 68.0, 120.0, 340.0, 480.0] {{
        for menuH in [180.0, 260.0, 380.0] {{
            for yFrac in [0.05, 0.25, 0.5, 0.72, 0.90] {{
                let y = minTop + (maxBottom - minTop - min(rowH, 100)) * yFrac
                let anchor = CGRect(x: 16, y: y, width: screen.width - 32, height: rowH)
                let res = NagramContextMenuPlacement.solve(
                    containerSize: screen,
                    safeTop: safeTop,
                    safeBottom: safeBottom,
                    naturalMenuSize: CGSize(width: 256, height: menuH),
                    anchorRect: anchor,
                    hasPreview: true,
                    preferAboveAnchor: false,
                    cornerLeadsLeading: false,
                    visibleKeyboardTop: nil
                )
                // NEVER overlap lifted preview and menu
                check(!res.previewRect.intersects(res.menuRect),
                      "no overlap screen=\\(screen) rowH=\\(rowH) menuH=\\(menuH) y=\\(y): preview=\\(res.previewRect) menu=\\(res.menuRect)")
                // Stay within horizontal margins
                check(res.menuRect.minX >= 11.9 && res.menuRect.maxX <= screen.width - 11.9,
                      "menu horizontal bounds screen=\\(screen)")
                // Stay within vertical safe band
                check(res.menuRect.minY >= minTop - 0.5 && res.menuRect.maxY <= maxBottom + 0.5,
                      "menu vertical bounds screen=\\(screen) rowH=\\(rowH) menuH=\\(menuH)")
            }}
        }}
    }}
}}

// 3. Composer `+` menu anchored to full-width composer card aligns with FloatingToolBar
//    leading edge (x=12) and ToolPreviewThumbnail bottom edge (composer.minY - 8),
//    both with keyboard open AND after keyboard dismisses.
let kbTop: CGFloat = 485
let composerCardUp = CGRect(x: 12, y: 382, width: 369, height: 95)
let plusUpRes = NagramContextMenuPlacement.solve(
    containerSize: CGSize(width: 393, height: 852),
    safeTop: 59,
    safeBottom: 34,
    naturalMenuSize: CGSize(width: 248, height: 140),
    anchorRect: composerCardUp,
    hasPreview: false,
    preferAboveAnchor: true,
    cornerLeadsLeading: false,
    visibleKeyboardTop: kbTop,
    horizontalAnchor: .leading
)
check(plusUpRes.opensAbove, "composer + opens above composer card when keyboard is up")
check(abs(plusUpRes.menuRect.minX - 12) < 0.1, "composer + left edge aligns with FloatingToolBar (12pt)")
check(abs(plusUpRes.menuRect.maxY - (composerCardUp.minY - 8)) < 0.1,
      "composer + bottom edge aligns with ToolPreviewThumbnail bottom (composer.minY - 8)")
check(!plusUpRes.alignsTrailing, "composer + aligns leading even for full-width composer card")

let composerCardDown = CGRect(x: 12, y: 745, width: 369, height: 95)
let plusDownRes = NagramContextMenuPlacement.solve(
    containerSize: CGSize(width: 393, height: 852),
    safeTop: 59,
    safeBottom: 34,
    naturalMenuSize: CGSize(width: 248, height: 140),
    anchorRect: composerCardDown,
    hasPreview: false,
    preferAboveAnchor: true,
    cornerLeadsLeading: false,
    visibleKeyboardTop: nil,
    horizontalAnchor: .leading
)
check(plusDownRes.opensAbove, "composer + stays above composer after keyboard dismisses")
check(abs(plusDownRes.menuRect.minX - 12) < 0.1, "composer + keeps leading alignment after keyboard dismisses")
check(abs(plusDownRes.menuRect.maxY - (composerCardDown.minY - 8)) < 0.1,
      "composer + follows composer smoothly down to bottom")

// 4. Top-right `...` corner dropdown (both with keyboard hidden and keyboard open)
let moreRes = NagramContextMenuPlacement.solve(
    containerSize: CGSize(width: 393, height: 852),
    safeTop: 59,
    safeBottom: 34,
    naturalMenuSize: CGSize(width: 252, height: 540),
    anchorRect: nil,
    hasPreview: false,
    preferAboveAnchor: false,
    cornerLeadsLeading: false,
    visibleKeyboardTop: nil
)
check(moreRes.alignsTrailing, "top-right dropdown aligns trailing")
check(!moreRes.opensAbove, "top-right dropdown opens downward")
check(abs(moreRes.menuRect.maxX - (393 - 12)) < 0.5, "top-right dropdown respects 12pt side margin")
check(abs(moreRes.menuRect.minY - (59 + 50)) < 0.5, "top-right dropdown starts below nav bar button")

let moreWithKbRes = NagramContextMenuPlacement.solve(
    containerSize: CGSize(width: 393, height: 852),
    safeTop: 59,
    safeBottom: 34,
    naturalMenuSize: CGSize(width: 252, height: 540),
    anchorRect: nil,
    hasPreview: false,
    preferAboveAnchor: false,
    cornerLeadsLeading: false,
    visibleKeyboardTop: kbTop
)
check(moreWithKbRes.menuRect.maxY <= kbTop - 8 + 0.1, "top-right menu with keyboard stays strictly above keyboard")
check(abs(moreWithKbRes.menuRect.minY - (59 + 50)) < 0.5, "top-right menu with keyboard stays anchored below nav bar")
check(moreWithKbRes.menuRect.height < 540, "tall top-right menu clamps height so scrollView enables scrolling to last item")
check(moreWithKbRes.menuRect.height >= 200, "top-right menu keeps comfortable scrollable viewport above keyboard")

print("NAGRAM_OPTICS_MENU_LOGIC_OK checks=\\(passed)")
'''

    with tempfile.TemporaryDirectory() as td:
        src = Path(td) / 'main.swift'
        exe = Path(td) / 'nagram_test'
        src.write_text(harness, encoding='utf-8')
        comp = subprocess.run(
            ['swiftc', '-O', str(src), '-o', str(exe)],
            cwd='/tmp',
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        if comp.returncode != 0:
            print(comp.stdout, file=sys.stderr)
            raise SystemExit(f'swiftc compile failed ({comp.returncode})')
        run = subprocess.run([str(exe)], cwd='/tmp', text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        print(run.stdout, end='')
        if run.returncode != 0:
            raise SystemExit(f'nagram_test failed ({run.returncode})')


def main():
    check_wiring_contracts()
    run_executable_swift_tests()


if __name__ == '__main__':
    main()
