//
//  ToolFoldPlanner.swift
//  MinisApp
//
//  [T-fold-consecutive-tools] Decides which runs of consecutive tool calls in
//  one assistant message the message list folds into a single "Ran N tools"
//  row. Pure: it sees only a compact description of each block, so the rule
//  is unit-tested without the list (MinisTests/Standalone/ToolFoldPlannerTests).
//
//  [T-fold-all-process] A run is the PROCESS of a request, not just its calls:
//  thinking on its own folds the same way, as one "Thinking process" row.
//

import Foundation

/// Folding rule for one request's process (Settings → Appearance → Tool Calls).
///
/// [T-fold-all-process] A run is one continuous stretch of PROCESS: tool calls
/// and the thinking around them. It starts at
/// - the first finished tool block, or
/// - [T-fold-all-process] the first thinking block when no call has come yet —
///   thinking alone is process too, and a reply that follows it folds it into
///   one "Thinking process" row instead of leaving every pill expanded.
///
/// and continues through
/// - more finished tool blocks (counted),
/// - thinking blocks (members; a run of thinking only has `toolCount == 0`),
/// - empty text blocks (a text block that has not received content yet),
/// - one-line remarks between tool calls (`note`, see `markingNotes`): folded
///   along, not counted. [T-fold-tool-notes] [T-fold-lead-gap] A remark before
///   the FIRST call always keeps its own row, but it is not a barrier: when the
///   run opened on thinking, that thinking still folds with the calls below the
///   remark, and the remark becomes a GAP inside the group — visible, still in
///   order, its neighbours folded around it. This is the boundary the device
///   screenshot showed: "Deep Thinking 3K" on its own above "Ran 14 tools".
///   A remark with nothing folded before it (`o TTt`) behaves exactly as before.
///   A MULTI-line text is never a note, so a real paragraph between the
///   thinking and the calls still cuts the run in two.
///
/// It ends at a non-empty text block, [T-fold-card-boundary] an interactive
/// card for the user (a question, a generated UI), an info block, a delegate
/// block, or a tool that has not finished (streaming / running / awaiting
/// confirmation). [T-fold-open-card] A generated UI that is still streaming or
/// running is the card BEFORE it lands: it closes the run above it the same
/// way, and never discards it.
///
/// [T-fold-card-boundary] A CARD closes the run before it instead of dropping
/// it: the card is a boundary the model drew on purpose — it asked, or handed
/// over a form, and the request is over — while the calls and thinking before
/// it are a finished process that has to read as one row. The card itself is
/// never a member and is never hidden (it may still be waiting for an answer),
/// and the thinking between two cards is a run of its own, so the shape is
/// "process · card · thinking · card · thinking · reply". Info rows and
/// sub-agent delegations stay plain barriers: they are process, not a handover,
/// and keep cutting a run without folding it.
///
/// [T-fold-open-card] A `show_ui` that has NOT rendered yet (streaming,
/// running, or never sent) sits between the two: it is not a card on screen
/// yet — it draws as a capsule, and nothing has been handed over — but it is
/// already the card the model chose to write, so the run before it is over and
/// must be CLOSED rather than discarded. A barrier threw that run away, and
/// with "fold while replying" on that is a row the user was looking at: it came
/// apart the moment the program started streaming and folded again once it
/// validated (with "fold after the reply" off it never came back). So an open
/// card closes the run exactly like the settled card does — same range, same
/// counts, same flags — using the switch that owns the run's state: "fold while
/// replying" for a running task, "fold after the reply" for a finished message.
/// The card itself is never a member: it keeps its own row in every state.
///
/// [T-fold-blank-thinking] A thinking block with nothing visible in it is
/// transparent, exactly like an empty text block: it never opens, joins or
/// closes a run, and the list gives it no row of its own once it cannot grow
/// any more (`isBlankThinking` is the one test every surface uses).
///
/// A run folds when it has at least `minimumToolCount` tools — or, with no tool
/// at all, at least `minimumThinkingCount` thinking blocks — and one of:
/// - a NON-EMPTY text block closes it — the reply it produced;
/// - [T-fold-stopped-tools] the task that wrote the blocks is over (`ended`)
///   and every tool of the run finished: a user stop, a failed turn or an
///   end with no reply at all would otherwise leave the capsules expanded for
///   good. Mid-task that shape is exactly the pause before the next calls
///   run, so `ended == false` folds nothing there.
///
/// A fold covers the run from its first block — the lead thinking, when there
/// is one — through its last block: the last tool or note, or the thinking
/// that trails it into the reply (or into the end of a stopped turn). Text is
/// NEVER a member: the reply (and every further segment of it) stays outside,
/// however many blocks it was loaded as.
///
/// [T-fold-lead-thinking] Thinking right before the run's first tool (only
/// empty text may sit between them) folds with the run too — it is the
/// reasoning that led to those calls, and left outside it hung alone above
/// the folded row. [T-fold-trailing-thinking] Thinking after the last member
/// folds as well, once a reply closes the run or the task ends; while that
/// thinking is still being written it stays outside, so the pill never
/// vanishes before the reply it leads into.
///
/// WHEN a message is planned (during its task: at qualifying request ends,
/// over the part before them; after it: all of it) is a separate rule, see
/// `foldHorizon`. [T-fold-at-request-end] Note that the end of the planned
/// PREFIX is not the end of the task: `ended` is, and only `ended` lets a
/// run fold without a reply.
///
/// A note is also a soft end: when the run is then cut by an unfinished tool,
/// a barrier or the end of the message, the part up to its latest note still
/// folds. Without it a live run would open again the moment the model
/// followed a remark with another call (the remark turns into a note right
/// then), and close again once that call finished.
///
/// [FEAT-261105-06] The reply rule and the soft end hold only while the turn
/// runs (`turnEnded == false`). Once the turn is over, every run of at least
/// `minimumToolCount` finished tools folds whole, whatever ends it: reply
/// text, a barrier (sub agent call, user_ask, info row), an unfinished or
/// cancelled call, or the end of the message. A long turn interleaved with
/// sub agent calls used to leave every run before a sub agent card unfolded.
enum ToolFoldPlanner {
    /// The minimum number of tool blocks in a run before it folds.
    /// [T-fold-all-process] 1: a single call between two replies is process
    /// too, and the user asked for one row per process whatever its size.
    /// (Was 2 with [T-fold-tools-min2].)
    static let minimumToolCount = 1

