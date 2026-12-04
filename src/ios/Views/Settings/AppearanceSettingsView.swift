//
//  AppearanceSettingsView.swift
//  Minis - home screen (session list, navigation, settings entry)
//
//  Settings > Appearance: theme, app icon, language (supportedLanguages - also
//  edited by scripts/register_locale.py), font scale and related toggles.
//  Opened from SettingsSheet.
//
//  Map of the ContentView files: ContentView/ContentView.swift.
//

import PhotosUI
import SwiftUI

// MARK: - Appearance Settings

private struct AppIconOption: Identifiable {
    let id: Int
    let title: String
    let subtitle: String
    let iconName: String?  // nil = automatic (default asset catalog icon)
    let imageName: String  // bundle image file name for preview
}

private let appIconOptions: [AppIconOption] = [
    AppIconOption(id: 0, title: "Automatic", subtitle: "Follows system", iconName: nil, imageName: "AlternateIcons/AppIcon-Light"),
    AppIconOption(id: 1, title: "Light", subtitle: "Always light", iconName: "AppIcon-Light", imageName: "AlternateIcons/AppIcon-Light"),
    AppIconOption(id: 2, title: "Dark", subtitle: "Always dark", iconName: "AppIcon-Dark", imageName: "AlternateIcons/AppIcon-Dark"),
    AppIconOption(id: 3, title: "Light (Legacy)", subtitle: "Classic light icon", iconName: "AppIcon-LegacyLight", imageName: "AlternateIcons/AppIcon-LegacyLight"),
    AppIconOption(id: 4, title: "Dark (Legacy)", subtitle: "Classic dark icon", iconName: "AppIcon-LegacyDark", imageName: "AlternateIcons/AppIcon-LegacyDark"),
]

private struct LanguageOption: Identifiable {
    let id: String   // language code, "" = system
    let name: String  // native name
    let flag: String
}

// Native names are deliberately NOT localized: a language picker shows each
// option in its own language so a user who cannot read the current UI language
// can still find theirs.
//
// [T-ios-inapp-language-string-localized] zh-Hant was missing even though the
// catalog carries a full Traditional Chinese translation, so those users could
// not select it in-app; es is new. Every id here must have a matching .lproj in
// the bundle — `Bundle.setLanguage(_:)` looks the directory up by this string
// and silently falls back to the system language if it is absent.
private let supportedLanguages: [LanguageOption] = [
    LanguageOption(id: "",       name: "System", flag: ""),
    LanguageOption(id: "en",     name: "English", flag: "🇺🇸"),
    LanguageOption(id: "zh-Hans", name: "简体中文", flag: "🇨🇳"),
    LanguageOption(id: "zh-Hant", name: "繁體中文", flag: "🇭🇰"),
    LanguageOption(id: "ja",     name: "日本語", flag: "🇯🇵"),
    LanguageOption(id: "ko",     name: "한국어", flag: "🇰🇷"),
    LanguageOption(id: "es",     name: "Español", flag: "🇪🇸"),
    LanguageOption(id: "fr",     name: "Français", flag: "🇫🇷"),
    LanguageOption(id: "de",     name: "Deutsch", flag: "🇩🇪"),
    LanguageOption(id: "ru",     name: "Русский", flag: "🇷🇺"),
    LanguageOption(id: "id",     name: "Bahasa Indonesia", flag: "🇮🇩"),
    LanguageOption(id: "ms",    name: "Bahasa Melayu", flag: "🇲🇾"),
    LanguageOption(id: "fil",   name: "Filipino", flag: "🇵🇭"),
    LanguageOption(id: "th",    name: "ไทย", flag: "🇹🇭"),
    LanguageOption(id: "tr",    name: "Türkçe", flag: "🇹🇷"),
    LanguageOption(id: "pl",    name: "Polski", flag: "🇵🇱"),
    LanguageOption(id: "ro",    name: "Română", flag: "🇷🇴"),
    LanguageOption(id: "pt-BR", name: "Português (Brasil)", flag: "🇧🇷"),
    LanguageOption(id: "hr",    name: "Hrvatski", flag: "🇭🇷"),
]

private struct FontScaleRow: View {
    let label: String
    @Binding var level: FontScaleLevel

    private static let cases = FontScaleLevel.allCases
    private let stepCount = FontScaleRow.cases.count  // 5

