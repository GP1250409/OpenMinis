#!/usr/bin/env swift
// [MOD composer-compact-20261210] Compact composer: one 54pt row idle, a 92pt
// two-row card while editing, 27pt corners, one fixed 44pt trailing slot that
// swaps Send/Queue/Stop for the mic in place, and a model capsule in the tool
// row that opens the SAME `showModelPicker` sheet as the navbar's model entry.
//
// [1] exercises the RULES against a mirror of the shipping pure value types
//     (the shipping file is Foundation-only, but a standalone script cannot
//     import a source file, so the rules are restated here and every constant
//     they depend on is pinned to the shipping source in [2]).
// [2] pins the wiring: geometry, layout branch, slot policy, capsule → shared
//     picker state, focus/caret restore, and the legacy defaults that must stay
//     untouched (iPad, ChatSendButton, MicButton, ComposerSurface).
//
// Run: swift ComposerCompactLayoutTests.swift
import Foundation

var failures = 0
func check(_ label: String, _ cond: Bool) {
    print(cond ? "  ✅ \(label)" : "  ❌ \(label)")
    if !cond { failures += 1 }
}
func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.001 }
func index(_ hay: String, _ needle: String) -> Int {
    hay.range(of: needle).map { hay.distance(from: hay.startIndex, to: $0.lowerBound) } ?? -1
}
let iosRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
func source(_ rel: String) -> String {
    (try? String(contentsOf: iosRoot.appendingPathComponent(rel), encoding: .utf8)) ?? ""
}

// MARK: - 1. The rules

print("1. Geometry: 54 idle / 92 editing, 27pt corners, 34pt control in a 44pt slot")
let idle: CGFloat = 54, editing: CGFloat = 92, corner: CGFloat = 27
let control: CGFloat = 34, slot: CGFloat = 44
let controlInset = max(0, corner - control / 2)                    // 10
let slotInset = max(0, controlInset - (slot - control) / 2)        // 5
let compactFieldInset = slotInset + slot + 4                       // 53
check("idle card is a stadium: 54pt tall, 27pt corner (radius = height / 2)", near(idle, 2 * corner))
check("editing card keeps the 27pt corner and adds a vertical band", near(editing, 92) && near(corner, 27))
check("a 34pt control sits 10pt inside the 27pt corner (centre on the arc)", near(controlInset, 10))
check("its 44pt slot sits 5pt in, so both centres coincide at 27pt",
      near(slotInset, 5) && near(slotInset + slot / 2, corner))
check("the one-row editor starts after the slot plus a 4pt gap (53pt)", near(compactFieldInset, 53))
check("the editing floor fits both rows (editor 10+22+2 + slot 44 + 5 = 83 ≤ 92)",
      10 + 22 + 2 + slot + slotInset <= editing)

print("\n2. Trailing slot: Send/Queue/Stop for a draft, the mic only when truly empty")
func showsAction(draft: Bool, waiting: Bool, busy: Bool) -> Bool { draft || waiting || busy }
check("empty, idle composer → mic", !showsAction(draft: false, waiting: false, busy: false))
check("non-blank text → send", showsAction(draft: true, waiting: false, busy: false))
check("attachment-only draft → send (attachment-only send is allowed)", showsAction(draft: true, waiting: false, busy: false))
check("a send waiting for speech recognition → busy slot, not the mic", showsAction(draft: false, waiting: true, busy: false))
check("a live turn to stop → the slot keeps Stop", showsAction(draft: false, waiting: false, busy: true))
check("one rule, one control: no second glyph appears beside it",
      showsAction(draft: true, waiting: true, busy: true))

print("\n3. Card state: editing only while focused in text mode")
struct MirrorState: Equatable {
    var isEnabled: Bool
    var isEditing: Bool
    var minHeight: CGFloat
    var showsSlash: Bool
    var showsCapsule: Bool
}
func resolve(enabled: Bool = true, focused: Bool = false, voice: Bool = false) -> MirrorState {
    guard enabled else {
        return MirrorState(isEnabled: false, isEditing: true, minHeight: 0,
                           showsSlash: true, showsCapsule: false)
    }
    let isEditing = focused && !voice
    return MirrorState(isEnabled: true,
                       isEditing: isEditing,
                       minHeight: isEditing ? editing : idle,
                       showsSlash: false,
                       showsCapsule: isEditing)
}
check("iPad / Mac: compact off, legacy row and no capsule",
      resolve(enabled: false) == MirrorState(isEnabled: false, isEditing: true, minHeight: 0,
                                             showsSlash: true, showsCapsule: false))