    /// [T-fold-all-process] The minimum number of thinking blocks in a run
    /// with NO tool call at all. 1 — one thought is a process. A run that
    /// reaches neither minimum (only empty text) is not a run and never folds.
    static let minimumThinkingCount = 1

    enum ToolOutcome: Equatable {
        case unfinished
        case succeeded
        case failed
        case cancelled
    }

    /// What the planner needs to know about one block.
    enum Input: Equatable {
        /// A foldable tool call (shell, file, browser, image, memory).
        case tool(ToolOutcome)
        case thinking
        /// A text block; `isEmpty` is true while it has no visible content.
        case text(isEmpty: Bool)
        /// [T-fold-tool-notes] A one-line text with a tool call after it — a
        /// remark between calls, not the reply. See `markingNotes`.
        /// [T-fold-lead-gap] Before the first call it stays visible and becomes
        /// a gap in the group it sits in, never a member.
        case note
        /// [T-fold-card-boundary] A card for the user (a question, a generated
        /// UI). Always visible, never a member, and it CLOSES the run before
        /// it like a reply does — the process up to the card is over.
        case card
        /// Always visible and ends a run WITHOUT folding it: info rows and sub
        /// agent delegations.
        case barrier
        case orphan
        /// [T-fold-open-card] A card for the user that has NOT landed yet: a
        /// `show_ui` that is still streaming / running (or never got a status).
        /// It is never a member and it closes the run before it, exactly like
        /// the `.card` it is about to become — but it must not throw that run
        /// away the way `.barrier` does (see `plan`).
        case openCard
    }

    /// What a folded run is made of. Derived from `toolCount` so the two can
    /// never disagree: a run without a single call IS the thinking.
    enum Kind: Equatable {
        case tools
        /// [T-fold-all-process] A run of thinking only: drawn as one
        /// "Thinking process" row, never as "Ran 0 tools".
        case thinking
    }

    struct Group: Equatable {
        /// Indices of the folded blocks, first block of the run through its
        /// last member. Never empty — a run always opens on a real block.
        let range: ClosedRange<Int>
        let toolCount: Int
        let failedCount: Int
        let cancelledCount: Int
        /// [T-fold-all-process] How many thinking blocks the run covers.
        let thinkingCount: Int
        /// [T-fold-lead-gap] Blocks inside `range` that KEEP their own row: the
        /// one-line remarks written between the opening thinking and the first
        /// call. They are not members (nothing is hidden there) but they sit
        /// inside the range, so every surface that draws a range has to skip
        /// them instead of treating the range as one solid block of members.
        let visibleGaps: [Int]
        /// [T-fold-live-process] Number of `.tool(.unfinished)` calls currently
        /// inside the group while the task is executing.
        let runningCount: Int
        /// [T-fold-live-process] True when this run is at the active tail of an
        /// unfinished turn (`ended == false`) and has not yet been closed by a
        /// reply or card boundary.
        let isLive: Bool

        /// A run with no tool call is a thinking run ([T-fold-all-process]).
        var kind: Kind { toolCount > 0 ? .tools : .thinking }

        /// Settled tools in this group (succeeded, failed, or cancelled).
        var completedCount: Int { max(0, toolCount - runningCount) }

        init(range: ClosedRange<Int>, toolCount: Int, failedCount: Int, cancelledCount: Int,
             thinkingCount: Int = 0, visibleGaps: [Int] = [],
             runningCount: Int = 0, isLive: Bool = false) {
            self.range = range
            self.toolCount = toolCount
            self.failedCount = failedCount
            self.cancelledCount = cancelledCount
            self.thinkingCount = thinkingCount
            self.visibleGaps = visibleGaps
            self.runningCount = runningCount
            self.isLive = isLive
        }
    }

