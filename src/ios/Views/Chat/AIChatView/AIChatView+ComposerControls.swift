//
//  AIChatView+ComposerControls.swift
//  Minis - chat page (AIChatView)
//
//  AIChatView, composer controls: the attachments "+" button, the bottom row
//  (slash, edit-exit, language badge, read-aloud toggle, mic, send), the input
//  field or voice waveform, and the iPad composer resize handle / height.
//
//  Map of the AIChatView files: AIChatView/AIChatView.swift.
//

import AVFoundation
import AVKit
import Combine
import PhotosUI
import QuickLook
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

extension AIChatView {
    /// Attachment "+" button.
    /// iOS 16's Menu has a vertical alignment bug inside HStack that causes it
    /// to sit higher than sibling buttons when the keyboard is up.
    /// Use confirmationDialog on iOS 16, Menu on iOS 17+.
    @ViewBuilder
    private var attachmentMenuButton: some View {
        if #available(iOS 26.0, *) {
            attachmentNativeMenu
        } else if liquidGlassEnabled {
            LiquidGlassAnchorMenuButton(
                preferAboveAnchor: true,
                horizontalAnchor: .leading,
                anchorProbe: composerAnchorProbe,
                buildSections: { attachmentGlassMenuSections() },
                label: { attachmentMenuIcon }
            )
            .buttonStyle(.plain)
            .nagramTouchEffect(pressedScale: 1.09)
        } else if #available(iOS 17, *) {
            attachmentNativeMenu
        } else {
            Button { showAttachmentMenu = true } label: {
                attachmentMenuIcon
            }
            .confirmationDialog("Add Attachment", isPresented: $showAttachmentMenu) {
                Button { showCamera = true } label: { Label("Take Photo", minisSymbol: "camera") }
                Button { showPhotoPicker = true } label: { Label("Choose Photos & Videos", minisSymbol: "photo.on.rectangle") }
                Button { showDocumentPicker = true } label: { Label("Add File", minisSymbol: "doc") }
                if composerCompactEnabled && !voiceInputActive {
                    Button { toggleVoiceInput() } label: { Label("Voice Input", minisSymbol: "mic") }
                }
            }
        }
    }

    private var composerIconBg: Color {
        _ = chatWallpaperIdObserver
        _ = chatWallpaperDimObserver
        return ChatWallpaperControlColors.iconBg(isDark: colorScheme == .dark)
    }

    private var composerIconBorder: Color {
        _ = chatWallpaperIdObserver
        _ = chatWallpaperDimObserver
        return ChatWallpaperControlColors.iconBorder(isDark: colorScheme == .dark)
    }

    private var attachmentMenuIcon: some View {
        // [T-ios-voiceover-labels] Labelled on the shared `icon` so all branches
        // announce the same thing; otherwise VoiceOver reads "plus".
        Image(minisSymbol: "plus")
            .font(.system(size: composerControlIconSize, weight: .medium))
            .foregroundStyle(ChatColors.secondaryText)
            .frame(width: composerControlDiameter, height: composerControlDiameter)
            .accessibilityLabel(Text("Add attachment", comment: "VoiceOver label for the attachment button"))
            .background(composerIconBg)
            .clipShape(Circle())
            .overlay(Circle().stroke(composerIconBorder, lineWidth: 0.5))
            // [MOD composer-compact-20261210] No-op outside the compact card.
            .composerHitSlot(composerControlHitSlot, controlDiameter: composerControlDiameter)
    }

    private var attachmentNativeMenu: some View {
        Menu {
            Button { showCamera = true } label: { Label("Take Photo", minisSymbol: "camera") }
            Button { showPhotoPicker = true } label: { Label("Choose Photos & Videos", minisSymbol: "photo.on.rectangle") }
            Button { showDocumentPicker = true } label: { Label("Add File", minisSymbol: "doc") }
            if composerCompactEnabled && !voiceInputActive {
                Button { toggleVoiceInput() } label: { Label("Voice Input", minisSymbol: "mic") }
            }
        } label: {
            attachmentMenuIcon
        }
    }

    private func attachmentGlassMenuSections() -> [LiquidGlassMenuSection] {
        let cameraItem = LiquidGlassMenuItem(
            title: AppLocalized("Take Photo"),
            systemImage: "camera",
            action: { showCamera = true }
        )
        let photoItem = LiquidGlassMenuItem(
            title: AppLocalized("Choose Photos & Videos"),
            systemImage: "photo.on.rectangle",
            action: { showPhotoPicker = true }
        )
        let fileItem = LiquidGlassMenuItem(
            title: AppLocalized("Add File"),
            systemImage: "doc",
            action: { showDocumentPicker = true }
        )
        var items = [cameraItem, photoItem, fileItem]
        if composerCompactEnabled && !voiceInputActive {
            items.append(LiquidGlassMenuItem(title: AppLocalized("Voice Input"), systemImage: "mic", action: { toggleVoiceInput() }))
        }
        return [LiquidGlassMenuSection(items: items)]
    }

    /// Bottom toolbar under the text field (+ / edit-exit / mic / send).
    /// Returns AnyView to keep `inputBar`'s generic type compact; SwiftUI
    /// runtime demangle chokes on deep nested types otherwise.
    var inputBottomRow: AnyView {
        let row = HStack(spacing: ComposerGeometry.bottomRowSpacing) {
            attachmentMenuButton
            if !composerCompactEnabled { slashMenuButton }
            if vm.editingMessageIndex != nil { editExitButton }
            Spacer()
                // [FIX-261030-14] VoiceOver-only "Message field" strip over the
                // gap between the leading and trailing buttons. An overlay, so
                // the spacer still does all the layout; absent without VoiceOver.
                .overlay {
                    // Captures the focus binding and `vm`, never this view
                    // ([T-ios-crash-objectdestroy-composer-uaf]).
                    ComposerLandingStrip(minHeight: Self.composerRowControlSize) { [focus = $inputFocused, vm] in
                        focus.wrappedValue = true
                        ComposerVoiceOverFocus.request(sessionId: vm.sessionId, activation: true)
                    }
                    // Read right after the text field, before + and /.
                    .accessibilitySortPriority(Self.landingStripSortPriority)
                }
            // Mutually exclusive with editExitButton: while editing a past
            // message the exit capsule owns this row — showing both capsules
            // overflows the row and they render overlapped.
            // [UI-261025-03] In the vertical bar read replies is a bar item.
            // [FIX-261027-04] Not while the voice transcript is edited: the
            // row is then +, /, keyboard / mic and send.
            if voiceInputActive, vm.editingMessageIndex == nil, !chatUsesVerticalBar, !voiceVM.isEditingTranscript {
                readAloudToolbarToggle
                Spacer()
            }
            micButtonContainer
            sendButton
        }
        // [FEAT-261108-05] The hidden window anchor for this chat's browser
        // tabs, in the gap under "+" and "/": 1x1, clipped, alpha 0.01, no
        // touches, not accessible. A background, so it adds nothing to the
        // row's layout. See WebViewPlacement.
        .background(alignment: .bottomLeading) {
            BrowserTabAnchorSlot(pool: vm.browserTabPool)
                .frame(width: WebViewAnchorHostView.side, height: WebViewAnchorHostView.side)
                .offset(x: Self.composerRowControlSize / 2, y: 6)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        return AnyView(row)
    }

    /// [T-ios-de-voice-toolbar] Fixed controls in `inputBottomRow`: two leading
    /// buttons, the mic and the send button, plus the four HStack gaps between
    /// them. Everything left over is what the read-aloud capsule may use.
    private static var readAloudRowFixedWidth: CGFloat {
        ComposerGeometry.buttonDiameter * 4 + ComposerGeometry.bottomRowSpacing * 4
    }
    static let composerRowControlSize: CGFloat = 34

    /// [FIX-261030-14] VoiceOver order inside the composer: text field, then
    /// the landing strip, then the row's buttons (default priority 0).
    static let composerFieldSortPriority: Double = 3
    static let landingStripSortPriority: Double = 2

    /// Free width below which the toggle drops its text and becomes icon-only.
    ///
    /// Measured, not guessed. Capsule width is icon(16) + spacing(5) + text +
    /// padding(20); at `minimumScaleFactor(0.75)` the shipped translations need
    /// 86pt (zh-Hans) to 161pt (fil), with German at 141pt and English 105pt.
    ///
    /// 130pt is the point where a mid-length label still reads comfortably.
    /// It is deliberately BELOW the longest string's 161pt: the gate is on
    /// available width, and between 130pt and a given string's own need the
    /// scale factor absorbs the difference — so a long label degrades by
    /// shrinking (readable) before it degrades by vanishing. Only when the row
    /// drops under 130pt, where even a short label would be cramped against
    /// the mic and send buttons, does the text go entirely.
    ///
    /// Effect per device (usable = width − 24 side padding − 184 fixed):
    /// 320pt SE → 112pt → icon-only (the reported German case);
    /// 375pt mini → 167pt, 393pt → 185pt, 430pt → 222pt → label kept.
    private static let readAloudLabelMinWidth: CGFloat = 130

    /// Whether the read-aloud toggle shows its text label.
    ///
    /// Width-driven rather than size-class or locale driven: the failure is
    /// "this particular string does not fit in this particular row", and a
    /// size class says nothing about string length. A locale allow-list would
    /// have to be revisited on every new translation.
    private var showReadAloudLabel: Bool {
        // Before the first measurement, assume room. On every real device the
        // wide case is the common one, and a label that flickers in on the
        // second frame is worse than one that briefly overflows on a phone
        // narrow enough to be rare.
        guard inputBottomRowWidth > 0 else { return true }
        return inputBottomRowWidth - Self.readAloudRowFixedWidth >= Self.readAloudLabelMinWidth
    }

    /// "Read replies aloud" toggle shown centered in the toolbar during voice
    /// input (TTS on/off). Styled like the other secondary toolbar controls.
    private var readAloudToolbarToggle: some View {
        // Source of truth = vm.speakEnabled (also driven by the floating speaker's
        // tap-cycle / long-press-off), so this toggle reflects those changes too.
        // Three states, in lockstep with the global voice-output capsule:
        //  • disabled  (!isEnabled)        → gray, slashed speaker
        //  • muted     (isEnabled & muted) → accent, slashed speaker
        //  • active    (isEnabled & !muted)→ accent, wave speaker
        let on = voiceOutput.isEnabled
        let muted = voiceOutput.isMuted
        return Button {
            if on && !muted {
                // Active → mute (temporary silence, capsule stays visible).
                voiceOutput.isMuted = true
            } else if on && muted {
                // Muted → fully off (capsule hides).
                vm.speakEnabled = false
                VoiceOutputPreferences.isEnabled = false
            } else {
                // Off → turn on (resume last speed, un-muted).
                voiceOutput.isMuted = false
                vm.speakEnabled = true
                VoiceOutputPreferences.isEnabled = true
            }
        } label: {
            HStack(spacing: 5) {
                // Fixed-width icon slot so the size stays constant when the glyph
                // swaps between wave / slash.
                // [T-ios-voiceover-labels] The glyph only mirrors the on/off
                // state that the accessibilityValue below already announces,
                // and the row carries visible text — so it is pure decoration
                // for VoiceOver and would otherwise be read as
                // "speaker wave 2 fill".
                Image(minisSymbol: (on && !muted) ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 12))
                    .frame(width: 16)
                    .accessibilityHidden(true)
                // [T-ios-de-voice-toolbar] The label is the only part of this
                // row that may shrink, and past a point it disappears entirely,
                // leaving the speaker glyph as an icon-only control.
                //
                // Two stages because one is not enough: `minimumScaleFactor`
                // recovers ~25% of the width, which covers the mild cases
                // (fr/pl/tr on a 375pt screen) but not German at 320pt, where
                // the capsule needs 174pt against 112pt of free space. Rather
                // than let the text squash to an unreadable size, the label is
                // dropped below `readAloudLabelMinWidth` and the glyph — which
                // already carries the on/off/muted state — stands alone.
                if showReadAloudLabel {
                    Text("Read replies", comment: "Voice TTS toggle (compact)")
                        .font(.subheadline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(-1)
                        .transition(.opacity)
                }
            }
            .foregroundStyle(on ? ChatColors.tint : ChatColors.secondaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(on ? ChatColors.tint.opacity(0.15)
                                  : ChatColors.secondaryText.opacity(0.10))
            )
        }
        .buttonStyle(.plain)
        // [T-ios-de-voice-toolbar] Name the control explicitly. It used to be
        // named implicitly by the visible Text, which is exactly what the
        // icon-only fallback removes — and the glyph beside it is
        // `accessibilityHidden`, so without this the button would announce as
        // unnamed on a narrow screen. Stating it unconditionally keeps the name
        // identical in both layouts rather than having it appear and disappear.
        .accessibilityLabel(Text("Read replies", comment: "Voice TTS toggle (compact)"))
        // [T-ios-voiceover-labels] State goes in the VALUE, not the label:
        // folding "on"/"off" into the label would lose VoiceOver's own
        // "on/off" semantics and make the control's name change as it toggles.
        // Muted is a third state the glyph distinguishes visually, so it is
        // announced too rather than being flattened into "on".
        .accessibilityValue(Text(
            on ? (muted
                    ? AppLocalized("On, muted", comment: "VoiceOver value for the read-replies toggle when enabled but muted")
                    : AppLocalized("On", comment: "VoiceOver value for the read-replies toggle when enabled"))
               : AppLocalized("Off", comment: "VoiceOver value for the read-replies toggle when disabled")
        ))
        .accessibilityHint(Text("Toggles reading replies aloud", comment: "VoiceOver hint for the read-replies toggle"))
    }

    /// `/` button that opens the slash command menu.
    private var slashMenuButton: some View {
        Button {
            if vm.showSlashMenu {
                vm.dismissSlashMenu()
            } else {
                vm.showSlashMenuOverInput()
                inputFocused = true
            }
        } label: {
            Text("/")
                .font(.system(size: composerControlIconSize, weight: .semibold, design: .rounded))
                .italic()
                .foregroundStyle(ChatColors.secondaryText)
                .frame(width: composerControlDiameter, height: composerControlDiameter)
                .background(composerIconBg)
                .clipShape(Circle())
                .overlay(Circle().stroke(composerIconBorder, lineWidth: 0.5))
                // [MOD composer-compact-20261210] No-op outside the compact card.
                .composerHitSlot(composerControlHitSlot, controlDiameter: composerControlDiameter)
        }
    }

    /// "Exit Edit Mode" capsule shown while editing a past message.
    private var editExitButton: some View {
        Button {
            vm.cancelEdit()
        } label: {
            Text("Exit Edit Mode", comment: "Cancel message editing")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ChatColors.secondaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(composerIconBg)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(composerIconBorder, lineWidth: 0.5))
        }
    }

    /// Speech language badge shown only while recording.
    private var languageBadgeButton: some View {
        Button {
            speechManager.showLanguagePicker = true
        } label: {
            Text(speechManager.languageLabel)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ChatColors.secondaryText)
                .frame(width: ComposerGeometry.buttonDiameter, height: ComposerGeometry.buttonDiameter)
                .background(composerIconBg)
                .clipShape(Circle())
                .overlay(Circle().stroke(composerIconBorder, lineWidth: 0.5))
        }
    }

    /// Mic button plus the attached language-picker sheet.
    private var micButtonContainer: some View {
        MicButton(speechManager: speechManager,
                  inputFocused: $inputFocused,
                  onTap: { toggleVoiceInput() },
                  isVoiceActive: voiceInputActive,
                  diameter: composerControlDiameter,
                  hitSlot: composerControlHitSlot)
    }

    /// [MOD composer-compact-20261210] The single voice entry point, lifted out
    /// of `micButtonContainer` so the compact card's fixed trailing slot can
    /// drive the very same switch (the mic there is the same control, in the
    /// same place the send arrow uses).
    func toggleVoiceInput() {
        if composerCompactEnabled {
            if voiceInputActive { finishCompactVoice() }
            else {
                composerVoiceCaret = vm.inputCaret
                voiceVM.reset()
                vm.voiceUsedInComposition = true
                inputFocused = false
                voiceInputActive = true
            }
            return
        }
        if voiceInputActive {
            // Already in voice mode — the "T" button switches back to text.
            // [T-ios-voice-keyboard-text-carry] Keep the transcript: the
            // composer mirrors it, so clearing here would empty the input
            // box and lose the dictated text on the way back to keyboard.
            voiceVM.reset(clearTranscript: false)
            withAnimation(NagramMotion.smoothFold) { voiceInputActive = false }
        } else {
            // Mark the composition as voice-assisted (committed to the
            // "voice" input-mode preference only at send time). Switch the
            // composer into inline voice mode — the single voice entry point.
            vm.voiceUsedInComposition = true
            // Switching text→voice opens the panel expanded this one time;
            // afterwards it resumes the remembered expand/compact state.
            VoiceModePreference.shared.enteredFromText = true
            withAnimation(NagramMotion.smoothFold) { voiceInputActive = true }
        }
    }

    private func finishCompactVoice() {
        guard !voiceVM.isFinishingForSend else { return }
        voiceVM.finishCaptureForSend { ready in
            guard ready, voiceInputActive else { return }
            let spoken = voiceVM.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !spoken.isEmpty {
                let draft = vm.inputText
                let utf16 = draft.utf16
                let requested = max(0, min(composerVoiceCaret ?? vm.inputCaret, utf16.count))
                var offset = requested
                while offset > 0 && String.Index(utf16.index(utf16.startIndex, offsetBy: offset), within: draft) == nil {
                    offset -= 1
                }
                let index = String.Index(utf16.index(utf16.startIndex, offsetBy: offset), within: draft) ?? draft.startIndex
                let prefix = draft[..<index]
                let suffix = draft[index...]
                let leading = prefix.last.map { $0.isASCII && $0.isLetter } == true && spoken.first.map { $0.isASCII && $0.isLetter } == true ? " " : ""
                let trailing = suffix.first.map { $0.isASCII && $0.isLetter } == true && spoken.last.map { $0.isASCII && $0.isLetter } == true ? " " : ""
                vm.inputText = String(prefix) + leading + spoken + trailing + String(suffix)
                vm.pendingCaret = offset + (leading + spoken).utf16.count
            }
            cancelCompactVoice()
            DispatchQueue.main.async {
                guard !voiceInputActive, !hasOverlayPresented,
                      canRunDelayedComposerFocus("voice-compact-return") else { return }
                inputFocused = true
            }
        }
    }

    private func cancelCompactVoice() {
        voiceVM.reset()
        composerVoiceCaret = nil
        voiceInputActive = false
    }

    /// Send / Enqueue / Stop circular button.
    ///
    /// [T-ios-voiceover-labels] All three states are icon-only, and two of them
    /// (send / enqueue) use the SAME glyph, so without explicit labels
    /// VoiceOver reads "arrow up circle fill" for both and a blind user cannot
    /// tell what pressing it will do. Each branch therefore names its own
    /// action; the destructive one also carries a hint.
    /// [T-sub-agents-busy] Extracted into its own struct so it can observe
    /// `AgentJobRegistry` without adding another `@StateObject` to
    /// `AIChatView` — the same reason `SessionLockGateOverlay` was split out
    /// (this body's generic depth already blew iOS 26's metadata budget once).
    private var sendButton: some View {
        ChatSendButton(vm: vm,
                       canSend: canSend,
                       canEnqueue: canEnqueue,
                       isWaitingToSendVoice: isWaitingToSendVoice,
                       // [T-ios-crash-objectdestroy-sendbutton-uaf] Through the
                       // channel: a closure calling performSend() captures the
                       // whole AIChatView and the button stores it.
                       onSend: { [composerActions] in _ = composerActions.send(.send) },
                       onEnqueue: { [composerActions] in _ = composerActions.send(.enqueue) })
    }

    /// Either the multi-line text field or the audio waveform, depending on
    /// whether speech recording is active. Returning `AnyView` erases the
    /// nested `PastableTextView` generic so SwiftUI's runtime type metadata
    /// decoder doesn't recurse past its stack limit (see crash 2026-04-17
    /// where `AIChatView.inputBar.getter` blew the stack via
    /// `__swift_instantiateConcreteTypeFromMangledNameV2`).
    var inputFieldOrWaveform: AnyView {
        // [T-ios-chat-body-stack-erase] Deepest app frame of the chat page's
        // body; record how much main-thread stack is left here (new lows only).
        MainStackHeadroom.note("chat-input")
        let topPadding: CGFloat = (vm.attachments.isEmpty && vm.loadingVideoCount == 0) ? 16 : 11
        if voiceInputActive {
            return AnyView(
                // [voice-correction §6] Recent conversation turns, straight from the
                // already-loaded in-memory list (§12.1 forbids a DB query on this path),
                // budgeted by CorrectionContextBuilder.
                InlineVoiceInputView(
                    viewModel: voiceVM,
                    inputText: composerCompactEnabled ? .constant("") : inputTextBinding,
                    onPasteImage: { image in vm.addImageAttachment(image) },
                    onPasteFile: { url in vm.addFileAttachment(from: url) },
                    onPasteLongText: { text in vm.stashPastedText(text) },
                    conversationContext: {
                        voiceCorrectionContext(from: vm.messages,
                                               viewport: vm.captureViewportSnapshot?())
                    },
                    // [T-ios-context-usage-hint] Same request the text composer
                    // gets; the voice panel renders it in its status line.
                    contextUsageHint: vm.contextUsageHint,
                    compactComposer: composerCompactEnabled,
                    onCompactStop: { finishCompactVoice() },
                    // [FIX-261025-25] Caps the panel to the visible area.
                    room: composerRoom,
                    // [FIX-261025-25] Shared with swipe-to-send.
                    transcriptScroll: voiceTranscriptScroll
                )
                .frame(height: composerCompactEnabled ? ComposerCompactLayout.idleMinHeight : nil)
            )
        }
        if speechManager.state == .recording {
            // Transcript area grows with content up to a cap (~5 lines),
            // then scrolls internally. ScrollView is greedy in its scroll
            // axis, so we measure the Text's intrinsic height via a
            // GeometryReader preference and clamp the ScrollView frame to
            // min(measured, cap).
            let transcriptMaxHeight: CGFloat = 100
            let waveform = VStack(spacing: 6) {
                AudioWaveformView(levels: speechManager.audioLevels)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 8)
                if !speechManager.recognizedText.isEmpty {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            Text(speechManager.recognizedText)
                                .font(.subheadline)
                                .foregroundStyle(ChatColors.secondaryText)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .background(GeometryReader { geo in
                                    Color.clear.preference(key: TranscriptHeightKey.self, value: geo.size.height)
                                })
                                .id("transcriptTail")
                        }
                        .frame(height: min(max(transcriptHeight, 22), transcriptMaxHeight))
                        .onPreferenceChange(TranscriptHeightKey.self) { transcriptHeight = $0 }
                        .onReceive(speechManager.$recognizedText) { _ in
                            withAnimation(.linear(duration: 0.1)) {
                                proxy.scrollTo("transcriptTail", anchor: .bottom)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, topPadding)
            .padding(.bottom, 10)
            return AnyView(waveform)
        }
        _ = returnKeyBehavior  // [T-send-longpress-return-mode] dependency, see declaration
        let field = PastableTextView(
            text: inputTextBinding,
            isFocused: $inputFocused,
            hasSelection: $inputHasSelection,
            isScrollable: $inputIsScrollable,
            isAtScrollBottom: $inputAtScrollBottom,
            // `String(localized:)` with an interpolation extracts the
            // `%@` form ("Message %@ (@ to mention files)") as the lookup
            // key in Localizable.xcstrings, so translators get one
            // parameterized entry per locale instead of one per soul name.
            placeholder: AppLocalized("Message \(soulName) (@ to mention files)"),
            // [T-ios-composer-placeholder-rotation] Feature hints cycled
            // while the composer sits empty. Same parameterized-`%@` rule as
            // the default above: the soul name is interpolated INTO the
            // localized key, never concatenated onto it, so each hint stays
            // one translatable entry rather than one per soul name.
            placeholderRotation: [
                AppLocalized("Try @ to mention files for \(soulName) to read"),
                AppLocalized("Type / for SKILLs and quick commands"),
                composerCompactEnabled ? AppLocalized("Drop text to send") : AppLocalized("Try dragging text into the chat to send it"),
                AppLocalized("Long-press anywhere in a reply to select and copy it all"),
                // Unlike the hints above, this one points at a Setting rather
                // than an in-composer gesture, and so takes no soul name — the
                // Return Key preference (Settings -> Appearance) is global.
                AppLocalized("Minis can make the Return key send or insert a newline"),
            ],
            // [T-ios-composer-placeholder-rotation] Rotate on the very first
            // focus too, but only when there is already a conversation to
            // apply the hints to. In an empty session the default ("Message
            // <soul>…") is the one line that tells a new user what the field
            // is for, so it stays put until they have actually sent something.
            singleLinePlaceholder: composerCompactEnabled,
            centerPlaceholderVertically: composerCompactEnabled && !composerCompactState.isEditingLayout,
            shortPlaceholder: AppLocalized("Message \(soulName)"),
            placeholderRotatesOnFirstFocus: !vm.messages.isEmpty,
            // [T-ios-context-usage-hint] One request per finished turn; the
            // Coordinator debounces and shows it for a few seconds.
            contextUsageHint: vm.contextUsageHint,
            // [T-ios-crash-objectdestroy-composer-uaf] Every stored closure
            // below captures ONLY a class reference (`vm`, `composerActions`),
            // never this view. Passing `handleReturnKey` & co. (instance
            // methods) or reading `vm` through `self` put a whole AIChatView
            // copy into each closure context; when SwiftUI's graph teardown
            // released it, the stale copy was destroyed after its @State boxes
            // were gone — `objectdestroy.NNTm` under `destroy for
            // PastableTextView` (build 25, iOS 16.0.3 / 17.3.1).
            onPasteImage: { [vm] image in vm.addImageAttachment(image) },
            onPasteFile: { [vm] url in vm.addFileAttachment(from: url) },
            // [T-paste-placeholder] Long pasted text stays inline: the vm
            // stashes it and the composer inserts the returned `[pasted#N]`.
            onPasteLongText: { [vm] text in vm.stashPastedText(text) },
            onReturnKey: { [composerActions] in _ = composerActions.send(.returnKey) },
            onArrowUp: { [composerActions] in composerActions.send(.arrowUp) },
            onArrowDown: { [composerActions] in composerActions.send(.arrowDown) },
            onTab: { [composerActions] in composerActions.send(.tab) },
            onCaretChange: { [composerActions] caret in _ = composerActions.send(.caret(caret)) },
            onSelectionReplace: { before, after in
                // [T-text-input-correction-source] Feed composer select-and-
                // replace edits into the SAME correction learner as voice
                // transcript fixes, tagged source=text_input. Fire-and-forget
                // off the keystroke path (design §12.2). The recorder applies
                // the phonetic-admission + consent gate, so a plain reword is
                // dropped and nothing is stored without opt-in. locale "zh" is
                // the only phonetic normalizer currently active; the composer
                // has no ASR language context, and a non-normalizable locale
                // would just be discarded downstream.
                Task.detached(priority: .utility) {
                    await VoiceCorrectionRecorder.shared.recordEdit(
                        before: before, after: after,
                        locale: "zh", source: "text_input")
                }
            },
            desiredCaret: vm.pendingCaret,
            // [T-ipad-composer-resize] Raise the text view's growth cap in
            // lockstep with the dragged frame, otherwise text would scroll at
            // 120pt inside a taller box and the extra space would be dead.
            maxHeightOverride: composerTextHeight
        )
        // [FIX-261030-14] Read first in the composer, with the landing strip
        // (`landingStripSortPriority`) straight after it, ahead of the row's buttons.
        return AnyView(composerBody(field: field, topPadding: topPadding)
            .accessibilitySortPriority(Self.composerFieldSortPriority))
    }

    // MARK: - [MOD composer-compact-20261210] Compact card

    /// Whether the compact card applies. iPhone only: iPad keeps the
    /// draggable-height composer with mic and send side by side, and Mac
    /// Catalyst reports `.pad`, so both keep the legacy layout byte for byte.
    var composerCompactEnabled: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }

    /// Visual diameter of the composer's small controls: 34pt in the compact
    /// card, the legacy Dock-concentric size everywhere else.
    var composerControlDiameter: CGFloat {
        composerCompactEnabled ? ComposerCompactLayout.controlDiameter
                               : ComposerGeometry.buttonDiameter
    }

    /// Touch target around those controls: the 44pt slot in the compact card,
    /// the control's own bounds otherwise (0 = "add no padding").
    var composerControlHitSlot: CGFloat {
        composerCompactEnabled ? ComposerCompactLayout.hitSlot : 0
    }

    var composerControlIconSize: CGFloat {
        composerCompactEnabled ? 17 : ComposerGeometry.buttonIconFontSize
    }

    /// Outer radius of the composer card: 27pt in the compact card, the legacy
    /// Dock-concentric value everywhere else. `ComposerSurface` and
    /// `ComposerContextGlow` both take it, so the material, the glow and the
    /// tap shape can never disagree.
    var composerShapeRadius: CGFloat {
        composerCompactState.isEnabled ? ComposerCompactLayout.cornerRadius
                                       : ComposerGeometry.cornerRadius
    }

    /// "There is something in the composer": non-blank text, any attachment
    /// chip (a loading one included — the Send arrow then stays disabled
    /// exactly as before), or speech still being recognised. This is the
    /// trailing slot's gate, not `canSend`: the slot must not flip back to the
    /// mic while an attachment is still being prepared.
    var hasComposerDraftContent: Bool {
        if !vm.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if !vm.attachments.isEmpty || vm.loadingVideoCount > 0 { return true }
        return voiceOwesText
    }

    /// The compact card's layout state, resolved in one place.
    var composerCompactState: ComposerCompactState {
        ComposerCompactState.resolve(isEnabled: composerCompactEnabled,
                                     isFocused: inputFocused && !composerKeyboardHiding,
                                     isVoiceActive: voiceInputActive)
    }

    /// Finite ease-out curve for the compact card's bottom-anchored 54pt ↔ 92pt
    /// morph. Collapse finishes in 160ms (ahead of iOS 16's ~250ms keyboard
    /// drop) with zero spring tail so the shell never keeps settling after "+"
    /// has already come to rest.
    func composerCompactMorphAnimation(expanding: Bool) -> Animation? {
        guard !UIAccessibility.isReduceMotionEnabled else { return nil }
        return expanding
            ? .timingCurve(0.22, 1.0, 0.36, 1.0, duration: ComposerCompactMorphGeometry.expandDuration)
            : .easeOut(duration: ComposerCompactMorphGeometry.collapseDuration)
    }

    /// The compact card's content: one persistent editor above one persistent
    /// bottom-anchored control row.
    ///
    /// Because `hitSlotInset (5) + hitSlot (44) + hitSlotInset (5) == 54`
    /// equals `idleMinHeight`, "+" and the trailing mic/send slot sit at the
    /// exact same bottom-leading / bottom-trailing coordinates in BOTH idle
    /// (54pt) and editing (92pt+). Hosting them once in `compactToolRow` inside
    /// a bottom-anchored `ZStack` keeps their identity continuous across
    /// idle ↔ editing (Claude-style glide, zero cross-fade flash), while only
    /// the editing-only middle controls fade/scale in place.
    var composerCompactBody: some View {
        let state = composerCompactState
        let isSingleLine = !voiceInputActive
            && speechManager.state != .recording
            && !inputIsScrollable
            && vm.attachments.isEmpty
            && vm.loadingVideoCount == 0
            && vm.pastedTexts.isEmpty
            && composerFieldProbe.height <= 32
        return ZStack(alignment: .bottom) {
            inputFieldOrWaveform
                .modifier(ComposerCompactEditorGlideModifier(
                    isEditing: state.isEditingLayout,
                    enabled: state.isEnabled,
                    isSingleLine: isSingleLine
                ))
                .frame(maxWidth: .infinity,
                       minHeight: state.minHeight,
                       alignment: state.isEditingLayout ? .top : .center)

            compactToolRow
                // [T-ios-de-voice-toolbar] Measure the row so the
                // read-aloud toggle can decide whether its label fits.
                // `onGeometryChange`, NOT a GeometryReader background —
                // see [T-ios-geometry-observer-crash].
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { w in
                    guard w > 0, abs(w - inputBottomRowWidth) > 0.5 else { return }
                    inputBottomRowWidth = w
                }
                .padding(.horizontal, ComposerCompactLayout.hitSlotInset)
                .padding(.bottom, ComposerCompactLayout.hitSlotInset)
        }
        .frame(minHeight: state.minHeight, alignment: .bottom)
    }

    /// Persistent bottom control row: leading "+" (or voice cancel) and
    /// trailing mic/send (or voice keyboard toggle) keep one continuous
    /// identity across idle ↔ editing, while the editing-only middle controls
    /// (edit-exit, model capsule, read-aloud) fade/scale cleanly and yield
    /// hit-testing in idle so taps in the centre reach the text field directly.
    var compactToolRow: AnyView {
        let state = composerCompactState
        let showMiddle = state.isEditingLayout
        let row = HStack(spacing: ComposerCompactLayout.toolRowSpacing) {
            Group {
                if voiceInputActive && (voiceVM.state == .recording || VoiceModePreference.shared.isCapturing || voiceVM.isFinishingForSend) {
                    compactRoundButton("xmark", label: "Cancel", action: { cancelCompactVoice() })
                } else {
                    attachmentMenuButton
                }
            }
            HStack(spacing: ComposerCompactLayout.toolRowSpacing) {
                if vm.editingMessageIndex != nil { editExitButton }
                ComposerCompactMorphMiddleSlot(showsInSteadyState: state.showsModelCapsule) {
                    composerModelCapsule
                }
                Spacer(minLength: 0).layoutPriority(-1)
                compactRoundButton("speaker.wave.2", label: "Read replies", action: { readLatestComposerReply() })
                    .disabled(vm.messages.isEmpty)
            }
            .modifier(ComposerCompactMiddleFadeModifier(enabled: state.isEnabled))
            .allowsHitTesting(showMiddle)
            .accessibilityHidden(!showMiddle)

            Group {
                if voiceInputActive {
                    compactRoundButton("keyboard", label: "Keyboard", action: { toggleVoiceInput() })
                } else {
                    composerTrailingSlot
                }
            }
        }
        .frame(height: ComposerCompactLayout.hitSlot)
        return AnyView(row)
    }

    private func compactRoundButton(_ icon: String, label: StaticString, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(minisSymbol: icon)
                .font(.system(size: composerControlIconSize, weight: .medium))
                .foregroundStyle(ChatColors.secondaryText)
                .frame(width: composerControlDiameter, height: composerControlDiameter)
                .background(Circle().fill(composerIconBg))
                .overlay(Circle().strokeBorder(composerIconBorder, lineWidth: 0.5))
                .composerHitSlot(composerControlHitSlot, controlDiameter: composerControlDiameter)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(AppLocalized(label)))
    }

    private func readLatestComposerReply() {
        let activeID = vm.isProcessing ? vm.messages.last?.id : nil
        guard let reply = vm.messages.last(where: { message in
            message.role == .assistant && message.id != activeID && message.blocks.contains {
                if case .text = $0.kind { return !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                return false
            }
        }) else { return }
        vm.readReplyFromStart(reply)
    }

    /// The fixed trailing slot: one control, one place. Empty + idle → mic;
    /// anything to send, a send waiting on speech recognition, or a live turn →
    /// send / queue / stop. See `ComposerTrailingSlotView`.
    private var composerTrailingSlot: some View {
        ComposerTrailingSlotView(
            vm: vm,
            speechManager: speechManager,
            inputFocused: $inputFocused,
            canSend: canSend,
            canEnqueue: canEnqueue,
            isWaitingToSendVoice: isWaitingToSendVoice,
            hasDraftContent: hasComposerDraftContent,
            controlDiameter: composerControlDiameter,
            hitSlot: composerControlHitSlot,
            isVoiceActive: voiceInputActive,
            onSend: { performSend() },
            onEnqueue: { performEnqueue() },
            onVoiceTap: { toggleVoiceInput() }
        )
    }

    /// "Model · thinking ▾" capsule in the editing card's tool row.
    ///
    /// It is a second TRIGGER for the existing picker and nothing more: the tap
    /// sets the same `showModelPicker` the navbar's model entry sets, so both
    /// entries present the one `SessionModelPicker` sheet, over the same model
    /// state and the same switching logic. No second picker, no local copy of
    /// the model state, no change to the navbar entry.
    private var composerModelCapsule: some View {
        let display = SessionModelDisplay(store: configStore, draftGroupId: vm.initialGroupId)
        // The model's own short name, not the group name the navbar shows for a
        // group-bound session: the capsule is about the model being used.
        let name = display.resolvedDetail(for: vm.sessionId)?.modelName
            ?? display.displayName(for: vm.sessionId)
        // Same gate the navbar's thinking badge uses: an enabled level always
        // shows, "Off" only for models that support reasoning. A model without
        // thinking support grows no level label at all.
        let showsLevel = !vm.availableThinkingLevels.isEmpty
            && (vm.currentThinkingLevel.isEnabled || vm.currentModelSupportsReasoning)
        return HStack(spacing: 0) {
            Button(action: openModelPickerFromComposer) {
                HStack(spacing: 4) {
                    Text(name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !showsLevel { composerPickerChevron }
                }
                .padding(.leading, 12)
                .padding(.trailing, showsLevel ? 5 : 12)
                .frame(minHeight: ComposerCompactLayout.hitSlot)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Model", comment: "VoiceOver label for the model picker button"))
            .accessibilityValue(Text(name))

            if showsLevel {
                Button {
                    composerModelPickerRestore = ComposerFocusRestore(wasFocused: inputFocused, caret: vm.inputCaret)
                    showThinkingLevelSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: "·").foregroundStyle(ChatColors.tertiaryText)
                        Text(vm.currentThinkingLevel.displayName).lineLimit(1)
                        composerPickerChevron
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.leading, 2)
                    .padding(.trailing, 12)
                    .frame(minHeight: ComposerCompactLayout.hitSlot)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
                .accessibilityLabel(Text("Thinking Level"))
                .accessibilityValue(Text(vm.currentThinkingLevel.displayName))
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(ChatColors.secondaryText)
        .background {
            Capsule().fill(composerIconBg)
                .overlay(Capsule().stroke(composerIconBorder, lineWidth: 0.5))
                .frame(height: ComposerCompactLayout.controlDiameter)
                .allowsHitTesting(false)
        }
    }

    private var composerPickerChevron: some View {
        Image(minisSymbol: "chevron.down")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(ChatColors.tertiaryText)
            .accessibilityHidden(true)
    }

    /// [MOD composer-compact-20261210] Open the SAME picker sheet the navbar's
    /// model entry opens (`showModelPicker` → `SessionModelPicker`), after
    /// remembering whether the composer was focused and where the caret was.
    ///
    /// Presenting a sheet resigns first responder, so the keyboard drops and
    /// the card falls back to its idle row; that is expected. The capture is
    /// what lets the dismissal put both back. Nothing here sends or changes the
    /// model: the picker's existing bindings do that, exactly as from the
    /// navbar.
    func openModelPickerFromComposer() {
        composerModelPickerRestore = ComposerFocusRestore(wasFocused: inputFocused,
                                                        caret: vm.inputCaret)
        showModelPicker = true
    }

    /// Dismissal half of `openModelPickerFromComposer()`: restore what the
    /// presentation took away, and only if the composer HAD focus — a tap from
    /// an unfocused composer must not raise the keyboard on the way back.
    func restoreComposerFocusAfterModelPicker() {
        guard let restore = composerModelPickerRestore else { return }
        composerModelPickerRestore = nil
        guard restore.wasFocused else { return }
        // The sheet's dismissal is still animating; asking for first responder
        // now would be swallowed by it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard !hasOverlayPresented, canRunDelayedComposerFocus("model-picker-restore") else { return }
            // Only when something actually moved the caret: arming
            // `pendingCaret` unconditionally would leave it set (nothing
            // publishes a matching caret) and the text view would keep forcing
            // that offset on later edits.
            if vm.inputCaret != restore.caret { vm.pendingCaret = restore.caret }
            inputFocused = true
        }
    }

    /// [T-ipad-composer-resize] Wraps the text field with its (optional) fixed
    /// height and the iPad drag handle.
    ///
    /// `.fixedSize(vertical:)` and an explicit `.frame(height:)` are mutually
    /// exclusive: fixedSize asks the view for its intrinsic height, which is
    /// exactly what we're overriding once the user has resized. So only one of
    /// them is ever in effect.
    ///
    /// [FIX-261105-07] One view with both modifiers switched by their
    /// arguments, not an if/else. The branches were two different views: the
    /// first drag from a never-resized composer flips nil -> a height, SwiftUI
    /// swapped the text view, and the handle's drag was cancelled mid-gesture
    /// without onEnded - the composer stopped at the default height while the
    /// finger kept going, and nothing was saved.
    private func composerBody(field: PastableTextView, topPadding: CGFloat) -> some View {
        let compact = composerCompactState
        return field
            .fixedSize(horizontal: false, vertical: composerTextHeight == nil)
            .frame(height: composerTextHeight)
            // [FIX-261105-18] The text view's real height, the origin of the next drag.
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear { composerFieldProbe.height = geo.size.height }
                    .onChange(of: geo.size.height) { composerFieldProbe.height = $0 }
            })
        // [FIX-261026-01] Re-capped whenever the visible area changes
        // (keyboard, rotation, window size, the iPhone Duo's screens).
        .onReceive(composerRoom.$visible) { visible in
            guard abs(visible.height - composerVisibleHeight) > 0.5 else { return }
            IOS16TxnProbe.tag(.composerHeight)
            withAnimation(.easeOut(duration: 0.2)) { composerVisibleHeight = visible.height }
        }
        .onChange(of: Int(composerMaxHeight)) { cap in
            guard composerResizeEnabled else { return }
            AppLogger(category: "InputBarLayout").info("[composer-cap] max=\(cap) visible=\(Int(composerVisibleHeight)) chrome=\(Int(composerChromeHeight)) toolBar=\(Int(floatingBarHeight)) text=\(composerTextHeight.map { String(Int($0)) } ?? "auto")")
        }
        .padding(.horizontal, compact.isEnabled
                 ? (compact.isEditingLayout
                    ? ComposerCompactLayout.editingFieldInset
                    : ComposerCompactLayout.compactFieldInset)
                 : ComposerGeometry.textFieldHorizontalPadding)
        .padding(.top, compact.isEnabled
                 ? (compact.isEditingLayout ? ComposerCompactLayout.editingFieldTopInset : 0)
                 : topPadding)
        .padding(.bottom, compact.isEnabled
                 ? (compact.isEditingLayout ? ComposerCompactLayout.editingFieldBottomInset : 0)
                 : 10)
        .overlay(alignment: .top) {
            if composerResizeEnabled { composerResizeHandle }
        }
    }

    /// The grab affordance. Dragging UP makes the composer taller, so the drag
    /// translation is negated. Double-tapping toggles between the two extremes.
    private var composerResizeHandle: some View {
        Capsule()
            .fill(ChatColors.secondaryText.opacity(0.35))
            .frame(width: 36, height: 5)
            .padding(.top, 4)
            .contentShape(Rectangle().inset(by: -12))  // enlarge the hit area
            .onTapGesture(count: 2) { toggleComposerHeight() }
            // [FIX-261104-34] `.global`, not the default `.local`. The handle
            // rides on the composer's top edge, so it moves up exactly as far
            // as the composer grows. Measured in its own (moving) space, each
            // reading was finger travel minus the growth the previous reading
            // caused, so the composer stood still on every other event and
            // moved at about half the finger's speed: a handle that lags and
            // stutters (iPad, Mac).
            // [FIX-261105-07] Simultaneous with the double-tap, not exclusive.
            // As a plain .gesture the drag waited for the double-tap to fail
            // (~0.35 s on the iPad VM) and then measured from where the finger
            // was by then, so the first ~50-100 pt of every drag were lost.
            // A double-tap that stays within 2 pt never starts the drag, and a
            // drag is never two taps, so the two do not fight.
            .simultaneousGesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    // [FIX-261105-18] The origin is the height the text view had when
                    // the drag began (its measured height when it was sizing
                    // itself), not the default height: starting from the
                    // default made a one-line composer jump ~100 pt and run
                    // that far ahead of the finger.
                    .updating($composerDrag) { value, drag, _ in
                        if drag == nil {
                            let origin = dragOriginHeight
                            composerFieldProbe.dragOrigin = origin
                            drag = ComposerDrag(origin: origin, up: 0)
                        }
                        drag?.up = -value.translation.height
                    }
                    .onEnded { value in
                        let origin = composerFieldProbe.dragOrigin ?? dragOriginHeight
                        composerFieldProbe.dragOrigin = nil
                        // Released at or below the default height: back to
                        // auto-grow, the same state double-tap collapses to
                        // (persistComposerHeight clears the fraction).
                        persistComposerHeight(ComposerResizeMath.dragHeight(
                            origin: origin, dragUp: -value.translation.height,
                            defaultHeight: Self.composerDefaultHeight,
                            maxHeight: composerMaxHeight))
                    }
            )
            .accessibilityLabel(AppLocalized("Resize input box"))
            .accessibilityHint(AppLocalized("Drag to resize, double tap to toggle"))
    }

    /// Double-tap: jump between the 50% cap and the default height. Anything
    /// short of the cap counts as "not expanded" and expands, so a partially
    /// dragged composer grows rather than collapsing unexpectedly.
    private func toggleComposerHeight() {
        let isExpanded = currentComposerHeight >= composerMaxHeight - 0.5
        withAnimation(.easeOut(duration: 0.2)) {
            persistComposerHeight(isExpanded ? Self.composerDefaultHeight : composerMaxHeight)
        }
    }

    /// Store a resolved composer height as a screen fraction. Collapsing to the
    /// default clears the preference entirely, so the composer returns to
    /// content-driven sizing rather than being pinned at the default.
    private func persistComposerHeight(_ height: CGFloat) {
        composerHeightFraction = height <= Self.composerDefaultHeight + 0.5
            ? 0
            : height / SceneMetrics.bounds.height
    }

    /// [FIX-261105-18] Where a drag starts: the pinned height if there is one, else the
    /// height the self-sizing text view was measured at (the default height
    /// only if it has not been laid out yet).
    private var dragOriginHeight: CGFloat {
        if let pinned = composerTextHeight { return pinned }
        let measured = composerFieldProbe.height
        return measured > 0 ? measured : Self.composerDefaultHeight
    }

    /// The composer's height right now, used by the double-tap toggle.
    private var currentComposerHeight: CGFloat {
        composerHeightFraction > 0
            ? min(max(SceneMetrics.bounds.height * composerHeightFraction,
                      Self.composerDefaultHeight), composerMaxHeight)
            : Self.composerDefaultHeight
    }
}