    private var currentIndex: Int {
        Self.cases.firstIndex(of: level) ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // `label` is a fixed English identifier ("Chat Input" etc.);
            // wrap in LocalizedStringKey so SwiftUI looks it up in the
            // String Catalog instead of rendering the verbatim English.
            Text(LocalizedStringKey(label))
            HStack(spacing: 12) {
                Button {
                    let idx = currentIndex - 1
                    if idx >= 0 {
                        level = Self.cases[idx]
                    }
                } label: {
                    Text("A")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                SteppedSlider(value: currentIndex, steps: stepCount) { newIndex in
                    if newIndex >= 0, newIndex < Self.cases.count {
                        let newLevel = Self.cases[newIndex]
                        if newLevel != level { level = newLevel }
                    }
                }

                Button {
                    let idx = currentIndex + 1
                    if idx < Self.cases.count {
                        level = Self.cases[idx]
                    }
                } label: {
                    Text("A")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Faithful port of Nagram's `LiquidLensFlex.swift` (120Hz EMA velocity/acceleration
/// integrator + 480Hz sub-stepped spring + `tanh` soft-clamped squash & stretch).
private struct NagramSliderLensPhysics {
    struct FlexState: Equatable {
        var scaleX: CGFloat = 1.0
        var scaleY: CGFloat = 1.0
        var driftX: CGFloat = 0.0
        static let identity = FlexState()
    }

    private var filteredX: CGFloat?
    private var velocityX: CGFloat = 0
    private var accelX: CGFloat = 0
    private var lastTimestamp: CFTimeInterval = 0
    private var hasVelocity = false
    private var hasAccel = false

    mutating func reset() {
        filteredX = nil
        velocityX = 0
        accelX = 0
        lastTimestamp = 0
        hasVelocity = false
        hasAccel = false
    }

    mutating func sample(x: CGFloat, thumbSize: CGFloat, timestamp: CFTimeInterval) -> FlexState {
        guard let prevX = filteredX else {
            filteredX = x
            lastTimestamp = timestamp
            return .identity
        }
        let dt = max(1.0 / 240.0, min(0.05, timestamp - lastTimestamp))
        let weight = CGFloat(1.0 - pow(0.7, dt * 120.0))
        let nextX = (1.0 - weight) * prevX + weight * x
        let sampleVel = (nextX - prevX) / CGFloat(dt)
        let nextVel = hasVelocity ? ((1.0 - weight) * velocityX + weight * sampleVel) : sampleVel
        let sampleAcc = (abs(nextVel) - abs(velocityX)) / CGFloat(dt)
        let nextAcc = hasAccel ? ((1.0 - weight) * accelX + weight * sampleAcc) : sampleAcc

        filteredX = nextX
        velocityX = nextVel
        accelX = nextAcc
        lastTimestamp = timestamp
        hasVelocity = true
        hasAccel = true

        // Nagram `LiquidLensFlexSpec` (smallLoupe baseline around 37pt)
        let normFactor: CGFloat = 2000.0
        let normalized = nextAcc / normFactor
        guard normalized != 0 && normalized.isFinite else {
            return .identity
        }
        let minScale: CGFloat = 0.88
        let maxScale: CGFloat = 1.16
        let stretch = Self.softClamp(1.0 + normalized * (maxScale - 1.0), lower: minScale, upper: maxScale)
        let squash = Self.softClamp(1.0 + normalized * (minScale - 1.0), lower: minScale, upper: maxScale)
        let dir: CGFloat = nextVel > 0 ? 1.0 : (nextVel < 0 ? -1.0 : 0.0)
        let drift = (1.0 - stretch) * 0.45 * thumbSize * dir
        return FlexState(scaleX: stretch, scaleY: squash, driftX: drift)
    }

    private static func softClamp(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        let reach = (upper - lower) / 3.0
        guard reach > 0 else { return min(max(value, lower), upper) }
        if value < lower {
            return lower + reach * tanh(0.55 * (value - lower) / reach)
        } else if value > upper {
            return upper + reach * tanh(0.55 * (value - upper) / reach)
        }
        return value
    }
}

/// A custom stepped slider that supports both drag and tap-to-snap, enhanced with
/// Nagram's `LiquidLensFlex` velocity-driven lens squash/stretch physics while dragging.
/// Uses local gesture state to avoid layout feedback loops from SwiftUI's Slider.
private struct SteppedSlider: View {
    let value: Int
    let steps: Int
    let onChanged: (Int) -> Void

    private let trackHeight: CGFloat = 4
    private let thumbSize: CGFloat = 22
    private let tickSize: CGFloat = 6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var dragValue: Int?
    @State private var dragFraction: CGFloat?
    @State private var isDragging = false
    @State private var lensFlex = NagramSliderLensPhysics.FlexState.identity
    @State private var physics = NagramSliderLensPhysics()

    private var displayValue: Int { dragValue ?? value }

    private var displayFraction: CGFloat {
        if let dragFraction { return dragFraction }
        guard steps > 1 else { return 0 }
        return CGFloat(displayValue) / CGFloat(steps - 1)
    }

    var body: some View {
        GeometryReader { geo in
            let totalW = geo.size.width
            let midY = geo.size.height / 2
            let maxStep = CGFloat(steps - 1)

            ZStack(alignment: .leading) {
                // Track background
                Capsule()
                    .fill(Color(.systemFill))
                    .frame(height: trackHeight)
                    .position(x: totalW / 2, y: midY)

                // Filled portion
                let fillW = max(0, totalW * displayFraction)
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: fillW, height: trackHeight)
                    .position(x: fillW / 2, y: midY)

                // Tick marks
                ForEach(0..<steps, id: \.self) { i in
                    let x = maxStep > 0 ? totalW * CGFloat(i) / maxStep : 0
                    Circle()
                        .fill(i <= displayValue ? Color.accentColor : Color(.systemFill))
                        .frame(width: tickSize, height: tickSize)
                        .position(x: x, y: midY)
                }

                // Liquid Lens Thumb (lifts & flexes smoothly on drag)
                let thumbX = totalW * displayFraction
                let liftScale: CGFloat = (isDragging && !reduceMotion) ? 1.24 : 1.0
                Capsule()
                    .fill(isDragging
                          ? (colorScheme == .dark ? Color.white.opacity(0.28) : Color.white.opacity(0.84))
                          : Color.white)
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                Color.white.opacity(isDragging ? 0.85 : 0.45),
                                lineWidth: isDragging ? 1.2 : 0.5
                            )
                    }
                    .shadow(color: .black.opacity(isDragging ? 0.22 : 0.15), radius: isDragging ? 6 : 2, y: isDragging ? 3 : 1)
                    .frame(width: isDragging ? thumbSize + 6 : thumbSize, height: thumbSize)
                    .scaleEffect(
                        x: liftScale * (reduceMotion ? 1.0 : lensFlex.scaleX),
                        y: liftScale * (reduceMotion ? 1.0 : lensFlex.scaleY)
                    )
                    .offset(x: reduceMotion ? 0 : lensFlex.driftX)
                    .position(x: thumbX, y: midY)
                    .animation(.spring(response: 0.28, dampingFraction: 0.68), value: isDragging)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let frac = totalW > 0 ? min(max(drag.location.x / totalW, 0), 1) : 0
                        let step = stepFromX(drag.location.x, width: totalW)
                        if !isDragging {
                            isDragging = true
                            physics.reset()
                        }
                        dragFraction = frac
                        if step != dragValue {
                            dragValue = step
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                        if !reduceMotion {
                            let nextFlex = physics.sample(x: drag.location.x, thumbSize: thumbSize, timestamp: CACurrentMediaTime())
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.62)) {
                                lensFlex = nextFlex
                            }
                        }
                    }
                    .onEnded { drag in
                        let step = stepFromX(drag.location.x, width: totalW)
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.64)) {
                            isDragging = false
                            dragFraction = nil
                            dragValue = nil
                            lensFlex = .identity
                        }
                        physics.reset()
                        onChanged(step)
                    }
            )
        }
        .frame(height: thumbSize + 10)
    }

    private func stepFromX(_ x: CGFloat, width: CGFloat) -> Int {
        guard width > 0, steps > 1 else { return 0 }
        let fraction = x / width
        let clamped = min(max(fraction, 0), 1)
        return Int((clamped * CGFloat(steps - 1)).rounded())
    }
}