    /// - Parameters:
    ///   - blocks: the message's blocks, in order (see `Input`).
    ///   - enabled: the user setting.
    ///   - ended: [T-fold-stopped-tools] [T-fold-live-process] whether the
    ///     task that wrote these blocks is OVER — a finished turn, a
    ///     stopped/cancelled or failed one, or history read back from disk.
    ///     Active tail runs also fold while `ended == false` (marked `isLive:
    ///     true`) when [T-fold-two-switches] `liveFolding` is on.
    ///   - liveFolding: [T-fold-two-switches] "fold while replying" — the run
    ///     still OPEN at the end of these blocks folds too (a running call is a
    ///     member, not a barrier), and the row says its counts are live.
    ///   - endFolding: [T-fold-two-switches] "fold after the reply" — a run a
    ///     reply or a card CLOSED folds. Off: such a run opens again as soon as
    ///     its reply lands (only the manual close of a row keeps it folded, see
    ///     `MessageListV3Coordinator.toolGroupManuallyFolded`).
    ///
    /// The two switches are independent and the four combinations are the
    /// product: neither folds nothing, only `endFolding` is the pre-live
    /// behavior ("expanded while generating, folded once the reply ended"),
    /// both is live folding, only `liveFolding` folds the growing run and
    /// expands it again when the reply closes it. Defaults (true/true) are the
    /// live behavior every existing caller and test was written against.
    static func plan(_ blocks: [Input], enabled: Bool, ended: Bool = false,
                     liveFolding: Bool = true, endFolding: Bool = true,
                     liveVisibleCount: Int = 0) -> [Group] {
        // [T-fold-two-switches] One gate for every surface: with both switches
        // off nothing folds, whatever `enabled` says.
        guard enabled, liveFolding || endFolding else { return [] }
        var groups: [Group] = []
        /// First block of the open run, while one is open.
        var start: Int?
        var lastMember = 0
        var tools = 0, thinks = 0, failed = 0, cancelled = 0, running = 0
        /// The run as it stood at its latest note (the soft end).
        var softEnd: Group?
        /// [T-fold-lead-gap] One-line remarks between the run's opening
        /// thinking and its first call: they stay visible (range gaps).
        var leadGaps: [Int] = []
        /// [T-fold-trailing-thinking] Last thinking block of the stretch that
        /// follows the run's latest member, while no tool, note or barrier has
        /// come after it: it folds when the reply closes the run.
        var trailingThinking: Int?

        func reset() {
            start = nil
            tools = 0; thinks = 0; failed = 0; cancelled = 0; running = 0
            softEnd = nil
            leadGaps = []
            trailingThinking = nil
        }
        /// Whether a run with `t` calls and `k` thinking blocks is worth a row:
        /// one call, or — with no call at all — one thought. Anything less is
        /// only empty text, which is never a run.
        func qualifies(_ t: Int, _ k: Int) -> Bool {
            t >= minimumToolCount || k >= minimumThinkingCount
        }
        /// The run's last folded block: its last member, or the thinking that
        /// trails it when that thinking leads into the reply.
        func lastBlock() -> Int { max(lastMember, trailingThinking ?? lastMember) }
        /// Whether the run is worth folding when it closes here. [T-fold-lead-gap]
        /// A run that opened on thinking and only ever met remarks before a
        /// barrier or the end never got its calls: the remark cuts it exactly
        /// as it always did, and the thinking keeps the row it always had.
        func foldsAtClose() -> Bool {
            qualifies(tools, thinks) && !(tools == 0 && !leadGaps.isEmpty)
        }
        /// [T-fold-lead-gap] The gaps that fall inside `lo...hi` — and only for
        /// a run that really has a call: a remark whose calls never arrived
        /// leaves the thinking on its own, and a run of thinking only has no
        /// gap to draw.
        func gaps(_ lo: Int, _ hi: Int) -> [Int] {
            guard tools > 0 else { return [] }
            return leadGaps.filter { $0 >= lo && $0 <= hi }
        }
        /// The run was cut without a reply: fold what came before its latest
        /// note, if that much qualifies on its own.
        func closeAtSoftEnd() {
            if let g = softEnd, qualifies(g.toolCount, g.thinkingCount) { groups.append(g) }
        }
        /// [T-fold-open-card] The run that a card just closed, as one row —
        /// the same shape the settled `.card` case emits, so the row does not
        /// change its range, counts or flags when the card lands.
        func closeAtCard(from s: Int) {
            groups.append(Group(range: s...lastBlock(), toolCount: tools,
                                failedCount: failed, cancelledCount: cancelled,
                                thinkingCount: thinks,
                                visibleGaps: gaps(s, lastBlock()),
                                runningCount: running,
                                isLive: false))
        }
        /// The run was cut without a reply. [FEAT-261105-06] After the turn
        /// the whole run folds; while it runs, only up to the soft end.
        func closeCut() {
            guard ended, endFolding, let s = start, foldsAtClose() else {
                if endFolding { closeAtSoftEnd() }
                return
            }
            closeAtCard(from: s)
        }

        for (i, block) in blocks.enumerated() {
            switch block {
            case .openCard:
                // [T-fold-open-card] A show_ui that has not rendered yet is a
                // card the moment it lands: it is never a member, and the run
                // before it is OVER (the model is handing over a UI, not
                // calling another tool), so it closes here like it does at a
                // settled `.card`. What it must NOT do is what `.barrier` did:
                // throw that run away. With "fold while replying" on the row
                // was on screen one snapshot earlier, and `closeAtSoftEnd()`
                // found no note to keep — so the row came apart, the capsules
                // came back, and it folded again once the card validated (or,
                // with "fold after the reply" off, never: the calls stayed
                // expanded for the rest of the message).
                // The switch that owns the state the run is in folds it, i.e.
                // the one that folded it as a tail a moment ago: `liveFolding`
                // for a running task, `endFolding` for a finished message.
                // With "fold while replying" off nothing folds early, exactly
                // as the old barrier did — that switch is "nothing folds
                // before the reply".
                let foldsHere = ended ? endFolding : liveFolding
                if foldsHere, let s = start, foldsAtClose() { closeAtCard(from: s) }
                reset()
            case .barrier:
                closeCut()
                reset()
            // [FIX-261030-11 F4] On reload a cancelled call might never have run.
            case .orphan:
                closeCut()
                reset()
            case .tool(.unfinished) where !liveFolding:
                closeCut()
                reset()
            case .tool(let outcome):
                // [T-fold-all-process] [T-fold-live-process] Any tool call
                // (including streaming/running `.unfinished`) joins the run its
                // lead thinking opened, or opens one.
                if start == nil { start = i }
                lastMember = i
                trailingThinking = nil
                tools += 1
                if outcome == .unfinished { running += 1 }
                if outcome == .failed { failed += 1 }
                if outcome == .cancelled { cancelled += 1 }
            case .note:
                // [T-fold-lead-gap] A remark between the run's thinking and its
                // first call is the model introducing the work it is about to
                // do. It keeps its own row (it is text, never a member), but it
                // no longer cuts the thinking above it out of the process: with
                // the old `reset()` the device showed a "Deep Thinking" pill of
                // its own above the folded "Ran 14 tools" row. The remark is
                // recorded as a GAP inside the run instead.
                if let s = start, tools == 0, thinks > 0, s <= i {
                    leadGaps.append(i)
                    continue
                }
                // Only after a call: a remark with no run open (or none yet)
                // is not part of the process and stays visible.
                guard let s = start, tools > 0 else { reset(); continue }
                lastMember = i
                trailingThinking = nil
                softEnd = Group(range: s...i, toolCount: tools,
                                failedCount: failed, cancelledCount: cancelled,
                                thinkingCount: thinks,
                                visibleGaps: gaps(s, i),
                                runningCount: running,
                                isLive: false)
            case .thinking:
                // [T-fold-all-process] Thinking IS the process: it opens the
                // run when no call has come yet (the old `leadThinking` case)
                // and joins it afterwards — including as the trailing member
                // that folds once the reply arrives.
                if start == nil { start = i }
                thinks += 1
                trailingThinking = i
            case .text(isEmpty: true):
                continue
            case .card, .text(isEmpty: false):
                // The reply — never a member, however many segments it has.
                // [T-fold-card-boundary] A card closes the run the same way:
                // what came before it is a finished process (its trailing
                // thinking included), and the card stays outside it, on show.
                // [T-fold-two-switches] A run a reply CLOSED folds only with
                // "fold after the reply" on: that switch is exactly "the calls
                // before a finished reply become one line".
                if endFolding, let s = start, foldsAtClose() {
                    groups.append(Group(range: s...lastBlock(), toolCount: tools,
                                        failedCount: failed, cancelledCount: cancelled,
                                        thinkingCount: thinks,
                                        visibleGaps: gaps(s, lastBlock()),
                                        runningCount: running,
                                        isLive: false))
                }
                reset()
            }
        }
        // [T-fold-stopped-tools] [T-fold-live-process] A run open at the end
        // of the message folds both while the task is still executing
        // (`isLive: true`, showing running/completed counts) and once the task
        // ends or is loaded from history (`isLive: false`).
        // [T-fold-two-switches] Which of the two it is depends on the switch
        // that owns the state the run is in: a still-growing run is "fold while
        // replying", a finished message is "fold after the reply". With the
        // owning switch off the run stays expanded — the manual close of its
        // row is the only thing that can still fold it (see the coordinator).
        let tailFolds = ended ? endFolding : liveFolding
        if !ended, liveFolding, liveVisibleCount > 0, let s = start {
            // [T-fold-two-switches] Keep the newest `liveVisibleCount` tool
            // calls expanded at the active tail while folding everything before
            // them with the exact same planner rules (including lead gaps and
            // thinking-only prefixes). Once the reply ends or closes the run,
            // normal `endFolding` applies to the whole run.
            let tailTools = (s..<blocks.count).filter {
                if case .tool = blocks[$0] { return true }
                return false
            }
            if let cutoff = tailTools.count > liveVisibleCount
                ? tailTools[tailTools.count - liveVisibleCount]
                : tailTools.first {
                if cutoff > s {
                    let prefixGroups = Self.plan(Array(blocks[s..<cutoff]),
                                                 enabled: true,
                                                 ended: false,
                                                 liveFolding: true,
                                                 endFolding: true,
                                                 liveVisibleCount: 0)
                    for g in prefixGroups {
                        groups.append(Group(
                            range: (s + g.range.lowerBound)...(s + g.range.upperBound),
                            toolCount: g.toolCount,
                            failedCount: g.failedCount,
                            cancelledCount: g.cancelledCount,
                            thinkingCount: g.thinkingCount,
                            visibleGaps: g.visibleGaps.map { s + $0 },
                            runningCount: g.runningCount,
                            isLive: g.runningCount > 0
                        ))
                    }
                }
                return groups
            }
        }
        if let s = start, tailFolds, foldsAtClose() {
            groups.append(Group(range: s...lastBlock(), toolCount: tools,
                                failedCount: failed, cancelledCount: cancelled,
                                thinkingCount: thinks,
                                visibleGaps: gaps(s, lastBlock()),
                                runningCount: running,
                                isLive: !ended))
        } else if endFolding && (tailFolds || !ended) {
            closeAtSoftEnd()
        }
        return groups
    }

