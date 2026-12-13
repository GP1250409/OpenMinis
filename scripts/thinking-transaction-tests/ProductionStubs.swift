// Stubs for the application services the verbatim production files call into.
// Kept as thin as the compile needs them; every behaviour the tests assert on
// comes from the real MessageListLayout / SelfSizingCell.
import Foundation
import UIKit

/// Diagnostics-only timestamp read by the verbatim SelfSizingCell logger.
/// This does not replace any view-model or sizing behaviour under test.
enum AIChatViewModel {
    static let onAppearTimestamp: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
}

/// Fixed default message scale used only to qualify cross-session memo keys.
/// The real row and text measurement still use SwiftUI's actual font metrics.
final class FontSettings {
    static let shared = FontSettings()
    func scaledMessage(_ reference: CGFloat) -> CGFloat { reference }
}

/// Test double for the app's logger. Records lines so a failure can print the
/// production trace (e.g. the [CellSizing] INVALIDATE lines) instead of nothing.
final class AppLogger {
    static var lines: [String] = []
    static let lock = NSLock()
    let category: String
    init(category: String) { self.category = category }
    func debug(_ m: String) { record("DEBUG", m) }
    func info(_ m: String) { record("INFO", m) }
    func warning(_ m: String) { record("WARN", m) }
    func error(_ m: String) { record("ERROR", m) }
    func fault(_ m: String) { record("FAULT", m) }
    private func record(_ level: String, _ m: String) {
        AppLogger.lock.lock()
        AppLogger.lines.append("[\(category)][\(level)] \(m)")
        if AppLogger.lines.count > 4000 { AppLogger.lines.removeFirst(1000) }
        AppLogger.lock.unlock()
    }
}

/// Test double for the markdown table column planner used by
/// `MarkdownHeightEstimate` (compiled verbatim inside MessageListLayout.swift).
/// The tests never exercise tables; only `plan(columns:availableWidth:)`'s
/// `widths` shape is required to compile.
enum TableColumnPlanner {
    struct Column {
        var natural: CGFloat
        var minUnbreakable: CGFloat
        init(natural: CGFloat, minUnbreakable: CGFloat) {
            self.natural = natural
            self.minUnbreakable = minUnbreakable
        }
    }
    struct Plan { var widths: [CGFloat]; var isWide: [Bool] }
    static func plan(columns: [Column], availableWidth: CGFloat) -> Plan {
        let total = max(columns.reduce(0) { $0 + $1.natural }, 1)
        let scale = min(1, max(0, availableWidth) / total)
        return Plan(widths: columns.map { max($0.minUnbreakable, $0.natural * scale) },
                    isWide: columns.map { _ in false })
    }
}

/// `CrashBreadcrumbs` is an ObjC helper in the app; the verbatim code only
/// records strings.
enum CrashBreadcrumbs {
    static var recorded: [String] = []
    static func record(_ kind: String, detail: String) { recorded.append("\(kind) \(detail)") }
}

/// Bounds the number of printed PASS lines so a 200-check run stays readable.
final class CheckLog {
    static var passed = 0
    static var failed = 0
    static func pass(_ name: String) {
        passed += 1
        ThinkingPhaseTrace.mark("PASS " + name)
        print("PASS: \(name)")
        fflush(stdout)
    }
    static func fail(_ name: String) {
        failed += 1
        ThinkingPhaseTrace.mark("FAIL " + name)
        print("FAIL: \(name)")
        fflush(stdout)
    }
}

/// Test double for the app's markdown text view. `SelfSizingCell`'s
/// `renderQualifiedKey` walks the subtree asking for a render signal; the
/// fixtures host no such view, so the signal is only here to type-check.
final class SelectableMarkdownTextView: UIView {
    private var signal = 0
    func asyncAttachmentRenderSignal() -> Int { signal }
}


/// The list strips UIKit implicit animations: the transaction sets
/// `animatesNextLayoutPass` on it. The class itself lives in
/// MessageListInfrastructure.swift (not compiled here), so the fixture defines
/// the one member the transaction touches.
// NOT final: the answered-question card fixture subclasses it to force the
// production `isTracking`/`isDragging` reads (a simulator cannot start a real
// touch). Test-double only; the shipping class in MessageListInfrastructure.swift
// stays `final`.
class NoAnimationCollectionView: UICollectionView {
    var animatesNextLayoutPass = false
}

enum AssistantTextVisibility {
    static let maxInvisibleLength = 256
    static func rendersNothing(_ content: String) -> Bool {
        if content.isEmpty { return true }
        guard content.utf8.count <= maxInvisibleLength else { return false }
        var rest = content.trimmingCharacters(in: .whitespacesAndNewlines)
        while let r = rest.range(of: #"\[\s*\]\(\s*\)"#, options: .regularExpression) {
            rest.removeSubrange(r)
        }
        return rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Diagnostic only: stdout can be truncated when simctl detaches or the app
/// dies. This append+fsync journal records which assertions REALLY executed.
/// A journal completion is NOT used to bypass the runner's stdout PASS gate.
enum ThinkingPhaseTrace {
    private static let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("thinking-phase.log")
    static func reset() { try? Data().write(to: url, options: .atomic) }
    static func mark(_ phase: String) {
        let line = "\(CACurrentMediaTime()) main=\(Thread.isMainThread) \(phase)\n"
        guard let data = line.data(using: .utf8) else { return }
        guard let f = try? FileHandle(forWritingTo: url) else { return }
        _ = try? f.seekToEnd()
        try? f.write(contentsOf: data)
        try? f.synchronize()
        try? f.close()
    }
}