/// Continuous fluid slider (0...100) using Nagram's `LiquidLensFlex` thumb physics.
private struct NagramLiquidPercentSlider: View {
    @Binding var percent: Int
    var onCommit: () -> Void

    private let trackHeight: CGFloat = 5
    private let thumbSize: CGFloat = 24

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var isDragging = false
    @State private var liveFraction: CGFloat?
    @State private var lensFlex = NagramSliderLensPhysics.FlexState.identity
    @State private var physics = NagramSliderLensPhysics()

    private var fraction: CGFloat {
        liveFraction ?? (CGFloat(min(max(percent, 0), 100)) / 100.0)
    }

    var body: some View {
        GeometryReader { geo in
            let totalW = max(1, geo.size.width)
            let midY = geo.size.height / 2
            let fillW = totalW * fraction

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(.systemFill))
                    .frame(height: trackHeight)
                    .position(x: totalW / 2, y: midY)

                Capsule()
                    .fill(ChatColors.tint)
                    .frame(width: fillW, height: trackHeight)
                    .position(x: fillW / 2, y: midY)

                let liftScale: CGFloat = (isDragging && !reduceMotion) ? 1.24 : 1.0
                Capsule()
                    .fill(isDragging
                          ? (colorScheme == .dark ? Color.white.opacity(0.30) : Color.white.opacity(0.86))
                          : Color.white)
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.white.opacity(isDragging ? 0.90 : 0.45), lineWidth: isDragging ? 1.25 : 0.5)
                    }
                    .shadow(color: .black.opacity(isDragging ? 0.24 : 0.16), radius: isDragging ? 6 : 2.5, y: isDragging ? 3 : 1)
                    .frame(width: isDragging ? thumbSize + 8 : thumbSize, height: thumbSize)
                    .scaleEffect(
                        x: liftScale * (reduceMotion ? 1.0 : lensFlex.scaleX),
                        y: liftScale * (reduceMotion ? 1.0 : lensFlex.scaleY)
                    )
                    .offset(x: reduceMotion ? 0 : lensFlex.driftX)
                    .position(x: totalW * fraction, y: midY)
                    .animation(.spring(response: 0.28, dampingFraction: 0.68), value: isDragging)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let clamped = min(max(drag.location.x / totalW, 0), 1)
                        if !isDragging {
                            isDragging = true
                            physics.reset()
                        }
                        liveFraction = clamped
                        let nextVal = Int((clamped * 100.0).rounded())
                        if nextVal != percent {
                            percent = nextVal
                            onCommit()
                        }
                        if !reduceMotion {
                            let nextFlex = physics.sample(x: drag.location.x, thumbSize: thumbSize, timestamp: CACurrentMediaTime())
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.62)) {
                                lensFlex = nextFlex
                            }
                        }
                    }
                    .onEnded { drag in
                        let clamped = min(max(drag.location.x / totalW, 0), 1)
                        percent = Int((clamped * 100.0).rounded())
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.64)) {
                            isDragging = false
                            liveFraction = nil
                            lensFlex = .identity
                        }
                        physics.reset()
                        onCommit()
                    }
            )
        }
        .frame(height: thumbSize + 10)
    }
}

// MARK: - AppearanceMenuSettingsSections

struct AppearanceMenuSettingsSections: View {
    @AppStorage("appearanceMode") private var appearanceMode: Int = 0
    @AppStorage("chatThemeId") private var chatThemeId: String = ""
    /// [MOD genui] show_ui chart colour style ("" = system, "economist").
    @AppStorage(MUChartStyle.key) private var genuiChartPalette: String = ""
    @AppStorage(MUChartDrawing.weightKey) private var genuiChartWeight = "standard"
    @AppStorage(MUChartDrawing.dashKey) private var genuiChartPattern = "solid"
    @State private var isPreviewExpanded = false
    private let onPreviewToggleReady: ((@escaping () -> Void) -> Void)?

    init(onPreviewToggleReady: ((@escaping () -> Void) -> Void)? = nil) {
        self.onPreviewToggleReady = onPreviewToggleReady
    }