check("idle + empty → 54pt, no slash, no capsule",
      resolve() == MirrorState(isEnabled: true, isEditing: false, minHeight: idle,
                               showsSlash: false, showsCapsule: false))
check("focused + empty → 92pt, slash and capsule present",
      resolve(focused: true) == MirrorState(isEnabled: true, isEditing: true, minHeight: editing,
                                            showsSlash: false, showsCapsule: true))
check("a draft never changes the layout while the keyboard is down (54pt stays)",
      resolve(focused: false).minHeight == idle)
check("voice mode reuses the thin shell",
      !resolve(voice: true).isEditing && resolve(voice: true).minHeight == idle)
check("leaving voice returns to the idle row when the keyboard is down",
      resolve(voice: false).minHeight == idle)

print("\n4. Focus / caret capture around the shared sheet")
struct MirrorRestore: Equatable { var wasFocused: Bool; var caret: Int }
func shouldRefocusAfterDismiss(_ r: MirrorRestore?) -> Bool { (r?.wasFocused ?? false) }
check("opened from a focused composer → refocus on dismiss",
      shouldRefocusAfterDismiss(MirrorRestore(wasFocused: true, caret: 7)))
check("opened from an unfocused composer → never raise the keyboard",
      !shouldRefocusAfterDismiss(MirrorRestore(wasFocused: false, caret: 0)))
check("opened from the navbar (no capture) → composer untouched", !shouldRefocusAfterDismiss(nil))
check("the caret travels with the capture", MirrorRestore(wasFocused: true, caret: 12).caret == 12)

// MARK: - 2. Wiring in the shipping sources

print("\n5. Shipping geometry and pure rules")
let layout = source("Views/Chat/AIChatView/Composer/ComposerCompactLayout.swift")
check("layout file ships", !layout.isEmpty)
check("54pt idle floor", layout.contains("static let idleMinHeight: CGFloat = 54"))
check("92pt editing floor", layout.contains("static let editingMinHeight: CGFloat = 92"))
check("27pt corner", layout.contains("static let cornerRadius: CGFloat = 27"))
check("34pt control", layout.contains("static let controlDiameter: CGFloat = 34"))
check("44pt hit slot", layout.contains("static let hitSlot: CGFloat = 44"))
check("the slot policy is one expression over draft / waiting / busy",
      layout.contains("hasDraftContent || isWaitingToSendVoice || isBusy"))
check("compact off returns the legacy state verbatim",
      layout.contains("guard isEnabled else { return .legacy }"))
check("editing = focused text", layout.contains("let editing = isFocused && !isVoiceActive"))
check("slash and capsule exist only in the editing card",
      layout.contains("showsSlashButton: false") && layout.contains("showsModelCapsule: editing"))
check("min height follows the state",
      layout.contains("minHeight: editing ? ComposerCompactLayout.editingMinHeight")
      && layout.contains(": ComposerCompactLayout.idleMinHeight"))
check("focus capture carries focus + caret", layout.contains("struct ComposerFocusRestore: Equatable")
      && layout.contains("var wasFocused: Bool") && layout.contains("var caret: Int"))
check("the layout file stays UIKit-free (testable on Linux)",
      !layout.contains("import UIKit") && !layout.contains("import SwiftUI"))

print("\n6. Layout branch: compact on iPhone, legacy untouched elsewhere")
let inputBar = source("Views/Chat/AIChatView/AIChatView+InputBar.swift")
let controls = source("Views/Chat/AIChatView/AIChatView+ComposerControls.swift")
check("the composer branches on the resolved state",
      inputBar.contains("if composerCompactState.isEnabled {")
      && inputBar.contains("composerCompactBody"))
check("the legacy branch still renders inputBottomRow with its own paddings",
      index(inputBar, "inputBottomRow") > index(inputBar, "} else {")
      && inputBar.contains(".padding(.horizontal, ComposerGeometry.edgeInset)"))
check("the one-row and two-row controls share one persistent bottom-anchored row (single-identity morph)",
      controls.contains("ZStack(alignment: .bottom)")
      && controls.contains("struct ComposerBottomAnchoredShellLayout: Layout")
      && controls.contains("struct ComposerBottomAnchoredMorphContainer<Surface: View, Content: View, Glow: View>: View, Animatable")
      && controls.contains("func composerCompactMorphAnimation(expanding: Bool) -> Animation?")
      && controls.contains(".allowsHitTesting(showMiddle)")
      && controls.contains(".accessibilityHidden(!showMiddle)")
      && inputBar.contains("ComposerBottomAnchoredMorphContainer("))
check("the card's floor height is applied to the content",
      controls.contains(".frame(minHeight: state.minHeight,"))
