//
//  ComposerTrailingSlotView.swift
//  Minis - chat page (AIChatView)
//
//  [MOD composer-compact-20261210] The composer's fixed trailing slot: one
//  control, in one place. Empty and idle → the mic; anything to send, a send
//  waiting on speech recognition, or a live turn → `ChatSendButton`
//  (send / queue / stop). The slot never shows both and never moves, so the
//  send arrow appears exactly where the mic was.
//
//  In its own struct, like `ChatSendButton`, so it can observe
//  `AgentJobRegistry` / `SessionActivityTracker` without adding another
//  observation to `AIChatView`'s body (whose generic depth already had to be
//  protected — see [T-ios-chat-body-stack-erase] and [T-sub-agents-busy]).
//
//  Map of the AIChatView files: AIChatView/AIChatView.swift.
//

import AVFoundation
import AVKit
import Combine
import SwiftUI
import UIKit

// MARK: - Hit slot

/// Grows a control's touch target to `hitSlot` without changing its visual
/// size: the control keeps its own frame, the padding around it completes the
/// slot, and `contentShape(Rectangle())` makes the whole slot tappable.
///
/// A no-op when `hitSlot` is not larger than the control, which is the legacy
/// path (iPad / Mac, and every pre-redesign call site): those keep exactly the
/// bounds they had.
struct ComposerHitSlotModifier: ViewModifier {
    var hitSlot: CGFloat
    var controlDiameter: CGFloat

    func body(content: Content) -> some View {
        if hitSlot > controlDiameter + 0.5 {
            content
                .padding((hitSlot - controlDiameter) / 2)
                .contentShape(Rectangle())
        } else {
            content
        }
    }
}

extension View {
    /// See `ComposerHitSlotModifier`.
    func composerHitSlot(_ hitSlot: CGFloat, controlDiameter: CGFloat) -> some View {
        modifier(ComposerHitSlotModifier(hitSlot: hitSlot, controlDiameter: controlDiameter))
    }
}

// MARK: - Trailing slot

struct ComposerTrailingSlotView: View {
    @ObservedObject var vm: AIChatViewModel
    @ObservedObject var speechManager: SpeechRecognitionManager
    @Binding var inputFocused: Bool

    let canSend: Bool
    let canEnqueue: Bool
    let isWaitingToSendVoice: Bool
    /// Non-blank text, any attachment chip, or speech still being recognised.
    let hasDraftContent: Bool
    /// Visual diameter of the glyph (34pt in the compact card).
    let controlDiameter: CGFloat
    /// Touch target around the glyph; 0 keeps the legacy control-sized target.
    let hitSlot: CGFloat
    let isVoiceActive: Bool

    let onSend: () -> Void
    let onEnqueue: () -> Void
    let onVoiceTap: () -> Void

    @ObservedObject private var jobs = AgentJobRegistry.shared
    @ObservedObject private var tracker = SessionActivityTracker.shared

    /// The same three terms `ChatSendButton` uses for its own Stop / queue
    /// decision: own loop running, a sub agent still working for us, a
    /// scheduled follow-up of ours still due. Kept in lockstep with
    /// `ChatSendButton.isBusy` — if that one grows a term this must too, or
    /// the slot would hand a live conversation back to the mic and take Stop
    /// away from the user.
    private var isBusy: Bool {
        vm.isProcessing
            || (vm.sessionId.map { jobs.hasActiveChildren(parent: $0) } ?? false)
            || (vm.sessionId.map(tracker.isBusy) ?? false)
    }

    private var showsAction: Bool {
        ComposerTrailingSlotPolicy.showsAction(
            hasDraftContent: hasDraftContent,
            isWaitingToSendVoice: isWaitingToSendVoice,
            isBusy: isBusy
        )
    }

    var body: some View {
        Group {
            if showsAction {
                ChatSendButton(vm: vm,
                               canSend: canSend,
                               canEnqueue: canEnqueue,
                               isWaitingToSendVoice: isWaitingToSendVoice,
                               glyphDiameter: controlDiameter,
                               hitSlot: hitSlot,
                               onSend: onSend,
                               onEnqueue: onEnqueue)
            } else {
                MicButton(speechManager: speechManager,
                          inputFocused: $inputFocused,
                          onTap: onVoiceTap,
                          isVoiceActive: isVoiceActive,
                          diameter: controlDiameter,
                          hitSlot: hitSlot)
            }
        }
        // Both states occupy the same slot, so the row never shifts when the
        // glyph swaps. The control inside stays at its visual size.
        .frame(width: slotSide, height: slotSide)
    }

    private var slotSide: CGFloat {
        hitSlot > 0 ? max(hitSlot, controlDiameter) : controlDiameter
    }
}
