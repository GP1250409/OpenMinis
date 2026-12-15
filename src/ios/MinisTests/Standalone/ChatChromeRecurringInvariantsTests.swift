// Recurring-area guards for the iOS chat chrome, week of 2026-09-16.
//
// Each section pins an invariant that was changed more than once this week, so
// the next edit cannot silently flip it back:
//
//   A. Status-bar scroll-to-top — ab61013a0 turned it OFF on the message list,
//      65acd11e3 turned it back ON (T-chat-statusbar-scrolltotop-mistap). The
//      settled contract: the message list stays eligible, every code-block
//      scroll view opts out, and the "..." mis-tap is handled by padding the
//      button's hit area (HitPaddedButton), not by disabling the gesture.
//   B. FloatingToolBar index math — 271633fb9 (T-toolbar-published-read-uaf)
//      moved it onto a plain `BlockFacts` snapshot and made `displayedBlock`
//      bounds-checked, because `displayedIdx` is -1 for an empty list.
//      `collapsedBar(now:)` still subscripts `toolBlocks[idx]` unchecked; that
//      is only safe because the bar is never built for an empty list. Pin both.
//   C. Transcript sheet over the tool sheet — 6ab57bec5
//      (T-agent-transcript-halfsheet): closing the transcript must NOT fire
//      `onTakeoverDone` (it would resume a browser-takeover continuation that
//      was never paused); closing the takeover browser still must.
//   D. FileProvider boot breaker — 0c9875798 (T-ios-fp-mac-bootcrash): the
//      appex stamps its OWN executable's mtime, which is not the main app's
//      generation. Pin that a successful boot still un-trips the app's breaker
//      even when the two stamps differ (the existing suite always uses one gen).
//
// Standalone: `swift ChatChromeRecurringInvariantsTests.swift`.

import Foundation

/// The chat page's sources, read as one text: AIChatView.swift (state and
/// `body`) first, then every other file under Views/Chat/AIChatView/ - the
/// old single AIChatView.swift was split into them.
func chatViewSource() -> String {
    let ios = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let dir = ios.appendingPathComponent("Views/Chat/AIChatView")
    let main = dir.appendingPathComponent("AIChatView.swift")
    let rest = (FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
        .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "AIChatView.swift" }
        .sorted { $0.path < $1.path }
    return ([main] + rest).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
}

var failures = 0
func check(_ label: String, _ ok: Bool) {
    if ok { print("  ✅ \(label)") } else { print("  ❌ \(label)"); failures += 1 }
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
func source(_ rel: String) -> String {
    var dir = URL(fileURLWithPath: root)
    for _ in 0..<7 {
        let p = dir.appendingPathComponent("src/ios/" + rel).path
        if let s = try? String(contentsOfFile: p, encoding: .utf8) { return s }
        dir = dir.deletingLastPathComponent()
    }
    print("  ⚠️  could not locate \(rel)")
    return ""
}
func slice(_ src: String, from start: String, maxLen: Int = 3000) -> String {
    guard let r = src.range(of: start) else { return "" }
    return String(src[r.lowerBound...].prefix(maxLen))
}
/// Strip `//` comments so a pin cannot be satisfied (or tripped) by prose.
func code(_ s: String) -> String {
    s.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
        if let r = line.range(of: "//") { return String(line[..<r.lowerBound]) }
        return String(line)
    }.joined(separator: "\n")
}