    var body: some View {
        Section {
            Picker("Theme", selection: $appearanceMode) {
                Text("System").tag(0)
                Text("Light").tag(1)
                Text("Dark").tag(2)
            }
            .pickerStyle(.menu)
            .tint(Color(uiColor: .secondaryLabel))
        } header: {
            Text("Theme")
        } footer: {
            Text("Override the system appearance for this app.")
        }
        .onChange(of: appearanceMode) { _ in
            guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
            windowScene.windows.forEach { window in
                window.overrideUserInterfaceStyle = appearanceMode == 1 ? .light : appearanceMode == 2 ? .dark : .unspecified
            }
        }

        Section {
            Picker("Chat Theme", selection: chatThemeBinding) {
                Text("Default Theme").tag("")
                ForEach(ChatTheme.custom) { t in
                    Text(LocalizedStringKey(t.name)).tag(t.id)
                }
            }
            .pickerStyle(.menu)
            .tint(Color(uiColor: .secondaryLabel))
        } header: {
            Text("Chat Theme")
        } footer: {
            Text("Colours for chat background, bubbles, text and the send button. Light / Dark above still applies.")
        }

        Section {
            Picker("Chart Colours", selection: $genuiChartPalette) {
                Text("System").tag("")
                Text("The Economist").tag(MUChartStyle.economist)
                Text("The Economist (2017 guide)").tag(MUChartStyle.economist2017)
            }
            .pickerStyle(.menu)
            .tint(Color(uiColor: .secondaryLabel))
            Picker("Chart stroke weight", selection: $genuiChartWeight) {
                Text("Fine").tag("fine")
                Text("Standard").tag("standard")
                Text("Bold").tag("bold")
            }
            .pickerStyle(.menu)
            .tint(Color(uiColor: .secondaryLabel))
            Picker("Chart line pattern", selection: $genuiChartPattern) {
                Text("Solid").tag("solid")
                Text("Dashed context series").tag("context")
                Text("All lines dashed").tag("dashed")
            }
            .pickerStyle(.menu)
            .tint(Color(uiColor: .secondaryLabel))
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isPreviewExpanded.toggle()
                }
            } label: {
                HStack {
                    Text("Preview")
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isPreviewExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings_preview_toggle")
            if isPreviewExpanded {
                MUChartSettingsPreview()
            }
        } header: {
            Text("Interactive Cards · Charts & Maps")
        } footer: {
            Text("Cards follow Chat Theme; charts and maps keep independent colours. Line weight adjusts chart lines, axes and grid; dashed styles apply only to line charts, not maps. Chart settings are saved separately.")
        }
        .onAppear {
            onPreviewToggleReady? {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isPreviewExpanded.toggle()
                }
            }
        }
    }

    /// Keeps Menu selection synchronized with `ChatThemeStore.select` so cache
    /// and `.chatThemeChanged` observers update immediately.
    private var chatThemeBinding: Binding<String> {
        Binding(
            get: {
                if chatThemeId.isEmpty || ChatTheme.custom.contains(where: { $0.id == chatThemeId }) {
                    return chatThemeId
                }
                return ""
            },
            set: { newId in
                guard chatThemeId != newId else { return }
                ChatThemeStore.select(newId)
            }
        )
    }
}

// MARK: - End AppearanceMenuSettingsSections

struct AppearanceSettingsView: View {
    @AppStorage("appIconMode") private var appIconMode: Int = 0
    @AppStorage("appLanguage") private var appLanguage: String = ""
    @AppStorage("launchScreen") private var launchScreen: Int = 0  // 0=Auto, 1=Last Session, 2=New Chat, 3=Home
    @AppStorage("toolPreviewEnabled") private var toolPreviewEnabled: Bool = true
    /// 0 = Return inserts a newline (default), 1 = Return sends the message.
    @AppStorage("returnKeyBehavior") private var returnKeyBehavior: Int = 0
    /// When true, holds `UIApplication.isIdleTimerDisabled` while any session
    /// is running a task. See `KeepScreenAwakeController`.
    @AppStorage("keepScreenAwakeDuringTasks") private var keepScreenAwakeDuringTasks: Bool = false
    /// [T-always-on-idle-setting] Screen Saver: seconds without a touch before
    /// the black screen, 0 = Off (default). See `AlwaysOnController.idleDelay`.
    @AppStorage(AlwaysOnController.idleSecondsKey) private var alwaysOnIdleSeconds: Int = 0
    /// [T-keyboard-auto-pop default flip] When true, the input field becomes
    /// the first responder ~1.5 s after the model finishes a reply (the
    /// historical behavior). ON by default — most users want the composer
    /// ready for a follow-up immediately. Existing users who explicitly
    /// toggled OFF keep their stored false; users who never opened the
    /// toggle get the new ON default via @AppStorage's fallback.
    @AppStorage("chat.autoFocusAfterReply") private var autoFocusAfterReply: Bool = true
    /// [T-stop-confirm] Ask before the composer's stop button stops a running
    /// task. Read by ChatSendButton through `StopConfirmPolicy.settingsKey`;
    /// [T-stop-mode-longpress] OFF by default, also set from the stop button's long-press.
    @AppStorage(StopConfirmPolicy.settingsKey) private var confirmBeforeStopping: Bool = StopConfirmPolicy.defaultValue
    /// [T-thinking-auto-expand-toggle] When true (default, historical
    /// behavior) a NEW streaming thinking block auto-expands while reasoning
    /// streams. When false it stays collapsed until tapped. Read at
    /// block-mount time in ThinkingBlockView.
    @AppStorage("chat.autoExpandThinking") private var autoExpandThinking: Bool = true
    /// [T-fold-consecutive-tools] Mirrors `ToolFoldPlanner.settingsKey`.
    /// [T-fold-two-switches] "Fold tools after the reply": the calls a finished
    /// reply closed become one row. Independent of the switch below.
    @AppStorage("chat.foldConsecutiveTools") private var foldConsecutiveTools: Bool = false
    /// [T-fold-two-switches] "Fold tools while replying", mirrors
    /// `ToolFoldPlanner.liveSettingsKey`. Independent: it folds the run that is
    /// still growing, whether or not a finished reply folds anything.
    @AppStorage("chat.foldToolsWhileReplying") private var foldToolsWhileReplying: Bool = false
    /// Number of newest tool calls kept visible while replying (`0` = fold all, `1...3` = keep tail calls).
    @AppStorage("chat.liveVisibleToolCount") private var liveVisibleToolCount: Int = 0
    /// [T-sidebar-recent-section] "显示最近分区" + "最近分区条数" (3 / 5 / 10).
    /// Literal keys on purpose: they must match `RecentSectionSettings` in the
    /// sidebar, and this file has to compile standalone in the settings
    /// harness, so it cannot import that enum. `scripts/sidebar_recent_regression.py`
    /// asserts the two spellings still agree.
    @AppStorage("sidebarRecentSectionEnabled") private var showsRecentSection: Bool = true
    @AppStorage("sidebarRecentSectionCount") private var recentSectionCount: Int = 5
    /// [MOD ios16-liquid-glass] Literal keys matching `LiquidGlassLegacySettings`
    /// so this file stays standalone-compilable in the settings harness.
    @AppStorage("liquidGlassLegacyEnabled") private var liquidGlassLegacyEnabled: Bool = true
    @AppStorage("nagramGlassTransparencyMode") private var glassTransparencyMode: String = "system"
    @AppStorage("nagramGlassTransparencyPercent") private var glassTransparencyPercent: Int = 100
    @AppStorage("nagramControlHighlightEnabled") private var controlHighlightEnabled: Bool = true
    @AppStorage("nagramEnhancedGlassBackdropEnabled") private var enhancedGlassBackdropEnabled: Bool = true
    @AppStorage("nagramSpringSendEnabled") private var springSendEnabled: Bool = true
    @AppStorage("nagramFluidTextPacingEnabled") private var fluidTextPacingEnabled: Bool = true
    @ObservedObject private var fontSettings = FontSettings.shared
    @ObservedObject private var wallpaperStore = ChatWallpaperStore.shared
    @State private var selectedWallpaperPhoto: PhotosPickerItem?

