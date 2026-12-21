import Combine
import SwiftUI
import UIKit

// MARK: - Speech player control (read-replies TTS)
//
// A floating audio-player-style control for the "Read replies" TTS, with two
// states like the voice-input panel:
//   • expand  — a capsule showing the TTS model (tappable to switch), a speed
//               chip, a pause/resume button, and a close (×) button.
//   • compact — a small circular speaker button.
// Lifecycle:
//   - Enabling read-replies opens it EXPANDED.
//   - When the first reply utterance actually starts speaking → collapse to
//     compact.
//   - Tapping the compact button → expand.
//   - 15s of no interaction while expanded → collapse to compact.
//   - In expand mode the capsule can be DRAGGED to reposition; tapping any empty
//     area outside it collapses to compact (the tap-catcher lives in AIChatView,
//     driven by `vm.speechPlayerExpanded`).

struct SpeechPlayerControl: View {
    /// GLOBAL read-replies state — this control is a single app-root instance that
    /// persists across chat → home (mounted in MinisApp beside AudioPiPCapsule).
    @ObservedObject private var state = VoiceOutputState.shared
    /// Drives the "…" loading animation on the speaker while cloud TTS is
    /// synthesizing (network request in flight, nothing playing yet).
    @ObservedObject private var voicePlayer = VoiceOutputPlayer.shared
    /// Keyboard / scroll-button placement signals so the capsule never covers a
    /// tappable element.
    @ObservedObject private var placement = SpeechCapsulePlacement.shared
    /// Height reserved at the bottom (the control can be dragged DOWN until its
    /// bottom edge reaches just above this). App-root default = above the home
    /// indicator / tab area.
    var bottomReserve: CGFloat = 40

    /// Expand/compact — local to this single global control.
    @State private var expandedState = false
    @State private var idleCollapseToken = 0
    /// True for ~3 s after a synthesis failure → speaker icon flashes red.
    @State private var showFailureFlash = false
    @State private var showModelSelector = false
    /// [T-readaloud-volume-toggle] The volume row is open (above the
    /// controls). Closed by default and whenever the capsule folds: the
    /// speaker button opens and closes it.
    @State private var volumeOpen = false
    /// The controls capsule's measured width, so the volume row above it is
    /// exactly as wide.
    @State private var controlsWidth: CGFloat = 0
    @State private var modelLabel = ""
    /// Persistent drag offset applied to the whole control. Plain @State (NOT
    /// @GestureState) so it survives the frequent parent re-renders during TTS
    /// playback — a @GestureState reset mid-drag was the flicker source.
    @State private var dragOffset: CGSize = .zero
    /// Offset captured at drag start, so onChanged adds translation to a stable base.
    @State private var dragStart: CGSize = .zero
    /// Auto-collapse after this idle period in expand mode.
    private static let idleCollapseSeconds: TimeInterval = 10
    /// Horizontal/vertical inset for the drag bounds — matched to the message
    /// content's distance from the screen edge (the chat list uses 16pt), so the
    /// capsule can't be dragged past the message content's left/right margin.
    private static let edgeMargin: CGFloat = 16

    private var expanded: Bool { expandedState }

    /// Show whenever read-replies is ON (so it can be turned off from anywhere) or
    /// something is actively playing/synthesizing. When the keyboard is up the
    /// capsule LIFTS above it (via placement.totalLift) — it stays visible, it does
    /// NOT hide. Idle + off → hidden.
    private var isActive: Bool { Self.isActive(state: state, player: voicePlayer) }

    /// [UI-261025-05] Shared with SpeechControlPresence (the home list's
    /// vertical-bar item), so the item and the capsule come and go together.
    static func isActive(state: VoiceOutputState, player: VoiceOutputPlayer) -> Bool {
        state.isEnabled || state.isReadingAloud || state.speechPaused
            || player.isPlaying || player.isSynthesizing || player.hasPendingAudio
    }

    /// Default gap from the screen's bottom safe-area edge for the resting capsule.
    private static let restingBottomGap: CGFloat = 12

    /// The avoidance offset currently applied (points the capsule is lifted up).
    @State private var avoidLift: CGFloat = 0

    /// [T-voice-capsule-cramped-hide → GH#399] True when the lift needed to
    /// clear the obstacle stack (keyboard + a tall voice panel) would push the
    /// capsule above the top limit. It used to HIDE the capsule (opacity 0, no
    /// hit testing) — and with a saved offset near the top that state never
    /// ended, so pause / speed were unreachable even after a relaunch. Now the
    /// capsule collapses to the compact button and is pinned at the top limit
    /// (SpeechCapsuleGeometry.placement): a fixed spot, so no jitter, and
    /// always tappable.
    @State private var spaceInsufficient = false