    /// [T-fold-tool-notes] Marks the one-line remarks a model writes between
    /// tool calls ("Now let me check the logs.") as `.note`, so a run of calls
    /// folds with them instead of being cut into single-call pieces.
    ///
    /// A non-empty text is a note when `isSingleLine(index)` holds AND a tool
    /// call comes after it in the message. Everything after the message's
    /// last tool call is the reply — including every segment of a long reply,
    /// which a reload splits into several text blocks — and is never a note.
    /// Mid-turn, a remark is the reply until the model follows it with another
    /// call.
    static func markingNotes(_ inputs: [Input], isSingleLine: (Int) -> Bool) -> [Input] {
        guard let lastTool = inputs.lastIndex(where: { if case .tool = $0 { return true }; return false })
        else { return inputs }
        var out = inputs
        for i in 0..<lastTool where out[i] == .text(isEmpty: false) && isSingleLine(i) {
            out[i] = .note
        }
        return out
    }

    /// One line by line BREAKS, not by how it wraps on screen: no newline
    /// between its first and last visible character. Scans in place (no
    /// trimmed copy) and stops at the first inner newline.
    static func isSingleLine(_ text: String) -> Bool {
        guard let first = text.firstIndex(where: { !$0.isWhitespace }),
              let last = text.lastIndex(where: { !$0.isWhitespace }) else { return true }
        return !text[first...last].contains(where: \.isNewline)
    }

