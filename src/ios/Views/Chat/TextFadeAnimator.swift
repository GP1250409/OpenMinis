//  TextFadeAnimator.swift
//  Minis
//
//  Word-by-word fade-in animation for streaming Markdown output.
//
//  When the renderer appends new tokens to a message's textStorage via the
//  `[AttachHotPath]` append-only fast path in SelectableMarkdownView, instead
//  of the new glyphs popping in instantly we fade each word from alpha 0 → 1
//  with a small per-word stagger, producing a "ripple" reveal.
//
//  Design constraints:
//   - Display-layer only. Does NOT touch MinisMarkdownParser / AST /
//     MarkdownNSRenderer. We mutate the live NSTextStorage's `.foregroundColor`
//     attribute and rely on TextKit 1's behaviour that a foregroundColor change
//     does NOT invalidate layout (no `ensureLayout` reflow) — only a redraw.
//   - O(new words), never O(full text). Only the appended NSRange is scanned.
//   - A single CADisplayLink drives ALL in-flight words; it stops itself once
//     every word has settled, so an idle (non-streaming) view costs nothing.
//
//  This file deliberately owns no parsing or rendering logic; it is a pure
//  per-word alpha scheduler over an existing NSTextStorage.

import UIKit

/// Faithful port of Nagram-iOS's `TextRevealController` (`StreamingTextReveal`):
/// predicts the next streaming SSE chunk arrival via EWMA inter-arrival timing
/// and computes a smooth, stall-free reveal velocity so bursty chunks appear as
/// a continuous fluid stream rather than stutter-and-dump batches.
final class NagramTextRevealController {
    private static let velocityTau: Double = 0.12
    private static let gapEwmaAlpha: Double = 0.4
    private static let initialGap: Double = 0.5
    private static let stallFloor: Double = 0.10
    private static let finalizeTime: Double = 0.30
    private static let frameDtCap: Double = 0.05
    private static let initialInputRate: Double = 40.0

    private(set) var revealedCount: Double
    private var velocity: Double = 0.0
    private var avgInterArrival: Double = NagramTextRevealController.initialGap
    private var lastSampleTime: Double?
    private var lastSampleLength: Int?
    private var predictedNextArrivalTime: Double?
    private var chunkCount: Int = 0
    private(set) var latestLength: Int
    private(set) var isFinalizing: Bool = false
    private var lastFrameTime: Double?
    var durationMultiplier: Double

    init(initialRevealedCount: Int, initialLength: Int, durationMultiplier: Double = 1.0) {
        self.revealedCount = Double(initialRevealedCount)
        self.latestLength = initialLength
        self.durationMultiplier = max(0.0001, durationMultiplier)
    }

    var currentGlyphCount: Int { Int(revealedCount) }

    func observeUpdate(latestLength: Int, at now: Double) {
        if let lastLen = lastSampleLength {
            if latestLength > lastLen {
                if let lastTime = lastSampleTime {
                    let interArrival = max(now - lastTime, 0.001)
                    avgInterArrival = Self.gapEwmaAlpha * interArrival
                        + (1.0 - Self.gapEwmaAlpha) * avgInterArrival
                }
                lastSampleTime = now
                lastSampleLength = latestLength
                predictedNextArrivalTime = now + avgInterArrival
                chunkCount += 1
            } else if latestLength < lastLen {
                lastSampleLength = latestLength
            }
        } else {
            lastSampleTime = now
            lastSampleLength = latestLength
            predictedNextArrivalTime = now + avgInterArrival
            chunkCount += 1
        }
        self.latestLength = latestLength
        if revealedCount > Double(latestLength) {
            revealedCount = Double(latestLength)
        }
    }

    func finalize(finalLength: Int) {
        latestLength = finalLength
        isFinalizing = true
        if revealedCount > Double(finalLength) {
            revealedCount = Double(finalLength)
        }
    }

    @discardableResult
    func tick(now: Double) -> (revealedGlyphCount: Int, isComplete: Bool) {
        let dt = min(now - (lastFrameTime ?? now), Self.frameDtCap)
        let lag = max(0.0, Double(latestLength) - revealedCount)
        let targetVelocity: Double
        if isFinalizing {
            targetVelocity = max(velocity, lag / Self.finalizeTime)
        } else if chunkCount < 2 {
            targetVelocity = lag > 0.0 ? Self.initialInputRate : 0.0
        } else if let predNext = predictedNextArrivalTime {
            let timeToNext = max(Self.stallFloor, predNext - now)
            targetVelocity = lag / timeToNext
        } else {
            targetVelocity = lag > 0.0 ? Self.initialInputRate : 0.0
        }
        let smoothing = min(1.0, dt / Self.velocityTau)
        velocity += (targetVelocity - velocity) * smoothing
        revealedCount = min(Double(latestLength), revealedCount + velocity * dt / durationMultiplier)
        lastFrameTime = now
        let isComplete = isFinalizing && revealedCount >= Double(latestLength)
        return (Int(revealedCount), isComplete)
    }