    private var isZh: Bool {
        Locale.preferredLanguages.first?.hasPrefix("zh") == true
    }

    private var isLiquidGlassActive: Bool {
        if #available(iOS 26.0, *) { return true }
        return liquidGlassLegacyEnabled
    }

    private func postGlassSettingsChanged() {
        NotificationCenter.default.post(
            name: Notification.Name("LiquidGlassLegacySettingsDidChange"),
            object: nil
        )
    }

    enum LanguageSummaryDisplay: Equatable {
        case localizedKey(String)
        case verbatim(String)
    }

    static func appIconSummaryKey(for mode: Int) -> String {
        appIconOptions.first(where: { $0.id == mode })?.title ?? "Automatic"
    }

    static func languageSummary(for languageId: String) -> LanguageSummaryDisplay {
        if languageId.isEmpty {
            return .localizedKey("System")
        }
        if let matched = supportedLanguages.first(where: { $0.id == languageId }) {
            return .verbatim(matched.name)
        }
        return .verbatim(languageId)
    }

    /// Settings' choices, plus a value set from `minis-config` that is not one
    /// of them, so the picker never shows an empty selection.
    private var screenSaverChoices: [Int] {
        let base = AlwaysOnController.idleChoices
        return base.contains(alwaysOnIdleSeconds) ? base : (base + [alwaysOnIdleSeconds]).sorted()
    }

    private static func screenSaverLabel(_ seconds: Int) -> String {
        switch seconds {
        case ..<1: return AppLocalized("Off")
        case 30: return AppLocalized("After 30 Seconds")
        case 60: return AppLocalized("After 1 Minute")
        case 120: return AppLocalized("After 2 Minutes")
        case 300: return AppLocalized("After 5 Minutes")
        default: return String(format: AppLocalized("After %d Seconds"), seconds)
        }
    }

    private static func liveVisibleToolCountLabel(_ count: Int) -> String {
        switch count {
        case 0: return AppLocalized("Fold All (0)")
        case 1: return AppLocalized("1 tool")
        case 2: return AppLocalized("2 tools")
        case 3: return AppLocalized("3 tools")
        default: return AppLocalized("Fold All (0)")
        }
    }