/// The markdown renderer module (Views/Chat/Markdown/, formerly the single file
/// SelectableMarkdownView.swift), read as one text with its files in path order.
func markdownModuleSource() -> String {
    var dir = URL(fileURLWithPath: root)
    for _ in 0..<7 {
        let module = dir.appendingPathComponent("src/ios/Views/Chat/Markdown")
        let files = (FileManager.default.enumerator(at: module, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.path < $1.path }
        if !files.isEmpty {
            return files.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
        }
        dir = dir.deletingLastPathComponent()
    }
    print("  ⚠️  could not locate Views/Chat/Markdown")
    return ""
}

let infra = code(source("Agent/MessageList/MessageListInfrastructure.swift"))
let markdown = code(markdownModuleSource())
let chatView = code(chatViewSource())
let toolSheet = code(source("Views/Chat/ToolLiveSheet.swift"))

// MARK: - A. scroll-to-top

print("\n▶️  A. status-bar scroll-to-top (ab61013a0 → 65acd11e3)")
check("the message list does NOT opt out of scrollsToTop",
      !infra.contains("collectionView.scrollsToTop = false"))
let codeBlockMake = slice(markdown, from: "final class CodeBlockAttachment", maxLen: 12000)
check("the code-block scroll view opts out (keeps the list the sole candidate)",
      codeBlockMake.contains("scrollView.scrollsToTop = false"))
check("the \"...\" button is a HitPaddedButton",
      chatView.contains("let button = HitPaddedButton(type: .system)"))

// Model of HitPaddedButton.point(inside:) — grows the hit box, never shrinks it.
func hitRect(w: Double, h: Double, min m: Double = 44) -> (x: Double, y: Double, w: Double, h: Double) {
    let dx = Swift.min(0, (w - m) / 2), dy = Swift.min(0, (h - m) / 2)
    return (dx, dy, w - 2 * dx, h - 2 * dy)
}
let small = hitRect(w: 14, h: 4)
check("a 14x4 glyph gets a 44x44 target", small.w == 44 && small.h == 44)
let big = hitRect(w: 60, h: 50)
check("a target already over 44pt is not shrunk", big.w == 60 && big.h == 50 && big.x == 0 && big.y == 0)
let padded = slice(chatView, from: "final class HitPaddedButton", maxLen: 600)
check("shipped padding uses min(0, …) so it only ever grows",
      padded.contains("min(0, (bounds.width - Self.minimumTouchSize) / 2)")
      && padded.contains("min(0, (bounds.height - Self.minimumTouchSize) / 2)"))

// MARK: - B. FloatingToolBar

print("\n▶️  B. FloatingToolBar index safety (271633fb9)")
// Model of displayedIdx's fallbacks: manual pick (count-checked) → followed →
// held → last active → count - 1.
func displayedIdx(count: Int, selected: Int?, lastActive: Int?) -> Int {
    if let s = selected, s < count { return s }
    if let a = lastActive { return a }
    return count - 1
}
var allInRange = true
for count in 1...6 {
    for sel in [nil, -0, 0, count - 1, count, count + 3] as [Int?] {
        for act in [nil, 0, count - 1] as [Int?] {
            let i = displayedIdx(count: count, selected: sel, lastActive: act)
            if !(0..<count).contains(i) { allInRange = false }
        }
    }
}
check("for any non-empty list displayedIdx is in range (incl. a stale manual pick)", allInRange)
check("for an empty list displayedIdx is -1 — callers MUST guard", displayedIdx(count: 0, selected: nil, lastActive: nil) == -1)

let host = slice(chatView, from: "var floatingToolPreview: some View {", maxLen: 700)
check("the bar is only built for a non-empty block list (what keeps collapsedBar's subscript safe)",
      host.contains("if !allToolBlocks.isEmpty {") && host.contains("FloatingToolBar(toolBlocks: allToolBlocks"))
check("FloatingToolBar.toolBlocks is an immutable value (no shrink between guard and body)",
      toolSheet.contains("struct FloatingToolBar: View {\n    let toolBlocks: [AssistantBlock]"))
check("displayedBlock stays bounds-checked",
      slice(toolSheet, from: "private var displayedBlock: AssistantBlock? {", maxLen: 200)
        .contains("guard toolBlocks.indices.contains(idx) else { return nil }"))
// The index math must read the snapshot, not the @Published fields.
for (name, start) in [("runningAgentIdx", "private var runningAgentIdx: Int? {"),
                      // [T-composer-typing-lag] now takes the render's single snapshot.
                      ("recentlyFinishedIdx", "private func recentlyFinishedIdx(in facts: [BlockFacts]) -> Int? {"),
                      ("agentActivity", "private var agentActivity: [UUID: String] {")] {
    let body = slice(toolSheet, from: start, maxLen: 600)
    let end = body.range(of: "\n    }\n").map { String(body[..<$0.upperBound]) } ?? body
    check("\(name) reads BlockFacts, not live @Published fields",
          // `info.toolStatus` is the child tracker's field, not a block's.
          (end.contains("blockFacts") || end.contains("in facts: [BlockFacts]")) && !end.contains("b.kind") && !end.contains("b.toolStatus")
            && !end.contains("toolBlocks") && !end.contains("Self.isActive("))
}

// MARK: - C. transcript sheet dismissal

print("\n▶️  C. transcript sheet dismissal (6ab57bec5)")
enum Sheet { case takeoverBrowser, linkPreview, agentTranscript }
func onDismissFiresTakeoverDone(_ closed: Sheet?) -> Bool {
    if case .agentTranscript = closed { return false }
    return true
}
check("closing the transcript does not resume a takeover", !onDismissFiresTakeoverDone(.agentTranscript))
check("closing the takeover browser still resumes it", onDismissFiresTakeoverDone(.takeoverBrowser))
let dismissSrc = slice(toolSheet, from: ".sheet(item: $activeSheet, onDismiss: {", maxLen: 500)
check("shipped onDismiss returns early for .agentTranscript before onTakeoverDone",
      dismissSrc.range(of: "if case .agentTranscript = closed { return }").map { g in
          dismissSrc.range(of: "onTakeoverDone?()").map { g.lowerBound < $0.lowerBound } ?? false
      } ?? false)
check("the transcript is stacked on the tool sheet, not via dismiss + notification",
      toolSheet.contains("activeSheet = .agentTranscript(HelperSheetTarget(id: childId, title: title))"))

// MARK: - D. FP breaker with differing app / appex generations

print("\n▶️  D. FileProvider breaker, appex stamp != app stamp (0c9875798)")
struct State { var generation: String; var pending: Int }
struct Breaker {
    var s: State?
    let threshold = 3
    mutating func attempt(_ gen: String) {
        let p = (s?.generation == gen ? (s?.pending ?? 0) : 0) + 1
        s = State(generation: gen, pending: p)
    }
    mutating func boot(_ gen: String) { s = State(generation: gen, pending: 0) }
    func withhold(_ gen: String) -> Bool {
        guard let s, s.generation == gen else { return false }
        return s.pending >= threshold
    }
}
let appGen = "2026-09-21T03:14:00Z", appexGen = "2026-09-21T03:14:02Z"
var b = Breaker()
b.attempt(appGen); b.attempt(appGen); b.attempt(appGen)
check("tripped after three unanswered registrations", b.withhold(appGen))
b.boot(appexGen)
check("an appex boot stamped with the APPEX's generation still un-trips the app", !b.withhold(appGen))
b.attempt(appGen)
check("…and counting restarts at 1 on the next launch", b.s?.pending == 1)

let ext = code(source("FileProvider/FileProviderExtension.swift"))
check("precondition: the appex stamps its own Bundle.main executable",
      ext.contains("let bundle = Bundle.main") && ext.contains("FileProviderBootHealth.recordSuccessfulBoot(generation: execStamp)"))

// MARK: - E. Fixed chat chrome: interactive pop ownership is UIKit's, not a timer
//
// e727b28 still armed a 1.6 s fallback when a Home<->Chat transition *began*,
// so a long swipe-back hold lost the fixed Chat row mid-drag, and the swipe-back
// itself was never recognised (UIKit only calls the pop hook when it commits).
// The settled contract: ownership starts from UIKit's own transition
// coordinator (or its pop gesture), lasts for the whole drag, ends on UIKit's
// completion, and a fallback may only run once no gesture and no transition is
// live — and a previous gesture's fallback may never restore under a new one.
print("\n▶️  E. Fixed chat chrome interactive-pop ownership")

let chromeSrc = source("Views/ContentView/Support/NagramSettingsChrome.swift")
let beginSrc = chromeSrc.components(separatedBy: "private func beginFixedChromeTransition(").dropFirst().first?
    .components(separatedBy: "private func refreshFixedChromeSuppression(").first ?? ""
let adoptSrc = slice(chromeSrc, from: "func adoptInFlightFixedChromeInteractivePop(", maxLen: 1800)
let fallbackSrc = slice(chromeSrc, from: "private func armFixedChromeFallback(", maxLen: 1600)
let finishSrc = slice(chromeSrc, from: "private func finishFixedChromeHandover(", maxLen: 2200)
let gestureSrc = slice(chromeSrc, from: "func fixedChromePopGesture(changed state:", maxLen: 1400)
// The fixed coordinator's hook is the last `handleStackTransition` in the file;
// matching its guard text keeps the check from pinning the backdrop attachment.
let fixedStackGuard = "if isFixedChromeTransition, fixedChromeIsDragging || nav.transitionCoordinator != nil {\n            refreshFixedChromeSuppression(in: nav)\n            return\n        }"

check("the fixed transition arms no fallback at begin while a drag may be live",
      !beginSrc.contains("now() + 1.6") && !beginSrc.contains("scheduleSafetyCap"))
check("an interactive transition defers the fallback to the release callback",
      beginSrc.contains("coordinator.notifyWhenInteractionChanges")
      && beginSrc.contains("self.armFixedChromeFallback(for: nav, delay: 0.65)"))
check("a non-interactive push keeps exactly one post-animation cap",
      beginSrc.contains("armFixedChromeFallback(for: nav, delay: 1.6)"))
check("the fallback refuses to run during a drag or a live transition",
      fallbackSrc.contains("!fixedChromeIsDragging") && fallbackSrc.contains("nav.transitionCoordinator == nil"))
check("a previous gesture's fallback cannot restore under a newer gesture",
      fallbackSrc.contains("fixedChromeGestureSession == session")
      && fallbackSrc.contains("self.fixedChromeIsDragging"))
check("…and a stale token cannot hand over at all",
      fallbackSrc.contains("self.fixedChromeToken == token"))
check("in-flight recognition comes from the real coordinator, interactive or becoming so",
      adoptSrc.contains("coordinator.isInteractive || coordinator.initiallyInteractive")
      && adoptSrc.contains("coordinator.viewController(forKey: .from)")
      && adoptSrc.contains("coordinator.viewController(forKey: .to)"))
check("…and it never depends on a Home<->Chat stack count",
      !adoptSrc.contains("viewControllers.count ==") && !adoptSrc.contains("previousCount")
      && !adoptSrc.contains("count == 2"))
check("…it requires the registered fixed chat row on the from side",
      adoptSrc.contains("NagramChatFixedChromeRegistry.host(for: fromVC)"))
check("layout passes adopt an in-flight swipe-back before anything treats it as resting chat",
      chromeSrc.range(of: "func syncDuringTransition(in nav: UINavigationController) {").map { g in
          let after = chromeSrc[g.upperBound...]
          guard let call = after.range(of: "adoptInFlightFixedChromeInteractivePop(in: nav)") else { return false }
          let head = after[..<call.lowerBound]
          return !head.contains("activePlatterView") && !head.contains("if let restingHost")
      } ?? false)
check("repeated begin calls for the same transition are idempotent",
      beginSrc.contains("fixedChromeBoundCoordinator === coordinator")
      && beginSrc.contains("refreshFixedChromeSuppression(in: nav)"))
check("a stack hook fired mid-flight never retires the owner",
      chromeSrc.contains(fixedStackGuard)
      && chromeSrc.contains("must refresh suppression, never retire the"))
check("the pop gesture is observed passively (a target, never a delegate swap)",
      chromeSrc.contains("addTarget(observer, action:" )
      && !chromeSrc.contains("interactivePopGestureRecognizer?.delegate")
      && gestureSrc.contains("case .ended, .cancelled, .failed:"))
check("a finished push keeps Home's items suppressed under the fixed Chat row",
      finishSrc.contains("if leavesChat {") && finishSrc.contains("} else {")
      && finishSrc.contains("hideHomeBarButtons(in: nav.navigationBar)"))

// Timeline model of those guards: a hold longer than the old cap keeps the row,
// the release decides, and a new gesture invalidates the older fallback.
struct FixedChromeOwnershipModel {
    var isTransition = false
    var isDragging = false
    var session = 0
    var token = 0
    var fallbackToken: Int?

    mutating func beginOwnership() { token += 1; isTransition = true; fallbackToken = nil }
    mutating func gestureBegan() { session += 1; isDragging = true; fallbackToken = nil }
    mutating func gestureEnded(transitionLive: Bool) {
        isDragging = false
        guard isTransition, !transitionLive else { return }
        fallbackToken = token
    }
    /// Returns the commit decision a fallback would apply, nil when it must not run.
    func fallbackFires(session firedSession: Int, transitionLive: Bool, topIsChat: Bool) -> Bool? {
        guard isTransition, !isDragging, !transitionLive, firedSession == session else { return nil }
        return !topIsChat
    }
    mutating func uikitCompletion(committed: Bool) { isTransition = false; fallbackToken = nil; isDragging = false }
}

var model = FixedChromeOwnershipModel()
model.beginOwnership()
model.gestureBegan()
check("a 1.6 s hold keeps ownership (nothing is armed while dragging)", model.fallbackToken == nil && model.isTransition)
model.gestureEnded(transitionLive: true)
check("the release itself does not hand over while UIKit is still settling", model.fallbackToken == nil)
check("a fallback cannot fire during the live settle",
      model.fallbackFires(session: model.session, transitionLive: true, topIsChat: true) == nil)
model.uikitCompletion(committed: false)
check("UIKit's cancellation completion keeps the Chat row", model.isTransition == false)
model.beginOwnership()
model.gestureBegan()
let staleSession = model.session
model.gestureEnded(transitionLive: false)
check("a new gesture discards the older session's fallback",
      model.fallbackFires(session: staleSession - 1, transitionLive: false, topIsChat: true) == nil)
check("…and the current session resolves it once, from the actual top",
      model.fallbackFires(session: model.session, transitionLive: false, topIsChat: true) == false)

// F. Fixed-row confirmed-release morph (Chat -> Home, eac72d8 follow-up).
//    The bar must stay stationary while the finger drags and morph in place
//    only on a confirmed release (Nagram `endInteraction`, L662-679), with one
//    visual owner throughout: the row hidden exactly while the renderer draws.
let morphSrc = slice(chromeSrc, from: "private func startFixedChromeReleaseMorph(", maxLen: 3600)
let fixedSideSrc = slice(chromeSrc, from: "private func buildFixedChatSide(", maxLen: 4600)
let stopSrc = slice(chromeSrc, from: "private func stopFixedChromeReleaseMorph(", maxLen: 600)
let releaseBranch = slice(beginSrc, from: "if !context.isCancelled {", maxLen: 900)
let rendererOrder = slice(chromeSrc, from: "func beginTransition(isInteractive: Bool, toTop: Bool) {", maxLen: 900)

check("both accepted pop styles commit the shared renderer, never on cancel",
      releaseBranch.contains("self.commitFixedChromePop(in: nav, fromDrag: true)")
      && beginSrc.contains("commitFixedChromePop(in: nav, fromDrag: false)")
      && !slice(beginSrc, from: "coordinator.animate(alongsideTransition: nil)", maxLen: 500)
            .contains("startFixedChromeReleaseMorph"))
check("the renderer's from-side is the top side when toTop is false",
      rendererOrder.contains("fromSideKind = toTop ? .bottom : .top"))
check("sides are bottom = Home, top = Chat (never reversed)",
      morphSrc.contains("morph.setSides(bottom: homeSide, top: chatSide)")
      && morphSrc.contains("beginTransition(isInteractive: true, toTop: false)")
      && morphSrc.contains("endInteraction(towardTop: false)"))
check("only a pop release morphs (a push keeps its row)",
      morphSrc.contains("isFixedChromeTransition, fixedChromeIsPopping"))
check("title geometry is the public measurement, and ambiguous shapes are refused",
      fixedSideSrc.contains("hosting.sizeThatFits(in: CGSize(width: maxTitleWidth, height: diameter))")
      && fixedSideSrc.contains("guard fitted.width < maxTitleWidth - 1.0 else { return nil }")
      && fixedSideSrc.contains("APPROXIMATE"))
check("no animation without real title content: it falls back, never two layers",
      morphSrc.contains("let chatSide = buildFixedChatSide(from: host, in: nav) else { return false }")
      && fixedSideSrc.contains("guard let titleBuilder = host.titleContentBuilder else { return nil }"))
check("the outgoing title pill carries the page's own content, glass suppressed",
      source("Views/Chat/AIChatView/Toolbar/ChatFixedChromeHost.swift")
        .contains("nagramSuppressGlassSurface, true"))
check("the row is hidden in the same transaction the morph becomes visible",
      morphSrc.contains("host.isHidden = true") && morphSrc.contains("CATransaction.setDisableActions(true)"))
check("suppression can never un-hide the row under a live morph",
      chromeSrc.contains("host.isHidden = fixedChromeReleaseMorphView != nil")
      && chromeSrc.contains("fixedChromePopBarOriginalAlpha == nil"))
check("completion stops the morph inside the ownership transaction",
      finishSrc.contains("stopFixedChromeReleaseMorph()")
      && finishSrc.contains("CATransaction.begin()\n        CATransaction.setDisableActions(true)\n        // Clear transient visuals"))
check("a leftover morph is retired by the next transition",
      beginSrc.contains("stopFixedChromeReleaseMorph()") && beginSrc.contains("restoreFixedChromePopBar(in: nav, showingHome: false)"))
let disposalSrc = slice(chromeSrc, from: "private func scheduleFixedChromeReleaseMorphDisposal(", maxLen: 900)
check("retirement clears visibility/ownership now and hides the morph",
      stopSrc.contains("morph.isHidden = true") && stopSrc.contains("fixedChromeReleaseMorphView = nil"))
check("the hosting-controller title is torn down only on the next main turn, retained until then",
      disposalSrc.contains("DispatchQueue.main.async")
      && disposalSrc.contains("withExtendedLifetime(titleHosting)")
      && disposalSrc.contains("morph.stopAndClear()")
      && disposalSrc.contains("morph.removeFromSuperview()"))

// G. Home plain title reveal on an interactive Chat -> Home pop.
//
// During a fixed-chrome pop Home's bar is suppressed for the whole drag, so the
// arriving Home pane used to show no title until UIKit's completion drew it in
// one frame. The reveal is Nagram's `NavigationBarTransitionLayer.liftedLayout`
// rule (L136-159) for exactly one piece of chrome: a plain, non-touchable title
// riding Home's screen, clipped to the revealed part of Home, started only for
// an interactive pop and retired inside UIKit's completion transaction.
let tapHost = source("Views/Chat/AIChatView/Toolbar/ChatFixedChromeHost.swift")
check("the fixed Back action has no speculative title cut or timer",
      tapHost.contains("onBack: onBack,")
      && !tapHost.contains("performBackAction") && !tapHost.contains("fadeTitleExitOut")
      && !tapHost.contains("titleExitMask"))

let speechControl = source("Views/Chat/Voice/SpeechPlayerControl.swift")
let speechControls = slice(speechControl, from: "private var controlsCapsule:", maxLen: 4600)
let voiceState = source("Providers/Voice/VoiceProviderResolver.swift")
check("expanded speech close is a child button with a full target, not consumed by the drag",
      speechControls.contains("state.disable()")
      && speechControls.contains(".frame(width: 44, height: 44)")
      && speechControls.contains(".simultaneousGesture(dragGesture)"))
check("speech close stops output even if there is no active chat controller",
      voiceState.contains("activeController?.silenceCurrentTurn()\n        activeController?.disableSpeech(resetSpeed: false)")
      && voiceState.contains("if activeController == nil { stop() }\n        isEnabled = false")
      && voiceState.contains("else { VoiceOutputPlayer.shared.stopAll() }"))

print("\n▶️  G. Home plain-title reveal on an interactive pop")

let hostSrc = source("Views/Chat/AIChatView/Toolbar/ChatFixedChromeHost.swift")
let geometrySrc = slice(hostSrc, from: "enum NagramHomePlainTitleRevealGeometry {", maxLen: 2600)
let revealViewSrc = slice(hostSrc, from: "final class NagramHomePlainTitleRevealView: UIView {", maxLen: 3200)
let titleStartSrc = slice(chromeSrc, from: "private func startFixedChromeHomeTitleReveal(", maxLen: 4200)
let titleStepSrc = slice(chromeSrc, from: "private func fixedChromeHomeTitleStep(", maxLen: 1500)
let titleStopSrc = slice(chromeSrc, from: "private func stopFixedChromeHomeTitleReveal(", maxLen: 1250)
let titleCaptureSrc = slice(chromeSrc, from: "private func captureHomePlainTitle(", maxLen: 2200)
let titleTextSrc = slice(chromeSrc, from: "private func homePlainTitleText(", maxLen: 1900)
let titleRectSrc = slice(chromeSrc, from: "private func centredHomePlainTitleRect(", maxLen: 1800)
let commitSrc = slice(chromeSrc, from: "private func commitFixedChromePop(", maxLen: 1900)
check("the title is prepared for both pop styles, never a push",
      beginSrc.contains("if isPush {")
      && beginSrc.contains("startFixedChromeHomeTitleReveal(in: nav, coordinator: coordinator)"))
check("a committed pop places Home's title at rest without a second animation",
      commitSrc.contains("reveal.apply(clip: navView.bounds, titleRect: reveal.restingTitleRect)")
      && commitSrc.contains("reveal.alpha = 0") && !commitSrc.contains("UIView.animate"))
check("…and the starter itself is gated to a live pop",
      titleStartSrc.contains("isFixedChromeTransition,")
      && titleStartSrc.contains("fixedChromeIsPopping,")
      && titleStartSrc.contains("NagramChatFixedChromeSettings.isEnabledNow"))
check("Reduce Motion keeps the native hand-over (no pane to clip against)",
      titleStartSrc.contains("UIAccessibility.isReduceMotionEnabled"))
check("the native bar and its buttons are never unsuppressed by the reveal",
      titleStartSrc.contains("insertSubview(reveal, belowSubview: nav.navigationBar)")
      && !titleStartSrc.contains("navigationBar.alpha")
      && !titleStartSrc.contains("restoreHomeBarButtons")
      && !titleStepSrc.contains("navigationBar.alpha"))
check("the surface takes no touches and overrides no hitTest",
      revealViewSrc.contains("isUserInteractionEnabled = false")
      && !revealViewSrc.contains("hitTest")
      && !titleStepSrc.contains("hitTest"))
check("it is chrome only: not a second accessibility title",
      revealViewSrc.contains("isAccessibilityElement = false")
      && revealViewSrc.contains("accessibilityElementsHidden = true"))
check("geometry is Nagram's liftedLayout bottom-range rule, on real rects",
      geometrySrc.contains("if chat.minX >= visible.minX {")
      && geometrySrc.contains("maxX = min(maxX, chat.minX)")
      && geometrySrc.contains("minX = max(minX, chat.maxX)")
      && geometrySrc.contains("home.intersection(container)"))
check("the title rides Home's screen origin and lands on its native rect",
      geometrySrc.contains("restingTitle.minX + home.minX")
      && geometrySrc.contains("restingTitle.minY + home.minY"))
check("the title is clipped to the revealed Home pane",
      revealViewSrc.contains("clipView.clipsToBounds = true")
      && revealViewSrc.contains("NagramHomePlainTitleRevealGeometry.titleRect(titleRect, inClip: clip)")
      && revealViewSrc.contains("isHidden = !shows"))
check("its frames never animate on top of the pages' own motion",
      revealViewSrc.contains("CATransaction.setDisableActions(true)"))
check("the home title is captured from Home only, never from a Chat item",
      titleCaptureSrc.contains("top === nav.viewControllers.first")
      && titleCaptureSrc.contains("NagramChatFixedChromeRegistry.host(for: top) == nil"))
check("the native title rect comes from the bar's own item, no view-tree scan",
      titleCaptureSrc.contains("bar.topItem?.titleView")
      && titleCaptureSrc.contains("titleView.convert(titleView.bounds, to: bar)")
      && !titleCaptureSrc.contains("subviews"))
check("the string is the native item's title, else the app display name (default \"Minis\")",
      titleTextSrc.contains("CFBundleDisplayName")
      && titleTextSrc.contains("topItem?.titleView?.accessibilityLabel")
      && titleTextSrc.contains("\"Minis\""))
check("…with no session/agent dependency (the UIKit fixture compiles this layer alone)",
      !titleTextSrc.contains("SoulStore")
      && !chromeSrc.contains("SoulStore.cachedMetadata"))
check("a cold launch straight into Chat still gets the bar's own inline rect",
      titleRectSrc.contains("NagramHomePlainTitleMetrics.contentBandHeight")
      && titleRectSrc.contains("restingSafeTop(in: nav)"))
check("presentation geometry follows a release settle too",
      chromeSrc.contains("private func presentationRect(of view: UIView, in container: UIView) -> CGRect")
      && chromeSrc.contains("presentation.convert(presentation.bounds, to: container.layer)"))
check("the display link ticks only while the pop is live, in tracking mode",
      titleStartSrc.contains("CADisplayLink(target: target, selector:")
      && titleStartSrc.contains("link.add(to: .main, forMode: .common)")
      && titleStepSrc.contains("stopFixedChromeHomeTitleReveal()"))
check("cleanup invalidates the link and clears ownership",
      titleStopSrc.contains("fixedChromeHomeTitleLink?.invalidate()")
      && titleStopSrc.contains("fixedChromeHomeTitleLink = nil")
      && titleStopSrc.contains("fixedChromeHomeTitleReveal = nil"))
check("a paused drag does not expire by wall time and a new transition clears it",
      !titleStartSrc.contains("deadline:")
      && chromeSrc.contains("stopFixedChromeHomeTitleReveal()\n        finishHandover()"))
check("only committed pops start the center fade, driven by one sampled settle",
      commitSrc.contains("fixedChromeReleaseChatWidth = width")
      && chromeSrc.contains("morph.setOutgoingCenterOpacity(handoff.chat)")
      && chromeSrc.contains("reveal.alpha = handoff.home")
      && !chromeSrc.contains("host.setTitleExitOpacity"))
let restoreBarSrc = slice(chromeSrc, from: "private func restoreFixedChromePopBar(", maxLen: 650)
check("the exact parent suppressed during pop is restored, not its children",
      restoreBarSrc.contains("bar.alpha = showingHome ? 1.0 : originalAlpha")
      && restoreBarSrc.contains("fixedChromePopBarOriginalAlpha = nil")
      && !chromeSrc.contains("suppressHomeBarContent") && !chromeSrc.contains("restoreHomeBarContent"))
check("fallback relinquishes the title and parent suppression together",
      commitSrc.contains("stopFixedChromeHomeTitleReveal()\n            restoreFixedChromePopBar(in: nav, showingHome: true)"))
check("completion retires both transient surfaces BEFORE Home's real bar returns",
      finishSrc.contains("stopFixedChromeHomeTitleReveal()\n        stopFixedChromeReleaseMorph()\n        restoreFixedChromePopBar(in: nav, showingHome: leavesChat)")
      && !finishSrc.contains("UIView.animate") && !finishSrc.contains("crossFade"))
check("cancellation takes the same path (one stop, no branch of its own)",
      !finishSrc.contains("if committed { stopFixedChromeHomeTitleReveal()"))
check("a leftover reveal is retired by the next transition",
      beginSrc.contains("stopFixedChromeHomeTitleReveal()\n        restoreFixedChromePopBar(in: nav, showingHome: false)"))
check("the platter hand-over retires it too (Home's bar returns there)",
      chromeSrc.contains("// This path restores Home's bar too: the plain title must leave first.\n        stopFixedChromeHomeTitleReveal()"))

// The same rule, executed: a mirrored model (the app code is the source of
// truth; the pins above keep the two from drifting apart).
enum HomeTitleGeometryModel {
    static let screen = CGRect(x: 0, y: 0, width: 390, height: 844)

    static func revealedRect(home: CGRect, chat: CGRect?) -> CGRect {
        let container = screen
        guard home.width > 0, home.height > 0, container.width > 0, container.height > 0 else { return .zero }
        let visible = home.intersection(container)
        guard !visible.isNull, visible.width > 0, visible.height > 0 else { return .zero }
        guard let chat, chat.width > 0, !chat.isNull else { return visible }
        var minX = visible.minX
        var maxX = visible.maxX
        if chat.minX >= visible.minX {
            maxX = min(maxX, chat.minX)
        } else {
            minX = max(minX, chat.maxX)
        }
        let width = maxX - minX
        guard width > 0 else { return .zero }
        return CGRect(x: minX, y: visible.minY, width: width, height: visible.height)
    }

    static func titleRect(resting: CGRect, home: CGRect) -> CGRect {
        CGRect(x: resting.minX + home.minX, y: resting.minY + home.minY,
               width: resting.width, height: resting.height)
    }
}

// Native inline rect for a 44pt band under a 47pt status area.
let nativeTitle = CGRect(x: 195 - 40, y: 47 + 22 - 12, width: 80, height: 24)
let homeAtRest = CGRect(x: 0, y: 0, width: 390, height: 844)
let chatAtRest = CGRect(x: 0, y: 0, width: 390, height: 844)
let homeMid = CGRect(x: -137, y: 0, width: 390, height: 844)
let chatMid = CGRect(x: 253, y: 0, width: 390, height: 844)

check("before the drag nothing is revealed (the Chat page still covers Home)",
      HomeTitleGeometryModel.revealedRect(home: CGRect(x: -390, y: 0, width: 390, height: 844), chat: chatAtRest) == .zero)
check("at rest (a stray tick) the clip is Home itself, title on its native rect",
      HomeTitleGeometryModel.revealedRect(home: homeAtRest, chat: nil) == homeAtRest
      && HomeTitleGeometryModel.titleRect(resting: nativeTitle, home: homeAtRest) == nativeTitle)
check("mid-drag the clip is the revealed Home pane, cut at the Chat edge",
      HomeTitleGeometryModel.revealedRect(home: homeMid, chat: chatMid)
        == CGRect(x: 0, y: 0, width: 253, height: 844))
let titleMid = HomeTitleGeometryModel.titleRect(resting: nativeTitle, home: homeMid)
check("…and the title rides Home's origin (it slides in with the page)",
      titleMid.minX == nativeTitle.minX - 137 && titleMid.minY == nativeTitle.minY)
check("…so it is inside the revealed pane, never ahead of Home",
      titleMid.minX >= 0 && titleMid.maxX <= 253)
check("a partially revealed pane clips the title instead of moving it",
      HomeTitleGeometryModel.revealedRect(home: homeMid, chat: CGRect(x: 100, y: 0, width: 390, height: 844))
        == CGRect(x: 0, y: 0, width: 100, height: 844))
check("the settled end is the native rect, frame for frame",
      HomeTitleGeometryModel.revealedRect(home: homeAtRest, chat: CGRect(x: 390, y: 0, width: 390, height: 844)) == homeAtRest
      && HomeTitleGeometryModel.titleRect(resting: nativeTitle, home: homeAtRest) == nativeTitle)
check("RTL mirrors through the same rule (Home arrives from the right)",
      HomeTitleGeometryModel.revealedRect(home: CGRect(x: 137, y: 0, width: 390, height: 844),
                                          chat: CGRect(x: -253, y: 0, width: 390, height: 844))
        == CGRect(x: 137, y: 0, width: 253, height: 844))
check("a cross-fade (both pages at rest, no slide) reveals nothing",
      HomeTitleGeometryModel.revealedRect(home: homeAtRest, chat: chatAtRest) == .zero)
check("zero-width clips draw nothing, not a title at the edge",
      !NagramHomePlainTitleRevealGeometryMirror.revealsAnything(.zero)
      && NagramHomePlainTitleRevealGeometryMirror.revealsAnything(CGRect(x: 0, y: 0, width: 2, height: 844)))

enum NagramHomePlainTitleRevealGeometryMirror {
    static func revealsAnything(_ clip: CGRect, minimumWidth: CGFloat = 0.5) -> Bool {
        clip.width >= minimumWidth && clip.height >= 0.5
    }
}

print(failures == 0 ? "\n✅ ALL PASS" : "\n❌ \(failures) FAILED")
exit(failures == 0 ? 0 : 1)