    /// Adaptive stagger span (in seconds) for a newly arrived batch of `unitCount`
    /// words/gaps, pacing them smoothly across the EWMA predicted arrival gap.
    func adaptiveBatchWindow(unitCount: Int, charCount: Int, now: Double) -> CFTimeInterval {
        guard unitCount > 1 else { return 0.0 }
        let predictedGap: Double
        if chunkCount >= 2, let pred = predictedNextArrivalTime {
            predictedGap = max(Self.stallFloor, pred - now)
        } else {
            predictedGap = max(Self.stallFloor, Double(charCount) / Self.initialInputRate)
        }
        // Keep stagger tight enough that typing feels crisp, wide enough to bridge SSE gaps.
        return min(0.32, max(0.06, predictedGap * 0.72))
    }
}

/// Drives word-by-word alpha fade-in for newly appended text in an
/// NSTextStorage. Lives on the SelectableMarkdownView Coordinator; one
/// instance per on-screen textView.
@MainActor
final class TextFadeAnimator {

    // MARK: - Tunables

    /// How long a single word takes to fade from alpha 0 → 1. Matches
    /// Microsoft SwiftStreamingMarkdown's 0.5s; slightly shorter reads as more
    /// responsive on a phone without losing the smooth settle.
    private static let wordFadeDuration: CFTimeInterval = 0.45

    /// Hard cap on how many reveal units (words + inter-word gaps) a single
    /// schedule call will animate. A large paste (or a big non-streaming
    /// append) would otherwise schedule hundreds of fades on one frame; above
    /// this we skip the animation entirely and let the text appear instantly.
    /// Streaming appends are only a handful of units per call, so this never
    /// trips during normal output. Raised from 80 since each word now also
    /// contributes its trailing-gap unit (~2× the count for the same text).
    private static let maxAnimatedWords = 160

    /// Total stagger window for ONE batch, divided across its words — the key
    /// to a steady reveal regardless of bursty token arrival (this is exactly
    /// Microsoft SwiftStreamingMarkdown's `0.1 / wordCount`). A 2-word batch
    /// staggers 0.05s apart; a 30-word burst staggers ~0.003s apart, so every
    /// batch finishes in ~`window + duration` (~0.55s) no matter its size. The
    /// per-batch baseStart is simply `now`, so consecutive batches overlap
    /// naturally rather than queueing into an ever-growing tail.
    private static let staggerWindow: CFTimeInterval = 0.10

    private static var fluidPacingEnabled: Bool {
        if let stored = UserDefaults.standard.object(forKey: "nagramFluidTextPacingEnabled") as? Bool {
            return stored
        }
        return true
    }

    private static func stagger(forWordCount count: Int, window: CFTimeInterval = staggerWindow) -> CFTimeInterval {
        guard count > 0 else { return 0 }
        return window / CFTimeInterval(count)
    }

    // MARK: - State

    private struct FadeWord {
        let range: NSRange
        let startTime: CFTimeInterval
        let duration: CFTimeInterval
        /// Original (fully-opaque) foreground color to restore on completion.
        let originalColor: UIColor
    }

    /// The storage we mutate. Weak — the textView (and its storage) outlives
    /// us via the Coordinator, but we never want to keep it alive ourselves.
    private weak var storage: NSTextStorage?
    /// Called after each frame's attribute mutation so the textView repaints.
    /// Weak capture lives in the closure the owner supplies.
    private let requestRedraw: () -> Void

    private var words: [FadeWord] = []
    private var displayLink: CADisplayLink?
    private var revealController: NagramTextRevealController?
    private var lastScheduledTailStart: CFTimeInterval = 0

    // MARK: - Init

    /// - Parameter requestRedraw: invoked on the main thread after each frame's
    ///   alpha mutation. The owner should call `textView.setNeedsDisplay()`.
    init(requestRedraw: @escaping () -> Void) {
        self.requestRedraw = requestRedraw
    }

    deinit {
        // CADisplayLink retains its target; we invalidate in cancelAll, but
        // guard here too in case the owner is torn down mid-animation.
        displayLink?.invalidate()
    }