    // MARK: Nothing to show [T-fold-blank-thinking]
    //
    // A thinking block whose text is a lone space, a newline or a zero-width
    // marker holds nothing a reader can see, yet it is a block with its own
    // row: measured, drawn as the "Deep Thinking" header with a count of 1 and
    // an empty body when opened. The planner already treats it as empty text,
    // so it never folds and can never be hidden with a run — it stayed on
    // screen as a residual pill next to the fold row it was left out of.
    // ONE test decides "nothing to show", shared by the planner, the list's
    // rows and the share export.

    /// Characters that occupy no space of their own: the zero-width markers a
    /// model sometimes emits instead of nothing at all. Deliberately NARROW —
    /// whitespace is covered by `isWhitespace`, and marks that change how their
    /// NEIGHBOURS render (U+200E LRM, U+200F RLM, U+00AD soft hyphen, the
    /// variation selectors) are NOT here: a block holding only one of those
    /// must keep its row rather than have text hidden on a guess.
    static let invisibleScalars: Set<Unicode.Scalar> = [
        "\u{200B}",  // zero width space
        "\u{200C}",  // zero width non-joiner
        "\u{200D}",  // zero width joiner
        "\u{2060}",  // word joiner
        "\u{FEFF}",  // zero width no-break space (BOM)
    ]

    /// Whether `text` has no visible character at all. Stops at the first
    /// visible one, so a long thought costs one comparison.
    static func isBlank(_ text: String) -> Bool {
        for ch in text {
            if ch.isWhitespace { continue }
            if ch.unicodeScalars.allSatisfy(invisibleScalars.contains) { continue }
            return false
        }
        return true
    }

    // MARK: When a run folds [T-fold-at-request-end]
    //
    // Folding never happens while a reply streams or a tool runs. A message
    // whose task is still running folds only at the end of a request (one LLM
    // call) whose reply was long enough, and then only the part of the message
    // up to that request's last block — see `foldHorizon`. Once the task ends,
    // the whole message is planned with `plan(..., ended: true)`, whatever the
    // reply lengths and even with no reply at all ([T-fold-stopped-tools]).
    // History is always "ended". The horizon is where planning STOPS, not
    // where the task does.

    /// The fewest lines a request's reply needs for the end of that request to
    /// fold the tool runs before it. A shorter reply (a one-line remark between
    /// calls) leaves them open until the task ends.
    static let separatorMinimumLines = 2

