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

// BEGIN ComposerCompactMorphGeometry
/// Pure bottom-anchored morph arithmetic for the iPhone compact composer card
/// (54pt idle ↔ 92pt editing).
///
/// Why explicit bottom anchoring instead of SwiftUI's default `.animation` on
/// the card frame:
/// - SwiftUI animates a child's `bounds.height` around its geometric center
///   while the outer dock follows UIKit's keyboard safe area. Whenever the
///   keyboard drop finishes ahead of a long-tail spring, the card's bottom edge
///   overshoots below the dock by `(delta / 2) * (p_kb - p_morph)` and visibly
///   retracts back up after "+" has already stopped.
/// - Anchoring `shellOriginY = boundsMaxY - shellHeight` guarantees `0.0pt`
///   bottom drift on every frame, and a finite 160ms collapse finishes ahead
///   of the ~250ms keyboard drop with zero spring tail.
enum ComposerCompactMorphGeometry {
    /// Finite collapse duration (160ms): completes before/with iOS 16's ~250ms
    /// keyboard drop so the shell never keeps settling after "+" stops.
    static let collapseDuration: Double = 0.16
    /// Finite expand duration (240ms): matches the keyboard rise cleanly.
    static let expandDuration: Double = 0.24
    /// Floor height delta between editing (92pt) and idle (54pt).
    static let heightDelta: CGFloat = ComposerCompactLayout.editingMinHeight - ComposerCompactLayout.idleMinHeight
    /// Distance between single-line text center in idle (27pt from bottom) and
    /// editing top row (71.5pt from bottom in a 92pt card).
    static let singleLineVerticalTravel: CGFloat = 44.5

    /// Extra visual height added above the current bottom-aligned bounds.
    /// Positive when collapsing (bounds already 54pt, shell shrinks 92 → 54);
    /// negative when expanding (bounds already 92pt, shell grows 54 → 92).
    /// Both branches yield the exact same height `idle + delta * progress` on
    /// any mid-flight reversal.
    static func shellExtraTop(progress: CGFloat,
                              isEditing: Bool,
                              enabled: Bool,
                              delta: CGFloat = heightDelta) -> CGFloat {
        guard enabled else { return 0 }
        let p = min(max(progress, 0), 1)
        return isEditing ? -(1 - p) * delta : p * delta
    }

    static func shellHeight(boundsHeight: CGFloat,
                            progress: CGFloat,
                            isEditing: Bool,
                            enabled: Bool,
                            minHeight: CGFloat = ComposerCompactLayout.idleMinHeight,
                            delta: CGFloat = heightDelta) -> CGFloat {
        max(minHeight, boundsHeight + shellExtraTop(progress: progress,
                                                    isEditing: isEditing,
                                                    enabled: enabled,
                                                    delta: delta))
    }

    /// Strictly bottom-anchored origin Y: `originY + shellHeight == boundsMaxY`.
    static func shellOriginY(boundsMaxY: CGFloat, shellHeight: CGFloat) -> CGFloat {
        boundsMaxY - shellHeight
    }

    /// Vertical visual offset for `floatingToolPreview` above the composer so
    /// its bottom edge tracks the card's live top edge with zero overlap and
    /// C0 continuity on mid-flight reversal.
    static func floatingPreviewOffsetY(progress: CGFloat,
                                       isEditing: Bool,
                                       enabled: Bool,
                                       delta: CGFloat = heightDelta) -> CGFloat {
        -shellExtraTop(progress: progress, isEditing: isEditing, enabled: enabled, delta: delta)
    }

    /// Editing-only middle controls fade in past 35% expansion and disappear
    /// early during collapse before the single-line text settles into center.
    static func middleControlsOpacity(progress: CGFloat, enabled: Bool) -> Double {
        guard enabled else { return 1 }
        let p = min(max(progress, 0), 1)
        return Double(min(max((p - 0.35) / 0.65, 0), 1))
    }

    static func middleControlsScale(progress: CGFloat, enabled: Bool) -> CGFloat {
        guard enabled else { return 1 }
        let alpha = CGFloat(middleControlsOpacity(progress: progress, enabled: true))
        let hidden = ComposerCompactLayout.middleControlsHiddenScale
        return hidden + (1 - hidden) * alpha
    }

    /// Pure-GPU vertical glide for single-line text between idle center (27pt
    /// from bottom) and editing top row (71.5pt from bottom), C0 continuous on
    /// any mid-flight reversal without per-frame TextKit width relayout.
    static func editorVerticalOffset(progress: CGFloat,
                                     isEditing: Bool,
                                     enabled: Bool,
                                     isSingleLine: Bool) -> CGFloat {
        guard enabled, isSingleLine else { return 0 }
        let p = min(max(progress, 0), 1)
        return isEditing ? (1 - p) * singleLineVerticalTravel : -p * singleLineVerticalTravel
    }
}
// END ComposerCompactMorphGeometry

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