    // MARK: - Scheduling

    /// Begin fading the words inside `range` of `targetStorage` from alpha 0 → 1.
    ///
    /// Call this from the append-only fast path AFTER `replaceCharacters`, with
    /// the NSRange of the freshly-appended tail. Safe to call repeatedly while
    /// streaming — each call adds its words to the shared in-flight set.
    func scheduleAnimation(for range: NSRange, in targetStorage: NSTextStorage) {
        guard range.length > 0 else { return }
        let storageLen = targetStorage.length
        // Defensive clamp: the caller computed `range` from the same storage,
        // but a racing edit could have shrunk it. Never index out of bounds.
        guard range.location >= 0, range.location < storageLen else { return }
        let safeRange = NSRange(
            location: range.location,
            length: min(range.length, storageLen - range.location)
        )
        guard safeRange.length > 0 else { return }

        self.storage = targetStorage

        // Split the appended tail into reveal units. Unlike a bare
        // `.byWords` enumeration (which omits the punctuation / whitespace /
        // symbols / emoji BETWEEN words, leaving them to pop in instantly),
        // this also emits the inter-word gaps + leading/trailing separators so
        // EVERY character in the new range fades — matching Microsoft
        // SwiftStreamingMarkdown's `splitIntoWords`. We collect ranges first
        // (cheap, read-only) so we can bail before mutating on a huge paste.
        let nsString = targetStorage.string as NSString
        let wordRanges = Self.revealUnits(in: nsString, within: safeRange, cap: Self.maxAnimatedWords)

        // Word count over the cap → skip the animation for this batch. The
        // text is already in the storage at full opacity, so it just appears.
        guard !wordRanges.isEmpty, wordRanges.count <= Self.maxAnimatedWords else { return }

        let now = CACurrentMediaTime()
        let batchWindow: CFTimeInterval
        let baseStart: CFTimeInterval
        if Self.fluidPacingEnabled {
            let controller = revealController ?? {
                let c = NagramTextRevealController(
                    initialRevealedCount: safeRange.location,
                    initialLength: NSMaxRange(safeRange)
                )
                revealController = c
                return c
            }()
            controller.observeUpdate(latestLength: NSMaxRange(safeRange), at: now)
            batchWindow = controller.adaptiveBatchWindow(
                unitCount: wordRanges.count,
                charCount: safeRange.length,
                now: now
            )
            // Chain smoothly onto a slightly-ahead tail (capped at +0.16s) so rapid bursts
            // glide continuously instead of jumping in chunks, while never building latency lag.
            baseStart = min(now + 0.16, max(now, lastScheduledTailStart))
            lastScheduledTailStart = baseStart + batchWindow
        } else {
            batchWindow = Self.staggerWindow
            baseStart = now
            lastScheduledTailStart = now
        }
        let step = Self.stagger(forWordCount: wordRanges.count, window: batchWindow)

        // Batch all alpha-0 writes inside one begin/endEditing so TextKit only
        // posts a single processEditing pass for the whole appended tail.
        targetStorage.beginEditing()
        for (i, wr) in wordRanges.enumerated() {
            // A reveal unit may cross a link/code colour boundary. Preserve
            // every attributed run instead of painting the unit's first colour.
            var segments: [(NSRange, UIColor)] = []
            targetStorage.enumerateAttribute(.foregroundColor, in: wr, options: []) { color, run, _ in
                segments.append((run, (color as? UIColor) ?? .label))
            }
            let start = baseStart + CFTimeInterval(i) * step
            for (run, original) in segments {
                words.append(FadeWord(range: run, startTime: start,
                                      duration: Self.wordFadeDuration, originalColor: original))
                targetStorage.addAttribute(.foregroundColor,
                                           value: original.withAlphaComponent(0), range: run)
            }
        }
        targetStorage.endEditing()

        requestRedraw()
        startDisplayLinkIfNeeded()
    }

    /// Cancel every in-flight fade and restore full opacity immediately. Called
    /// on a new message, rotation/width change, or any non-append update — the
    /// ranges we hold are no longer valid against the rebuilt storage.
    func cancelAll() {
        stopDisplayLink()
        // Snap any partially-faded words to their final color so nothing is
        // left stuck translucent. Only safe while `storage` still holds the
        // ranges we recorded; on a full replace the caller has already swapped
        // storage, in which case the ranges are stale and we simply drop them.
        if let storage, !words.isEmpty {
            let len = storage.length
            storage.beginEditing()
            for w in words where w.range.location + w.range.length <= len {
                storage.addAttribute(.foregroundColor, value: w.originalColor, range: w.range)
            }
            storage.endEditing()
            requestRedraw()
        }
        words.removeAll(keepingCapacity: true)
        revealController = nil
        lastScheduledTailStart = 0
    }