/// [FIX-261105-18] A drag of the composer's resize handle in flight.
struct ComposerDrag: Equatable {
    /// The text view's height when the drag began, in points.
    var origin: CGFloat
    /// How far the finger has moved up since then, in points.
    var up: CGFloat
}

/// [FIX-261105-18] Layout writes the text view's height here; a drag reads it as its
/// origin. A class held in @State, so these writes never trigger a render.
final class ComposerFieldProbe {
    var height: CGFloat = 0
    var dragOrigin: CGFloat?
}

/// [FIX-261105-18] The resize drag's arithmetic, kept pure for the Standalone test.
enum ComposerResizeMath {
    /// The text view's height during a drag: the origin plus the finger's
    /// travel, so the handle stays under the finger. It never goes above the
    /// cap, and never below the default height - or below the origin, when
    /// the composer started out smaller than that (a one-line composer
    /// dragged down stays as it is instead of jumping up).
    static func dragHeight(origin: CGFloat, dragUp: CGFloat,
                           defaultHeight: CGFloat, maxHeight: CGFloat) -> CGFloat {
        let floor = min(origin, defaultHeight)
        return min(max(origin + dragUp, floor), max(maxHeight, floor))
    }
}

// MARK: - Bottom-anchored compact composer morph

private struct ComposerCompactMorphProgressKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var composerCompactMorphProgress: CGFloat {
        get { self[ComposerCompactMorphProgressKey.self] }
        set { self[ComposerCompactMorphProgressKey.self] = newValue }
    }
}