    /// [UI-261025-03] Shown unless a chat page's vertical-bar item owns the
    /// read-aloud controls (SpeechCapsulePlacement.barOwnsControls).
    private var showsControl: Bool { isActive && !placement.barOwnsControls }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if showsControl && expanded {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        VoiceLog.log("[capsule] tap-outside → collapse")
                        setExpanded(false)
                    }
            }
            if showsControl {
                control
                    .padding(.trailing, Self.edgeMargin)
                    .padding(.bottom, Self.restingBottomGap)
                    .offset(y: -avoidLift)
                    .animation(isDragging ? nil : .easeInOut(duration: 0.2), value: avoidLift)
                    // [GH#399] Never hidden: when cramped, recompute() pins it
                    // at the top limit as the compact button instead.
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .ignoresSafeArea(.keyboard)
        .animation(.easeInOut(duration: 0.2), value: showsControl)
        .onChange(of: showsControl) { active in
            if !active {
                isDragging = false
                descentTask?.cancel()
                descentTask = nil
                recomputeTask?.cancel()
                reclampTask?.cancel()
            }
        }
        .onChange(of: panActive) { active in
            guard !active else { return }
            // A system cancellation can reset GestureState without onEnded.
            DispatchQueue.main.async {
                guard !panActive, isDragging else { return }
                isDragging = false
                scheduleReclamp()
            }
        }
        .onReceive(placement.$protectedRects) { _ in scheduleRecompute() }
        // [GH#399] Turning read-replies on re-checks the position: a saved
        // offset that is no longer usable is dropped and the capsule comes back
        // at the resting corner, so re-enabling always brings it into view.
        .onChange(of: state.isEnabled) { enabled in
            if enabled { healPositionIfNeeded(reason: "enabled") }
        }
        // Window resize (rotation / iPad Stage Manager / Split View): the
        // resting corner moves with the layout, but a dragged offset that was
        // valid in the old size may now push the capsule outside the window —
        // re-clamp it into the new bounds (after the base frame re-measures),
        // like the scroll-to-bottom/top buttons that are layout-constrained.
        .background(
            GeometryReader { geo in
                Color.clear.onChange(of: geo.size) { _ in scheduleReclamp() }
            }
        )
    }

    @State private var capsuleSize: CGSize = .zero
    @State private var recomputeTask: Task<Void, Never>?

    // Use the unpadded control size and the SAME untransformed anchor for
    // placement and drag bounds. A display-only lift must never move the anchor.
    private var anchorFrame: CGRect {
        SpeechCapsuleGeometry.anchor(window: Self.windowBounds(), size: capsuleSize,
            safeBottom: Self.safeAreaBottomInset(), gap: Self.restingBottomGap, margin: Self.edgeMargin)
    }

    private var restingFrame: CGRect {
        anchorFrame.offsetBy(dx: dragOffset.width, dy: dragOffset.height)
    }

    private func scheduleRecompute() {
        recomputeTask?.cancel()
        recomputeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            recompute()
        }
    }

    /// [T-voice-capsule-streaming-ratchet] Pending settle-window descent; see
    /// the ratchet block at the end of `recompute`.
    @State private var descentTask: Task<Void, Never>?
    private static let descentSettleMillis = 1200

    private func recompute(allowDescent: Bool = false) {
        guard !isDragging, showsControl else { return }
        let rf = restingFrame
        guard rf.width > 0 else { return }
        let requiredLift = placement.requiredLift(forCapsule: rf)

        // [GH#399] Cap the lift at the top limit. When the obstacle stack
        // (keyboard + a tall voice panel) needs more, the capsule is cramped:
        // it collapses to the compact button and stays pinned just below the
        // nav band — a fixed spot (no jitter), visible and tappable. It used
        // to fade out here, and a capsule saved near the top never came back.
        let topLimit = SpeechCapsuleGeometry.topLimit(safeTopInset: Self.safeAreaTopInset())
        let (newLift, cramped) = SpeechCapsuleGeometry.placement(
            requiredLift: requiredLift, restingTop: rf.minY, topLimit: topLimit,
            wasCramped: spaceInsufficient)
        if cramped != spaceInsufficient {
            VoiceLog.log("[capsule] space \(cramped ? "CRAMPED → compact, pinned at top limit" : "recovered") (required=\(Int(requiredLift)) capped=\(Int(newLift)) restingTop=\(Int(rf.minY)) topLimit=\(Int(topLimit)))")
            spaceInsufficient = cramped
            if cramped, expanded { setExpanded(false) }
        }

        // [T-voice-capsule-streaming-ratchet] Ratchet with settle-window
        // descent. During a streaming reply the obstacle set under the capsule
        // genuinely oscillates at content rhythm (the FloatingToolBar preview
        // grows/swaps inside the "inputBar" composite, the scroll buttons pop
        // in and out) — each flip is slower than the 200/250ms debounces, so a
        // faithfully-tracking lift bounced the button ~80px up and down about
        // once a second (GH report, frame-tracked 590↔670px). Asymmetric
        // policy instead:
        //   rise: apply immediately — never let UI cover the button;
        //   fall: apply only after the LOWER target has held continuously for
        //         `descentSettleMillis`; any interim rise/return cancels the
        //         pending descent, so an oscillating obstacle pins the capsule
        //         at its high-water mark instead of dancing with it.
        let delta = newLift - avoidLift
        if delta > 6 {
            descentTask?.cancel()
            descentTask = nil
            VoiceLog.log("[capsule] APPLY lift \(Int(avoidLift)) → \(Int(newLift)) (rise); restingBottom=\(Int(rf.maxY)) → displayBottom=\(Int(rf.maxY - newLift))")
            avoidLift = newLift
        } else if delta < -6 {
            if allowDescent {
                descentTask = nil
                VoiceLog.log("[capsule] APPLY lift \(Int(avoidLift)) → \(Int(newLift)) (settled descent); restingBottom=\(Int(rf.maxY)) → displayBottom=\(Int(rf.maxY - newLift))")
                avoidLift = newLift
            } else if descentTask == nil {
                VoiceLog.log("[capsule] descent \(Int(avoidLift)) → \(Int(newLift)) ARMED — applying after \(Self.descentSettleMillis)ms of stability")
                descentTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(Self.descentSettleMillis))
                    guard !Task.isCancelled else { return }
                    descentTask = nil
                    // Re-evaluate from a FRESH requiredLift at fire time — the
                    // world may have moved during the settle window.
                    recompute(allowDescent: true)
                }
            }
            // else: a descent is already pending — let it fire and re-evaluate.
        } else {
            // Target is back at (≈) the current lift — the obstacle returned.
            // A pending descent would undershoot; cancel it.
            if let t = descentTask {
                t.cancel()
                descentTask = nil
                VoiceLog.log("[capsule] descent CANCELLED — obstacle returned (lift stays \(Int(avoidLift)))")
            }
        }
    }

    private var control: some View {
        // Anchor both states bottom-trailing so the expand↔compact change is an
        // IN-PLACE size morph (the trailing edge stays put), not a move-to-corner.
        ZStack(alignment: .bottomTrailing) {
            if expanded {
                expandedCapsule
                    .transition(.scale(scale: 0.6, anchor: .bottomTrailing).combined(with: .opacity))
            } else {
                compactButton
                    .transition(.scale(scale: 0.6, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
        // [FEAT-261108-03 G4] The minimized floating bubble keeps off it. Inside
        // both offsets (drag, avoid lift), so the frame is where it is drawn.
        .floatingBubbleObstacle("speechCapsule")
        // Track size, never the global origin animated by avoidance.
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { measureCapsule(geo.size) }
                    .onChange(of: geo.size) { size in measureCapsule(size) }
            }
        )
        // Pure @State offset, no implicit animation — drag tracks the finger 1:1.
        .offset(x: dragOffset.width, y: dragOffset.height)
        .onAppear {
            refreshModelLabel()
            if expanded { scheduleIdleCollapse() }
        }
        // First real utterance → collapse to compact.
        .onChange(of: state.isReadingAloud) { reading in
            if reading, expanded { setExpanded(false) }
        }
        // Fail-over switched the active model → update the capsule's model name.
        .onChange(of: voicePlayer.activeModelLabel) { _ in refreshModelLabel() }
        // Synthesis failed → flash the speaker red for 3 s, then restore.
        .onChange(of: voicePlayer.synthFailureTick) { _ in
            showFailureFlash = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { showFailureFlash = false }
        }
        .sheet(isPresented: $showModelSelector, onDismiss: { refreshModelLabel(); bumpIdle() }) {
            NavigationStack {
                UnifiedModelPicker(config: .voiceOutput())
            }
        }
    }

    @GestureState private var panActive = false
    @State private var isDragging = false
    @State private var restoredAnchor = false

    private func measureCapsule(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        capsuleSize = size
        guard !isDragging else { return }
        if !restoredAnchor, offsetBounds() != nil {
            restoredAnchor = true
            restoreSavedPositionIfNeeded()
        }
        if isActive { recompute() }
        scheduleReclamp()
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($panActive) { _, active, _ in active = true }
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    restoredAnchor = true
                    recomputeTask?.cancel()
                    descentTask?.cancel()
                    descentTask = nil
                    reclampTask?.cancel()
                    // Take over the visible position once. The finger owns it
                    // until release; no second lift or saved-position replay.
                    dragStart = SpeechCapsuleGeometry.takeOver(dragOffset, lift: avoidLift)
                    avoidLift = 0
                }
                let raw = CGSize(width: dragStart.width + value.translation.width,
                                 height: dragStart.height + value.translation.height)
                dragOffset = clampedOffset(raw)
            }
            .onEnded { _ in
                isDragging = false
                dragOffset = clampedOffset(dragOffset)
                bumpIdle()
                // [T-tts-capsule-home-fab] Snap to the nearer side edge, like the
                // FABs: a capsule left mid-row covered list text (row times).
                if let b = offsetBounds() {
                    let snapped = SpeechCapsuleGeometry.snapToSideEdge(dragOffset, into: b)
                    if snapped != dragOffset {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragOffset = snapped }
                    }
                }
                // Persist the drag offset RELATIVE to the resting corner (not an
                // absolute window coordinate) — valid in any window size, so the
                // capsule re-anchors correctly after rotation / Stage Manager
                // resizes. Only on release.
                // The protected rect under the finger and the one at the
                // snapped edge may be different. Test the final position.
                recompute()
                VoiceOutputPreferences.capsuleAnchorOffset = dragOffset
                VoiceOutputPreferences.capsuleAnchorWindowHeight = Self.windowBounds().height
                VoiceLog.log("[capsule] saved anchor offset=(\(Int(dragOffset.width)),\(Int(dragOffset.height)))")
            }
    }

    private func clampedOffset(_ proposed: CGSize) -> CGSize {
        guard let b = offsetBounds() else { return proposed }
        return SpeechCapsuleGeometry.clamp(proposed, into: b)
    }

    private func offsetBounds() -> SpeechCapsuleGeometry.Bounds? {
        let rest = anchorFrame
        guard rest.width > 0, rest.height > 0 else { return nil }
        return SpeechCapsuleGeometry.offsetBounds(
            restLeft: rest.minX, restTop: rest.minY, size: rest.size,
            window: Self.windowBounds(),
            topLimit: SpeechCapsuleGeometry.topLimit(safeTopInset: Self.safeAreaTopInset()),
            bottomReserve: bottomReserve,
            edgeMargin: Self.edgeMargin)
    }

    private static func safeAreaTopInset() -> CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.top ?? 47
    }
    private static func safeAreaBottomInset() -> CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.bottom ?? 34
    }

    /// The app WINDOW's bounds — NOT UIScreen. On iPad (Stage Manager / Split
    /// View) the window is smaller than the screen; every resting/clamp
    /// computation must use window space or the "resting corner" lands outside
    /// the visible window and the capsule floats mid-content.
    private static func windowBounds() -> CGRect {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.bounds ?? SceneMetrics.bounds
    }

    /// Read once per mounted player; resize only clamps the live position.
    private func restoreSavedPositionIfNeeded() {
        guard !isDragging, let saved = VoiceOutputPreferences.capsuleAnchorOffset,
              let bounds = offsetBounds() else { return }
        let target: CGSize
        switch SpeechCapsuleGeometry.restoreDecision(
            saved: saved, savedWindowHeight: VoiceOutputPreferences.capsuleAnchorWindowHeight,
            window: Self.windowBounds(), bounds: bounds) {
        case .apply(let clamped):
            target = clamped
            // Legacy positive Y values sometimes included the temporary lift.
            // Repair only this axis, never rewrite a rotated window's anchor.
            if let h = VoiceOutputPreferences.capsuleAnchorWindowHeight,
               abs(h - Self.windowBounds().height) <= 1, saved.height > bounds.maxY + 1 {
                VoiceOutputPreferences.capsuleAnchorOffset = CGSize(width: saved.width, height: clamped.height)
            }
        case .discard(let reason):
            VoiceLog.log("[capsule] saved offset (\(Int(saved.width)),\(Int(saved.height))) DISCARDED (\(reason)) → resting corner")
            resetPositionToDefault()
            return
        }
        guard abs(target.width - dragOffset.width) > 0.5
                || abs(target.height - dragOffset.height) > 0.5 else { return }
        VoiceLog.log("[capsule] restore anchor offset (\(Int(dragOffset.width)),\(Int(dragOffset.height))) → (\(Int(target.width)),\(Int(target.height)))")
        dragOffset = target
        scheduleRecompute()
    }

    /// [GH#399] Back to the default bottom-trailing corner and forget the saved
    /// offset.
    private func resetPositionToDefault() {
        VoiceOutputPreferences.capsuleAnchorOffset = nil
        withAnimation(.easeInOut(duration: 0.25)) { dragOffset = .zero }
        scheduleRecompute()
    }

    /// [GH#399] Self-heal: if the current or saved position has no legal place
    /// in this window, return to the resting corner.
    private func healPositionIfNeeded(reason: String) {
        guard !isDragging, let bounds = offsetBounds() else { return }
        let saved = VoiceOutputPreferences.capsuleAnchorOffset ?? dragOffset
        if case .discard(let why) = SpeechCapsuleGeometry.restoreDecision(
            saved: saved, savedWindowHeight: VoiceOutputPreferences.capsuleAnchorWindowHeight,
            window: Self.windowBounds(), bounds: bounds) {
            VoiceLog.log("[capsule] heal (\(reason)): position unusable (\(why)) → resting corner")
            resetPositionToDefault()
            return
        }
        let clamped = SpeechCapsuleGeometry.clamp(dragOffset, into: bounds)
        if clamped != dragOffset {
            withAnimation(.easeInOut(duration: 0.2)) { dragOffset = clamped }
        }
        scheduleRecompute()
    }

    /// Debounced re-clamp of the current drag offset into the CURRENT window
    /// bounds — runs after rotation / Stage Manager resize (and after restore),
    /// once the base frame has re-measured. Keeps the capsule inside the window
    /// the same way the scroll-to-bottom/top buttons stay layout-constrained.
    @State private var reclampTask: Task<Void, Never>?
    private func scheduleReclamp() {
        reclampTask?.cancel()
        reclampTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, !isDragging else { return }
            let clamped = clampedOffset(dragOffset)
            if abs(clamped.width - dragOffset.width) > 0.5 || abs(clamped.height - dragOffset.height) > 0.5 {
                VoiceLog.log("[capsule] window-resize reclamp offset (\(Int(dragOffset.width)),\(Int(dragOffset.height))) → (\(Int(clamped.width)),\(Int(clamped.height)))")
                withAnimation(.easeInOut(duration: 0.2)) { dragOffset = clamped }
            }
            scheduleRecompute()
        }
    }

    private func setExpanded(_ v: Bool) {
        guard expandedState != v else { return }
        VoiceLog.log("[capsule] expanded → \(v)")
        withAnimation(.easeInOut(duration: 0.16)) {
            expandedState = v
            // The volume row belongs to one visit of the expanded capsule.
            if !v { volumeOpen = false }
        }
    }

    // MARK: - Compact

    /// The speaker icon, with a rotating 75°-arc loading ring around it while cloud
    /// TTS is synthesizing, and a brief RED tint when synthesis fails. `ring` is the
    /// diameter of the circular frame the spinner traces (the compact circle / the
    /// expanded button), so the arc hugs the icon's bounding circle in both states.
    @ViewBuilder
    private func speakerGlyph(size: CGFloat, ring: CGFloat, showsPauseState: Bool = false) -> some View {
        // Muted → dimmed slashed speaker; paused while reading → play icon; active → pause/speaker.
        let isPaused = state.isReadingAloud && state.speechPaused
        let tint: Color = showFailureFlash ? ChatColors.danger
            : (state.isMuted ? ChatColors.secondaryText : ChatColors.tint)
        let iconName: String = {
            if state.isMuted { return "speaker.slash.fill" }
            if showsPauseState && state.isReadingAloud {
                return isPaused ? "play.fill" : "pause.fill"
            }
            if isPaused { return "play.fill" }
            return "speaker.wave.2.fill"
        }()
        Image(minisSymbol: iconName)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(tint)
            .opacity(state.isMuted ? 0.55 : 1.0)
            .overlay {
                // Rotating 75° blue arc around the icon while synthesizing.
                if voicePlayer.isSynthesizing && !state.isMuted && !isPaused && !showFailureFlash {
                    RotatingArc(diameter: ring)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: showFailureFlash)
    }

    private var compactButton: some View {
        ZStack(alignment: .bottomTrailing) {
            speakerGlyph(size: 15, ring: 40)
                .frame(width: 40, height: 40)
                .modifier(SpeechFloatingGlassSurface(shape: Circle(), style: .floatingButton))
        }
        // [T-tts-capsule-home-fab] The speed badge is an OVERLAY: it never
        // takes part in the button's layout, so its appearing / disappearing
        // (or a wider label) cannot change the measured size the anchor,
        // clamp and obstacle avoidance are computed from.
        .overlay(alignment: .bottomTrailing) {
            if state.speechSpeed > 1.0 {
                Text(Self.speedLabel(state.speechSpeed))
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(ChatColors.onTint)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(Capsule().fill(ChatColors.tint))
                    .fixedSize()
                    .offset(x: 6, y: 4)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Circle())
        // Double-tap toggles MUTE (temporary silence; capsule stays visible).
        .onTapGesture(count: 2) { state.isMuted.toggle() }
        // Single-tap always EXPANDS to the controls.
        .onTapGesture { setExpanded(true); bumpIdle() }
        .highPriorityGesture(dragGesture)
    }


    // MARK: - Expanded

    /// [T-readaloud-volume] Expanded = the controls capsule, and - only while
    /// the speaker button has it open ([T-readaloud-volume-toggle]) - the
    /// read-aloud volume row above it. A separate row (not a member of the
    /// capsule's HStack), so it never widens the capsule or squeezes its
    /// controls, and the whole stack stays trailing-anchored for the in-place
    /// expand morph. The control's measured size (drag bounds, keyboard
    /// avoidance, cramped → compact) includes it automatically.
    private var expandedCapsule: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if volumeOpen {
                volumeRow
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
            }
            controlsCapsule
        }
    }

    /// Width of the volume row until the controls capsule has been measured
    /// (one frame): room for icon + slider + "200%" while fitting a 320 pt
    /// screen with the 16 pt edge margins.
    static let volumeRowWidth: CGFloat = 200

    private var volumeRow: some View {
        HStack(spacing: 8) {
            // Mute lives here now that the speaker button below opens this row.
            Button {
                state.isMuted.toggle(); bumpIdle()
            } label: {
                Image(minisSymbol: state.isMuted || state.readAloudVolume <= 0 ? "speaker.slash.fill" : "speaker.wave.1.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ChatColors.secondaryText)
                    .frame(width: 20, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(state.isMuted ? "Unmute" : "Mute"))
            Slider(value: Binding(
                get: { Double(state.readAloudVolume) },
                set: { state.readAloudVolume = Float($0); bumpIdle() }
            ), in: 0...Double(ReadAloudVolume.maxValue), step: 0.05)
            .controlSize(.small)
            .accessibilityLabel(Text("Read-aloud volume"))
            .accessibilityValue(Text(verbatim: "\(ReadAloudVolume.percent(state.readAloudVolume))%"))
            Text(verbatim: "\(ReadAloudVolume.percent(state.readAloudVolume))%")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                // Large Dynamic Type shrinks the digits instead of truncating
                // them inside the fixed-width row.
                .minimumScaleFactor(0.6)
                // [T-readaloud-boost] Above 100% the speech is amplified.
                .foregroundStyle(state.readAloudVolume > 1 ? ChatColors.tint : ChatColors.secondaryText)
                .frame(width: 36, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        // As wide as the controls capsule under it.
        .frame(width: controlsWidth > 0 ? controlsWidth : Self.volumeRowWidth)
        .modifier(SpeechFloatingGlassSurface(shape: Capsule(), style: .pill))
        .accessibilityElement(children: .contain)
    }

    private var controlsCapsule: some View {
        HStack(spacing: 6) {
            // [MOD speech-pause-hit-target] Tap toggles pause/resume while reading
            // aloud (falls back to mute when idle) with a full 36×40pt hit target.
            Button {
                if state.isReadingAloud {
                    state.togglePause()
                } else {
                    state.isMuted.toggle()
                }
                bumpIdle()
            } label: {
                speakerGlyph(size: 15, ring: 28, showsPauseState: true)
                    .frame(width: 36, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(
                state.isReadingAloud
                    ? (state.speechPaused ? "Resume" : "Pause")
                    : (state.isMuted ? "Unmute" : "Mute")
            ))

            // Model chip (tap to switch the TTS model).
            Button {
                showModelSelector = true; bumpIdle()
            } label: {
                HStack(spacing: 4) {
                    Image(minisSymbol: "waveform")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ChatColors.secondaryText)
                    Text(modelLabel.isEmpty ? "Voice" : modelLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ChatColors.primaryText)
                        .lineLimit(1)
                    Image(minisSymbol: "chevron.up.chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(ChatColors.tertiaryText)
                }
                .frame(maxWidth: 130, minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Speed chip (tap to cycle 1×→1.25×→1.5×→2×).
            Button {
                state.nextSpeed(); bumpIdle()
            } label: {
                Text(Self.speedLabel(state.speechSpeed))
                    .font(.caption2.weight(.bold))
                    .lineLimit(1)
                    .foregroundStyle(state.speechSpeed > 1.0 ? ChatColors.tint : ChatColors.secondaryText)
                    // Fixed width sized for the widest label ("1.25×") so cycling
                    // through speeds doesn't change the chip width (→ no jitter).
                    .frame(width: 34)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(ChatColors.secondaryText.opacity(0.15)))
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Close (turn read-replies off).
            Button {
                state.disable()
            } label: {
                Image(minisSymbol: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ChatColors.secondaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .modifier(SpeechFloatingGlassSurface(shape: Capsule(), style: .pill))
        // Measured for the volume row above, which is made exactly as wide
        // (the model's name changes this width).
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { controlsWidth = proxy.size.width }
                .onChange(of: proxy.size.width) { controlsWidth = $0 }
        })
        // Let child buttons win taps. A real drag still repositions the pill.
        .simultaneousGesture(dragGesture)
    }

    // MARK: - Idle collapse

    private func bumpIdle() { scheduleIdleCollapse() }

    private func scheduleIdleCollapse() {
        idleCollapseToken &+= 1
        let token = idleCollapseToken
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.idleCollapseSeconds) {
            guard token == idleCollapseToken, expanded else { return }
            setExpanded(false)
        }
    }

    private func refreshModelLabel() {
        // Prefer the model that's ACTUALLY synthesizing (after a fail-over) so the
        // capsule reflects the live active model, not the configured default.
        modelLabel = voicePlayer.activeModelLabel ?? VoiceProviderResolver.outputModelLabel()
    }

    static func speedLabel(_ s: Float) -> String {
        if s == 2.0 { return "2×" }
        return "\(String(format: "%g", s))×"
    }
}

// MARK: - Synthesizing loading ring (rotating 75° arc)

/// A thin blue 75° arc traced on a `diameter`-wide circle, spinning continuously
/// while cloud TTS audio is being generated. Driven by `TimelineView(.animation)`
/// so it keeps spinning across compact↔expand morphs (no onAppear restart needed).
private struct RotatingArc: View {
    let diameter: CGFloat
    /// Arc length as a fraction of the full circle — 75° / 360° ≈ 0.208.
    private let arcFraction: CGFloat = 75.0 / 360.0
    /// Seconds per full revolution.
    private let period: Double = 0.9

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let angle = Angle(degrees: (t / period).truncatingRemainder(dividingBy: 1) * 360)
            Circle()
                .trim(from: 0, to: arcFraction)
                .stroke(ChatColors.tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .frame(width: diameter, height: diameter)
                .rotationEffect(angle)
        }
    }
}

// BEGIN SpeechCapsuleGeometry
/// [GH#399] Where the read-replies capsule may sit, as pure math (CoreGraphics
/// only) so MinisTests/Standalone/SpeechCapsuleGeometryTests.swift compiles it.
///
/// The bug: the drag clamp let the capsule's top reach the nav band
/// (`safeTop + 52`), while the "no stable place" rule hid it (opacity 0, no hit
/// testing) whenever its top was less than 8 pt below that band — 32 pt to
/// come back. A capsule dragged to the top was saved there, and from then on
/// it was invisible after every relaunch and every re-enable. Now both use ONE
/// top limit (`topLimit`), a capsule at rest can never be in the band, a bad
/// saved offset is discarded, and "cramped" pins the capsule instead of hiding it.
enum SpeechCapsuleGeometry {
    static func anchor(window: CGRect, size: CGSize, safeBottom: CGFloat,
                       gap: CGFloat, margin: CGFloat) -> CGRect {
        CGRect(x: window.maxX - margin - size.width,
               y: window.maxY - safeBottom - gap - size.height,
               width: size.width, height: size.height)
    }

    static func takeOver(_ offset: CGSize, lift: CGFloat) -> CGSize {
        CGSize(width: offset.width, height: offset.height - lift)
    }

    /// Clear gap the capsule's top keeps below the nav band.
    static let minStableHeadroom: CGFloat = 8
    /// Once cramped, extra room needed before counting as uncramped again.
    static let crampedHysteresis: CGFloat = 24
    /// Nav bar height + gap below it (matches the chat's navigation band).
    static let navBand: CGFloat = 44 + 8

    /// Highest point (smallest y) the capsule's top may reach.
    static func topLimit(safeTopInset: CGFloat) -> CGFloat {
        safeTopInset + navBand + minStableHeadroom
    }

    struct Bounds: Equatable {
        var minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat
        /// The window is too small to fit the capsule anywhere legal.
        var isEmpty: Bool { minX > maxX || minY > maxY }
    }

    /// Allowed drag offsets for a capsule whose un-offset top-left is
    /// (restLeft, restTop): inside the window's side margins, top at or below
    /// `topLimit`, bottom above `bottomReserve`.
    static func offsetBounds(restLeft: CGFloat, restTop: CGFloat, size: CGSize,
                             window: CGRect, topLimit: CGFloat,
                             bottomReserve: CGFloat, edgeMargin: CGFloat) -> Bounds {
        Bounds(minX: window.minX + edgeMargin - restLeft,
               maxX: window.maxX - edgeMargin - size.width - restLeft,
               minY: topLimit - restTop,
               maxY: window.maxY - bottomReserve - size.height - restTop)
    }

    /// Pull an offset inside `b`. On an empty axis the offset goes to 0 there
    /// (the resting corner) rather than to either inverted end.
    static func clamp(_ o: CGSize, into b: Bounds) -> CGSize {
        let x = b.minX <= b.maxX ? min(max(o.width, b.minX), b.maxX) : 0
        let y = b.minY <= b.maxY ? min(max(o.height, b.minY), b.maxY) : 0
        return CGSize(width: x, height: y)
    }

    /// [T-tts-capsule-home-fab] After a drag: clamp, then move horizontally to
    /// whichever side edge (left / right margin) is nearer. Height is kept.
    static func snapToSideEdge(_ o: CGSize, into b: Bounds) -> CGSize {
        let c = clamp(o, into: b)
        guard b.minX <= b.maxX else { return c }
        let x = (c.width - b.minX) < (b.maxX - c.width) ? b.minX : b.maxX
        return CGSize(width: x, height: c.height)
    }

    enum RestoreDecision: Equatable {
        /// Apply this (clamped) offset.
        case apply(CGSize)
        /// Delete the saved offset and use the resting corner.
        case discard(reason: String)
    }

    /// Decide what to do with a persisted offset.
    ///  - Corrupt (non-finite, or further than twice the window away): discard.
    ///  - Saved in THIS window size (or by a build that did not record the
    ///    size) and outside the bounds on the top side — the band the old clamp
    ///    allowed and the old hide rule made invisible — or no legal place at
    ///    all: discard, back to the resting corner.
    ///  - Otherwise (a valid offset, or one from a different window size after
    ///    rotation / a Stage Manager resize): clamp and apply, keeping the
    ///    user's chosen position as close as the new window allows.
    static func restoreDecision(saved: CGSize, savedWindowHeight: CGFloat?,
                                window: CGRect, bounds: Bounds,
                                tolerance: CGFloat = 1) -> RestoreDecision {
        guard saved.width.isFinite, saved.height.isFinite,
              abs(saved.width) <= window.width * 2, abs(saved.height) <= window.height * 2 else {
            return .discard(reason: "corrupt")
        }
        guard !bounds.isEmpty else { return .discard(reason: "no legal position in this window") }
        let sameWindow = savedWindowHeight.map { abs($0 - window.height) <= 1 } ?? true
        if sameWindow, saved.height < bounds.minY - tolerance {
            return .discard(reason: "above the top limit")
        }
        return .apply(clamp(saved, into: bounds))
    }

    /// How far to lift a capsule resting with its top at `restingTop` when
    /// the obstacles below need `requiredLift`. The lift is capped so the top
    /// never goes above `topLimit`; when the cap bites the capsule is
    /// "cramped" — pinned at the limit, still visible and tappable. Hysteresis
    /// keeps a value near the boundary from flipping the state every pass.
    static func placement(requiredLift: CGFloat, restingTop: CGFloat,
                          topLimit: CGFloat, wasCramped: Bool) -> (lift: CGFloat, cramped: Bool) {
        let maxLift = max(0, restingTop - topLimit)
        let cramped = wasCramped
            ? requiredLift > maxLift - crampedHysteresis
            : requiredLift > maxLift
        return (min(requiredLift, maxLift), cramped)
    }
}
// END SpeechCapsuleGeometry

private struct SpeechFloatingGlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let style: LiquidGlassStyle
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else if liquidGlassEnabled {
            content
                .clipShape(shape)
                .modifier(LiquidGlassSurface(shape: shape, style: style))
        } else {
            content
                .background(shape.fill(.ultraThinMaterial))
                .overlay(shape.stroke(ChatColors.toolBorder, lineWidth: 0.5))
        }
    }
}

/// [UI-261025-05] Whether the read-aloud controls exist at all (the floating
/// capsule's `isActive`), published only when that flips - so a view that
/// shows or hides an item for it (the home list's toolbar) is not rebuilt by
/// every playback state change the way observing VoiceOutputState would.
@MainActor
final class SpeechControlPresence: ObservableObject {
    static let shared = SpeechControlPresence()

    @Published private(set) var isActive = false

    private var cancellables: Set<AnyCancellable> = []

    private init() {
        let state = VoiceOutputState.shared
        let player = VoiceOutputPlayer.shared
        isActive = SpeechPlayerControl.isActive(state: state, player: player)
        // objectWillChange fires before the write; read on the next turn.
        state.objectWillChange.merge(with: player.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                let active = SpeechPlayerControl.isActive(state: state, player: player)
                if self?.isActive != active { self?.isActive = active }
            }
            .store(in: &cancellables)
    }
}