    /// Lines by line BREAKS, not by on-screen wrapping, so the answer never
    /// depends on the width: lines with at least one visible character.
    static func nonEmptyLineCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isNewline)
            .filter { $0.contains(where: { !$0.isWhitespace }) }
            .count
    }

    /// Whether a request whose reply text (all its text blocks, joined) is
    /// `requestText` folds the runs before it when it ends. The whole
    /// request's text counts, not just its last text block: one rule for every
    /// shape a request can take (text only, text then calls, text between
    /// parallel calls). Stops scanning at the threshold.
    static func isFoldSeparator(requestText: String) -> Bool {
        var lines = 0
        for line in requestText.split(whereSeparator: \.isNewline)
        where line.contains(where: { !$0.isWhitespace }) {
            lines += 1
            if lines >= separatorMinimumLines { return true }
        }
        return false
    }

    /// For a message whose task is still running: how many of its leading
    /// blocks may be planned. That is through the last block of the latest
    /// request that ended with a long-enough reply (`separators` holds those
    /// requests' last block ids); 0 before the first one. Ids no longer in the
    /// message (a retried round rolled back) are ignored.
    ///
    /// [T-fold-card-boundary] `isCard` extends that prefix over the cards that
    /// follow it. A card is final the moment it is on screen — the model asked
    /// the user something (or handed over a generated UI) and that request is
    /// over, so nothing more can arrive in it — and planning THROUGH it is what
    /// lets the run before the card fold while the answer is still pending.
    /// This is not a blanket "plan to the end": the scan stops at the first
    /// block that is not a settled card, so a request still streaming behind
    /// the card keeps everything after it out of the plan, and a message
    /// ending on a running tool still folds nothing.
    static func foldHorizon<ID: Hashable>(blockIds: [ID], separators: Set<ID>,
                                          isCard: (ID) -> Bool = { _ in false }) -> Int {
        var horizon: Int
        if let last = blockIds.lastIndex(where: { separators.contains($0) }) {
            horizon = last + 1
        } else {
            horizon = 0
        }
        while horizon < blockIds.count, isCard(blockIds[horizon]) { horizon += 1 }
        return horizon
    }

    /// [FIX-261030-11] The same, never below `resumedFloor`: the number of
    /// blocks the message already had in the store when this loop resumed it
    /// (0 for a loop that did not resume one). That content is finished and
    /// was planned whole before; the separator for it is kept by block id, and
    /// a resume after a crash rebuilds the message from the store with new
    /// block ids, so it no longer matched - the horizon fell to 0 and the
    /// whole message unfolded. The count does not depend on the ids. Capped at
    /// the blocks the message has.
    static func foldHorizon<ID: Hashable>(blockIds: [ID], separators: Set<ID>, resumedFloor: Int) -> Int {
        max(foldHorizon(blockIds: blockIds, separators: separators), min(max(0, resumedFloor), blockIds.count))
    }

    /// [T-fold-browse-hold] Whether a run that is due to fold is held back
    /// for now because folding it would move what the user is reading: only
    /// while they are scrolled up (`browsing`), never for a run already folded
    /// once (it stays folded), and never for a live running message (which
    /// folds immediately from its first block). `shownAsRows` is only called
    /// for non-running messages when the cheaper conditions leave it open.
    /// [T-fold-two-switches] With "fold while replying" off nothing folds in
    /// the running message, so the old rule is back: the running message is
    /// held back while the user browses exactly like any other row.
    static func holdsBack(browsing: Bool, alreadyFolded: Bool, inRunningMessage: Bool,
                          liveFolding: Bool = true,
                          shownAsRows: () -> Bool) -> Bool {
        guard browsing, !alreadyFolded else { return false }
        guard liveFolding else { return inRunningMessage || shownAsRows() }
        guard !inRunningMessage else { return false }
        return shownAsRows()
    }
}
// END ToolFoldPlanner

extension ToolFoldPlanner {
    /// [T-fold-tool-notes] The planner's view of one message's blocks, with
    /// the one-line remarks between tool calls marked as notes.
    static func inputs(for blocks: [AssistantBlock]) -> [Input] {
        markingNotes(blocks.map(input(for:))) { isSingleLine(blocks[$0].content) }
    }

    /// The planner's view of a live block.
    static func input(for block: AssistantBlock) -> Input {
        if block.restoredWithoutToolResult { return .orphan }
        switch block.kind {
        case .text:
            // Stops at the first visible character: this runs for every text
            // block on every snapshot, so it must not copy or scan the reply.
            return .text(isEmpty: !block.content.contains(where: { !$0.isWhitespace }))
        case .thinking:
            // [T-fold-all-process] Thinking with no text yet (a fresh stream,
            // or a block that never got one) is transparent, exactly like an
            // empty text block: there is nothing to fold and nothing to hide,
            // and a run must not open on a pill that is still empty. The
            // buffer counts as content: it is text that is about to show.
            // [T-fold-blank-thinking] "Empty" is the shared `isBlankThinking`
            // rule (whitespace AND lone zero-width markers) — the same one the
            // list uses to give such a block no row of its own.
            return isBlankThinking(block) ? .text(isEmpty: true) : .thinking
        case .info, .delegateTool:  // [T-user-ask] never folded
            return .barrier
        case .userAskTool:
            return isCard(block) ? .card : .barrier
        case .genuiTool:
            // A rendered UI is a handover. Failed/cancelled calls are settled
            // process, not unfinished barriers that discard the preceding run.
            // [T-fold-open-card] Streaming / running / never-sent is the card
            // BEFORE it lands: it closes the run above it like the card does
            // instead of discarding it (`.barrier` made a row already on
            // screen come apart for as long as the program streamed).
            switch block.toolStatus {
            case .success: return .card
            case .failed: return .tool(.failed)
            case .cancelled: return .tool(.cancelled)
            case .streaming, .running, .none: return .openCard
            }
        case .shellTool, .fileReadTool, .fileWriteTool, .fileEditTool,
             .browserTool, .readImageTool, .memoryTool:
            switch block.toolStatus {
            case .success: return .tool(.succeeded)
            case .failed: return .tool(.failed)
            case .cancelled: return .tool(.cancelled)
            case .streaming, .running, .none: return .tool(.unfinished)
            }
        }
    }

    /// [T-fold-blank-thinking] A thinking block with nothing to show: neither
    /// its text nor the buffer that is about to become text holds a visible
    /// character (see `isBlank`). ONE test for every surface — the planner's
    /// input, the list's rows and the share export — so a block can never be a
    /// leftover pill in the chat while the exported image drops it.
    static func isBlankThinking(_ block: AssistantBlock) -> Bool {
        isBlank(block.content) && isBlank(block.thinkingContentBuffer)
    }

    /// [T-fold-card-boundary] A block drawn as a card the user acts on: a
    /// `user_ask` question (waiting, answered, failed or never sent — the card
    /// is on screen in every one of those states) or a `show_ui` that rendered.
    /// Info rows and sub-agent delegations are NOT cards: they are process.
    static func isCard(_ block: AssistantBlock) -> Bool {
        switch block.kind {
        case .userAskTool:
            return true
        case .genuiTool:
            // While the program streams, or when it failed to validate, the
            // block draws as an ordinary capsule: a call, not a handover.
            if case .success = block.toolStatus { return true }
            return false
        default:
            return false
        }
    }