    var body: some View {
        List {
            AppearanceMenuSettingsSections()

            // Chat Wallpaper: Built-in Telegram Pattern Wallpapers + Custom Photo Picker
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        // 1) None / Default background
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            wallpaperStore.clearWallpaper()
                        } label: {
                            wallpaperTile(
                                title: isZh ? "默认" : "None",
                                selected: !wallpaperStore.hasActiveWallpaper
                            ) {
                                ZStack {
                                    Color(uiColor: .secondarySystemGroupedBackground)
                                    Image(systemName: "slash.circle")
                                        .font(.system(size: 20, weight: .regular))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        // 2) Custom photo from Photos library
                        PhotosPicker(selection: $selectedWallpaperPhoto, matching: .images, photoLibrary: .shared()) {
                            wallpaperTile(
                                title: isZh ? "自定义照片" : "Photo",
                                selected: wallpaperStore.isCustomActive
                            ) {
                                if let img = wallpaperStore.customImage {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    ZStack {
                                        Color(uiColor: .tertiarySystemFill)
                                        Image(systemName: "photo.badge.plus")
                                            .font(.system(size: 20, weight: .medium))
                                            .foregroundStyle(ChatColors.tint)
                                    }
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        // 3) Built-in Telegram wallpapers
                        ForEach(TelegramWallpaperPreset.all) { preset in
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                wallpaperStore.selectPreset(preset.id)
                            } label: {
                                wallpaperTile(
                                    title: isZh ? preset.nameZh : preset.nameEn,
                                    selected: wallpaperStore.selectionId == preset.id
                                ) {
                                    TelegramWallpaperCanvas(preset: preset, compactPreview: true)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: selectedWallpaperPhoto) { newItem in
                    guard let newItem else { return }
                    Task {
                        if let data = try? await newItem.loadTransferable(type: Data.self) {
                            await MainActor.run {
                                if wallpaperStore.saveCustomPhoto(data: data) {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                }
                                selectedWallpaperPhoto = nil
                            }
                        } else {
                            await MainActor.run { selectedWallpaperPhoto = nil }
                        }
                    }
                }

                if wallpaperStore.hasActiveWallpaper {
                    Toggle(
                        isZh ? "壁纸背景模糊" : "Blur Wallpaper",
                        isOn: $wallpaperStore.blurEnabled
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(isZh ? "文字可读性遮罩" : "Readability Veil")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(wallpaperStore.dimOpacityPercent)%")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(wallpaperStore.dimOpacityPercent) },
                                set: { wallpaperStore.dimOpacityPercent = Int($0.rounded()) }
                            ),
                            in: 0...60,
                            step: 5
                        )
                    }
                    .padding(.vertical, 2)

                    if wallpaperStore.customImage != nil {
                        Button(role: .destructive) {
                            wallpaperStore.removeCustomPhoto()
                        } label: {
                            Text(isZh ? "移除自定义照片壁纸" : "Remove Custom Photo Wallpaper")
                        }
                    }
                }
            } header: {
                Text(isZh ? "聊天壁纸" : "Chat Wallpaper")
            } footer: {
                Text(
                    isZh
                        ? "内置 Telegram 经典渐变与底纹壁纸（自动适配浅色/深色模式），也支持从相册自定义照片作为聊天背景。"
                        : "Built-in Telegram gradient & pattern wallpapers adapt automatically to Light and Dark Mode, or pick any photo from your library."
                )
            }

            // Liquid Glass Optics, Transparency & Fluid Motion (iOS 16–26+)
            Section {
                if #unavailable(iOS 26.0) {
                    Toggle(
                        isZh ? "液态玻璃效果" : "Liquid Glass",
                        isOn: $liquidGlassLegacyEnabled
                    )
                    .onChange(of: liquidGlassLegacyEnabled) { _ in
                        postGlassSettingsChanged()
                    }
                    if liquidGlassLegacyEnabled {
                        Toggle(
                            isZh ? "增强玻璃光学引擎" : "Enhanced Glass Optics",
                            isOn: $enhancedGlassBackdropEnabled
                        )
                        .onChange(of: enhancedGlassBackdropEnabled) { _ in
                            postGlassSettingsChanged()
                        }
                    }
                }

                if isLiquidGlassActive {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(isZh ? "玻璃透明度模式" : "Glass Transparency Mode")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            nagramOptionChip(
                                title: isZh ? "跟随系统" : "Follow System",
                                selected: glassTransparencyMode != "custom"
                            ) {
                                glassTransparencyMode = "system"
                                postGlassSettingsChanged()
                            }
                            nagramOptionChip(
                                title: isZh ? "自定义" : "Custom",
                                selected: glassTransparencyMode == "custom"
                            ) {
                                glassTransparencyMode = "custom"
                                postGlassSettingsChanged()
                            }
                        }
                    }
                    .padding(.vertical, 2)

                    if glassTransparencyMode == "custom" {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(isZh ? "玻璃不透明度" : "Glass Tint Opacity")
                                Spacer()
                                Text(glassTransparencyPercent == 0
                                     ? (isZh ? "0%（澄澈透明）" : "0% (Clear)")
                                     : "\(glassTransparencyPercent)%")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            NagramLiquidPercentSlider(percent: $glassTransparencyPercent) {
                                postGlassSettingsChanged()
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    Toggle(
                        isZh ? "控件玻璃按压高光与弹性" : "Control Glass Highlight & Lift",
                        isOn: $controlHighlightEnabled
                    )
                    .onChange(of: controlHighlightEnabled) { _ in
                        postGlassSettingsChanged()
                    }
                }

                Toggle(
                    isZh ? "发送消息物理弹簧飞入" : "Spring Message Send Flight",
                    isOn: $springSendEnabled
                )
                Toggle(
                    isZh ? "流式输出平滑节奏控速" : "Fluid Streaming Text Pacing",
                    isOn: $fluidTextPacingEnabled
                )
            } header: {
                Text(isZh ? "液态玻璃与动效" : "Liquid Glass & Motion")
            } footer: {
                Text(
                    isZh
                        ? "支持 0% 澄澈玻璃与自定义玻璃不透明度调节、边缘渐进模糊与按钮弹性高光，以及 Nagram 同款发送弹簧动画和流式节奏控速。"
                        : "Adjust Liquid Glass overlay transparency (down to 0% clear glass), tactile press lift & catchlight, progressive edge blur, spring send animations, and adaptive streaming text reveal pacing."
                )
            }
            Section {
                Picker("Launch Session", selection: $launchScreen) {
                    Text("Auto").tag(0)
                    Text("Last Session").tag(1)
                    Text("New Chat").tag(2)
                    Text("Home").tag(3)
                }
            } header: {
                Text("Launch Session")
            } footer: {
                Text("Choose what to show when the app starts. \"Auto\" opens a new chat if the last session is older than 15 minutes.")
            }

            // Auto-grouping default is OFF on principle: it costs nothing
            // extra (it rides the title-generation call), but it moves user
            // data without being asked — a behavior the user must opt into.
            // No pendingSettingsReopen dance here: that exists only because
            // appLanguage rebuilds the root via .id(); a plain toggle has no
            // such side effect.
            Section {
                Toggle("Auto-Grouping", isOn: autoGroupingBinding)
            } header: {
                Text("Grouping")
            } footer: {
                Text("When a chat's title is first generated, also file it into a matching existing group. Runs once per chat, only uses groups you already created, and leaves the chat ungrouped when nothing matches.")
            }

            // [T-sidebar-recent-section] The "最近" bucket above "置顶" — the
            // switch, its 3/5/10 cap, and the rule in one place. No section
            // header: the official screen shows it directly under the
            // auto-grouping footer, and the footer below carries the whole
            // explanation (what lands there, what dims, when it appears).
            Section {
                Toggle("Show Recent Section", isOn: $showsRecentSection)
                if showsRecentSection {
                    Picker("Recent Section Chats", selection: $recentSectionCount) {
                        // Plain numbers, not localized strings.
                        ForEach([3, 5, 10], id: \.self) { count in
                            Text(verbatim: "\(count)").tag(count)
                        }
                    }
                    .pickerStyle(.menu)
                }
            } footer: {
                Text("Unread, running and recently active conversations also appear at the top of the list and stay in their original position. Read ones stay there, dimmed, until one hour after their last activity. This section appears only when pinned conversations and groups together exceed four.")
            }

            Section {
                Picker("Return Key", selection: $returnKeyBehavior) {
                    Text("Newline").tag(0)
                    Text("Send").tag(1)
                }
                .pickerStyle(.menu)
                .tint(Color(uiColor: .secondaryLabel))
            } header: {
                Text("Return Key")
            } footer: {
                Text("Choose whether the Return key in the chat input inserts a newline or sends the message. Hardware Shift+Return always inserts a newline.")
            }

            Section {
                Toggle(AppLocalized("Keep Screen Awake"), isOn: $keepScreenAwakeDuringTasks)
                // [T-always-on-idle-setting] One picker instead of a toggle plus a
                // duration: "Off" is the toggle. Shown only with the switch on —
                // it has no effect otherwise (a chat's … menu override still
                // uses it, which the footer says).
                if keepScreenAwakeDuringTasks {
                    Picker(AppLocalized("Screen Saver"), selection: $alwaysOnIdleSeconds) {
                        ForEach(screenSaverChoices, id: \.self) { seconds in
                            Text(Self.screenSaverLabel(seconds)).tag(seconds)
                        }
                    }
                }
            } header: {
                Text("Keep Screen Awake")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Prevent the screen from sleeping while any session is running a task. May increase battery drain.")
                    // [T-always-on] Kept as a second line so the sentence above
                    // keeps its existing translations.
                    Text("Screen Saver: after the chosen time without a touch, the chat on screen turns black and shows only the current step; tap anywhere to return. Staying in the foreground helps tasks run faster. Use “Keep Screen On” in a chat's … menu to turn it on or off for that chat only.")
                }
            }

            Section {
                Toggle(AppLocalized("Auto-Focus Input After Reply"), isOn: $autoFocusAfterReply)
            } header: {
                Text("Auto-Focus Input After Reply")
            } footer: {
                Text("When on, the keyboard pops up automatically after the model finishes replying so the input is ready for a follow-up. On by default; turn off if you prefer to read the response without an unexpected keyboard.")
            }

            Section {
                Toggle(AppLocalized("Confirm Before Stopping"), isOn: $confirmBeforeStopping)
            } header: {
                Text("Confirm Before Stopping")
            } footer: {
                Text("Ask for confirmation when you tap the stop button while a task is running, so an accidental tap does not end a long run. Off by default. You can also long-press the stop button to switch.")
            }

            Section {
                Toggle(AppLocalized("Tool Preview Window"), isOn: $toolPreviewEnabled)
            } header: {
                Text("Tool Status Bar")
            } footer: {
                Text("Show a live preview thumbnail alongside the tool status bar during agent execution.")
            }

            // [T-thinking-auto-expand-toggle] Whether a NEW streaming thinking
            // block opens expanded (historical behavior, default) or stays
            // collapsed. Only affects the streaming auto-expand; manual taps
            // always work either way.
            Section {
                Toggle(AppLocalized("Expand Thinking While Streaming"), isOn: $autoExpandThinking)
            } header: {
                Text("Deep Thinking")
            } footer: {
                Text("When on, a new thinking block expands automatically while the model is reasoning and collapses when it finishes. When off, thinking blocks stay collapsed — tap one to read it.")
            }

            // [T-fold-consecutive-tools] Fold a run of tool calls that a reply
            // follows into one "Ran N tools" line.
            // [T-fold-two-switches] TWO independent switches, never a master
            // with a conditional child: the first one folds what a finished
            // reply closed, the second folds the reply that is still being
            // written. All four combinations do something sensible (see
            // `ToolFoldPlanner.plan`), so both are always shown and both re-plan
            // the open chat the moment they change.
            Section {
                Toggle(AppLocalized("Fold Consecutive Tool Calls"), isOn: $foldConsecutiveTools)
                    .onChange(of: foldConsecutiveTools) { _ in
                        // Re-lay out an open chat (iPad split view) right away.
                        NotificationCenter.default.post(name: .messageListNeedsResnapshot, object: nil)
                    }
                Toggle(AppLocalized("Fold Tools While Replying"), isOn: $foldToolsWhileReplying)
                    .onChange(of: foldToolsWhileReplying) { _ in
                        // [T-fold-two-switches] Live folding changes rows while
                        // the reply streams — re-plan at once, not on the next
                        // token.
                        NotificationCenter.default.post(name: .messageListNeedsResnapshot, object: nil)
                    }
                if foldToolsWhileReplying {
                    Picker(AppLocalized("Tools Shown While Replying"), selection: $liveVisibleToolCount) {
                        // Standalone settings harnesses compile AppearanceSettingsView without ToolFoldPlanner.swift.
                        ForEach([0, 1, 2, 3], id: \.self) { count in
                            Text(Self.liveVisibleToolCountLabel(count)).tag(count)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: liveVisibleToolCount) { _ in
                        NotificationCenter.default.post(name: .messageListNeedsResnapshot, object: nil)
                    }
                }
            } header: {
                Text("Tool Calls")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Fold Consecutive Tool Calls: once a reply has ended, the tool calls before it fold into one summary line. Tap the line to see each call.")
                    Text("Fold Tools While Replying: also fold the tool calls and thinking of a reply that is still being written. With this one on and the first one off, a run folds while the model works and opens again when its reply ends. A line you open or close by hand stays that way until the chat is reloaded.")
                    Text("Tools Shown While Replying: keep the newest 1–3 tool calls expanded below the folded summary while the model is still working, or choose Fold All (0).")
                }
            }

            Section {
                FontScaleRow(
                    label: "Chat Input",
                    level: $fontSettings.chatInputScale
                )
                FontScaleRow(
                    label: "Message Text",
                    level: $fontSettings.messageBaseScale
                )
                FontScaleRow(
                    label: "App Base",
                    level: $fontSettings.appBaseScale
                )
                if fontSettings.isModified {
                    Button("Reset to Defaults") {
                        fontSettings.resetToDefaults()
                    }
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            } header: {
                Text("Font Size")
            } footer: {
                Text("Scale fonts for chat input, message content, and general app text. Changes apply immediately.")
            }

            Section {
                if UIApplication.shared.supportsAlternateIcons {
                    NavigationLink(value: SettingsDestination.appearanceAppIcon) {
                        HStack {
                            Text("App Icon")
                            Spacer()
                            Text(LocalizedStringKey(Self.appIconSummaryKey(for: appIconMode)))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                NavigationLink(value: SettingsDestination.appearanceLanguage) {
                    HStack {
                        Text("Language")
                        Spacer()
                        languageSummaryView
                            .foregroundStyle(.secondary)
                    }
                }
            }

        }
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
        .background(InteractivePopGestureDisabler())
    }

    @ViewBuilder
    private var languageSummaryView: some View {
        switch Self.languageSummary(for: appLanguage) {
        case .localizedKey(let key):
            Text(LocalizedStringKey(key))
        case .verbatim(let text):
            Text(verbatim: text)
        }
    }

    @ViewBuilder
    private func wallpaperTile<Content: View>(
        title: String,
        selected: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                content()
                    .frame(width: 66, height: 102)
                    .clipShape(shape)
                    .overlay(
                        shape.strokeBorder(
                            selected ? ChatColors.tint : Color.primary.opacity(0.14),
                            lineWidth: selected ? 2.5 : 0.75
                        )
                    )
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white, ChatColors.tint)
                        .padding(5)
                }
            }
            Text(title)
                .font(.caption2.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? .primary : .secondary)
                .lineLimit(1)
                .frame(width: 68)
        }
    }

    @ViewBuilder
    private func nagramOptionChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                action()
            }
        } label: {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? ChatColors.onTint : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .padding(.horizontal, 8)
                .background(
                    Capsule()
                        .fill(selected ? ChatColors.tint : Color(.tertiarySystemFill))
                )
        }
        .buttonStyle(.plain)
    }

    /// UserDefaults-backed binding (not @AppStorage: the key is read at
    /// title-generation time in AIChatViewModel, so a plain defaults write is
    /// the single source of truth).
    private var autoGroupingBinding: Binding<Bool> {
        Binding(
            get: { UserDefaults.standard.bool(forKey: "autoGroupingEnabled") },
            set: { UserDefaults.standard.set($0, forKey: "autoGroupingEnabled") }
        )
    }
}