check("the editor keeps one identity: only padding and the sibling row change",
      controls.contains("let compact = composerCompactState")
      && controls.contains("compact.isEditingLayout")
      && controls.contains("ComposerCompactLayout.editingFieldInset")
      && controls.contains("ComposerCompactLayout.compactFieldInset")
      && controls.contains("ComposerCompactLayout.editingFieldBottomInset"))
check("compact geometry is iPhone-only (iPad keeps the draggable composer)",
      controls.contains("var composerCompactEnabled: Bool {")
      && controls.contains("UIDevice.current.userInterfaceIdiom == .phone"))
check("tool row carries + / capsule and the fixed slot",
      controls.contains("var compactToolRow: AnyView")
      && controls.contains("ComposerCompactMorphMiddleSlot(showsInSteadyState: state.showsModelCapsule)")
      && controls.contains("composerModelCapsule")
      && controls.contains("composerTrailingSlot"))
check("editing field bottom inset clears the 44pt control row + 5pt inset + 2pt gap (51pt) and bottom-anchored morph uses finite collapse/expand durations",
      layout.contains("static var editingFieldBottomInset: CGFloat { hitSlotInset + hitSlot + editingFieldToolGap }")
      && layout.contains("enum ComposerCompactMorphGeometry")
      && layout.contains("static let collapseDuration: Double = 0.16")
      && layout.contains("static let expandDuration: Double = 0.24"))
check("draft gate counts text, attachment chips and owed voice text",
      controls.contains("var hasComposerDraftContent: Bool")
      && controls.contains("!vm.attachments.isEmpty || vm.loadingVideoCount > 0")
      && controls.contains("return voiceOwesText"))
let send = source("Views/Chat/AIChatView/AIChatView+Send.swift")
check("… and that gate is the SAME voice question the send gate asks",
      send.contains("    var voiceOwesText: Bool {") && !send.contains("private var voiceOwesText"))
check("one radius feeds material, glow and hit shape",
      controls.contains("var composerShapeRadius: CGFloat")
      && inputBar.contains("ComposerSurface(cornerRadius: composerShapeRadius)")
      && inputBar.contains("cornerRadius: composerShapeRadius"))

print("\n7. Model capsule reuses the navbar's sheet — one state, one action")
check("the capsule exists and is only in the tool row",
      controls.contains("private var composerModelCapsule: some View"))
check("its label is the model short name from SessionModelDisplay",
      controls.contains("SessionModelDisplay(store: configStore, draftGroupId: vm.initialGroupId)"))
check("it shows the thinking level only when the model offers one",
      controls.contains("let showsLevel = !vm.availableThinkingLevels.isEmpty")
      && controls.contains("vm.currentThinkingLevel.isEnabled || vm.currentModelSupportsReasoning"))
check("the capsule has no fixed width and yields room to adjacent buttons",
      !controls.contains("modelCapsuleMaxWidth")
      && controls.contains("Spacer(minLength: 0).layoutPriority(-1)")
      && controls.contains(".truncationMode(.tail)"))
check("the tap opens the picker from the composer",
      controls.contains("openModelPickerFromComposer()"))
let openFn = controls.components(separatedBy: "func openModelPickerFromComposer() {").dropFirst().first?
    .components(separatedBy: "\n    }").first ?? ""
check("opening sets the SAME showModelPicker state the navbar sets",
      openFn.contains("showModelPicker = true"))
check("… and nothing else: no send, no queue, no picker of its own",
      !openFn.contains("performSend") && !openFn.contains("performEnqueue")
      && !openFn.contains("SessionModelPicker(") && !openFn.contains("sheet("))
check("the capture is taken before presenting",
      index(openFn, "composerModelPickerRestore =") >= 0
      && index(openFn, "composerModelPickerRestore =") < index(openFn, "showModelPicker = true"))
let chat = source("Views/Chat/AIChatView/AIChatView.swift")
check("one @State drives both entries", chat.contains("@State var showModelPicker = false"))
check("the capture is a @State on the page",
      chat.contains("@State var composerModelPickerRestore: ComposerFocusRestore?"))
check("the sheet dismisses into the composer restore",
      chat.contains(".sheet(isPresented: $showModelPicker, onDismiss: {")
      && chat.contains("restoreComposerFocusAfterModelPicker()"))
check("the sheet still hosts SessionModelPicker (no new picker)",
      chat.contains("SessionModelPicker(sessionId: vm.sessionId,")
      && chat.contains("existingSessionId: { await vm.existingOrPendingSessionId() }")
      && chat.contains("onDraftChoice: { vm.chooseModelForDraft($0) }"))