    /// [T-share-fold-tools] One folded run as every surface draws it: the
    /// message list's "Ran N tools · 9s" row and the share picker / export,
    /// or — [T-fold-all-process] for a run with no call at all — one
    /// "Thinking process" row.
    struct FoldedRun: Equatable {
        /// Expanded-state key: the first TOOL's name and normalized input
        /// (`callIdentity`), numbered by how often that identity already led
        /// a run earlier in the conversation ("#2", "#3"…). It survives a
        /// session reload (block ids are regenerated on every load) and - the
        /// reason it is not the provider's `toolUseId` any more
        /// [FIX-261030-11 F4] - a re-run that sends the same call under a new
        /// id: the group the user opened stays open instead of closing, and a
        /// second group for the same call is told apart by its number.
        /// [T-fold-lead-thinking] The first TOOL, not the first block: the run
        /// may open on a thinking block. Its block id when there is no tool.
        let key: String
        /// The first folded block (a thinking block when lead thinking folds).
        let firstBlockId: UUID
        /// [T-fold-lead-gap] The block the fold row is DRAWN at: the first
        /// member that is actually hidden. With a visible gap in front of it
        /// (thinking · remark · calls) the row belongs where the calls are,
        /// below the remark, not above it.
        let anchorBlockId: UUID
        /// [T-fold-lead-gap] Blocks inside `group.range` that keep their own
        /// row (see `Group.visibleGaps`), in order.
        let visibleIds: [UUID]
        /// Every folded block, in order (gaps included).
        let memberIds: [UUID]
        let group: Group
        /// [T-fold-tool-duration] Summed execution time of the folded tool
        /// calls; nil when none of them recorded one.
        let duration: TimeInterval?

        /// [T-fold-live-process] All expanded-state keys that identify this run
        /// across its live lifecycle (`key` plus `firstBlockId.uuidString` when
        /// a leading-thinking run later receives its first tool call).
        var matchKeys: [String] {
            let fallback = firstBlockId.uuidString
            return key == fallback ? [key] : [key, fallback]
        }
    }

    /// [T-share-fold-tools] The runs `blocks` fold into (`plan` over
    /// `inputs(for:)`), with what drawing them needs. Shared by the message
    /// list and the share export so a shared image folds exactly like the chat.
    /// - Parameter ended: [T-fold-stopped-tools] whether the task that wrote
    ///   these blocks is over — the same value `plan` takes: true for a
    ///   finished or stopped turn and for history, false for the message the
    ///   agent loop is still writing into. Explicit on purpose: a prefix cut
    ///   at the fold horizon is not the end of the task.
    static func foldedRuns(in blocks: [AssistantBlock], ended: Bool,
                           liveFolding: Bool = true, endFolding: Bool = true,
                           liveVisibleCount: Int = 0) -> [FoldedRun] {
        var occurrences: [String: Int] = [:]
        return foldedRuns(in: blocks, ended: ended, occurrences: &occurrences,
                          liveFolding: liveFolding, endFolding: endFolding, liveVisibleCount: liveVisibleCount)
    }

    static func foldedRuns(in blocks: [AssistantBlock], ended: Bool, occurrences: inout [String: Int],
                           liveFolding: Bool = true, endFolding: Bool = true,
                           liveVisibleCount: Int = 0) -> [FoldedRun] {
        plan(inputs(for: blocks), enabled: true, ended: ended,
             liveFolding: liveFolding, endFolding: endFolding,
             liveVisibleCount: liveVisibleCount).map { group in
            let members = blocks[group.range]
            let firstTool = members.first { $0.toolUseId != nil || $0.toolInputArgs != nil }
            let identity = firstTool.map { callIdentity(kind: $0.kind, inputJSON: $0.toolInputArgs) }
            let key: String
            if let identity {
                let n = (occurrences[identity] ?? 0) + 1
                occurrences[identity] = n
                key = foldKey(identity: identity, occurrence: n)
            } else {
                key = members[members.startIndex].id.uuidString
            }
            let durations = members.compactMap(\.toolDuration)
            // [T-fold-lead-gap] The gaps keep their rows; the fold row anchors
            // on the first block that is really hidden behind it.
            // The row goes where the CALLS are: below the remark, so the
            // remark keeps its place in the reading order (thinking above it
            // is what moves into the row).
            let anchor = group.visibleGaps.last.map { min($0 + 1, group.range.upperBound) }
                ?? group.range.lowerBound
            return FoldedRun(key: key,
                             firstBlockId: members[members.startIndex].id,
                             anchorBlockId: blocks[anchor].id,
                             visibleIds: group.visibleGaps.filter { group.range.contains($0) }.map { blocks[$0].id },
                             memberIds: members.map(\.id),
                             group: group,
                             duration: durations.isEmpty ? nil : durations.reduce(0, +))
        }
    }

    /// [FIX-261030-11 F4] "shell:<16 hex>": the tool and a hash of its input
    /// with object keys sorted, so the live call (args serialized in any key
    /// order) and the reloaded one (the stored string) agree.
    static func callIdentity(kind: AssistantBlockKind, inputJSON: String?) -> String {
        "\(toolName(kind)):\(normalizedInputHash(inputJSON))"
    }