/// Disables the navigation controller's interactive pop gesture on the hosting page
/// to prevent conflict with horizontal Slider drag.
private struct InteractivePopGestureDisabler: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = GestureDisablerView()
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {}

    private class GestureDisablerView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            setPopGesture(enabled: false)
        }
        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil { setPopGesture(enabled: true) }
        }
        private func setPopGesture(enabled: Bool) {
            // Walk the responder chain to find the UINavigationController
            var responder: UIResponder? = self
            while let r = responder {
                if let nav = r as? UINavigationController {
                    nav.interactivePopGestureRecognizer?.isEnabled = enabled
                    return
                }
                responder = r.next
            }
        }
    }
}

// MARK: - App Icon Secondary Settings

struct AppIconSettingsView: View {
    @AppStorage("appIconMode") private var appIconMode: Int = 0

    var body: some View {
        List {
            if UIApplication.shared.supportsAlternateIcons {
                Section {
                    ForEach(appIconOptions) { option in
                        Button {
                            guard appIconMode != option.id else { return }
                            appIconMode = option.id
                            UIApplication.shared.setAlternateIconName(option.iconName) { error in
                                if let error = error {
                                    print("[AppIcon] Failed to set icon: \(error.localizedDescription)")
                                }
                            }
                        } label: {
                            HStack(spacing: 14) {
                                if let img = UIImage(named: option.imageName) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 60, height: 60)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .stroke(Color.primary.opacity(0.15), lineWidth: 0.5)
                                        )
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    // `option.title` / `option.subtitle` are fixed English
                                    // keys ("Automatic", "Light", "Always light", etc.).
                                    // Wrap in LocalizedStringKey so the catalog lookup kicks
                                    // in — Text(String) would render them verbatim.
                                    Text(LocalizedStringKey(option.title))
                                        .foregroundStyle(Color(uiColor: .label))
                                    Text(LocalizedStringKey(option.subtitle))
                                        .font(.caption)
                                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                                }
                                Spacer()
                                if appIconMode == option.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.blue)
                                        .font(.title3)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } footer: {
                    Text("\"Automatic\" uses the system icon which adapts to Dark Mode on iOS 18+.")
                }
            }
        }
        .navigationTitle("App Icon")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Language Secondary Settings

struct LanguageSettingsView: View {
    @AppStorage("appLanguage") private var appLanguage: String = ""