/// Strictly bottom-anchored 3-layer layout (shell surface, foreground content,
/// context glow) that keeps `shell.maxY == bounds.maxY` on every frame of the
/// compact 54pt ↔ 92pt morph so the outer card can never overshoot past the
/// dock bottom or retract after "+" has stopped.
struct ComposerBottomAnchoredShellLayout: Layout {
    var extraTopHeight: CGFloat
    var targetMinHeight: CGFloat
    var idleMinHeight: CGFloat = ComposerCompactLayout.idleMinHeight

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count >= 2 else { return .zero }
        let contentFit = subviews[1].sizeThatFits(proposal)
        return CGSize(width: contentFit.width, height: max(contentFit.height, targetMinHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count >= 2 else { return }
        let shellH = max(idleMinHeight, bounds.height + extraTopHeight)
        let shellOrigin = CGPoint(
            x: bounds.minX,
            y: ComposerCompactMorphGeometry.shellOriginY(boundsMaxY: bounds.maxY, shellHeight: shellH)
        )
        let shellProposal = ProposedViewSize(width: bounds.width, height: shellH)

        subviews[0].place(at: shellOrigin, proposal: shellProposal)
        subviews[1].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        if subviews.count > 2 {
            subviews[2].place(at: shellOrigin, proposal: shellProposal)
        }
    }
}

/// Drives the compact composer's 54pt ↔ 92pt morph through a single scalar
/// `progress` (`0` = idle, `1` = editing). Disables implicit child animations
/// so `NagramGlassUIView` / `clipShape` and `PastableUITextView` never fight
/// the keyboard safe-area transition with separate center-anchored CA bounds
/// animations or per-frame TextKit width relayouts.
struct ComposerBottomAnchoredMorphContainer<Surface: View, Content: View, Glow: View>: View, Animatable {
    var progress: CGFloat
    let isEditing: Bool
    let enabled: Bool
    let targetMinHeight: CGFloat
    let surface: Surface
    let content: Content
    let glow: Glow

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let extraTop = ComposerCompactMorphGeometry.shellExtraTop(
            progress: progress,
            isEditing: isEditing,
            enabled: enabled
        )
        ComposerBottomAnchoredShellLayout(
            extraTopHeight: extraTop,
            targetMinHeight: targetMinHeight
        ) {
            surface
                .transaction { txn in
                    if enabled { txn.animation = nil }
                }
            content
                .environment(\.composerCompactMorphProgress, progress)
                .transaction { txn in
                    if enabled { txn.animation = nil }
                }
            glow
                .allowsHitTesting(false)
                .transaction { txn in
                    if enabled { txn.animation = nil }
                }
        }
    }
}

