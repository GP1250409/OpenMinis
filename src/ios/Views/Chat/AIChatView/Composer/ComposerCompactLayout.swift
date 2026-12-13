//
//  ComposerCompactLayout.swift
//  Minis - chat page (AIChatView)
//
//  [MOD composer-compact-20261210] Geometry and layout rules for the compact
//  composer: one 54pt row while idle, a two-row card with a 92pt minimum while
//  editing, 27pt corners, 34pt controls inside one fixed 44pt hit slot, and a
//  single trailing slot whose glyph swaps in place (see
//  ComposerTrailingSlotView / ComposerTrailingSlotPolicy).
//
//  Foundation-only value types on purpose: nothing here reads a device, a view
//  or a view model — callers pass the flags in — so the rules can be exercised
//  by MinisTests/Standalone/ComposerCompactLayoutTests.swift on Linux without
//  UIKit or SwiftUI.
//
//  Map of the AIChatView files: AIChatView/AIChatView.swift.
//

import Foundation

// MARK: - Metrics

enum ComposerCompactLayout {
    /// Outer corner radius of the compact card. 27pt keeps the 54pt idle row a
    /// true stadium (radius = height / 2); the editing card keeps the same
    /// radius and only grows a vertical band between its two rows.
    static let cornerRadius: CGFloat = 27

    /// Idle card height: one row, the editor between "+" and the trailing
    /// slot.
    static let idleMinHeight: CGFloat = 54

    /// Minimum height of the editing card: editor row above, tool row below.
    /// A longer draft grows the card upwards past this floor.
    static let editingMinHeight: CGFloat = 92

    /// Visual diameter of the small controls ("+", "/", mic, send). The 44pt
    /// touch target comes from `hitSlot`, never from this.
    static let controlDiameter: CGFloat = 34

    /// Touch target of every control in the compact card. One fixed slot, so
    /// the trailing control can swap glyphs without moving anything.
    static let hitSlot: CGFloat = 44

    /// Spacing between controls in the editing card's tool row.
    static let toolRowSpacing: CGFloat = 8

    /// Gap between a one-row control slot and the editor text.
    static let fieldGap: CGFloat = 4

    /// Leading/trailing padding of the editor in the editing card (text sits
    /// inside the 27pt corner, not against the wall).
    static let editingFieldInset: CGFloat = 18

    /// Top inset of the editor in the editing card.
    static let editingFieldTopInset: CGFloat = 10

    /// Gap between the editor text bottom and the persistent bottom control row
    /// while editing.
    static let editingFieldToolGap: CGFloat = 2

    /// Bottom inset reserved for the persistent bottom control row while
    /// editing (`hitSlotInset + hitSlot + editingFieldToolGap = 51pt`). Keeping
    /// the editor in a single bottom-anchored ZStack above the persistent row
    /// lets "+" and the trailing slot stay one continuous identity across
    /// idle ↔ editing without unmounting or cross-fading.
    static var editingFieldBottomInset: CGFloat { hitSlotInset + hitSlot + editingFieldToolGap }

    /// Critically damped inner card morph timing (Claude-style continuous
    /// single-identity morph, zero overshoot so the bottom edge never clips
    /// past the keyboard or screen bottom while UIKit/SwiftUI owns the outer
    /// keyboard position).
    static let morphSpringResponse: Double = 0.30
    static let morphSpringDamping: Double = 1.0

    /// Subtle scale on the editing-only middle controls (model capsule, read
    /// aloud, edit exit) as they fade in/out between idle and editing.
    static let middleControlsHiddenScale: CGFloat = 0.94

    /// Visual inset of a control inside the 27pt corner: puts the control's
    /// centre on the corner arc's centre (27 - 34/2 = 10).
    static var controlInset: CGFloat { max(0, cornerRadius - controlDiameter / 2) }

    /// Inset of the 44pt hit slot. The slot is wider than the control, so its
    /// inset is smaller by half the difference (10 - (44-34)/2 = 5); the
    /// slot's centre still sits on the corner arc's centre.
    static var hitSlotInset: CGFloat { max(0, controlInset - (hitSlot - controlDiameter) / 2) }

    /// Leading/trailing inset of the editor while the card is one row: the
    /// "+" slot, the gap, then the text.
    static var compactFieldInset: CGFloat { hitSlotInset + hitSlot + fieldGap }
}

// MARK: - Trailing slot

enum ComposerTrailingSlotPolicy {
    /// True when the composer's fixed trailing slot shows Send / Queue / Stop
    /// instead of the mic.
    ///
    /// Send/queue/stop keeps the slot as soon as there is a draft, a send that
    /// is waiting for speech recognition, or a live turn to stop; only a truly
    /// empty, idle composer hands the slot back to the mic.
    ///
    /// `hasDraftContent` is deliberately "anything the user put in the
    /// composer" (non-blank text, any attachment chip — a loading one
    /// included, so the disabled arrow still reads as "not yet") and not
    /// `canSend`: the slot must not flip to the mic while an attachment is
    /// still being prepared.
    static func showsAction(hasDraftContent: Bool,
                            isWaitingToSendVoice: Bool,
                            isBusy: Bool) -> Bool {
        hasDraftContent || isWaitingToSendVoice || isBusy
    }
}

// MARK: - Layout state

/// Everything the compact card's layout depends on, resolved from flags so the
/// decision can be tested without a view or a device.
struct ComposerCompactState: Equatable {
    /// False on iPad / Mac, where the legacy two-button composer is kept
    /// verbatim (draggable height, mic and send side by side).
    var isEnabled: Bool
    /// True while the two-row editing card is shown (focused or in voice mode).
    var isEditingLayout: Bool
    /// Floor for the card's content height.
    var minHeight: CGFloat
    /// Compact composer uses the typed slash shortcut only.
    var showsSlashButton: Bool
    /// The model capsule only exists in the editing card.
    var showsModelCapsule: Bool

    /// Legacy layout, used verbatim when the compact card is off.
    static let legacy = ComposerCompactState(
        isEnabled: false,
        isEditingLayout: true,
        minHeight: 0,
        showsSlashButton: true,
        showsModelCapsule: false
    )

    static func resolve(isEnabled: Bool,
                        isFocused: Bool,
                        isVoiceActive: Bool) -> ComposerCompactState {
        guard isEnabled else { return .legacy }
        // Voice reuses the thin stadium, not the focused text toolbar.
        let editing = isFocused && !isVoiceActive
        return ComposerCompactState(
            isEnabled: true,
            isEditingLayout: editing,
            minHeight: editing ? ComposerCompactLayout.editingMinHeight
                               : ComposerCompactLayout.idleMinHeight,
            showsSlashButton: false,
            showsModelCapsule: editing
        )
    }
}

// MARK: - Focus / caret capture

/// What the composer looked like when its model capsule opened the shared
/// picker sheet, so the dismissal can put the keyboard and the caret back
/// exactly as they were.
struct ComposerFocusRestore: Equatable {
    /// The composer had first responder when the sheet was opened. A tap from
    /// an unfocused composer must never raise the keyboard on the way back.
    var wasFocused: Bool
    /// `vm.inputCaret` at the moment of the tap.
    var caret: Int
}
