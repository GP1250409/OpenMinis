// Tests for [T-fold-consecutive-tools] — which runs of tool calls the message
// list folds into one "Ran N tools" row — and for [T-fold-all-process], which
// makes that row the whole process of a request: a single call, and a run of
// thinking on its own ("Thinking process"). Compiles the REAL ToolFoldPlanner
// out of Agent/MessageList/ToolFoldPlanner.swift and runs it, then checks the
// list, settings and localization wiring in source.
//
// Standalone: `swift ToolFoldPlannerTests.swift` from this directory.
import Foundation

/// [T-messagelist-v3-split] CollectionViewMessageListV3.swift became the folder
/// Agent/MessageList/CollectionViewMessageListV3/ (code moved verbatim); read all
/// of it as one text, the way the single file used to be read.
func messageListV3Source() -> String {
    let ios = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let dir = ios.appendingPathComponent("Agent/MessageList/CollectionViewMessageListV3")
    let files = (FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
        .filter { $0.pathExtension == "swift" }
    return files.sorted { $0.path < $1.path }
        .compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
}

/// The sources that used to be the single file Agent/Chat/AIChatViewModel.swift -
/// the class body plus the AIChatViewModel+<Concern>.swift files it was split
/// into (the older extension files are NOT included) - read as one text.
func chatViewModelSource() -> String {
    let chat = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Agent/Chat")
    let names = ["AIChatViewModel", "AIChatViewModel+Lifecycle", "AIChatViewModel+ContextUsage",
                 "AIChatViewModel+StreamingUI", "AIChatViewModel+Speech", "AIChatViewModel+AutoPlayAudio",
                 "AIChatViewModel+SystemPrompt", "AIChatViewModel+Send", "AIChatViewModel+Rerun",
                 "AIChatViewModel+EditMessage", "AIChatViewModel+Cancel", "AIChatViewModel+PromptQueue",
                 "AIChatViewModel+DebugDumps", "AIChatViewModel+TurnCompletion", "AIChatViewModel+AgentLoop",
                 "AIChatViewModel+ThinkingLevel", "LLMProviderError"]
    return names.compactMap { try? String(contentsOf: chat.appendingPathComponent($0 + ".swift"), encoding: .utf8) }
        .joined(separator: "\n")
}

/// The home screen sources - Views/ContentView/ plus Views/Settings/SettingsSheet.swift
/// and AppearanceSettingsView.swift, formerly the single file ContentView.swift -
/// read as one text with the files in path order.
func contentViewSource() -> String {
    let ios = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let dir = ios.appendingPathComponent("Views/ContentView")
    var files = (FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
        .filter { $0.pathExtension == "swift" }
    files += ["Views/Settings/SettingsSheet.swift", "Views/Settings/AppearanceSettingsView.swift"]
        .map { ios.appendingPathComponent($0) }
    return files.sorted { $0.path < $1.path }
        .compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
}

var failures = 0
func check(_ l: String, _ ok: Bool) {
    if ok { print("  ✅ \(l)") } else { print("  ❌ \(l)"); failures += 1 }
}
let root = FileManager.default.currentDirectoryPath + "/../../"
func read(_ p: String) -> String { (try? String(contentsOfFile: root + p, encoding: .utf8)) ?? "" }
let plannerSrc = read("Agent/MessageList/ToolFoldPlanner.swift")
check("ToolFoldPlanner.swift readable", !plannerSrc.isEmpty)
guard let s = plannerSrc.range(of: "enum ToolFoldPlanner {"),
      let e = plannerSrc.range(of: "// END ToolFoldPlanner", range: s.upperBound..<plannerSrc.endIndex) else {
    print("❌ ToolFoldPlanner not found"); exit(1)
}
let planner = String(plannerSrc[s.lowerBound..<e.lowerBound])
// [FIX-261030-11 F4] The fold-key helpers (Foundation only).
guard let ks = plannerSrc.range(of: "// BEGIN ToolFoldKey"),
      let ke = plannerSrc.range(of: "// END ToolFoldKey", range: ks.upperBound..<plannerSrc.endIndex) else {
    print("❌ ToolFoldKey block not found"); exit(1)
}
let keyBlock = String(plannerSrc[ks.upperBound..<ke.lowerBound])

// Block notation: T = succeeded tool, F = failed, C = cancelled, R = unfinished
// (running/streaming), K = thinking, t = non-empty multi-line text, o = non-empty
// ONE-line text, e = empty text, B = barrier (info / delegate). Output: one
// "lo-hi:tools/failed/cancelled" per group, or "none". Like the list, `show`
// runs `markingNotes` first ([T-fold-tool-notes]).
let harness = "import Foundation\n" + planner + keyBlock + #"""
func parse(_ s: String) -> [ToolFoldPlanner.Input] {
    s.map { c -> ToolFoldPlanner.Input in
        switch c {
        case "T": return .tool(.succeeded)
        case "F": return .tool(.failed)
        case "X": return .orphan
        case "C": return .tool(.cancelled)
        case "R": return .tool(.unfinished)
        case "K": return .thinking
        case "t", "o": return .text(isEmpty: false)
        case "e": return .text(isEmpty: true)
        case "Q": return .card            // [T-fold-card-boundary]
        default: return .barrier
        }
    }
}
// `ended`: plan as a message whose turn is over [FEAT-261105-06]; the default
// is a message the running turn is still writing into (today's live rules).
func show(_ s: String, enabled: Bool = true, ended: Bool = true, liveMode: Bool = true) -> String {
    let chars = Array(s)
    let inputs = ToolFoldPlanner.markingNotes(parse(s)) { chars[$0] == "o" }
    let g = ToolFoldPlanner.plan(inputs, enabled: enabled, ended: ended, liveFolding: liveMode)
    if g.isEmpty { return "none" }
    return g.map { "\($0.range.lowerBound)-\($0.range.upperBound):\($0.toolCount)/\($0.failedCount)/\($0.cancelledCount)" }
        .joined(separator: ",")
}
// [T-fold-live-process] While its task still runs (`ended: false`), active
// tools (including `.unfinished`) and thinking fold live with running/settled
// counts and `isLive` status.
func live(_ s: String) -> String {
    let chars = Array(s)
    let inputs = ToolFoldPlanner.markingNotes(parse(s)) { chars[$0] == "o" }
    let g = ToolFoldPlanner.plan(inputs, enabled: true, ended: false)
    if g.isEmpty { return "none" }
    return g.map { "\($0.range.lowerBound)-\($0.range.upperBound):\($0.toolCount)/\($0.failedCount)/\($0.cancelledCount)" }
        .joined(separator: ",")
}
func liveMeta(_ s: String, ended: Bool = false) -> String {
    let chars = Array(s)
    let inputs = ToolFoldPlanner.markingNotes(parse(s)) { chars[$0] == "o" }
    let g = ToolFoldPlanner.plan(inputs, enabled: true, ended: ended)
    if g.isEmpty { return "none" }
    return g.map { "\($0.range.lowerBound)-\($0.range.upperBound):\($0.toolCount)/\($0.runningCount)/\($0.completedCount)/\($0.failedCount)/\($0.cancelledCount)/\($0.isLive ? "live" : "done")" }
        .joined(separator: ",")
}
let cases: [(String, String)] = [
    ("three", "TTTt"),
    ("two", "TTt"),
    ("one", "Tt"),
    ("oneThink", "TKKt"),
    ("leadText", "tTTTTt"),
    ("interleaved", "KTKTTt"),
    ("thinkOnly", "TKKTt"),
    ("thinkMid", "TKTKTt"),
    ("emptyMid", "TTeTt"),
    ("infoMid", "TTBTTt"),
    ("delegateSplit", "TTTBTTTt"),
    ("noReply", "tTTTT"),
    ("noReplyEmpty", "TTTe"),
    ("running", "TTTRt"),
    ("runningFirst", "RTTTt"),
    ("failCancel", "TFCTt"),
    // [FIX-261030-11 F4] cancelled calls are not members
    ("failFold", "TFTt"),
    ("cancelSplit", "TTCTTt"),
    ("crashReload", "TToTTCt"),
    ("twoRuns", "TTTtTTTTt"),
    ("trailingThink", "TTTKt"),
    ("trailingThinks", "TTKeKt"),
    ("trailingAll", "KTKTKt"),
    ("trailingNoReply", "TTK"),
    ("trailingOneTool", "TKt"),
    ("trailingThenCall", "TTKTt"),
    ("trailingThinkingRun2", "TTtTTKt"),
    ("allThinking", "KKKt"),
    // [T-fold-tool-notes]
    ("noteExample", "ToTo"),
    ("noteThenReply", "ToTt"),
    ("notesLong", "ToToTTt"),
    ("multiLineMid", "TTtTTt"),
    ("noteLive", "TToR"),
    ("noteNoReply", "TToTT"),
    ("noteOneTool", "ToR"),
    ("noteLead", "oTTt"),
    ("noteBeforeBarrier", "TToBt"),
    ("noteThink", "TKoTt"),
    ("noteAfterSoftEnd", "TToTTR"),
    // [T-fold-lead-thinking]
    ("leadThink", "KTTt"),
    ("leadThinks", "KKeTTt"),
    ("leadThinkAfterText", "tKTTt"),
    ("leadThinkSecondRun", "TTtKTTt"),
    ("leadThinkOneTool", "KTt"),
    ("leadThinkNote", "KoTTt"),
    // [T-fold-lead-gap] The same shape with the remark kept as a visible gap.
    ("leadGapTwo", "KooTTt"),
    ("leadGapTwoCalls", "KoTToTt"),
    ("leadGapCard", "KoQTt"),
    ("leadGapMultiText", "KtTTt"),
    ("leadThinkBarrier", "KBTTt"),
    ("leadThinkRunning", "KRTTt"),
    // [T-fold-all-process] One row per process, whatever it is made of.
    ("singleToolReply", "Tt"),
    ("singleToolLong", "Ttt"),
    ("singleToolStop", "T"),
    ("oneToolBothEndsThink", "KTKt"),
    ("thinkReply", "Kt"),
    ("thinkTwoReplies", "Ktt"),
    ("thinkOnlyEmptyText", "KeKt"),
    ("thinkBetweenReplies", "tKt"),
    ("thinkAfterReply", "tK"),
    ("twoThinkRuns", "KtKt"),
    ("leadEmptyThenThink", "eKt"),
    ("emptyThinkEmpty", "eKe"),
    ("pureText", "tt"),
    ("oneLineText", "o"),
    ("emptyOnly", "e"),
    // [T-fold-stopped-tools] The task is over and no reply follows the last
    // call: a Stop, a failed turn or a reply-less end. `stoppedFiveThink` is
    // the message the user's screenshot shows (5 calls, thinking before,
    // between and after them).
    ("stoppedTwo", "TT"),
    ("stoppedFiveThink", "KTKTKTKTKTK"),
    ("stoppedCancel", "KTKTC"),
    ("stoppedFail", "TTF"),
    ("stoppedFailCancel", "TTCTF"),
    ("stoppedOne", "C"),
    ("stoppedNoTools", "KK"),
    ("stoppedRunning", "TTTR"),
    ("stoppedBarrier", "TTB"),
    ("stoppedTrailThink", "TKTK"),
    ("stoppedAfterNote", "TToT"),
    ("stoppedTwoRuns", "TTtKTTC"),
    // [T-fold-card-boundary] The user's screenshot shape: thinking + 2 calls +
    // thinking, then three answered ask-cards with the thinking between them,
    // then the reply. Q = a card (user_ask / a rendered show_ui).
    ("cardUserScreenshot", "KTTKQKQKQKt"),
    ("cardWaiting", "KTTKQKQKQ"),
    ("cardThenRun", "TTQTTt"),
    ("cardTwoInARow", "TTQQt"),
    ("cardTextOnly", "tQt"),
    ("cardUnfinishedTool", "TTRQt"),
    ("cardCancelTool", "TCQ"),
    ("cardFailTool", "TFQ"),
    ("cardTrailingThinking", "TQK"),
    ("cardNoThinking", "TTQ"),
    // [FEAT-261105-06] sub agent cards between runs (the owner's PPT turn)
    ("subagentTurn", "KTTTBTTBTTt"),
    ("barrierThenOne", "TTBT"),
    ("oneThenBarrier", "TBTB"),
    ("endTrailingThink", "TTK"),
]
print("single1=\(ToolFoldPlanner.isSingleLine("  Now checking the logs.  \n"))")
print("single2=\(ToolFoldPlanner.isSingleLine("line one\nline two"))")
print("single3=\(ToolFoldPlanner.isSingleLine("\n\nOne line after blank lines\n\n"))")
print("single4=\(ToolFoldPlanner.isSingleLine(""))")
// [T-fold-all-process] What the row is: a run with no call at all is the
// thinking, and must never be drawn as "Ran 0 tools".
func kinds(_ s: String) -> String {
    let chars = Array(s)
    let inputs = ToolFoldPlanner.markingNotes(parse(s)) { chars[$0] == "o" }
    let g = ToolFoldPlanner.plan(inputs, enabled: true, ended: true)
    if g.isEmpty { return "none" }
    return g.map { "\($0.range.lowerBound)-\($0.range.upperBound):\($0.kind == .thinking ? "thinking" : "tools"):\($0.toolCount)/\($0.thinkingCount)" }
        .joined(separator: ",")
}
for (name, input) in cases {
    // A barrier cuts the growing process. Completed prefixes have separate end_ assertions.
    print("\(name)=\(show(input, ended: !input.contains("B")))")
}
// [T-fold-lead-gap] Where the visible gaps are: "lo-hi:[1,2]" per group.
func gapList(_ s: String) -> String {
    let chars = Array(s)
    let inputs = ToolFoldPlanner.markingNotes(parse(s)) { chars[$0] == "o" }
    let g = ToolFoldPlanner.plan(inputs, enabled: true, ended: true)
    if g.isEmpty { return "none" }
    return g.map { "\($0.range.lowerBound)-\($0.range.upperBound):[\($0.visibleGaps.map(String.init).joined(separator: ","))]" }
        .joined(separator: ",")
}
for (name, input) in cases { print("\(name)=\(gapList(input))") }
print("leadGapLive=\(live("KoR"))")
print("leadGapLiveOne=\(live("KoT"))")
print("leadGapRunning=\(live("KoRTTt"))")
print("kindTool=\(kinds("Tt"))")
print("kindThink=\(kinds("KKKt"))")
print("kindMixed=\(kinds("KTKt"))")
print("kindTwoRuns=\(kinds("KtKt"))")
print("kindNone=\(kinds("tt"))")
print("minThink=\(ToolFoldPlanner.minimumThinkingCount)")
// [T-fold-stopped-tools] The same blocks, task still running vs ended.
print("stStoppedLive=\(live("KTKTC"))|\(show("KTKTC"))")
print("stStoppedPair=\(live("TT"))|\(show("TT"))")
print("stStoppedTrail=\(live("TKTK"))|\(show("TKTK"))")
print("stStoppedThink=\(live("KK"))|\(show("KK"))")
print("stStoppedThinkOne=\(live("K"))|\(show("K"))")
print("stStreamThink=\(running("K", 0))|\(running("Kt", 1))|\(running("Kt", 2))")
print("stLiveThinkNoReply=\(live("Kt"))")
print("liveMetaThink=\(liveMeta("K"))|\(liveMeta("K", ended: true))")
print("liveMetaRun1=\(liveMeta("KR"))")
print("liveMetaRunMix=\(liveMeta("KTR"))")
print("liveMetaRunCounts=\(liveMeta("KTFCR"))")
print("liveMetaReplyClosed=\(liveMeta("KTTt"))")
print("liveMetaCardSplit=\(liveMeta("KTQKR"))")
print("liveMetaBarrierOutside=\(liveMeta("KTBKR"))")
print("liveMetaEnded=\(liveMeta("KTT", ended: true))")
for (name, input) in cases {
    let restored = input.replacingOccurrences(of: "C", with: "X")
    print("end_\(name)=\(show(restored, ended: true, liveMode: false))")
    print("before_\(name)=\(show(restored, ended: false, liveMode: false))")
}
// [T-fold-at-request-end] Timing. `running(s, h)` is what the list folds in a
// message whose task is still running: only its first `h` blocks are planned
// (notes marked within them), h = foldHorizon, `ended: false`. `show(s)` is the
// task-end view (`ended: true`), `live(s)` the same blocks with the task still
// running.
func running(_ s: String, _ horizon: Int) -> String {
    let chars = Array(s.prefix(horizon))
    let inputs = ToolFoldPlanner.markingNotes(parse(String(chars))) { chars[$0] == "o" }
    let g = ToolFoldPlanner.plan(inputs, enabled: true, ended: false)
    if g.isEmpty { return "none" }
    return g.map { "\($0.range.lowerBound)-\($0.range.upperBound):\($0.toolCount)/\($0.failedCount)/\($0.cancelledCount)" }
        .joined(separator: ",")
}
print("lines0=\(ToolFoldPlanner.nonEmptyLineCount(""))")
print("lines1=\(ToolFoldPlanner.nonEmptyLineCount("Checking the logs now."))")
print("lines1b=\(ToolFoldPlanner.nonEmptyLineCount("\n  \nOnly one line\n\n   \n"))")
print("lines2=\(ToolFoldPlanner.nonEmptyLineCount("First line\nSecond line"))")
print("lines2b=\(ToolFoldPlanner.nonEmptyLineCount("First\n\n\n   \nSecond\n"))")
print("lines2crlf=\(ToolFoldPlanner.nonEmptyLineCount("First\r\nSecond"))")
print("lines3=\(ToolFoldPlanner.nonEmptyLineCount("- a\n- b\n- c"))")
print("sep0=\(ToolFoldPlanner.isFoldSeparator(requestText: ""))")
print("sep1=\(ToolFoldPlanner.isFoldSeparator(requestText: "Now let me check the logs."))")
print("sep1blank=\(ToolFoldPlanner.isFoldSeparator(requestText: "One line\n\n   \n"))")
print("sep2=\(ToolFoldPlanner.isFoldSeparator(requestText: "Found it.\nThe config is wrong."))")
print("sep2blocks=\(ToolFoldPlanner.isFoldSeparator(requestText: ["First block", "Second block"].joined(separator: "\n")))")
print("minLines=\(ToolFoldPlanner.separatorMinimumLines)")
let ids = ["a", "b", "c", "d", "e"]
print("hNone=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: []))")
print("hOne=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: ["c"]))")
print("hLatest=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: ["b", "d"]))")
print("hGone=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: ["x"]))")
print("hGoneOne=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: ["b", "x"]))")
// [T-fold-card-boundary] The horizon runs on over settled cards, and stops at
// the first block that is not one.
let cardIds: Set<String> = ["c", "d"]
print("hCardRun=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: ["b"], isCard: { cardIds.contains($0) }))")
print("hCardFar=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: ["b"], isCard: { $0 == "d" }))")
print("hCardLast=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: ["d"], isCard: { $0 == "e" }))")
print("hCardStop=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: ["a"], isCard: { $0 == "c" }))")
print("hCardNone=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: ["d"], isCard: { cardIds.contains($0) }))")
// [T-fold-blank-thinking] One blank rule: whitespace and lone zero-width
// markers are nothing to show; anything a reader could see is not.
print("blankEmpty=\(ToolFoldPlanner.isBlank(""))")
print("blankSpace=\(ToolFoldPlanner.isBlank(" "))")
print("blankNewlines=\(ToolFoldPlanner.isBlank("\n \t\r\n"))")
print("blankZWSP=\(ToolFoldPlanner.isBlank("\u{200B}"))")
print("blankBOM=\(ToolFoldPlanner.isBlank("\u{FEFF}\u{200B}\u{200D}"))")
print("blankInside=\(ToolFoldPlanner.isBlank(" \u{200B}x\n"))")
print("blankText=\(ToolFoldPlanner.isBlank(" x "))")
print("blankHan=\(ToolFoldPlanner.isBlank("思考"))")
print("blankSoftHyphen=\(ToolFoldPlanner.isBlank("\u{00AD}"))")
print("blankLRM=\(ToolFoldPlanner.isBlank("\u{200E}"))")
// [T-fold-live-process] Live task folding along the running timeline.
print("stStreaming=\(running("TTt", 3))")
print("stShortEnd=\(running("TToR", 4))")
print("stLongEnd=\(running("TTtR", 4))")
print("stToolRuns=\(running("TTtTT", 5))")
print("stNextStream=\(running("TTtTTt", 6))")
print("stTrailThink=\(running("KTKTK", 5))")
print("stTrailThinkEnd=\(running("KTKTKt", 6))")
print("stTrailThinkHistory=\(show("KTKTKt"))")
print("stTaskEnd=\(show("TTtTTt"))")
print("stResume=\(running("TTtTToR", 7))|\(show("TTtTTo"))")
print("hFloorOnly=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: [], resumedFloor: 3))")
print("hFloorBelowSep=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: ["d"], resumedFloor: 2))")
print("hFloorAboveSep=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: ["b"], resumedFloor: 4))")
print("hFloorClamp=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: [], resumedFloor: 9))")
print("hFloorNone=\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: [], resumedFloor: 0))|\(ToolFoldPlanner.foldHorizon(blockIds: ids, separators: [], resumedFloor: -2))")
// Crash, then Resume: the stored message "TTtTTo" (6 blocks) reloaded with
// fresh ids n0..n5, the resumed request adds R (n6). The pre-crash separator
// (old id "o5") is gone. Without the floor: horizon 0, nothing folds; with it:
// the same folds as before the crash.
let crashIds = (0..<7).map { "n\($0)" }
let hLost = ToolFoldPlanner.foldHorizon(blockIds: crashIds, separators: ["o5"], resumedFloor: 0)
let hKept = ToolFoldPlanner.foldHorizon(blockIds: crashIds, separators: ["o5"], resumedFloor: 6)
print("stCrashResume=h\(hLost):\(running("TTtTToR", hLost))|h\(hKept):\(running("TTtTToR", hKept))|\(show("TTtTTo", ended: true))")
// [T-fold-browse-hold] holdsBack(browsing, alreadyFolded, running, shownAsRows)
var probed = 0
func hb(_ b: Bool, _ f: Bool, _ r: Bool, _ shown: Bool) -> Bool {
    ToolFoldPlanner.holdsBack(browsing: b, alreadyFolded: f, inRunningMessage: r, shownAsRows: { probed += 1; return shown })
}
print("hbAtBottom=\(hb(false, false, true, true))")
print("hbFolded=\(hb(true, true, true, true))")
print("hbRunning=\(hb(true, false, true, false))")
print("hbShownRows=\(hb(true, false, false, true))")
print("hbFreshSession=\(hb(true, false, false, false))")
probed = 0; _ = hb(false, false, false, true); _ = hb(true, true, false, true); _ = hb(true, false, true, true)
print("hbLazy=\(probed)")
// [T-fold-two-switches] The same probe with "fold while replying" off: the
// running message is held back again (the pre-live rule).
func hb2(_ b: Bool, _ f: Bool, _ r: Bool, _ shown: Bool, _ live: Bool) -> Bool {
    ToolFoldPlanner.holdsBack(browsing: b, alreadyFolded: f, inRunningMessage: r,
                              liveFolding: live, shownAsRows: { shown })
}
print("stShortOnly=\(running("TToTTo", 6)),\(show("TToTTo"))")
// [T-fold-card-boundary] A card is the boundary while its answer is pending AND
// after it: the run before it is closed by the card, not by the end of the task.
print("stCardWaiting=\(live("KTTKQKQKQ"))|\(show("KTTKQKQKQ"))")
print("stCardKinds=\(kinds("KTTKQK"))")
print("stCardText=\(show("tQt"))|\(live("tQt"))")
print("off=\(show("TTTTt", enabled: false))")
print("min=\(ToolFoldPlanner.minimumToolCount)")
// [T-fold-two-switches] The two independent switches. `sw(s, live:end:ended:)`
// is what the list folds with those settings in that state of the reply:
// lo-hi:tools/running/live|done per group, or "none".
func sw(_ s: String, live: Bool, end: Bool, ended: Bool) -> String {
    let chars = Array(s)
    let inputs = ToolFoldPlanner.markingNotes(parse(s)) { chars[$0] == "o" }
    let g = ToolFoldPlanner.plan(inputs, enabled: true, ended: ended,
                                 liveFolding: live, endFolding: end)
    if g.isEmpty { return "none" }
    return g.map { "\($0.range.lowerBound)-\($0.range.upperBound):\($0.toolCount)/\($0.runningCount)/\($0.isLive ? "live" : "done")" }
        .joined(separator: ",")
}
// While the reply is still being written (ended: false) -> while it has ended.
print("swGrowOffOff=\(sw("KTR", live: false, end: false, ended: false))|\(sw("KTR", live: false, end: false, ended: true))")
print("swGrowOffOn=\(sw("KTR", live: false, end: true, ended: false))|\(sw("KTR", live: false, end: true, ended: true))")
print("swGrowOnOn=\(sw("KTR", live: true, end: true, ended: false))|\(sw("KTR", live: true, end: true, ended: true))")
print("swGrowOnOff=\(sw("KTR", live: true, end: false, ended: false))|\(sw("KTR", live: true, end: false, ended: true))")
print("swClosedOffOff=\(sw("KTTt", live: false, end: false, ended: false))|\(sw("KTTt", live: false, end: false, ended: true))")
print("swClosedOffOn=\(sw("KTTt", live: false, end: true, ended: false))|\(sw("KTTt", live: false, end: true, ended: true))")
print("swClosedOnOn=\(sw("KTTt", live: true, end: true, ended: false))|\(sw("KTTt", live: true, end: true, ended: true))")
print("swClosedOnOff=\(sw("KTTt", live: true, end: false, ended: false))|\(sw("KTTt", live: true, end: false, ended: true))")
print("swStopOffOn=\(sw("KTT", live: false, end: true, ended: false))|\(sw("KTT", live: false, end: true, ended: true))")
print("swStopOffOff=\(sw("KTT", live: false, end: false, ended: true))")
print("swStopOnOff=\(sw("KTT", live: true, end: false, ended: false))|\(sw("KTT", live: true, end: false, ended: true))")
print("swStopOnOn=\(sw("KTT", live: true, end: true, ended: true))")
print("swSoftOffOn=\(sw("TToR", live: false, end: true, ended: false))|\(sw("TToR", live: false, end: true, ended: true))")
print("swSoftOnOff=\(sw("TToR", live: true, end: false, ended: false))|\(sw("TToR", live: true, end: false, ended: true))")
print("swCardOffOn=\(sw("TTQ", live: false, end: true, ended: false))")
print("swCardOnOff=\(sw("TTQ", live: true, end: false, ended: false))|\(sw("TTQ", live: true, end: false, ended: true))")
// The run the user closed by hand is not a planner state: the list keeps the
// row, and only a settings-independent `endFolding: true` plan can find it.
print("swManualOffOn=\(sw("KTTt", live: false, end: true, ended: true))")
print("swManualOnOff=\(sw("KTTt", live: true, end: true, ended: true))")
print("swHoldOff=\(hb2(true, false, true, false, false))|\(hb2(true, false, false, true, false))")
print("swHoldOn=\(hb2(true, false, true, false, true))|\(hb2(true, false, false, true, true))")
print("swHorizon=\(ToolFoldPlanner.foldHorizon(blockIds: ["a", "b", "c", "d"], separators: ["b"]))")
func lv(_ s: String, visible: Int, ended: Bool = false, end: Bool = true) -> String {
    let chars = Array(s)
    let inputs = ToolFoldPlanner.markingNotes(parse(s)) { chars[$0] == "o" }
    let g = ToolFoldPlanner.plan(inputs, enabled: true, ended: ended,
                                 liveFolding: true, endFolding: end,
                                 liveVisibleCount: visible)
    if g.isEmpty { return "none" }
    return g.map {
        let gaps = $0.visibleGaps.isEmpty ? "" : "@\($0.visibleGaps.map(String.init).joined(separator: ","))"
        return "\($0.range.lowerBound)-\($0.range.upperBound):\($0.toolCount)/\($0.runningCount)/\($0.isLive ? "live" : "done")\(gaps)"
    }.joined(separator: ",")
}
print("lvTail4=\(lv("TTTR", visible: 1))|\(lv("TTTR", visible: 2))|\(lv("TTTR", visible: 3))|\(lv("TTTR", visible: 0))")
print("lvEndSettle=\(lv("TTTT", visible: 2, ended: true, end: true))|\(lv("TTTT", visible: 2, ended: true, end: false))")
print("lvThinkPrefix=\(lv("K", visible: 1))|\(lv("KT", visible: 1))|\(lv("KTR", visible: 1))")
print("lvLeadGap=\(lv("KoT", visible: 1))|\(lv("KoTR", visible: 1))")
print("lvParallelRun=\(lv("TRR", visible: 1))")
print("lvClosedThenTail=\(lv("TTtTTTR", visible: 1, end: true))|\(lv("TTtTTTR", visible: 1, end: false))")
let hA = ToolFoldPlanner.normalizedInputHash("{\"command\":\"ls -la\",\"tool_title\":\"List\"}")
let hB = ToolFoldPlanner.normalizedInputHash("{\"tool_title\":\"List\",  \"command\": \"ls -la\"}")
let hC = ToolFoldPlanner.normalizedInputHash("{\"command\":\"ls -l\",\"tool_title\":\"List\"}")
print("keySameOrder=\(hA == hB)")
print("keyOtherInput=\(hA == hC)")
print("keyNoInput=\(ToolFoldPlanner.normalizedInputHash(nil) == ToolFoldPlanner.normalizedInputHash(""))")
print("key1=\(ToolFoldPlanner.foldKey(identity: "shell:abc", occurrence: 1))")
print("key2=\(ToolFoldPlanner.foldKey(identity: "shell:abc", occurrence: 2))")
print("key3=\(ToolFoldPlanner.foldKey(identity: "shell:abc", occurrence: 3))")
print("hashLen=\(hA.count)")
print("hashKnown=\(ToolFoldPlanner.normalizedInputHash("a"))")
"""#
let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("tfp-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
let main = tmp.appendingPathComponent("main.swift"); try! harness.write(to: main, atomically: true, encoding: .utf8)
func run(_ exe: String, _ args: [String]) -> (Int32, String) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
    try! p.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: output, as: UTF8.self))
}
let bin = tmp.appendingPathComponent("t").path
let (cs, cout) = run("/usr/bin/env", ["swiftc", "-o", bin, main.path])
check("ToolFoldPlanner compiles standalone", cs == 0)
if cs != 0 { print(cout); exit(1) }
let (runStatus, o) = run(bin, [])
check("all planner vectors ran to completion", runStatus == 0)
let lines = Set(o.split(separator: "\n").map(String.init))
func has(_ l: String) -> Bool { lines.contains(l) }

print("▶️  threshold")
check("3 tools + reply fold", has("three=0-2:3/0/0"))
check("2 tools + reply fold ([T-fold-tools-min2])", has("two=0-1:2/0/0"))
check("a single call before a reply folds too [T-fold-all-process]", has("one=0-0:1/0/0"))
check("one call is the threshold now (was 2)", has("min=1") && has("minThink=1"))
check("text before the run is not part of it", has("leadText=1-4:4/0/0"))

print("▶️  thinking and empty text")
check("interleaved thinking folds along, counts only tools (K T K T T t -> 3 tools, leading K too)", has("interleaved=0-4:3/0/0"))
check("thinking between tools does not break the run", has("thinkMid=0-4:3/0/0"))
check("thinking between 2 tools folds along (T K K T t -> 2 tools)", has("thinkOnly=0-3:2/0/0"))
check("thinking does not count toward the tool threshold (1 tool + thinking is one call)",
      has("oneThink=0-2:1/0/0"))
check("thinking alone IS a run: three thoughts and a reply fold into one row (K K K t)",
      has("allThinking=0-2:0/0/0"))
check("an empty text block does not break the run", has("emptyMid=0-3:3/0/0"))
print("▶️  thinking that trails the run [T-fold-trailing-thinking]")
check("thinking between the last tool and the reply folds with the run (T T T K t)",
      has("trailingThink=0-3:3/0/0"))
check("a stretch of thinking (and empty text) after the last tool folds whole (T T K e K t)",
      has("trailingThinks=0-4:2/0/0"))
check("lead AND trailing thinking fold: the whole execution is one row (K T K T K t)",
      has("trailingAll=0-4:2/0/0"))
check("one call with trailing thinking folds (T K t)", has("trailingOneTool=0-1:1/0/0"))
check("trailing thinking with no reply after it folds once the task has ended (T T K)", has("trailingNoReply=0-2:2/0/0"))
check("thinking followed by another call was already inside the run (T T K T t)",
      has("trailingThenCall=0-3:3/0/0"))
check("each run takes its own trailing thinking", has("trailingThinkingRun2=0-1:2/0/0,3-5:2/0/0"))
check("the planner declares the rule", planner.contains("[T-fold-trailing-thinking]"))

print("▶️  barriers")
check("an info block breaks the run: the 2 before it have no reply, the 2 after it fold", has("infoMid=3-4:2/0/0"))
check("a CARD closes the run before it instead of dropping it — the user's screenshot: process, card, "
      + "thinking, card, thinking, card, thinking, reply",
      has("cardUserScreenshot=0-3:2/0/0,5-5:0/0/0,7-7:0/0/0,9-9:0/0/0"))
check("the same message while the third card waits for its answer: the two earlier runs and live trailing thinking fold "
      + "(K T T K Q K Q K Q)",
      has("stCardWaiting=0-3:2/0/0,5-5:0/0/0,7-7:0/0/0|0-3:2/0/0,5-5:0/0/0,7-7:0/0/0"))
check("the thinking AFTER the last card is a row of its own, not part of the run before the card "
      + "(K T T K Q K)", has("stCardKinds=0-3:tools:2/2,5-5:thinking:0/1"))
check("two cards in a row do not make an empty group (T T Q Q t)", has("cardTwoInARow=0-1:2/0/0"))
check("a card cuts what follows it, so the next run folds on its own reply (T T Q T T t)",
      has("cardThenRun=0-1:2/0/0,3-4:2/0/0"))
check("pure text around a card is not a process: no row (t Q t)", has("cardTextOnly=none") && has("stCardText=none|none"))
check("a running tool in a card-closed run folds along with it (T T R Q t)", has("cardUnfinishedTool=0-2:3/0/0"))
check("cancelled and failed calls close on a card like any finished call (T C Q / T F Q)",
      has("cardCancelTool=0-1:2/0/1") && has("cardFailTool=0-1:2/1/0"))
check("a card with nothing before it makes no row (T T Q)", has("cardNoThinking=0-1:2/0/0"))
check("thinking after the last card folds into its own row at task end (T Q K)",
      has("cardTrailingThinking=0-0:1/0/0,2-2:0/0/0"))
check("a delegate block breaks the run; the run after it folds alone", has("delegateSplit=4-6:3/0/0"))

print("▶️  what closes a run: the reply, or live execution [T-fold-stopped-tools] [T-fold-live-process]")
check("a run the task ended on folds with no reply after it (t T T T T)", has("noReply=1-4:4/0/0"))
check("an empty text is never a reply, but the task end still folds the run (T T T e)", has("noReplyEmpty=0-2:3/0/0"))
check("while the task runs, a message that ends on its calls already folds live (T T)",
      has("stStoppedPair=0-1:2/0/0|0-1:2/0/0"))
check("the user's screenshot shape: 5 calls, thinking before/between/after them, nothing after",
      has("stoppedFiveThink=0-10:5/0/0"))
check("a stopped run folds with its cancelled call counted (K T K T C)", has("stoppedCancel=0-4:3/0/1"))
check("thinking left trailing the last call folds into the row too (T K T K)", has("stoppedTrailThink=0-3:2/0/0"))
check("thinking at both ends folds both live and ended (T K T K)",
      has("stStoppedTrail=0-3:2/0/0|0-3:2/0/0"))
check("a failed call ends a stopped run the same way (T T F)", has("stoppedFail=0-2:3/1/0"))
check("cancelled and failed calls are both counted, not split (T T C T F)", has("stoppedFailCancel=0-4:5/1/1"))
check("after a remark, a stopped run folds whole (T T o T)", has("stoppedAfterNote=0-3:3/0/0"))
check("two runs in a stopped message: both fold, the second one on the end of the task",
      has("stoppedTwoRuns=0-1:2/0/0,3-6:3/0/1"))
check("at task end a single cancelled call folds, and so do two thoughts with no call at all",
      has("stoppedOne=0-0:1/0/1") && has("stoppedNoTools=0-1:0/0/0"))
check("a running tool stays folded with its run (T T T R)",
      has("stoppedRunning=0-3:4/0/0"))
check("an info/delegate row still cuts the run without folding live; fold its prefix at task end (T T B)",
      has("stoppedBarrier=none") && has("end_stoppedBarrier=0-1:2/0/0"))

print("▶️  nothing to show: one blank rule [T-fold-blank-thinking]")
check("whitespace is blank (empty, a space, mixed newlines/tabs)",
      has("blankEmpty=true") && has("blankSpace=true") && has("blankNewlines=true"))
check("a lone zero-width marker is blank too (ZWSP, BOM, ZWJ)", has("blankZWSP=true") && has("blankBOM=true"))
check("a visible character anywhere makes it content, whatever surrounds it",
      has("blankInside=false") && has("blankText=false") && has("blankHan=false"))
check("marks that change their neighbours are NOT stripped (soft hyphen, LRM)",
      has("blankSoftHyphen=false") && has("blankLRM=false"))

print("▶️  status")
check("an unfinished tool before the reply folds into the run and updates runningCount (T T T R t)", has("running=0-3:4/0/0"))
check("a leading unfinished tool merges with finished tools after it (R T T T t)", has("runningFirst=0-3:4/0/0"))
check("failed and cancelled tools fold, and are counted", has("failCancel=0-3:4/1/1"))
check("an unfinished tool before the reply keeps the run open (no fold)", has("before_running=none"))
check("an unfinished tool ends the run; the finished ones after it fold", has("before_runningFirst=1-3:3/0/0"))
check("[FIX-261030-11 F4] a cancelled call ends the run and stays outside it (T F | C | T t: only the last tool folds)",
      has("before_failCancel=3-3:1/0/0"))
check("failed tools still fold and are counted", has("before_failFold=0-2:3/1/0"))
check("[FIX-261030-11 F4] the run after a cancelled call folds on its own", has("before_cancelSplit=3-4:2/0/0"))
check("[FIX-261030-11 F4] crash reload (calls restored as cancelled): the finished prefix up to its note folds, the cancelled call does not",
      has("before_crashReload=0-2:2/0/0"))
check("[FIX-261030-11 F4] same call, keys in any order: same identity; other input: another",
      has("keySameOrder=true") && has("keyOtherInput=false") && has("keyNoInput=true"))
check("[FIX-261030-11 F4] first run keeps the bare identity, later runs of the same call are numbered",
      has("key1=shell:abc") && has("key2=shell:abc#2") && has("key3=shell:abc#3"))
check("[FIX-261030-11 F4] the hash is 16 hex digits, the same on every launch (FNV-1a, not Hasher)",
      has("hashLen=16") && has("hashKnown=af63dc4c8601ec8c"))

print("▶️  one-line remarks between tool calls [T-fold-tool-notes]")
check("the user's example: T, 1-line, T, 1-line reply -> T..T fold, the final line stays as the reply", has("noteExample=0-2:2/0/0"))
check("a remark between calls folds with them; a multi-line reply closes the run", has("noteThenReply=0-2:2/0/0"))
check("several remarks keep one run going (4 tools)", has("notesLong=0-5:4/0/0"))
check("a MULTI-line text between calls still ends the run (two runs)", has("multiLineMid=0-1:2/0/0,3-4:2/0/0"))
check("live: a remark then a running call folds together into one live group (T T o R)", has("noteLive=0-3:3/0/0"))
check("message ends on tools after a remark: the task end folds the whole run (T T o T T)",
      has("noteNoReply=0-4:4/0/0"))
check("soft end: one call, remark and running tool fold together (T o R)", has("noteOneTool=0-2:2/0/0"))
check("a remark before the first call is not part of the run", has("noteLead=1-2:2/0/0"))
check("a one-line text with no call after it is the reply, not a remark", has("noteBeforeBarrier=0-1:2/0/0"))
check("thinking and a remark between calls both fold along", has("noteThink=0-3:2/0/0"))
check("tools after the note join the same live group (T T o T T R)", has("noteAfterSoftEnd=0-5:5/0/0"))
check("one line = no newline between first and last visible character",
      has("single1=true") && has("single2=false") && has("single3=true") && has("single4=true"))

print("▶️  thinking right before the run [T-fold-lead-thinking]")
check("thinking just before the first tool folds with the run", has("leadThink=0-2:2/0/0"))
check("a stretch of thinking (and empty text) before it folds whole", has("leadThinks=0-4:2/0/0"))
check("text before that thinking stays out", has("leadThinkAfterText=1-3:2/0/0"))
check("the second run takes its own leading thinking", has("leadThinkSecondRun=0-1:2/0/0,3-5:2/0/0"))
check("one call still takes its lead thinking along (K T t)", has("leadThinkOneTool=0-1:1/0/0"))
// [T-fold-lead-gap] The boundary the device screenshot showed: the thinking
// above a one-line introduction folds with the calls BELOW it, the remark keeps
// its own row, and nothing is hidden or re-ordered.
check("thinking above a one-line introduction folds with the calls below it",
      has("leadThinkNote=0-3:2/0/0"))
check("the introduction keeps its row as a gap at index 1 (not a member)",
      has("leadThinkNote=0-3:[1]"))
check("two introductions are both gaps, the run still one row",
      has("leadGapTwo=0-4:2/0/0") && has("leadGapTwo=0-4:[1,2]"))
check("a remark after the first call is still folded along (soft end), no gap",
      has("leadGapTwoCalls=0-5:3/0/0") && has("leadGapTwoCalls=0-5:[1]"))
check("a card between the remark and the calls: nothing folds above it, the calls after it do",
      has("leadGapCard=3-3:1/0/0"))
check("a MULTI-line paragraph is not a remark: it still cuts the run in two",
      has("leadGapMultiText=0-0:0/0/0,2-3:2/0/0"))
check("live: a remark then a RUNNING call folds lead thinking and running call with remark as gap (K o R)",
      has("leadGapLive=0-2:1/0/0") && has("leadGapRunning=0-4:3/0/0"))
check("live: lead thinking + remark + finished call folds with remark as gap (K o T)",
      has("leadGapLiveOne=0-2:1/0/0"))
check("a barrier between them keeps the thinking out", has("leadThinkBarrier=2-3:2/0/0"))
check("a running tool merges with lead thinking into one group (K R T T t)", has("leadThinkRunning=0-3:3/0/0"))

print("▶️  timing: live folding + running counts [T-fold-at-request-end] [T-fold-live-process]")
check("line count = lines with a visible character (0 / 1 / blank lines ignored / 2 / CRLF / 3)",
      has("lines0=0") && has("lines1=1") && has("lines1b=1") && has("lines2=2")
      && has("lines2b=2") && has("lines2crlf=2") && has("lines3=3"))
check("the threshold is a named constant, 2", has("minLines=2"))
check("separator: empty and 1-line replies are not; 1 line plus blank lines is not; 2 lines are",
      has("sep0=false") && has("sep1=false") && has("sep1blank=false") && has("sep2=true"))
check("separator: the whole request's text counts (two one-line blocks = 2 lines)", has("sep2blocks=true"))
check("horizon: none before the first separator; through its block; the latest wins; rolled-back ids ignored",
      has("hNone=0") && has("hOne=3") && has("hLatest=4") && has("hGone=0") && has("hGoneOne=2"))
check("a settled card extends the horizon: over the card(s) that follow a separator, and no further",
      has("hCardRun=4") && has("hCardFar=2") && has("hCardLast=5") && has("hCardStop=1") && has("hCardNone=4"))
check("live: tools before a reply already fold while the reply streams (T T t)",
      has("stStreaming=0-1:2/0/0") && has("three=0-2:3/0/0"))
check("live: tools + 1-line remark + running tool fold together mid-task (T T o R)", has("stShortEnd=0-3:3/0/0"))
check("a request ending on >=2 lines closes the run before it (T T t R)", has("stLongEnd=0-1:2/0/0,3-3:1/0/0"))
check("tools after the reply form a second run (T T t T T)", has("stToolRuns=0-1:2/0/0,3-4:2/0/0"))
check("the next reply closes the second run too (T T t T T t)", has("stNextStream=0-1:2/0/0,3-4:2/0/0"))
check("live: thinking after calls folds into the live run (K T K T K)",
      has("stTrailThink=0-4:2/0/0"))
check("the reply closes lead thinking, calls and trailing thinking into one row",
      has("stTrailThinkEnd=0-4:2/0/0"))
check("a reloaded/history message plans the same group", has("stTrailThinkHistory=0-4:2/0/0"))
check("task end folds the whole message, the run before a short reply included", has("stTaskEnd=0-1:2/0/0,3-4:2/0/0"))
check("live short notes keep one group while running, matching task end (T T o T T o)",
      has("stShortOnly=0-4:4/0/0,0-4:4/0/0"))
check("retry/resume folds previous settled run and new live run separately (T T t T T o R)",
      has("stResume=0-1:2/0/0,3-6:3/0/0|0-1:2/0/0,3-4:2/0/0"))
check("[FIX-261030-11] resumed floor: alone, below / above a separator (the larger wins), capped, 0 and negative",
      has("hFloorOnly=3") && has("hFloorBelowSep=4") && has("hFloorAboveSep=4") && has("hFloorClamp=5")
      && has("hFloorNone=0|0"))
check("[FIX-261030-11] after a crash and Resume the pre-crash prefix still folds as before (without the floor: nothing)",
      has("stCrashResume=h0:none|h6:0-1:2/0/0,3-4:2/0/0|0-1:2/0/0,3-4:2/0/0"))
check("browse hold: never at the bottom, never for an already-folded run",
      has("hbAtBottom=false") && has("hbFolded=false"))
check("browse hold: running message folds immediately (false), non-running visible rows hold back (true) [T-fold-browse-hold]",
      has("hbRunning=false") && has("hbShownRows=true"))
check("browse hold: a session just opened (rows never shown) folds at once", has("hbFreshSession=false"))
check("browse hold: the row lookup runs only when the cheap conditions leave it open", has("hbLazy=0"))
check("a folded run stays the same group as the task goes on (no flip-flop)",
      has("stLongEnd=0-1:2/0/0,3-3:1/0/0") && has("stToolRuns=0-1:2/0/0,3-4:2/0/0") && has("stNextStream=0-1:2/0/0,3-4:2/0/0"))

print("▶️  one row per process, whatever it is made of [T-fold-all-process]")
check("a single call and its reply (the memory_write screenshot: no thinking, one call)",
      has("singleToolReply=0-0:1/0/0") && has("singleToolLong=0-0:1/0/0"))
check("a stopped message that is nothing but one finished call still folds", has("singleToolStop=0-0:1/0/0"))
check("one call with thinking on BOTH sides is one row, not a pill + a capsule + a pill",
      has("oneToolBothEndsThink=0-2:1/0/0"))
check("thinking and a reply, no call at all: one 'Thinking process' row (K t)", has("thinkReply=0-0:0/0/0"))
check("the reply stays outside however many blocks it was loaded as (K t t)", has("thinkTwoReplies=0-0:0/0/0"))
check("empty text between thoughts does not split the run (K e K t)", has("thinkOnlyEmptyText=0-2:0/0/0"))
check("thinking between two segments of the body: the body stays out on both sides (t K t)",
      has("thinkBetweenReplies=1-1:0/0/0"))
check("thinking after the body is still a run of its own (t K)", has("thinkAfterReply=1-1:0/0/0"))
check("two processes in one message stay two rows (K t K t)", has("twoThinkRuns=0-0:0/0/0,2-2:0/0/0"))
check("an empty text before the thinking is not part of it (e K t)", has("leadEmptyThenThink=1-1:0/0/0"))
check("empty text is never a member: the run is the thought alone (e K e), and (e) is no run",
      has("emptyThinkEmpty=1-1:0/0/0") && has("emptyOnly=none"))
check("no thinking and no call is never a run (t t / one-line o)", has("pureText=none") && has("oneLineText=none"))
check("the kind comes from the members: no call at all = thinking, never 'Ran 0 tools'",
      has("kindTool=0-0:tools:1/0") && has("kindThink=0-2:thinking:0/3")
      && has("kindMixed=0-2:tools:1/2") && has("kindTwoRuns=0-0:thinking:0/1,2-2:thinking:0/1")
      && has("kindNone=none"))
check("a thinking-only message folds live while streaming and stays folded at end",
      has("stStoppedThink=0-1:0/0/0|0-1:0/0/0") && has("stStoppedThinkOne=0-0:0/0/0|0-0:0/0/0"))
check("a thinking block folds live as soon as it has content (with or without reply)",
      has("stStreamThink=none|0-0:0/0/0|0-0:0/0/0"))
check("mid-task a thought followed by a reply closes at that request end, like a call run",
      has("stLiveThinkNoReply=0-0:0/0/0"))

print("▶️  live running counts and boundaries [T-fold-live-process]")
check("live thinking-only gets live flag; ended gets done flag",
      has("liveMetaThink=0-0:0/0/0/0/0/live|0-0:0/0/0/0/0/done"))
check("live 1 running tool reports 1 running and 0 completed",
      has("liveMetaRun1=0-1:1/1/0/0/0/live"))
check("live mix of settled and running tools reports 1 running and 1 completed",
      has("liveMetaRunMix=0-2:2/1/1/0/0/live"))
check("live run counts failed, cancelled and running accurately",
      has("liveMetaRunCounts=0-4:4/1/3/1/1/live"))
check("reply closes run with done flag",
      has("liveMetaReplyClosed=0-2:2/0/2/0/0/done"))
check("card splits completed group from live tail group",
      has("liveMetaCardSplit=0-1:1/0/1/0/0/done,3-4:1/1/0/0/0/live"))
check("barrier (info/delegate) stays outside group and splits live tail",
      has("liveMetaBarrierOutside=3-4:1/1/0/0/0/live"))
check("ended message marks final group done",
      has("liveMetaEnded=0-2:2/0/2/0/0/done"))

print("▶️  after the turn: every run of 2+ finished tools folds, whatever ends it [FEAT-261105-06]")
check("live: a sub agent card cuts the runs before it; only the run before the reply folds",
      has("subagentTurn=8-9:2/0/0"))
check("ended: the runs before each sub agent card fold too (lead thinking included)",
      has("end_subagentTurn=0-3:3/0/0,5-6:2/0/0,8-9:2/0/0"))
check("ended: an info / delegate barrier no longer leaves the run before it open",
      has("end_infoMid=0-1:2/0/0,3-4:2/0/0") && has("end_delegateSplit=0-2:3/0/0,4-6:3/0/0"))
check("ended: a message that ends on tools folds them",
      has("end_noReply=1-4:4/0/0") && has("end_noReplyEmpty=0-2:3/0/0") && has("end_noteNoReply=0-4:4/0/0"))
check("ended: the whole run folds, not just up to its latest note",
      has("end_noteAfterSoftEnd=0-4:4/0/0") && has("end_crashReload=0-4:4/0/0"))
check("ended: an unfinished or cancelled call still stays outside, the finished run before it folds",
      has("end_running=0-2:3/0/0") && has("end_failCancel=0-1:2/1/0,3-3:1/0/0") && has("end_cancelSplit=0-1:2/0/0,3-4:2/0/0"))
check("ended: Mod single tools and trailing thinking also fold",
      has("end_barrierThenOne=0-1:2/0/0,3-3:1/0/0") && has("end_oneThenBarrier=0-0:1/0/0,2-2:1/0/0") && has("end_noteOneTool=0-1:1/0/0")
      && has("end_endTrailingThink=0-2:2/0/0") && has("before_endTrailingThink=none"))
check("ended: runs that end at a reply fold exactly as before",
      has("end_three=0-2:3/0/0") && has("end_twoRuns=0-2:3/0/0,4-7:4/0/0") && has("end_leadThinkBarrier=0-0:0/0/0,2-3:2/0/0")
      && has("end_noteBeforeBarrier=0-1:2/0/0") && has("end_one=0-0:1/0/0") && has("end_runningFirst=1-3:3/0/0"))

print("▶️  several runs")
check("two runs in one message give two groups", has("twoRuns=0-2:3/0/0,4-7:4/0/0"))

print("▶️  setting off")
check("with the setting off nothing folds", has("off=none"))

// MARK: - Wiring

let v3 = messageListV3Source()
let infra = read("Agent/MessageList/MessageListInfrastructure.swift")
let content = contentViewSource()
let registry = read("Shared/Config/ConfigRegistry+Builtins.swift")
let appSrc = read("MinisApp.swift")
let catalog = read("Localizable.xcstrings")
let blockView = read("Views/Chat/AssistantBlockView.swift")
let shareView = read("Views/Chat/ChatShareSelectionView.swift")
let exportRenderer = read("Views/Chat/ChatExportRenderer.swift")

print("▶️  list wiring")
check("MessageListItem has a toolGroup case", infra.contains("case toolGroup(UUID, UUID)"))
let blockSwitches = v3.components(separatedBy: "case .assistantBlock").count - 1
let groupMentions = v3.components(separatedBy: ".toolGroup").count - 1
check("V3 handles .toolGroup wherever it switches over list items (\(groupMentions) mentions for \(blockSwitches) block cases)",
      groupMentions >= 10)
check("the group row's content key carries its expanded state",
      v3.contains("\"g:\\(mid.uuidString):\\(first.uuidString):")
      && v3.contains(":\\(expanded ? 1 : 0)\""))
check("both content-key sites (configureCell seed, snapshot seed loop) use itemContentKey",
      v3.components(separatedBy: "= itemContentKey(for: item, messages: messages)").count - 1 == 2)
func body(of fn: String) -> String {
    guard let r = v3.range(of: fn),
          let end = v3.range(of: "\n        }\n", range: r.upperBound..<v3.endIndex) else { return "" }
    return String(v3[r.lowerBound..<end.lowerBound])
}
func ordered(_ text: String, _ parts: [String]) -> Bool {
    var from = text.startIndex
    for p in parts {
        guard let r = text.range(of: p, range: from..<text.endIndex) else { return false }
        from = r.upperBound
    }
    return true
}
let toggle = body(of: "func toggleToolGroup(firstBlockId: UUID) {")
// [T-toolgroup-original-toggle] The switch is the pre-accordion one again
// (user decision 2026-11-20): the tap keeps its business half and hands the
// instant transaction to `ToolGroupOriginalToggle` (Support/), which the UIKit
// harness runs too. This contract follows the REAL call chain — tap →
// transaction → structure apply / row reconfigure / layout settle → anchored
// offset — and proves the cancelled 0.32s reveal cannot be re-entered.
let folding = read("Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+ToolFolding.swift")
func slice(_ text: String, _ from: String, _ to: String) -> String {
    guard let a = text.range(of: from),
          let b = text.range(of: to, range: a.upperBound..<text.endIndex) else { return "" }
    return String(text[a.lowerBound..<b.lowerBound])
}
let toggleTap = slice(folding, "func toggleToolGroup(firstBlockId: UUID) {",
                      "func refreshToolGroupToggleRow")
let headerRefresh = slice(folding, "func refreshToolGroupToggleRow",
                          "func deferToolGroupAccordionConverge")
let originalTxn = read("Agent/MessageList/CollectionViewMessageListV3/Support/ToolGroupOriginalToggle.swift")

struct OriginalToggleSources {
    var tap = ""
    var refresh = ""
    var txn = ""
}
/// The steps the original toggle consists of, checked ACROSS the production
/// call chain. An empty result is the pass.
/// Comments may NAME the cancelled module (they explain why it is gone); only
/// executable code must be free of it. Stripping `//` before the absence checks
/// keeps them about behaviour instead of about prose.
func codeOnly(_ text: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
        if let r = line.range(of: "//") { return String(line[..<r.lowerBound]) }
        return String(line)
    }.joined(separator: "\n")
}
func originalToggleMissing(_ s: OriginalToggleSources) -> [String] {
    var missing: [String] = []
    func need(_ name: String, _ ok: Bool) { if !ok { missing.append(name) } }
    let tapCode = codeOnly(s.tap)
    let txnCode = codeOnly(s.txn)
    // 1. the tap keeps its business half and hands the switch to production
    need("tap-anchorY", s.tap.contains("let anchorY ="))
    need("tap-userBrowsing", s.tap.contains("scrollMode = .userBrowsing"))
    need("tap-transaction", s.tap.contains("ToolGroupOriginalToggle.run(request, in: env)"))
    need("tap-apply", s.tap.contains("self.applySnapshot(messages: vm.messages, caller: caller)"))
    need("tap-reconfigure", s.tap.contains("self?.refreshToolGroupToggleRow(item)"))
    need("tap-no-flight", !tapCode.contains("ToolGroupAccordion") && !tapCode.contains("Flight")
         && !tapCode.contains("retarget") && !tapCode.contains("deferConverge"))
    // 2. the transaction is the original instant switch, in the old order
    need("transaction-apply", s.txn.contains("env.applyStructure(\"toolGroupToggle\")"))
    need("transaction-invalidation", ordered(s.txn, ["clearCachedHeight()",
                                                     "layout.invalidateHeight(at: idx)",
                                                     "env.reconfigure(request.item)",
                                                     "layout.invalidateLayout()",
                                                     "cv.layoutIfNeeded()"]))
    need("transaction-anchor", ordered(s.txn, ["let target = min(max(newMinY - request.anchorY, minOff), maxOff)",
                                               "cv.setContentOffset(CGPoint(x: cv.contentOffset.x, y: target), animated: false)"]))
    need("transaction-instant", s.txn.contains("animated: false"))
    need("transaction-no-animation", !txnCode.contains("CADisplayLink") && !txnCode.contains("UIView.animate"))
    need("transaction-no-span", !txnCode.contains("setToolGroupAccordion") && !txnCode.contains("ToolGroupAccordion"))
    // 3. the header refresh IS the full invalidation, in the old order
    need("refresh-chain", ordered(s.refresh, ["clearCachedHeight()",
                                              "layout.invalidateHeight(at: idx)",
                                              "snap.reconfigureItems([item])",
                                              "ds.apply(snap, animatingDifferences: false)",
                                              "layout.invalidateLayout()"]))
    return missing
}
let chain = OriginalToggleSources(tap: toggleTap, refresh: headerRefresh, txn: originalTxn)
let chainMissing = originalToggleMissing(chain)
check("the tap follows the original instant switch across the real call chain (tap → transaction → apply → reconfigure → anchored offset); unresolved steps [\(chainMissing)]",
      chainMissing.isEmpty)
// Frozen negatives: losing ONE step must fail the contract (deleted from a copy
// of the real sources, never from the repo), so the check cannot degrade into
// "the text appears somewhere".
let stepLosses: [(String, WritableKeyPath<OriginalToggleSources, String>, String)] = [
    ("tap-anchorY", \.tap, "let anchorY ="),
    ("tap-userBrowsing", \.tap, "scrollMode = .userBrowsing"),
    ("tap-transaction", \.tap, "ToolGroupOriginalToggle.run(request, in: env)"),
    ("tap-reconfigure", \.tap, "self?.refreshToolGroupToggleRow(item)"),
    ("transaction-apply", \.txn, "env.applyStructure(\"toolGroupToggle\")"),
    ("transaction-reconfigure", \.txn, "env.reconfigure(request.item)"),
    ("transaction-invalidateHeight", \.txn, "layout.invalidateHeight(at: idx)"),
    ("transaction-layoutIfNeeded", \.txn, "cv.layoutIfNeeded()"),
    ("transaction-anchor-math", \.txn, "newMinY - request.anchorY"),
    ("transaction-anchor-write", \.txn, "cv.setContentOffset(CGPoint(x: cv.contentOffset.x, y: target), animated: false)"),
    ("refresh-clearCachedHeight", \.refresh, "clearCachedHeight()"),
    ("refresh-invalidateHeight", \.refresh, "layout.invalidateHeight(at: idx)"),
    ("refresh-reconfigure", \.refresh, "snap.reconfigureItems([item])"),
    ("refresh-apply", \.refresh, "ds.apply(snap, animatingDifferences: false)"),
    ("refresh-invalidateLayout", \.refresh, "layout.invalidateLayout()"),
    ("txn-instant", \.txn, "animated: false"),
]
for (label, path, needle) in stepLosses {
    var mutated = chain
    let before = mutated[keyPath: path]
    mutated[keyPath: path] = before.replacingOccurrences(of: needle, with: "")
    check("frozen negative: losing '\(label)' fails the original-toggle chain",
          before.contains(needle) && !originalToggleMissing(mutated).isEmpty)
}
check("the tap never re-enters the cancelled accordion (no flight, span, retarget or deferred converge)",
      !toggleTap.contains("ToolGroupAccordion") && !toggleTap.contains("Flight")
      && !toggleTap.contains("retarget") && !toggleTap.contains("Converge"))
let plan = body(of: "func planToolFolds(messages: [ChatMessage])")
check("a first fold is held back through ToolFoldPlanner.holdsBack, rows looked up lazily [T-fold-browse-hold]",
      plan.contains("if ToolFoldPlanner.holdsBack(browsing: browsing,")
      && plan.contains("shownAsRows: { isShownUnfolded(message.id, run.firstBlockId) }) {")
      && plan.contains("if shownRows == nil { shownRows = Set(previousSnapshotIds) }"))
check("the plan runs before the snapshot ids are replaced (it compares with the rows on screen)",
      ordered(v3, ["let toolFolds = planToolFolds(messages: messages)", "previousSnapshotIds = newItems"]))
check("re-plan triggers: request end, turn end, back to bottom — no longer a filled text block [T-fold-at-request-end]",
      v3.contains("caller: \"toolFold-requestEnd\"") && v3.contains("caller: \"toolFold-turnEnd\"")
      && v3.contains("caller: \"toolFold-backToBottom\"") && !v3.contains("toolFold-textFilled"))
check("the request-end trigger is the vm's separator signal",
      ordered(v3, ["vm.toolFoldSeparatorSignal", "resnapshotIfToolFoldsChanged(caller: \"toolFold-requestEnd\")"]))
check("running message plans all current blocks live, while each run keeps folded(ended: !isRunning) [T-fold-live-process]",
      plan.contains("let isRunning = message.id == runningId")
      // [FEAT-261105-06] Every message but the running one is planned as ended.
      && plan.contains("ended: !isRunning, occurrences: &liveOccurrences,")
      && plan.contains("let runningId = vm.toolFoldRunningMessageId")
      && plan.contains("let horizon = ToolFoldPlanner.foldHorizon(for: message, runningMessageId: runningId,")
      && plan.contains("separators: vm.toolFoldSeparators,")
      && plan.contains("liveFolding: settings.live)")
      && plannerSrc.contains("static func foldHorizon(for message: ChatMessage, runningMessageId: UUID?,")
      && plannerSrc.contains("message.blocks.count")
      && plan.contains("var folded = ToolFoldPlanner.foldedRuns(in: Array(message.blocks.prefix(horizon)),")
      && plan.contains("ended: !isRunning,")
      && plan.contains("liveFolding: settings.live,")
      && plan.contains("endFolding: settings.end,")
      && plan.contains("liveVisibleCount: settings.liveVisibleCount)"))
check("the planner supports live tail folding (ended: false -> isLive) and ended closing [T-fold-stopped-tools] [T-fold-live-process]",
      plannerSrc.contains("static func plan(_ blocks: [Input], enabled: Bool, ended: Bool = false,")
      && plannerSrc.contains("liveFolding: Bool = true, endFolding: Bool = true,\n                     liveVisibleCount: Int = 0) -> [Group] {")
      && plannerSrc.contains("static func foldedRuns(in blocks: [AssistantBlock], ended: Bool,")
      && plannerSrc.contains("liveFolding: Bool = true, endFolding: Bool = true,\n                           liveVisibleCount: Int = 0) -> [FoldedRun] {")
      && plannerSrc.contains("if endFolding, let s = start, foldsAtClose() {")
      && plannerSrc.contains("qualifies(tools, thinks) && !(tools == 0 && !leadGaps.isEmpty)")
      && plannerSrc.contains("[T-fold-live-process]"))
check("the share export passes the same two inputs (horizon + task end)",
      read("Views/Chat/ChatExportRenderer.swift")
        .contains("ended: m.id != runningMessageId,")
        && read("Views/Chat/ChatExportRenderer.swift").contains("liveFolding: settings.live,")
        && read("Views/Chat/ChatExportRenderer.swift").contains("endFolding: settings.end,")
        && read("Views/Chat/ChatExportRenderer.swift").contains("liveVisibleCount: settings.liveVisibleCount)"))
check("the list re-plans on the vm's turn-ended signal, not only on the isProcessing edge",
      v3.contains("caller: \"toolFold-turnEnded\"") && v3.contains("vm.toolFoldTurnEndedSignal"))

print("▶️  cards and blank thinking [T-fold-card-boundary] [T-fold-blank-thinking]")
check("user_ask and a rendered show_ui are cards; info rows and delegations stay barriers",
      plannerSrc.contains("case .userAskTool:")
      && plannerSrc.contains("case .genuiTool:")
      && plannerSrc.contains("return isCard(block) ? .card : .barrier")
      && plannerSrc.contains("case .info, .delegateTool:  // [T-user-ask] never folded"))
check("a card closes the run like a reply and is never a member",
      plannerSrc.contains("case .card, .text(isEmpty: false):")
      && ordered(plannerSrc, ["case .card, .text(isEmpty: false):",
                              "if endFolding, let s = start, foldsAtClose() {", "reset()"]))
// [T-fold-open-card] A show_ui that has not rendered yet is the card BEFORE it
// lands: it closes the run above it (never a member), it does NOT discard it
// the way an info/delegate barrier does, and the switch that owns the run's
// state decides whether that row folds — so live folding cannot make a row on
// screen come apart while the program streams.
check("an unrendered show_ui is an open card, not an info/delegate barrier",
      plannerSrc.contains("case .streaming, .running, .none: return .openCard")
      && ordered(plannerSrc, ["case .genuiTool:", "case .streaming, .running, .none: return .openCard"]))
check("the open card closes the run with the switch that owns it and keeps the row",
      ordered(plannerSrc, ["case .openCard:",
                           "let foldsHere = ended ? endFolding : liveFolding",
                           "if foldsHere, let s = start, foldsAtClose() { closeAtCard(from: s) }",
                           "reset()",
                           "case .barrier:"])
      && ordered(plannerSrc, ["func closeAtCard(from s: Int) {",
                              "groups.append(Group(range: s...lastBlock(), toolCount: tools,",
                              "visibleGaps: gaps(s, lastBlock())",
                              "isLive: false"]))
check("barriers and orphan calls cut the run and close completed prefixes",
      ordered(plannerSrc, ["case .barrier:",
                           "closeCut()",
                           "reset()", "case .orphan:", "closeCut()",
                           "case .tool(.unfinished) where !liveFolding:"]))
check("an open card is not a settled card for the horizon rule",
      plannerSrc.contains("if case .success = block.toolStatus { return true }")
      && plannerSrc.contains("case .streaming, .running, .none: return .openCard"))
let vmSrc = chatViewModelSource()
check("a request ending on a card registers a fold separator, so the run before it closes while the answer waits",
      ordered(vmSrc, ["if ToolFoldPlanner.isCard(lastBlock) {",
                      "toolFoldSeparators[messageId, default: []].insert(lastBlock.id)",
                      "toolFoldSeparatorSignal.send(messageId)",
                      "return"]))
check("generic foldHorizon helper still runs over settled cards only when invoked directly",
      plannerSrc.contains("while horizon < blockIds.count, isCard(blockIds[horizon]) { horizon += 1 }"))
check("the list gives a settled blank thinking no row and keeps the block still being written",
      v3.contains("let liveTailBlockId: UUID? = (vm.isProcessing && message.id == vm.toolFoldRunningMessageId)")
      && v3.contains("ToolFoldPlanner.isBlankThinking(blocks[bi]),")
      && v3.contains("!LivePlaceholderPolicy.blankThinkingKeepsRow(")
      && v3.contains("hasFoldRowAbove: foldRowEmitted,")
      && v3.contains("footerOwnsPlaceholder: message.shouldShowTypingIndicator,")
      && v3.contains("isLiveTail: blocks[bi].id == liveTailBlockId)"))
check("an expanded run leaves blank thinking members out too",
      v3.contains(".filter { !($0.kind == .thinking && ToolFoldPlanner.isBlankThinking($0)) }")
      && v3.contains("blocks[run.group.range]"))
check("thinking input, the list row and the share export all use one blank rule",
      plannerSrc.contains("return isBlankThinking(block) ? .text(isEmpty: true) : .thinking")
      && plannerSrc.contains("static func isBlankThinking(_ block: AssistantBlock) -> Bool {\n        isBlank(block.content) && isBlank(block.thinkingContentBuffer)")
      && read("Views/Chat/ChatExportRenderer.swift").contains("ToolFoldPlanner.isBlankThinking(b)"))
check("the blank rule is whitespace plus a narrow zero-width set, never every format character",
      plannerSrc.contains("static let invisibleScalars: Set<Unicode.Scalar> = [")
      && plannerSrc.contains("\"\\u{200B}\"") && plannerSrc.contains("\"\\u{FEFF}\"")
      && !plannerSrc.contains("Unicode.Scalar.Properties.isWhiteSpace")
      && plannerSrc.contains("U+00AD soft hyphen, the"))
check("recovery floor and cross-message occurrence counters wired into V3",
      plan.contains("resumedFloor: vm.toolFoldResumedFloor, liveFolding: settings.live)")
      && plannerSrc.contains("guard message.id == runningMessageId else { return message.blocks.count }")
      && plannerSrc.contains("let bound = foldHorizon(blockIds: ids, separators: separators[message.id] ?? [],")
      && plannerSrc.contains("resumedFloor: resumedFloor[message.id] ?? 0)")
      && plan.contains("occurrences: &keyOccurrences,") && plan.contains("keyOccurrences = liveOccurrences"))
check("[FIX-261030-11] the floor is set only on the resume path, from the committed count, and cleared at loop start and end",
      vmSrc.contains("if existingMsgIdx != nil, messages.indices.contains(msgIdx), messages[msgIdx].role == .assistant {\n            toolFoldResumedFloor[runMsgId] = committedBlocks ?? messages[msgIdx].blocks.count")
      && ordered(vmSrc, ["toolFoldSeparators.removeAll()\n        toolFoldResumedFloor.removeAll()\n        defer {",
                         "toolFoldSeparators.removeAll()\n            toolFoldResumedFloor.removeAll()"]))
let exportSrc = (try? String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Views/Chat/ChatExportRenderer.swift"), encoding: .utf8)) ?? ""
let menuSrc = (try? String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Views/Chat/AIChatView/AIChatView+TrailingMenu.swift"), encoding: .utf8)) ?? ""
check("[FIX-261030-11] the share export folds with the same floor as the list",
      exportSrc.contains("separators: separators, resumedFloor: resumedFloor,")
      && exportSrc.contains("resumedFloor: vm.toolFoldResumedFloor)") && menuSrc.contains("resumedFloor: vm.toolFoldResumedFloor)"))
check("the vm marks a request end once per request, after its stream result is final",
      ordered(vmSrc, ["let foldRequestStartBlockIds = Set(messages[msgIdx].blocks.map(\\.id))",
                      "let stopReason = streamResult.stopReason",
                      "noteToolFoldRequestEnded(messageId: runMsgId, startBlockIds: foldRequestStartBlockIds)"])
      && vmSrc.components(separatedBy: "noteToolFoldRequestEnded(messageId: runMsgId").count - 1 == 1)
check("the running message is set at a request start and cleared when the loop starts and ends",
      ordered(vmSrc, ["toolFoldRunningMessageId = nil\n        toolFoldSeparators.removeAll()\n        toolFoldResumedFloor.removeAll()\n        defer {\n            toolFoldRunningMessageId = nil"])
      && ordered(vmSrc, ["let foldRequestStartBlockIds", "noteToolFoldRequestStarting(messageId: runMsgId)"]))
check("a resumed/retried message's existing content counts as finished (its last block is a separator)",
      vmSrc.contains("if let last = messages.first(where: { $0.id == messageId })?.blocks.last {\n            toolFoldSeparators[messageId, default: []].insert(last.id)"))
check("the separator decision uses the request's whole text and the shared rule",
      vmSrc.contains(".filter { !startBlockIds.contains($0.id) && $0.kind == .text }")
      && vmSrc.contains("guard ToolFoldPlanner.isFoldSeparator(requestText: text) else { return }"))
check("re-plan only applies when the plan changed",
      body(of: "func resnapshotIfToolFoldsChanged(caller: String) {").contains("guard planned.runs != toolFoldRunsByMessage else {"))
check("the list plans from inputs(for:), so remarks become notes [T-fold-tool-notes]",
      plannerSrc.contains("plan(inputs(for: blocks), enabled: true, ended: ended,")
      && plannerSrc.contains("markingNotes(blocks.map(input(for:))) { isSingleLine(blocks[$0].content) }"))
check("the vm signals the turn's end twice where `isProcessing` cannot: loop unwound, stop cleaned up",
      vmSrc.contains("let toolFoldTurnEndedSignal = PassthroughSubject<Void, Never>()")
      && ordered(vmSrc, ["defer {\n            toolFoldRunningMessageId = nil\n            toolFoldSeparators.removeAll()",
                         "toolFoldTurnEndedSignal.send()"])
      && vmSrc.contains("let wasStopped = userDidCancel\n        defer { if wasStopped { toolFoldTurnEndedSignal.send() } }"))
check("a run that changed under the same row is reconfigured (skip path and full apply)",
      v3.contains("guard let old = previousFoldRuns[first], old != run else { return nil }")
      && v3.contains("snap.reconfigureItems(changedToolGroupItems.filter { snap.indexOfItem($0) != nil })")
      && v3.contains("if !regroupedRows.isEmpty { snapshot.reconfigureItems(regroupedRows) }"))
check("the fold key is the first TOOL's call, not a leading thinking block's [T-fold-lead-thinking]",
      plannerSrc.contains("let firstTool = members.first { $0.toolUseId != nil || $0.toolInputArgs != nil }")
      && plannerSrc.contains("let identity = firstTool.map { callIdentity(kind: $0.kind, inputJSON: $0.toolInputArgs) }"))
check("[FIX-261030-11 F4] the key is the call (name + normalized input), numbered across the conversation - never the provider's toolUseId",
      plannerSrc.contains("key = foldKey(identity: identity, occurrence: n)")
      && !plannerSrc.contains("FoldedRun(key: firstTool.toolUseId")
      && plan.contains("var keyOccurrences: [String: Int] = [:]")
      && (plan.components(separatedBy: "var keyOccurrences").count == 2))
check("the run sums its members' execution time [T-fold-tool-duration]",
      plannerSrc.contains("let durations = members.compactMap(\\.toolDuration)")
      && plannerSrc.contains("duration: durations.isEmpty ? nil : durations.reduce(0, +))")
      && plan.contains("duration: run.duration))"))
let row: String = {
    guard let r = blockView.range(of: "struct ToolGroupRowView: View {"),
          let end = blockView.range(of: "\n}\n", range: r.upperBound..<blockView.endIndex) else { return "" }
    return String(blockView[r.lowerBound..<end.lowerBound])
}()
check("the row shows the total time after the title, in the capsule's format",
      row.contains("Text(verbatim: durationText).monospacedDigit()")
      && row.contains("if dur < 1 { return String(format: \"%.1fs\", dur) }")
      && row.contains("if let durationText { parts.append(durationText) }"))
check("the setting is read with a default of ON [PAR-261022-04]",
      plannerSrc.contains("static let defaultValue = true")
      && plannerSrc.contains("(UserDefaults.standard.object(forKey: settingsKey) as? Bool) ?? defaultValue")
      && plannerSrc.contains("static let settingsKey = \"chat.foldConsecutiveTools\""))

print("▶️  two independent switches [T-fold-two-switches]")
check("both switches off folds nothing in any state (growing and ended)", has("swGrowOffOff=none|none")
      && has("swClosedOffOff=none|none") && has("swStopOffOff=none"))
check("only 'after the reply' (the original behavior): a reply-closed run folds, the growing one stays open",
      has("swClosedOffOn=0-2:2/0/done|0-2:2/0/done") && has("swGrowOffOn=none|0-1:1/0/done"))
check("only 'after the reply': a finished message with no reply folds its calls; a running call at the tail keeps them open",
      has("swStopOffOn=none|0-2:2/0/done"))
check("both switches on is live folding: the growing run folds while the reply streams and settles when it ends",
      has("swGrowOnOn=0-2:2/1/live|0-2:2/1/done") && has("swClosedOnOn=0-2:2/0/done|0-2:2/0/done")
      && has("swStopOnOn=0-2:2/0/done"))
check("only 'while replying': a run a reply closes opens again — the requested 'fold while working, expand at the end'",
      has("swClosedOnOff=none|none") && has("swGrowOnOff=0-2:2/1/live|none")
      && has("swStopOnOff=0-2:2/0/live|none"))
check("only 'while replying': a card-closed run opens at once too (the card is that run's reply)",
      has("swCardOffOn=0-1:2/0/done") && has("swCardOnOff=none|none"))
check("a remark's soft end folds in both states (it belongs to the generation, as before); with only 'while replying' on the finished message has no row at all",
      has("swSoftOffOn=0-2:2/0/done|0-2:2/0/done") && has("swSoftOnOff=0-3:3/1/live|none"))
check("the manual close survives the turn end: the settled plan still contains the run the list keeps folded",
      has("swManualOnOff=0-2:2/0/done") && has("swManualOffOn=0-2:2/0/done"))
check("browse hold: with 'while replying' off the running message is held back again, with it on it folds at once",
      has("swHoldOff=true|true") && has("swHoldOn=false|true"))
check("the planner still plans a running message only through its latest reply separator when live folding is off [T-fold-two-switches]",
      has("swHorizon=2") && plannerSrc.contains("guard !liveFolding else { return message.blocks.count }"))
check("after-reply defaults ON, live defaults OFF",
      plannerSrc.contains("static let liveSettingsKey = \"chat.foldToolsWhileReplying\"")
      && plannerSrc.contains("static let liveVisibleCountKey = \"chat.liveVisibleToolCount\"")
      && plannerSrc.contains("static var isEnabled: Bool {\n        isEndFoldingEnabled || isLiveFoldingEnabled\n    }"))
check("live visible tail count keeps newest 1-3 tools expanded while folding earlier prefix [T-fold-two-switches]",
      has("lvTail4=0-2:3/0/done|0-1:2/0/done|0-0:1/0/done|0-3:4/1/live")
      && has("lvEndSettle=0-3:4/0/done|none")
      && has("lvThinkPrefix=0-0:0/0/live|0-0:0/0/done|0-1:1/0/done")
      && has("lvLeadGap=none|0-2:1/0/done@1")
      && has("lvParallelRun=0-1:2/1/live")
      && has("lvClosedThenTail=0-1:2/0/done,3-5:3/0/done|3-5:3/0/done"))

print("▶️  settings")
check("Appearance has the toggle, default from the planner (ON)",
      content.contains("@AppStorage(ToolFoldPlanner.settingsKey) private var foldConsecutiveTools: Bool = ToolFoldPlanner.defaultValue"))
check("[T-fold-two-switches] Appearance has the second toggle too, independent and default off",
      content.contains("@AppStorage(\"chat.foldToolsWhileReplying\") private var foldToolsWhileReplying: Bool = false")
      && content.contains("@AppStorage(\"chat.liveVisibleToolCount\") private var liveVisibleToolCount: Int = 0")
      && content.contains("Toggle(AppLocalized(\"Fold Tools While Replying\"), isOn: $foldToolsWhileReplying)")
      && content.contains("Picker(AppLocalized(\"Tools Shown While Replying\"), selection: $liveVisibleToolCount)")
      && content.contains("Toggle(AppLocalized(\"Fold Consecutive Tool Calls\"), isOn: $foldConsecutiveTools)"))
check("[T-fold-two-switches] both toggles re-plan the open chat, and the CLI path does too",
      content.components(separatedBy: "NotificationCenter.default.post(name: .messageListNeedsResnapshot, object: nil)").count - 1 >= 3
      && registry.contains("path: \"chat.foldToolsWhileReplying\"")
      && registry.contains("path: \"chat.liveVisibleToolCount\"")
      && registry.contains("notification: .messageListNeedsResnapshot"))
check("the toggle re-lays the open chat out",
      content.contains("NotificationCenter.default.post(name: .messageListNeedsResnapshot, object: nil)"))
check("ConfigRegistry registers it, default from the planner (ON)",
      registry.contains("path: \"chat.foldTools\"") && registry.contains("userDefaultsKey: ToolFoldPlanner.settingsKey,\n            defaultValue: ToolFoldPlanner.defaultValue"))
check("MinisApp registers the default so an unset key reads ON and an explicit OFF is kept",
      appSrc.contains(".register(defaults: [ToolFoldPlanner.settingsKey: ToolFoldPlanner.defaultValue])"))

print("▶️  a thinking run is drawn as thinking [T-fold-all-process]")
check("the row title switches on the run's kind: 'Thinking process' when it has no call",
      row.contains("private var isThinkingOnly: Bool { toolCount == 0 }")
      && row.contains("isThinkingOnly ? AppLocalized(\"Thinking process\") : AppLocalized(\"Ran \\(toolCount) tools\")"))
check("it can never print a tool count of zero — there is no other title",
      row.components(separatedBy: "AppLocalized(\"Ran ").count - 1 == 1 && !row.contains("Ran 0"))
check("no invented time on a thinking run: a thinking block records none",
      row.contains("private var durationText: String? { isThinkingOnly ? nil : duration.map(Self.durationText) }"))
check("accessibility says what the row holds, and keeps working for thinking",
      row.contains("return isExpanded ? AppLocalized(\"Hide Thinking\") : AppLocalized(\"Show Thinking\")")
      && row.contains(".accessibilityLabel(accessibilityText)")
      && row.contains(".accessibilityAddTraits(.isButton)"))
check("expanding still inserts the ORIGINAL blocks, so each thinking block keeps its own chevron",
      ordered(v3, ["newItems.append(contentsOf: blocks[run.group.range]",
                   ".filter { !gapBlockIds.contains($0.id) }",
                   ".filter { !($0.kind == .thinking && ToolFoldPlanner.isBlankThinking($0)) }",
                   ".map { .assistantBlock(message.id, $0.id) })"]))
check("the memory tool is a foldable call, not a barrier (the memory_write screenshot)",
      plannerSrc.contains(".browserTool, .readImageTool, .memoryTool:")
      && plannerSrc.contains("case .success: return .tool(.succeeded)"))
check("the share picker hides a thinking run under Hide Thinking, next to the thinking blocks",
      shareView.contains("return cell.kind == .toolGroup && (cell.fold?.toolCount ?? 0) == 0"))
check("the export follows the same split: tool runs with the tools, thinking runs with the thinking",
      exportRenderer.contains("return (cell.fold?.toolCount ?? 0) > 0 ? includeTools : includeThinking"))

check("[T-fold-two-switches] the list passes both switches into every plan call, and keeps a run the user closed by hand",
      v3.contains("let settings = ToolFoldPlanner.FoldSettings.current")
      && v3.contains("liveFolding: settings.live")
      && v3.contains("endFolding: settings.end")
      && v3.contains("toolGroupManuallyFolded.insert(run.key)")
      && v3.contains("run.matchKeys.contains(where: { toolGroupManuallyFolded.contains($0) })"))
check("live group updates disable animations and preserve manual expansion keys [T-fold-live-process]",
      v3.contains("expandedToolGroups.insert(run.key)")
      && v3.contains("aliases.contains(where: { expandedToolGroups.contains($0) })")
      && v3.contains("observeFoldStateChanges(in: message.blocks)")
      && v3.contains("UIView.performWithoutAnimation")
      && read("Agent/MessageList/CollectionViewMessageListV3/Cells/BridgedToolGroupV3.swift")
            .contains(".transaction { $0.disablesAnimations = true }"))
check("row shows live running/done counts and Thinking… while active",
      row.contains("var runningCount: Int = 0")
      && row.contains("var isLive: Bool = false")
      && row.contains("AppLocalized(\"Running \\(runningCount) tools\")")
      && row.contains("AppLocalized(\"\\(completedCount) done\")")
      && row.contains("AppLocalized(\"Thinking…\")"))

print("▶️  localization")
let keys = ["Fold Consecutive Tool Calls", "Tool Calls",
            "Consecutive tool calls are shown as one line. Tap it to see each call.",
            "Ran %lld tools", "%lld failed", "%lld cancelled", "Shows each tool call", "Hides the tool calls",
            "Running %lld tools", "%lld done", "Thinking…",
            "Tools Shown While Replying", "Fold All (0)", "1 tool", "2 tools", "3 tools",
            "Tools Shown While Replying: keep the newest 1–3 tool calls expanded below the folded summary while the model is still working, or choose Fold All (0)."]
let locales = ["de", "es", "fil", "fr", "hr", "id", "ja", "ko", "ms", "pl", "pt-BR", "ro", "ru", "th", "tr", "zh-Hans", "zh-Hant"]
for k in keys {
    guard let r = catalog.range(of: "\n    \"\(k)\" : {") else { check("xcstrings has \"\(k)\"", false); continue }
    let next = catalog.range(of: "\n    \"", range: r.upperBound..<catalog.endIndex)?.lowerBound ?? catalog.endIndex
    let entry = catalog[r.upperBound..<next]
    let missing = locales.filter { !entry.contains("\"\($0)\" : {") }
    check("xcstrings \"\(k)\" has all 18 locales\(missing.isEmpty ? "" : " — missing \(missing)")", missing.isEmpty)
}
for k in ["Thinking process", "Ran 1 tool", "Running 1 tool"] {
    check("xcstrings has \"\(k)\"", catalog.contains("\n    \"\(k)\" : {") || catalog.contains("\"value\" : \"\(k)\""))
}
check("\"Thinking process\" is 思考过程 in both Chinese variants",
      catalog.range(of: "\n    \"Thinking process\" : {").map { r in
          let next = catalog.range(of: "\n    \"", range: r.upperBound..<catalog.endIndex)?.lowerBound ?? catalog.endIndex
          let entry = catalog[r.upperBound..<next]
          return entry.contains("\"value\" : \"思考过程\"") && entry.contains("\"value\" : \"思考過程\"")
      } ?? false)
check("English counts one call in the singular (plural variation on the existing key)",
      catalog.contains("\"one\" : {") && catalog.contains("\"value\" : \"Ran 1 tool\"")
      && blockView.contains("AppLocalized(\"Ran \\(toolCount) tools\")"))
check("the switch description never says 'default'",
      !keys[2].lowercased().contains("default"))
check("the group row uses the localized strings",
      blockView.contains("AppLocalized(\"Ran \\(toolCount) tools\")")
      && blockView.contains("AppLocalized(\"\\(failedCount) failed\")")
      && blockView.contains("AppLocalized(\"\\(cancelledCount) cancelled\")"))

print(failures == 0 ? "\n✅ ALL PASSED" : "\n❌ \(failures) FAILED")
exit(failures == 0 ? 0 : 1)
