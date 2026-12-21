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
    LanguageOption(id: "nl",    name: "Nederlands", flag: "🇳🇱"),
    LanguageOption(id: "it",    name: "Italiano", flag: "🇮🇹"),
    LanguageOption(id: "hu",    name: "Magyar", flag: "🇭🇺"),
    LanguageOption(id: "cs",    name: "Čeština", flag: "🇨🇿"),
    LanguageOption(id: "fa",    name: "فارسی", flag: "🇮🇷"),
    LanguageOption(id: "ar",    name: "العربية", flag: "🇸🇦"),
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

/// A custom stepped slider that supports both drag and tap-to-snap.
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
    @Environment(\.appTheme) private var appTheme
    @State private var dragValue: Int?
    @State private var isDragging = false

    private var displayValue: Int { dragValue ?? value }

    var body: some View {
        GeometryReader { geo in
            let totalW = geo.size.width
            let midY = geo.size.height / 2
            let maxStep = CGFloat(steps - 1)

            ZStack(alignment: .leading) {
                // Track background
                Capsule()
                    .fill(appTheme.isDefault ? Color(.systemFill) : appTheme.controlFill)
                    .frame(height: trackHeight)
                    .position(x: totalW / 2, y: midY)

                // Filled portion
                let fillW = maxStep > 0 ? totalW * CGFloat(displayValue) / maxStep : 0
                if appTheme.isDefault {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: fillW, height: trackHeight)
                        .position(x: fillW / 2, y: midY)
                } else {
                    Capsule()
                        .fill(appTheme.controlTint)
                        .frame(width: fillW, height: trackHeight)
                        .position(x: fillW / 2, y: midY)
                }

                // Tick marks
                ForEach(0..<steps, id: \.self) { i in
                    let x = maxStep > 0 ? totalW * CGFloat(i) / maxStep : 0
                    Circle()
                        .fill(i <= displayValue
                              ? (appTheme.isDefault ? Color.accentColor : appTheme.controlTint)
                              : (appTheme.isDefault ? Color(.systemFill) : appTheme.controlFill))
                        .frame(width: tickSize, height: tickSize)
                        .position(x: x, y: midY)
                }

                // Nagram Liquid Lens thumb (lifts smoothly into a translucent loupe while dragging)
                let thumbX = maxStep > 0 ? totalW * CGFloat(displayValue) / maxStep : 0
                Capsule()
                    .fill(isDragging
                          ? (colorScheme == .dark ? Color.white.opacity(0.32) : Color.white.opacity(0.86))
                          : Color.white)
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.white.opacity(isDragging ? 0.85 : 0.45), lineWidth: isDragging ? 1.1 : 0.5)
                    }
                    .shadow(color: .black.opacity(isDragging ? 0.22 : 0.15), radius: isDragging ? 5 : 2, y: isDragging ? 2.5 : 1)
                    .frame(width: isDragging && !reduceMotion ? thumbSize + 6 : thumbSize, height: thumbSize)
                    .scaleEffect(isDragging && !reduceMotion ? 1.18 : 1.0)
                    .position(x: thumbX, y: midY)
                    .animation(.spring(response: 0.26, dampingFraction: 0.68), value: isDragging)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging { isDragging = true }
                        let step = stepFromX(drag.location.x, width: totalW)
                        if step != dragValue {
                            dragValue = step
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                    }
                    .onEnded { drag in
                        let step = stepFromX(drag.location.x, width: totalW)
                        isDragging = false
                        dragValue = nil
                        onChanged(step)
                    }
            )
        }
        .frame(height: thumbSize + 8)
    }

    private func stepFromX(_ x: CGFloat, width: CGFloat) -> Int {
        guard width > 0, steps > 1 else { return 0 }
        let fraction = x / width
        let clamped = min(max(fraction, 0), 1)
        return Int((clamped * CGFloat(steps - 1)).rounded())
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
        .onChange(of: appearanceMode) { newMode in
            AppAppearanceSync.apply(mode: newMode)
        }

        Section {
            Picker("Chat Theme", selection: chatThemeBinding) {
                Text("Default Theme").tag("")
                Text("ChatGPT").tag(ChatTheme.chatgpt.id)
                Text("Claude").tag(ChatTheme.claude.id)
                Text("DeepSeek").tag(ChatTheme.deepseek.id)
                Text("Telegram Day").tag(ChatTheme.nagramDay.id)
                Text("Night Tinted").tag(ChatTheme.nagramNightTinted.id)
                Text("Night Pure Black").tag(ChatTheme.nagramNightPureBlack.id)
            }
            .pickerStyle(.menu)
            .tint(Color(uiColor: .secondaryLabel))
            .transaction { $0.animation = nil }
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
                withAnimation(NagramMotion.smoothFold) {
                    isPreviewExpanded.toggle()
                }
            } label: {
                HStack {
                    Text("Preview")
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(minisSymbol: "chevron.right")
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
                withAnimation(NagramMotion.smoothFold) {
                    isPreviewExpanded.toggle()
                }
            }
        }
    }

    /// Keeps Menu selection synchronized with `ChatThemeStore.select` so cache,
    /// `@AppStorage`, and `.chatThemeChanged` observers update atomically in a
    /// single main-thread transaction.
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
                chatThemeId = newId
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
    /// [FIX-261108-01] The global auto-grouping switch. @AppStorage writes the
    /// same UserDefaults key title generation reads, and it observes the key,
    /// so a change made in the Move-to-Group sheet or by minis-config shows
    /// here at once.
    @AppStorage(AutoGroupingSetting.key) private var autoGroupingOn = AutoGroupingSetting.defaultValue
    @AppStorage("toolPreviewEnabled") private var toolPreviewEnabled: Bool = true
    /// [FEAT-261024-04] Show Unread Section / its size.
    @ObservedObject private var unreadSection = UnreadSectionModel.shared
    /// [FEAT-261107-09] The section follows the Recent rules.
    private var isRecent: Bool { UnreadPartition.mode == .recent }
    /// 0 = Return inserts a newline (default), 1 = Return sends the message.
    @AppStorage("returnKeyBehavior") private var returnKeyBehavior: Int = 0
    /// When true, holds `UIApplication.isIdleTimerDisabled` while any session
    /// is running a task. See `KeepScreenAwakeController`.
    #if os(macOS)
    /// Keep Mac Awake (M-16): on by default; read by `KeepAlive.keepMacAwake`.
    @AppStorage(KeepAlive.keepAwakeKey) private var keepScreenAwakeDuringTasks: Bool = true
    #else
    @AppStorage("keepScreenAwakeDuringTasks") private var keepScreenAwakeDuringTasks: Bool = false
    /// [T-always-on-idle-setting] Screen Saver: seconds without a touch before
    /// the black screen, 0 = Off (default). See `AlwaysOnController.idleDelay`.
    @AppStorage(AlwaysOnController.idleSecondsKey) private var alwaysOnIdleSeconds: Int = 0
    #endif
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
    // [FIX-261106-06] The only way back from "Compact & Enable Auto-Compact".
    @AppStorage(AIChatViewModel.autoCompactKey) private var autoCompact: Bool = false
    /// [T-thinking-auto-expand-toggle] When true (default, historical
    /// behavior) a NEW streaming thinking block auto-expands while reasoning
    /// streams. When false it stays collapsed until tapped. Read at
    /// block-mount time in ThinkingBlockView.
    @AppStorage("chat.autoExpandThinking") private var autoExpandThinking: Bool = true
    /// [T-fold-consecutive-tools] Mirrors `ToolFoldPlanner.settingsKey`.
    @AppStorage(ToolFoldPlanner.settingsKey) private var foldConsecutiveTools: Bool = ToolFoldPlanner.defaultValue
    #if os(iOS)
    /// [FEAT-261108-03] Master switch of in-app floating windows (default on).
    @AppStorage(FloatingWindowSettings.enabledKey) private var floatingWindowsEnabled: Bool = true
    #endif
    /// [T-fold-two-switches] "Fold tools while replying", mirrors
    /// `ToolFoldPlanner.liveSettingsKey`. Independent: it folds the run that is
    /// still growing, whether or not a finished reply folds anything.
    @AppStorage("chat.foldToolsWhileReplying") private var foldToolsWhileReplying: Bool = false
    /// Number of newest tool calls kept visible while replying (`0` = fold all, `1...3` = keep tail calls).
    @AppStorage("chat.liveVisibleToolCount") private var liveVisibleToolCount: Int = 0
    /// [MOD ios16-liquid-glass] Literal key matching `LiquidGlassLegacySettings.defaultsKey`
    /// so this file stays standalone-compilable in the settings harness.
    @AppStorage("liquidGlassLegacyEnabled") private var liquidGlassLegacyEnabled: Bool = true
    @AppStorage("compact40ptChromeEnabled") private var compact40ptChromeEnabled: Bool = false
    @AppStorage("compact40ptIconEnabled") private var compact40ptIconEnabled: Bool = false
    /// [MOD tabler-icons] Literal key matching `MinisIcons.defaultsKey` so this
    /// file stays standalone-compilable in settings harnesses.
    @AppStorage("minisIconStyle") private var minisIconStyle: String = "tabler"
    /// [MOD ios16-liquid-glass] Literal keys matching `NagramOpticsThemeBridge`
    /// custom Liquid Glass mode (`"system"` / `"custom"`) and tint strength (`0...100`).
    @AppStorage("nagramGlassTransparencyMode") private var glassTransparencyMode: String = "system"
    @AppStorage("nagramGlassTransparencyPercent") private var glassTintStrengthPercent: Int = 100
    /// [MOD nagram-top-search] Literal key matching `SidebarTopSearchMetrics.defaultsKey`
    /// (default OFF) so this file stays standalone-compilable in the settings harness.
    @AppStorage("sidebarTopSearchBarEnabled") private var sidebarTopSearchBarEnabled: Bool = false
    // Match the capsule key without importing the home UI into the standalone harness.
    @AppStorage("nagramRecentPinnedCapsuleEnabled") private var recentPinnedCapsuleEnabled: Bool = false
    @ObservedObject private var fontSettings = FontSettings.shared
    @ObservedObject private var wallpaperStore = ChatWallpaperStore.shared
    @State private var pickedWallpaperItem: PhotosPickerItem?

    /// Nagram-style window snapshot cross-dissolve for Liquid Glass mode toggling:
    /// captures the pre-toggle frame, applies row-height / margin / corner /
    /// navigation-bar changes instantaneously behind the snapshot (preventing
    /// any bottom-of-screen section slide), then dissolves smoothly over 0.26s.
    private static func performLiquidGlassCrossDissolve(_ apply: () -> Void) {
        guard !UIAccessibility.isReduceMotionEnabled,
              let scene = UIApplication.shared.connectedScenes
                  .compactMap({ $0 as? UIWindowScene })
                  .first(where: { $0.activationState == .foregroundActive })
                  ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first,
              let snapshot = window.snapshotView(afterScreenUpdates: false) else {
            apply()
            return
        }
        snapshot.frame = window.bounds
        snapshot.isUserInteractionEnabled = false
        window.addSubview(snapshot)
        apply()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            UIView.animate(
                withDuration: 0.26,
                delay: 0.0,
                options: [.curveEaseInOut, .allowUserInteraction]
            ) {
                snapshot.alpha = 0.0
            } completion: { _ in
                snapshot.removeFromSuperview()
            }
        }
    }

    private var isZhLocale: Bool {
        if !appLanguage.isEmpty { return appLanguage.hasPrefix("zh") }
        return Locale.preferredLanguages.first?.hasPrefix("zh") == true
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
    #if os(iOS)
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
    #endif

    var body: some View {
        List {
            AppearanceMenuSettingsSections()
            if #available(iOS 26.0, *) {
                // Native system Liquid Glass is always active on iOS 26+.
            } else {
                Section {
                    Toggle(
                        Locale.preferredLanguages.first?.hasPrefix("zh") == true ? "液态玻璃效果" : "Liquid Glass",
                        isOn: Binding(
                            get: { liquidGlassLegacyEnabled },
                            set: { newValue in
                                guard liquidGlassLegacyEnabled != newValue else { return }
                                Self.performLiquidGlassCrossDissolve {
                                    liquidGlassLegacyEnabled = newValue
                                }
                            }
                        )
                    )
                    .onChange(of: liquidGlassLegacyEnabled) { _ in
                        NotificationCenter.default.post(
                            name: Notification.Name("LiquidGlassLegacySettingsDidChange"),
                            object: nil
                        )
                    }

                    if liquidGlassLegacyEnabled {
                        Picker(
                            isZhLocale ? "Liquid Glass" : "Glass Style",
                            selection: Binding(
                                get: { glassTransparencyMode == "custom" ? "custom" : "system" },
                                set: { newValue in
                                    guard glassTransparencyMode != newValue else { return }
                                    glassTransparencyMode = newValue
                                    NotificationCenter.default.post(
                                        name: NagramOpticsThemeBridge.glassTintDidChangeNotification,
                                        object: nil
                                    )
                                }
                            )
                        ) {
                            Text(isZhLocale ? "跟随系统" : "Follow System").tag("system")
                            Text(isZhLocale ? "自定义" : "Custom").tag("custom")
                        }

                        if glassTransparencyMode == "custom" {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(isZhLocale ? "色调强度" : "Tint Strength")
                                    Spacer()
                                    Text("\(min(max(glassTintStrengthPercent, 0), 100))%")
                                        .font(.footnote.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Slider(
                                    value: Binding(
                                        get: { Double(min(max(glassTintStrengthPercent, 0), 100)) },
                                        set: { newValue in
                                            let clamped = min(max(Int(newValue.rounded()), 0), 100)
                                            guard glassTintStrengthPercent != clamped else { return }
                                            glassTintStrengthPercent = clamped
                                            NotificationCenter.default.post(
                                                name: NagramOpticsThemeBridge.glassTintDidChangeNotification,
                                                object: nil
                                            )
                                        }
                                    ),
                                    in: 0...100,
                                    step: 1
                                )
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    Picker(
                        isZhLocale ? "胶囊尺寸" : "Capsule Size",
                        selection: Binding(
                            get: { compact40ptChromeEnabled },
                            set: { newValue in
                                guard compact40ptChromeEnabled != newValue else { return }
                                // Preserve the user's current effective icon size before changing capsule size
                                // so capsule and icon sizing stay strictly independent once either is adjusted.
                                if UserDefaults.standard.object(forKey: "compact40ptIconEnabled") == nil {
                                    compact40ptIconEnabled = compact40ptChromeEnabled
                                }
                                Self.performLiquidGlassCrossDissolve {
                                    compact40ptChromeEnabled = newValue
                                }
                            }
                        )
                    ) {
                        Text(isZhLocale ? "标准 (44pt)" : "Standard (44pt)").tag(false)
                        Text(isZhLocale ? "紧凑 (40pt)" : "Compact (40pt)").tag(true)
                    }
                    .pickerStyle(.menu)
                    .tint(Color(uiColor: .secondaryLabel))
                    .onChange(of: compact40ptChromeEnabled) { _ in
                        NotificationCenter.default.post(
                            name: Notification.Name("LiquidGlassChromeSizeSettingsDidChange"),
                            object: nil
                        )
                    }

                    Picker(
                        isZhLocale ? "图标尺寸" : "Icon Size",
                        selection: Binding(
                            get: {
                                if UserDefaults.standard.object(forKey: "compact40ptIconEnabled") == nil {
                                    return compact40ptChromeEnabled
                                }
                                return compact40ptIconEnabled
                            },
                            set: { newValue in
                                let currentEffective = UserDefaults.standard.object(forKey: "compact40ptIconEnabled") == nil
                                    ? compact40ptChromeEnabled
                                    : compact40ptIconEnabled
                                guard currentEffective != newValue || UserDefaults.standard.object(forKey: "compact40ptIconEnabled") == nil else { return }
                                Self.performLiquidGlassCrossDissolve {
                                    compact40ptIconEnabled = newValue
                                }
                            }
                        )
                    ) {
                        Text(isZhLocale ? "标准 (44pt)" : "Standard (44pt)").tag(false)
                        Text(isZhLocale ? "紧凑 (40pt)" : "Compact (40pt)").tag(true)
                    }
                    .pickerStyle(.menu)
                    .tint(Color(uiColor: .secondaryLabel))
                    .onChange(of: compact40ptIconEnabled) { _ in
                        NotificationCenter.default.post(
                            name: Notification.Name("LiquidGlassChromeSizeSettingsDidChange"),
                            object: nil
                        )
                    }
                } header: {
                    Text(isZhLocale ? "液态玻璃" : "Liquid Glass")
                } footer: {
                    Text(
                        isZhLocale
                            ? "在 iOS 16–25 上为悬浮按钮、输入框、搜索栏、弹出菜单、消息气泡、顶部导航栏与设置页启用半透明液态玻璃质感。关闭后恢复原版不透明样式；将 Liquid Glass 切换为「自定义」可从 0%（澄澈透明）至 100% 实时调节玻璃色调强度；「胶囊尺寸」与「图标尺寸」可分别在标准 44pt 与紧凑 40pt 间独立选择（例如胶囊 44pt 搭配图标 40pt）。"
                            : "Enable translucent Liquid Glass surfaces for floating buttons, input bar, search bar, menus, user bubbles, navigation bars, and settings on iOS 16–25. Turn off to restore the original opaque style; switch Glass Style to Custom to adjust glass tint strength live from 0% (clear glass) to 100%; Capsule Size and Icon Size can be chosen independently between Standard (44pt) and Compact (40pt), e.g. 44pt capsules with 40pt icons."
                    )
                }
            }

            Section {
                Picker(
                    isZhLocale ? "图标风格" : "Icon Style",
                    selection: Binding(
                        get: { minisIconStyle == "system" ? "system" : "tabler" },
                        set: { newValue in
                            guard minisIconStyle != newValue else { return }
                            // Persist reopen-hint + suspend streaming chat VMs BEFORE flipping
                            // `minisIconStyle` (same remount contract as `LanguageSettingsView`),
                            // so the root `.id(minisIconStyle)` rebuild refreshes every SwiftUI
                            // and UIKit icon across the app while landing the user right back
                            // on Settings → Appearance.
                            UserDefaults.standard.set("appearance", forKey: "pendingSettingsReopen")
                            ViewModelCache.shared.suspendAllForTreeRemount()
                            UserDefaults(suiteName: "group.com.minismod")?.set(newValue, forKey: "minisIconStyle")
                            minisIconStyle = newValue
                            NotificationCenter.default.post(
                                name: Notification.Name("MinisIconStyleDidChange"),
                                object: nil
                            )
                        }
                    )
                ) {
                    Text(isZhLocale ? "Tabler 图标" : "Tabler Icons").tag("tabler")
                    Text(isZhLocale ? "SF 图标" : "SF Symbols").tag("system")
                }
                .pickerStyle(.menu)
                .tint(Color(uiColor: .secondaryLabel))
            } header: {
                Text(isZhLocale ? "图标" : "Icons")
            } footer: {
                Text(
                    isZhLocale
                        ? "切换应用与灵动岛界面的图标风格：Tabler 图标为 1.5px 极简线性与实心风格（含定制思考与终端图标）；SF 图标为系统原生样式，切换后立即生效。"
                        : "Choose the icon style across the app and Live Activities: Tabler Icons use minimalist 1.5px outline and filled glyphs (with custom Thinking and Terminal icons); SF Symbols restore Apple's native icons and apply immediately."
                )
            }

            Section {
                Toggle(isZhLocale ? "最近与置顶悬浮胶囊" : "Recent & Pinned Capsule",
                       isOn: $recentPinnedCapsuleEnabled)
            } header: {
                Text(isZhLocale ? "首页会话" : "Home Sessions")
            } footer: {
                Text(isZhLocale
                     ? "默认关闭。左滑最近切换置顶，右滑返回最近；点击主体轮播，长按进入会话，只有一条时点击直接进入。右侧圆钮打开当前分类完整列表；空分类自动跳过。"
                     : "Off by default. Swipe left from Recent to Pinned, right to return. Tap to cycle, hold to open (one item opens directly). The circle opens the current list. Empty categories are skipped.")
            }

            Section {
                Toggle(
                    isZhLocale ? "首页顶部搜索栏" : "Home Top Search Bar",
                    isOn: $sidebarTopSearchBarEnabled
                )
            } header: {
                Text(isZhLocale ? "首页搜索" : "Home Search")
            } footer: {
                Text(
                    isZhLocale
                        ? "默认隐藏在首页导航栏下方，下拉列表渐进展开、上滑自动折叠；开启后隐藏底部悬浮搜索按钮。"
                        : "Hidden by default below the home navigation bar; pull down to reveal and scroll up to collapse. Hides the floating bottom search button when enabled."
                )
            }

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        Button {
                            wallpaperStore.clearWallpaper()
                        } label: {
                            VStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(ChatColors.background)
                                    .frame(width: 60, height: 82)
                                    .overlay {
                                        Image(minisSymbol: "circle.slash")
                                            .font(.system(size: 18, weight: .medium))
                                            .foregroundStyle(.secondary)
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(
                                                wallpaperStore.selectedId == "none" ? Color.accentColor : Color.primary.opacity(0.14),
                                                lineWidth: wallpaperStore.selectedId == "none" ? 2.2 : 0.8
                                            )
                                    }
                                Text(isZhLocale ? "默认" : "None")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)

                        PhotosPicker(selection: $pickedWallpaperItem, matching: .images) {
                            VStack(spacing: 5) {
                                ZStack {
                                    if let custom = wallpaperStore.customImage {
                                        Image(uiImage: custom)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 60, height: 82)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    } else {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(Color(.tertiarySystemFill))
                                            .frame(width: 60, height: 82)
                                    }
                                    Image(minisSymbol: "photo.badge.plus")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(wallpaperStore.customImage != nil ? .white : .primary)
                                        .padding(6)
                                        .background(.ultraThinMaterial, in: Circle())
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(
                                            wallpaperStore.selectedId == "custom" ? Color.accentColor : Color.primary.opacity(0.14),
                                            lineWidth: wallpaperStore.selectedId == "custom" ? 2.2 : 0.8
                                        )
                                }
                                Text(isZhLocale ? "相册" : "Photo")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .onChange(of: pickedWallpaperItem) { item in
                            guard let item else { return }
                            Task {
                                if let data = try? await item.loadTransferable(type: Data.self),
                                   let uiImg = UIImage(data: data) {
                                    await MainActor.run {
                                        wallpaperStore.saveCustomWallpaper(uiImg)
                                    }
                                }
                            }
                        }

                        ForEach(TelegramWallpaperPreset.presets) { preset in
                            Button {
                                wallpaperStore.selectedId = preset.id
                            } label: {
                                VStack(spacing: 5) {
                                    TelegramWallpaperPreviewTile(preset: preset)
                                        .frame(width: 60, height: 82)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(
                                                    wallpaperStore.selectedId == preset.id ? Color.accentColor : Color.primary.opacity(0.14),
                                                    lineWidth: wallpaperStore.selectedId == preset.id ? 2.2 : 0.8
                                                )
                                        }
                                    Text(preset.title)
                                        .font(.caption2)
                                        .lineLimit(1)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if wallpaperStore.hasActiveWallpaper {
                    Toggle(isZhLocale ? "壁纸同时应用于首页" : "Apply Wallpaper to Home", isOn: $wallpaperStore.applyToHome)
                    Toggle(isZhLocale ? "壁纸柔和虚化" : "Wallpaper Blur", isOn: $wallpaperStore.blurEnabled)

                    if wallpaperStore.blurEnabled {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(isZhLocale ? "虚化程度" : "Blur Intensity")
                                Spacer()
                                Text("\(wallpaperStore.blurRadius)")
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Slider(
                                value: Binding(
                                    get: { Double(wallpaperStore.blurRadius) },
                                    set: { wallpaperStore.blurRadius = Int($0.rounded()) }
                                ),
                                in: Double(ChatWallpaperStore.minBlurRadius)...Double(ChatWallpaperStore.maxBlurRadius),
                                step: 2
                            )
                        }
                        .padding(.vertical, 2)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(isZhLocale ? "壁纸压暗程度" : "Wallpaper Dimming")
                            Spacer()
                            Text("\(wallpaperStore.dimOpacityPercent)%")
                                .font(.footnote.monospacedDigit())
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
                            Text(isZhLocale ? "移除自定义壁纸" : "Remove Custom Wallpaper")
                        }
                    }
                }
            } header: {
                Text(isZhLocale ? "聊天壁纸" : "Chat Wallpaper")
            } footer: {
                Text(
                    isZhLocale
                        ? "内置 Nagram / Telegram 渐变暗纹壁纸（自动适配深浅色模式）并支持相册照片，上下边缘与胶囊实时折射同源对齐。"
                        : "Built-in Nagram / Telegram gradient & pattern wallpapers adapt automatically to Light and Dark Mode, with seamless coordinate-synced edge feathering."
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

            // [FIX-261108-01] The global auto-grouping switch, default OFF:
            // it moves user data, so the user opts in. Same key as the first
            // row of the Move-to-Group sheet and minis-config
            // `chat.autoGrouping` (AutoGroupingSetting). No
            // pendingSettingsReopen dance here: that exists only because
            // appLanguage rebuilds the root via .id(); a plain toggle has no
            // such side effect.
            Section {
                Toggle("Global Auto-Grouping", isOn: $autoGroupingOn)
            } header: {
                Text("Grouping")
            } footer: {
                Text("When a chat's title is first generated, also file it into the best-matching group. Runs once per chat and leaves the chat ungrouped when nothing matches.")
            }

            // [FEAT-261024-04] The home list's Unread section. On by default.
            Section {
                // [FEAT-261107-09] Named after the rules the section follows.
                Toggle(isOn: $unreadSection.isEnabled) {
                    isRecent ? Text("Show Recent Section") : Text("Show Unread Section")
                }
                if unreadSection.isEnabled {
                    Picker(selection: $unreadSection.maxVisible) {
                        ForEach(UnreadSectionModel.sizeChoices, id: \.self) { n in
                            Text(verbatim: "\(n)").tag(n)
                        }
                    } label: {
                        isRecent ? Text("Recent Section Size") : Text("Unread Section Size")
                    }
                }
            } footer: {
                // [FEAT-261028-02] ...and only with enough pinned chats and groups above it.
                if isRecent {
                    Text("Unread chats, running chats and chats active in the last hour also show at the top of the list and keep their usual place too. Once read, they stay there, dimmed, until an hour after their last activity. The section appears only when there are more than \(UnreadPartition.enableAbove) pinned chats and groups.")
                } else {
                    Text("Chats with new replies also show at the top of the list and keep their usual place too. Once read, they stay at the top, dimmed, until you come back to the app 30 or more minutes later. The section appears only when there are more than \(UnreadPartition.enableAbove) pinned chats and groups.")
                }
            }

            #if os(iOS)
            // [FEAT-261108-03] Off: every "Floating Window" button disappears,
            // open windows close, and agent --float requests open the
            // ordinary preview.
            Section {
                Toggle("Floating Windows", isOn: $floatingWindowsEnabled)
            } footer: {
                Text("Web pages, images, videos and audio can shrink into a small window that floats over the chat it belongs to. Turn off to always open the usual preview.")
            }
            #endif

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

            #if os(macOS)
            // M-16: no screen saver; while a task runs the Mac does not idle-sleep.
            Section {
                Toggle(String(localized: "Keep Mac Awake"), isOn: $keepScreenAwakeDuringTasks)
                    .onChange(of: keepScreenAwakeDuringTasks) { _ in KeepAlive.keepAwakeSettingChanged() }
            } footer: {
                Text("While a task is running, the Mac does not go to sleep on its own. The display still turns off as usual.")
            }
            #else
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
            #endif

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
                Toggle(AppLocalized("Auto-Compact"), isOn: $autoCompact)
            } header: {
                Text("Context")
            } footer: {
                Text("When a chat nears its model's context limit, compact older messages into a summary and send without asking. Off by default: Minis asks first. The \"Compact & Enable Auto-Compact\" button turns this on.")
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

// MARK: - App Icon Secondary Settings

struct AppIconSettingsView: View {
    @AppStorage("appIconMode") private var appIconMode: Int = 0
    @Environment(\.appTheme) private var appTheme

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
                                        .foregroundStyle(appTheme.textPrimary)
                                    Text(LocalizedStringKey(option.subtitle))
                                        .font(.caption)
                                        .foregroundStyle(appTheme.textSecondary)
                                }
                                Spacer()
                                if appIconMode == option.id {
                                    Image(minisSymbol: "checkmark.circle.fill")
                                        .foregroundStyle(appTheme.controlTint)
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
    @Environment(\.appTheme) private var appTheme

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
                        #if os(macOS)
                        // The Mac's per-app language, read when the app starts.
                        if lang.id.isEmpty {
                            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
                        } else {
                            UserDefaults.standard.set([lang.id], forKey: "AppleLanguages")
                        }
                        #endif
                    } label: {
                        HStack(spacing: 12) {
                            if !lang.flag.isEmpty {
                                Text(lang.flag).font(.title2)
                            } else {
                                Image(minisSymbol: "globe")
                                    .font(.title3)
                                    .foregroundStyle(appTheme.textSecondary)
                                    .frame(width: 28)
                            }
                            // "System" is the one name shown in the current language.
                            (lang.id.isEmpty ? Text("System") : Text(verbatim: lang.name))
                                .foregroundStyle(appTheme.textPrimary)
                            Spacer()
                            if appLanguage == lang.id {
                                Image(minisSymbol: "checkmark")
                                    .foregroundStyle(appTheme.controlTint)
                                    .fontWeight(.semibold)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .tint(.primary)
                    .settingsRowButton()
                }
            } footer: {
                Text("Override the display language for this app. \"System\" follows your device language.")
                #if os(macOS)
                Text("Minis uses the new language the next time it starts.")
                #endif
            }
        }
        .navigationTitle("Language")
        .navigationBarTitleDisplayMode(.inline)
    }
}
