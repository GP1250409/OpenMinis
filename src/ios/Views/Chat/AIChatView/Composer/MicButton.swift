//
//  MicButton.swift
//  Minis - chat page (AIChatView)
//
//  The composer's mic button: starts voice input on touch release (finger
//  lift) so a brushing touch does not activate it.
//
//  Map of the AIChatView files: AIChatView/AIChatView.swift.
//

import AVFoundation
import AVKit
import Combine
import GameController
import PhotosUI
import QuickLook
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - Mic Button (touch-release activation)

/// Mic button that triggers on touch-release (finger lift) to avoid accidental activation.
/// Press highlight is provided via GestureState.
struct MicButton: View {
    @ObservedObject var speechManager: SpeechRecognitionManager
    @Binding var inputFocused: Bool
    /// Opens the voice-input (VAD) panel. The mic button no longer drives the
    /// in-bar SFSpeech live dictation directly — the panel (with the configured
    /// ASR provider, or the offline System fallback) is the single voice entry
    /// point. The SpeechRecognitionManager path stays in place but is no longer
    /// triggered from here.
    var onTap: () -> Void = {}
    /// True while inline voice mode is active — the button flips to a "T" glyph
    /// that switches back to text input.
    var isVoiceActive: Bool = false
    /// Press feedback for the custom-gesture button.
    @State private var micPressed = false
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(ChatWallpaperStore.selectionDefaultsKey) private var wallpaperId: String = "none"
    @AppStorage(ChatWallpaperStore.dimDefaultsKey) private var wallpaperDimPercent: Int = 0

    /// [MOD composer-compact-20261210] Visual diameter. Defaults to the legacy
    /// Dock-concentric size, so every existing call site keeps its geometry;
    /// the compact card passes 34pt.
    var diameter: CGFloat = ComposerGeometry.buttonDiameter
    /// [MOD composer-compact-20261210] Touch target around the circle. 0 keeps
    /// the legacy circle-only press test; the compact card passes 44pt.
    var hitSlot: CGFloat = 0

    var body: some View {
        // NOT a Button: SwiftUI's Button has a generous system touch-slop / touch-
        // up tolerance that fires when the finger lifts slightly outside, or moves
        // a little during a scroll/drag — which made this toggle very easy to
        // mis-tap. We use a DragGesture(minimumDistance: 0) and only activate when
        // BOTH the press and release land inside the circle AND movement is tiny.
        // In voice mode: a keyboard glyph = switch back to text input. The keyboard
        // glyph is wider than the mic, so render it ~4pt smaller for parity.
        let glyphSize: CGFloat = isVoiceActive
            ? (diameter >= 40 ? 16 : 15)
            : (hitSlot > diameter + 0.5 ? 17 : ComposerGeometry.buttonIconFontSize)
        let _ = wallpaperId
        let _ = wallpaperDimPercent
        let isDark = (colorScheme == .dark)
        Image(systemName: isVoiceActive ? "keyboard" : "mic")
            .font(.system(size: glyphSize, weight: .medium))
            .foregroundStyle(ChatColors.secondaryText)
            .frame(width: diameter, height: diameter)
            .background(ChatWallpaperControlColors.iconBg(isDark: isDark))
            .clipShape(Circle())
            .overlay(Circle().stroke(ChatWallpaperControlColors.iconBorder(isDark: isDark), lineWidth: 0.5))
            .scaleEffect(micPressed ? 0.9 : 1.0)
            .contentShape(Circle())
            // [MOD composer-compact-20261210] No-op unless the caller asked for
            // a larger slot; then the padding completes a 44 × 44 target while
            // the visible circle keeps its size.
            .composerHitSlot(hitSlot, controlDiameter: diameter)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        micPressed = isInside(value.location)
                    }
                    .onEnded { value in
                        let started = isInside(value.startLocation)
                        let ended = isInside(value.location)
                        let moved = hypot(value.translation.width, value.translation.height)
                        micPressed = false
                        guard started, ended, moved < 10 else { return }
                        inputFocused = false
                        onTap()
                    }
            )
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(isVoiceActive
                ? Text("Switch to text input", comment: "Mic button exits voice mode")
                : Text("Voice input", comment: "Mic button opens voice panel"))
    }

    /// Whether a point (in the control's local space) counts as a press.
    /// Legacy: only the visible circle (unchanged). Compact: the whole 44pt
    /// slot, so the target meets the 44 × 44 minimum without growing the
    /// circle.
    private func isInside(_ p: CGPoint) -> Bool {
        let side = max(diameter, hitSlot)
        if side > diameter + 0.5 {
            return p.x >= 0 && p.y >= 0 && p.x <= side && p.y <= side
        }
        let r = diameter / 2
        let dx = p.x - r, dy = p.y - r
        return (dx * dx + dy * dy) <= r * r
    }
}