    static func toolName(_ kind: AssistantBlockKind) -> String {
        switch kind {
        case .shellTool: return "shell"
        case .fileReadTool: return "file_read"
        case .fileWriteTool: return "file_write"
        case .fileEditTool: return "file_edit"
        case .browserTool: return "browser"
        case .readImageTool: return "read_image"
        case .memoryTool: return "memory"
        case .delegateTool: return "delegate"
        case .userAskTool: return "user_ask"
        case .genuiTool: return "show_ui"
        case .text: return "text"
        case .thinking: return "thinking"
        case .info: return "info"
        }
    }
}

// BEGIN ToolFoldKey
extension ToolFoldPlanner {
    /// The identity, then "#n" from the second run on.
    static func foldKey(identity: String, occurrence: Int) -> String {
        occurrence <= 1 ? identity : "\(identity)#\(occurrence)"
    }

    /// 64-bit FNV-1a of the input, as JSON with sorted keys when it parses
    /// (the raw text otherwise), in 16 hex digits. Stable across launches,
    /// unlike Hasher.
    static func normalizedInputHash(_ inputJSON: String?) -> String {
        let raw = inputJSON ?? ""
        var text = raw
        if let data = raw.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
           let sorted = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .fragmentsAllowed]),
           let s = String(data: sorted, encoding: .utf8) {
            text = s
        }
        var h: UInt64 = 0xcbf29ce484222325
        for b in text.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        let hex = String(h, radix: 16)
        return String(repeating: "0", count: max(0, 16 - hex.count)) + hex
    }
}
// END ToolFoldKey

extension ToolFoldPlanner {

    /// [T-fold-at-request-end] How many of `message`'s leading blocks may be
    /// planned now: all of them, unless it is the message the running loop is
    /// writing into — then only through its latest fold separator.
    @MainActor
    static func foldHorizon(for message: ChatMessage, runningMessageId: UUID?,
                            separators: [UUID: Set<UUID>],
                            resumedFloor: [UUID: Int] = [:], liveFolding: Bool = true) -> Int {
        // [T-fold-two-switches] "Fold while replying" off: the running message
        // is planned again the way `7d8cea3` did — through the last request that
        // ended with a real reply (a fold separator) and the settled cards after
        // it. Nothing still streaming is planned, so nothing can fold before the
        // reply that closes it.
        guard !liveFolding else { return message.blocks.count }
        guard message.id == runningMessageId else { return message.blocks.count }
        // [T-fold-card-boundary] The cards already on screen may be planned
        // through (see the generic rule above).
        let cards = Set(message.blocks.filter(isCard).map(\.id))
        let ids = message.blocks.map(\.id)
        let bound = foldHorizon(blockIds: ids, separators: separators[message.id] ?? [],
                                resumedFloor: resumedFloor[message.id] ?? 0)
        var horizon = bound
        while horizon < ids.count, cards.contains(ids[horizon]) { horizon += 1 }
        return horizon
    }

    /// Default ON for an unset preference. A stored false is authoritative.
    static let settingsKey = "chat.foldConsecutiveTools"
    /// [PAR-261022-04] ON unless the user turned it off, as on Windows and
    /// Android. MinisApp registers this as the UserDefaults default; every
    /// read site falls back to the same value.
    static let defaultValue = true

    /// [T-fold-two-switches] Settings key for "fold tools while replying".
    static let liveSettingsKey = "chat.foldToolsWhileReplying"

    /// Settings key for how many newest tool calls remain visible while replying (`0` = fold all).
    static let liveVisibleCountKey = "chat.liveVisibleToolCount"

    /// Selectable visible tail counts when `foldToolsWhileReplying` is enabled.
    static let liveVisibleCountChoices: [Int] = [0, 1, 2, 3]

    /// "Fold after the reply": a run a reply or a card closed becomes one row.
    static var isEndFoldingEnabled: Bool {
        (UserDefaults.standard.object(forKey: settingsKey) as? Bool) ?? defaultValue
    }

    /// "Fold while replying": the run still growing at the tail folds too.
    static var isLiveFoldingEnabled: Bool {
        (UserDefaults.standard.object(forKey: liveSettingsKey) as? Bool) ?? false
    }

    /// Number of newest tool calls kept visible while replying (`0...3`).
    static var liveVisibleToolCount: Int {
        guard let stored = UserDefaults.standard.object(forKey: liveVisibleCountKey) as? Int else {
            return 0
        }
        return max(0, min(3, stored))
    }

    /// The switches and live visible tail count as one value every surface passes down.
    struct FoldSettings: Equatable {
        var live: Bool
        var end: Bool
        var liveVisibleCount: Int = 0
        /// The live behavior (both on): the shape `4a4f238` shipped.
        static let both = FoldSettings(live: true, end: true)
        /// The pre-live behavior: nothing folds while the model is working.
        static let afterReply = FoldSettings(live: false, end: true)
        /// Folds while the model works, expands once the reply lands.
        static let whileReplying = FoldSettings(live: true, end: false)
        /// Nothing folds in any state.
        static let off = FoldSettings(live: false, end: false)
        static var current: FoldSettings {
            FoldSettings(live: isLiveFoldingEnabled,
                         end: isEndFoldingEnabled,
                         liveVisibleCount: ToolFoldPlanner.liveVisibleToolCount)
        }
        /// Gate: false means no fold in any state.
        var any: Bool { live || end }
    }

    /// Whether ANY folding is on — the cheap gate the list, the loop and the
    /// share picker ask before planning.
    static var isEnabled: Bool {
        isEndFoldingEnabled || isLiveFoldingEnabled
    }
}