/// Keeps `floatingToolPreview` visually seated directly on the compact card's
/// live top edge throughout the 54pt ↔ 92pt morph without animating the outer
/// dock `VStack`.
struct ComposerFloatingPreviewLiftModifier: ViewModifier, Animatable {
    var progress: CGFloat
    let isEditing: Bool
    let enabled: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let liftY = ComposerCompactMorphGeometry.floatingPreviewOffsetY(
            progress: progress,
            isEditing: isEditing,
            enabled: enabled
        )
        content.offset(y: liftY)
    }
}

struct ComposerCompactMiddleFadeModifier: ViewModifier {
    let enabled: Bool
    @Environment(\.composerCompactMorphProgress) private var morphProgress

    func body(content: Content) -> some View {
        content
            .opacity(ComposerCompactMorphGeometry.middleControlsOpacity(
                progress: morphProgress,
                enabled: enabled
            ))
            .scaleEffect(ComposerCompactMorphGeometry.middleControlsScale(
                progress: morphProgress,
                enabled: enabled
            ), anchor: .bottom)
    }
}

struct ComposerCompactMorphMiddleSlot<Content: View>: View {
    let showsInSteadyState: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.composerCompactMorphProgress) private var morphProgress

    var body: some View {
        if showsInSteadyState || morphProgress > 0.01 {
            content()
        }
    }
}

struct ComposerCompactEditorGlideModifier: ViewModifier {
    let isEditing: Bool
    let enabled: Bool
    let isSingleLine: Bool
    @Environment(\.composerCompactMorphProgress) private var morphProgress

    func body(content: Content) -> some View {
        content.offset(y: ComposerCompactMorphGeometry.editorVerticalOffset(
            progress: morphProgress,
            isEditing: isEditing,
            enabled: enabled,
            isSingleLine: isSingleLine
        ))
    }
}