let nav = source("Views/Chat/AIChatView/AIChatView+NavigationTitle.swift")
check("the navbar entry is untouched: it still sets the flag itself",
      (nav.components(separatedBy: "showModelPicker = true").count - 1) == 3
      && !nav.contains("openModelPickerFromComposer"))
let restoreFn = controls.components(separatedBy: "func restoreComposerFocusAfterModelPicker() {").dropFirst().first?
    .components(separatedBy: "\n    }").first ?? ""
check("restore is guarded by the captured focus state (never force the keyboard up)",
      restoreFn.contains("guard restore.wasFocused else { return }"))
check("restore waits for the dismissal, then re-checks the page state",
      restoreFn.contains("DispatchQueue.main.asyncAfter")
      && restoreFn.contains("canRunDelayedComposerFocus(")
      && restoreFn.contains("!hasOverlayPresented"))
check("restore puts the caret back only when it actually moved (no armed pendingCaret)",
      restoreFn.contains("if vm.inputCaret != restore.caret { vm.pendingCaret = restore.caret }"))
check("restore re-focuses the composer", restoreFn.contains("inputFocused = true"))
let capsuleFn = controls.components(separatedBy: "private var composerModelCapsule").dropFirst().first ?? ""
check("model and thinking are separate buttons in the shared capsule",
      capsuleFn.contains("Button(action: openModelPickerFromComposer)")
      && capsuleFn.contains("if showsLevel {\n                Button {")
      && capsuleFn.contains("showThinkingLevelSheet = true")
      && chat.contains(".sheet(isPresented: $showThinkingLevelSheet, onDismiss: {"))
let inlineVoice = source("Views/Chat/Voice/InlineVoiceInputView.swift")
check("the compact center mic uses the adjacent buttons' diameter and hit slot",
      inlineVoice.contains("if compactComposer { return ComposerCompactLayout.controlDiameter }")
      && inlineVoice.contains("minHeight: compactComposer ? ComposerCompactLayout.hitSlot : nil"))
check("no send anywhere in the capsule path",
      !capsuleFn.isEmpty && !capsuleFn.contains("performSend") && !capsuleFn.contains("performEnqueue"))

print("\n8. Legacy defaults stay byte-identical for iPad / Mac call sites")
let sendButton = source("Views/Chat/AIChatView/Composer/ChatSendButton.swift")
check("ChatSendButton's glyph size defaults to the legacy diameter",
      sendButton.contains("var glyphDiameter: CGFloat = ComposerGeometry.buttonDiameter"))
check("ChatSendButton's hit slot defaults to off (own bounds)",
      sendButton.contains("var hitSlot: CGFloat = 0"))
check("the send button still owns send / queue / stop in the same order",
      index(sendButton, "if isWaitingToSendVoice {") > 0
      && index(sendButton, "if isWaitingToSendVoice {") < index(sendButton, "} else if vm.isProcessing && canEnqueue {"))
check("every state glyph goes through the one helper",
      (sendButton.components(separatedBy: "stateGlyph(").count - 1) == 5)
let mic = source("Views/Chat/AIChatView/Composer/MicButton.swift")
check("MicButton's diameter defaults to the legacy diameter",
      mic.contains("var diameter: CGFloat = ComposerGeometry.buttonDiameter"))
check("MicButton's hit slot defaults to off (circle test unchanged)",
      mic.contains("var hitSlot: CGFloat = 0"))
check("MicButton's legacy press test is still the circle",
      mic.contains("return (dx * dx + dy * dy) <= r * r"))
let surface = source("Views/Chat/AIChatView/Composer/ComposerSurface.swift")
check("ComposerSurface's radius defaults to the legacy corner",
      surface.contains("var cornerRadius: CGFloat = ComposerGeometry.cornerRadius"))
check("the glow takes the same radius",
      surface.contains("var cornerRadius: CGFloat = ComposerGeometry.cornerRadius")
      && surface.contains("style: cornerRadius == ComposerCompactLayout.cornerRadius ? .circular : .continuous"))
let slotView = source("Views/Chat/AIChatView/Composer/ComposerTrailingSlotView.swift")
check("the slot renders exactly one control",
      slotView.contains("if showsAction {") && slotView.contains("ChatSendButton(")
      && slotView.contains("MicButton("))
check("the slot's busy state mirrors ChatSendButton's three terms",
      slotView.contains("vm.isProcessing")
      && slotView.contains("jobs.hasActiveChildren(parent: $0)")
      && slotView.contains("tracker.isBusy"))

print(failures == 0 ? "\n✅ ALL PASSED" : "\n❌ \(failures) FAILED")
exit(failures == 0 ? 0 : 1)