    var body: some View {
        List {
            Section {
                ForEach(supportedLanguages) { lang in
                    Button {
                        // Persist a reopen-hint BEFORE flipping appLanguage —
                        // the @AppStorage write triggers the root
                        // `.id(appLanguage)` rebuild in MinisApp.swift, which
                        // drops the entire view tree including the Settings
                        // sheet. ContentView/SettingsSheet read this flag on
                        // re-mount and reopen the sheet + push back to the
                        // Language secondary page so the user lands where they
                        // were with all strings rendered in the new language.
                        UserDefaults.standard.set("appearance-language", forKey: "pendingSettingsReopen")
                        // [T-ios-stacknav-transition-attributegraph-race] The
                        // `.id(appLanguage)` re-key below is the app's only
                        // unconditional WHOLE-TREE teardown, and a chat can be
                        // streaming underneath this sheet while it happens —
                        // the same hosting-subgraph race the push/pop observers
                        // guard, with every mounted vm outgoing at once. Pin
                        // them all across the re-mount. No-ops when nothing is
                        // processing, which is the overwhelmingly common case.
                        ViewModelCache.shared.suspendAllForTreeRemount()
                        appLanguage = lang.id
                        Bundle.setLanguage(lang.id.isEmpty ? nil : lang.id)
                    } label: {
                        HStack(spacing: 12) {
                            if !lang.flag.isEmpty {
                                Text(lang.flag).font(.title2)
                            } else {
                                Image(systemName: "globe")
                                    .font(.title3)
                                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                                    .frame(width: 28)
                            }
                            Text(lang.name)
                                .foregroundStyle(Color(uiColor: .label))
                            Spacer()
                            if appLanguage == lang.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.blue)
                                    .fontWeight(.semibold)
                            }
                        }
                    }
                }
            } footer: {
                Text("Override the display language for this app. \"System\" follows your device language.")
            }
        }
        .navigationTitle("Language")
        .navigationBarTitleDisplayMode(.inline)
    }
}