    // MARK: - Frame loop

    private func startDisplayLinkIfNeeded() {
        guard displayLink == nil, !words.isEmpty else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        // Allow the system to pick within 30–120Hz, preferring 60. The fade is
        // smooth at 30 and we don't need to force 120Hz battery cost.
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func tick() {
        guard let storage else {
            stopDisplayLink()
            words.removeAll(keepingCapacity: true)
            return
        }
        let now = CACurrentMediaTime()
        let storageLen = storage.length

        var completed: [Int] = []
        storage.beginEditing()
        for (i, w) in words.enumerated() {
            // Stale range guard — a racing edit could have invalidated it.
            guard w.range.location + w.range.length <= storageLen else {
                completed.append(i)
                continue
            }
            let elapsed = now - w.startTime
            if elapsed <= 0 {
                continue // not started yet (still inside its stagger delay)
            }
            let t = min(1, elapsed / w.duration)
            let eased = Self.easeOutCubic(t)
            let color = w.originalColor.withAlphaComponent(CGFloat(eased))
            storage.addAttribute(.foregroundColor, value: color, range: w.range)
            if t >= 1 {
                // Restore the exact original (avoids float-rounding leaving a
                // hair under full opacity) and retire the word.
                storage.addAttribute(.foregroundColor, value: w.originalColor, range: w.range)
                completed.append(i)
            }
        }
        storage.endEditing()

        if !completed.isEmpty {
            // Remove from the back so earlier indices stay valid.
            for i in completed.reversed() {
                words.remove(at: i)
            }
        }

        requestRedraw()

        if words.isEmpty {
            stopDisplayLink()
        }
    }

    // MARK: - Helpers

    /// ease-out cubic: `1 - (1 - t)³`. Fast start, gentle settle.
    private static func easeOutCubic(_ t: CFTimeInterval) -> CFTimeInterval {
        let inv = 1 - t
        return 1 - inv * inv * inv
    }

    /// Split `range` of `string` into contiguous reveal units that together
    /// cover EVERY character — words PLUS the punctuation / whitespace /
    /// symbol / emoji gaps between and around them. A bare `.byWords`
    /// enumeration skips those gaps, so they'd pop in at full opacity instead
    /// of fading; this mirrors Microsoft SwiftStreamingMarkdown's
    /// `splitIntoWords`, which appends leading / inter-word / trailing gaps as
    /// their own ranges. Returns empty if the unit count would exceed `cap`
    /// (caller then skips the animation for that oversized batch). Falls back
    /// to the whole range as a single unit when no word boundary is found
    /// (e.g. a pure-symbol / emoji-only tail).
    private static func revealUnits(in string: NSString, within range: NSRange, cap: Int) -> [NSRange] {
        var units: [NSRange] = []
        var overflow = false
        let appendGap = { (start: Int, end: Int) in
            if end > start { units.append(NSRange(location: start, length: end - start)) }
        }
        string.enumerateSubstrings(in: range, options: [.byWords, .localized, .substringNotRequired]) { _, wordRange, _, stop in
            // Gap before this word: trailing edge of the previous unit (or the
            // range start) up to the word's start.
            let gapStart = units.last.map { NSMaxRange($0) } ?? range.location
            appendGap(gapStart, wordRange.location)
            units.append(wordRange)
            if units.count > cap { overflow = true; stop.pointee = true }
        }
        if overflow { return [] }
        // Trailing separators after the last word (or the whole range if there
        // were no words at all — pure punctuation / emoji).
        let tailStart = units.last.map { NSMaxRange($0) } ?? range.location
        appendGap(tailStart, NSMaxRange(range))
        if units.count > cap { return [] }
        return units
    }

    /// The foreground color a glyph currently carries, defaulting to label.
    /// We read it (rather than assuming `.label`) so colored inline spans —
    /// links, syntax-highlighted code, custom-styled runs — fade back to their
    /// real color rather than to black.
    private func currentForegroundColor(at location: Int, in storage: NSTextStorage) -> UIColor {
        guard location >= 0, location < storage.length else { return .label }
        if let c = storage.attribute(.foregroundColor, at: location, effectiveRange: nil) as? UIColor {
            return c
        }
        return .label
    }
}
