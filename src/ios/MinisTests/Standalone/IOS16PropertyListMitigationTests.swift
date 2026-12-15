#!/usr/bin/env swift
// [FIX-261107-07] iOS 16-only mitigations for crash B (INV-261104-04: a
// SwiftUI PropertyList chain thousands long whose release overflows the
// main stack, iOS 16.4-16.6.1 only). No iOS 16 device or simulator is
// available here, so these are source guards: the iOS 16 path is the one
// described, and the iOS 17+ path is byte-for-byte what it was.
//
//   [1] setFolderHeaderOffscreen: on iOS 16 the write happens on the next
//       main-loop turn, outside the SwiftUI update, without withAnimation;
//       on iOS 17+ the animated write is unchanged
//   [2] FolderLoadingBorder: on iOS 16, zero SwiftUI TimelineView ticks (the
//       crash B driver is strictly iOS 17+ only), while the flowing comet
//       border runs safely on the CoreAnimation GPU render server
//       (CAGradientLayer .conic + CABasicAnimation) and honours Reduce Motion,
//       scenePhase, and off-window cleanup; on iOS 17+ TimelineView is unchanged
//
// Run: swift IOS16PropertyListMitigationTests.swift
import Foundation

var failures = 0
func check(_ label: String, _ ok: Bool) {
    print(ok ? "  ✅ \(label)" : "  ❌ \(label)")
    if !ok { failures += 1 }
}
let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
func find(_ name: String) -> String {
    let e = FileManager.default.enumerator(atPath: ios.path)
    while let p = e?.nextObject() as? String { if p.hasSuffix("/" + name) || p == name { return (try? String(contentsOfFile: ios.appendingPathComponent(p).path, encoding: .utf8)) ?? "" } }
    return ""
}
func between(_ s: String, _ a: String, _ b: String) -> String? {
    guard let r0 = s.range(of: a), let r1 = s.range(of: b, range: r0.upperBound..<s.endIndex) else { return nil }
    return String(s[r0.upperBound..<r1.lowerBound])
}

print("[1] setFolderHeaderOffscreen")
let grouping = find("ContentView+SidebarGrouping.swift")
if let fn = between(grouping, "func setFolderHeaderOffscreen(_ folderId: String, _ offscreen: Bool) {", "\n    }\n") {
    let ios16 = between(fn, "if #unavailable(iOS 17) {", "            return\n        }") ?? ""
    check("an iOS 16-only branch exists", !ios16.isEmpty)
    check("iOS 16: the write is deferred to the next main-loop turn", ios16.contains("DispatchQueue.main.async {"))
    check("iOS 16: no withAnimation / withTransaction in that branch", !ios16.contains("withAnimation") && !ios16.contains("withTransaction"))
    check("iOS 16: the transition guard is re-checked when it runs",
          ios16.contains("guard offscreenFolderHeaderIds.contains(folderId) != offscreen else { return }"))
    let after = fn.components(separatedBy: "            return\n        }").last ?? ""
    check("iOS 17+: the original animated write follows unchanged",
          after.contains("withAnimation(.easeInOut(duration: 0.2)) {\n            if offscreen {\n                offscreenFolderHeaderIds.insert(folderId)\n            } else {\n                offscreenFolderHeaderIds.remove(folderId)\n            }\n        }"))
} else { check("setFolderHeaderOffscreen found", false) }

print("\n[2] FolderLoadingBorder")
let row = find("SessionRow.swift")
if let border = between(row, "struct FolderLoadingBorder: View {", "\nstruct SessionRow") {
    let timelineGate = between(border, "if #available(iOS 17, *) {", "} else {") ?? ""
    let ios16Branch = between(border, "} else {", "            }\n        }\n        .allowsHitTesting(false)") ?? ""
    check("TimelineView is strictly gated behind iOS 17+ (never runs on iOS 16)",
          timelineGate.contains("TimelineView(.animation(minimumInterval: nil, paused: scenePhase != .active))")
          && !ios16Branch.contains("TimelineView"))
    check("iOS 16 restores the flowing border via GPU CoreAnimation conic gradient",
          ios16Branch.contains("FolderLoadingBorderCoreAnimationArc(")
          && border.contains("gradientLayer.type = .conic")
          && border.contains("CABasicAnimation(keyPath: \"transform.rotation.z\")")
          && border.contains("gradientLayer.locations = [0.0, 0.55, 0.97, 1.0]"))
    check("iOS 16 CoreAnimation border pauses off-scene and stops off-window / on dismantle",
          ios16Branch.contains("isPaused: scenePhase != .active")
          && border.contains("if window == nil {\n            stopAnimation()")
          && border.contains("static func dismantleUIView(_ uiView: FolderLoadingBorderCAView, coordinator: ()) {\n        uiView.stopAnimation()\n    }"))
    check("Reduce Motion keeps the static lit ring with no animation on all OS versions",
          border.contains("shape.strokeBorder(color.opacity(reduceMotion ? 0.9 : 0.25), lineWidth: lineWidth)")
          && border.contains("if !reduceMotion {"))
} else { check("FolderLoadingBorder found", false) }

print(failures == 0 ? "\n🎉 all iOS 16 mitigation checks passed" : "\n❌ \(failures) check(s) failed")
exit(failures == 0 ? 0 : 1)
