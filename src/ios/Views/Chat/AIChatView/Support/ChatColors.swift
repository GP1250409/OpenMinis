//
//  ChatColors.swift
//  Minis - chat page (AIChatView)
//
//  ChatColors: the chat UI's color palette (system colors, light / dark).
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

// MARK: - Color Palette (clean light theme)

// MARK: - Chat Themes
//
// A theme is a small palette of light/dark colour pairs. `ChatColors` reads the
// selected theme, so every existing `ChatColors.xxx` call site follows it with
// no changes. "system" keeps the original iOS semantic colours.

private extension UIColor {
    convenience init(chatHex v: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255,
                  green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: alpha)
    }
}

struct ChatThemePair: @unchecked Sendable {
    let light: UIColor
    let dark: UIColor
    /// Built ONCE. A computed property here made every `body` pass (and every
    /// frame of the typing-dots animation) create a fresh dynamic UIColor, which
    /// SwiftUI sees as a changed value and re-lays-out.
    let uiColor: UIColor
    let color: Color
    init(_ l: UInt32, _ d: UInt32, la: CGFloat = 1, da: CGFloat = 1) {
        let lc = UIColor(chatHex: l, alpha: la), dc = UIColor(chatHex: d, alpha: da)
        light = lc; dark = dc
        let ui = UIColor { $0.userInterfaceStyle == .dark ? dc : lc }
        uiColor = ui
        color = Color(ui)
    }
}

struct ChatTheme: Identifiable, @unchecked Sendable {
    let id: String
    let name: String
    let background, secondaryBg, inputIconBorder, inputBg, inputBorder: ChatThemePair
    let primaryText, secondaryText, tertiaryText: ChatThemePair
    let userBubble, toolBg, toolBorder, accent, sendButton, sendButtonDisabled: ChatThemePair
    /// Markdown surfaces: fenced code block, inline code, table border.
    let codeBg, codeText, inlineCodeBg, inlineCodeText, tableBorder: ChatThemePair
    /// [MOD theme-tokens] Colours that used to be hard-coded system colours.
    /// link: Markdown links. tint: interactive accent (Color.accentColor before).
    /// onTint: glyphs/text on a tint (or status) fill. thinkingBg/Border: the
    /// Deep Thinking block (its header uses tint). success/warning/danger/caution:
    /// status colours, call sites apply their own opacity. codeChrome: code-block
    /// language label + copy button. sheetBg: tool / ask full-screen sheets.
    /// fieldBg: search field, callback card, sub-agent chips.
    let link, tint, onTint, thinkingBg, thinkingBorder: ChatThemePair
    let success, warning, danger, caution, codeChrome, sheetBg, fieldBg: ChatThemePair
    /// [MOD global-theme] Apple HIG grouped-list surfaces and safe global control tint
    /// (prevents monochrome white-on-white Toggle thumbs in dark mode while keeping
    /// existing chat RGB tokens pixel-identical for ThemeMatrix / ShowUI regressions).
    let groupedPageBg, groupedCardBg, controlTint: ChatThemePair

    // ChatGPT: neutral white / graphite (with ChatGPT emerald for global controls/toggles).
    static let chatgpt = ChatTheme(
        id: "chatgpt", name: "ChatGPT",
        background: .init(0xFFFFFF, 0x212121), secondaryBg: .init(0xF7F7F8, 0x2A2A2A),
        inputIconBorder: .init(0xE5E5E5, 0x3A3A3A), inputBg: .init(0xFFFFFF, 0x303030),
        inputBorder: .init(0xE5E5E5, 0x3A3A3A),
        primaryText: .init(0x0D0D0D, 0xECECEC), secondaryText: .init(0x5D5D5D, 0xB4B4B4),
        tertiaryText: .init(0x8F8F8F, 0x8E8E8E),
        userBubble: .init(0xF4F4F4, 0x303030), toolBg: .init(0xF7F7F8, 0x2A2A2A),
        toolBorder: .init(0xE5E5E5, 0x3A3A3A),
        accent: .init(0x0D0D0D, 0xECECEC), sendButton: .init(0x0D0D0D, 0xECECEC),
        sendButtonDisabled: .init(0xD7D7D7, 0x4A4A4A),
        codeBg: .init(0xF9F9F9, 0x171717), codeText: .init(0x0D0D0D, 0xECECEC),
        inlineCodeBg: .init(0xF0F0F0, 0x171717), inlineCodeText: .init(0x0D0D0D, 0xECECEC),
        tableBorder: .init(0xE5E5E5, 0x3A3A3A),
        link: .init(0x2964AA, 0x7AB7FF), tint: .init(0x0D0D0D, 0xECECEC), onTint: .init(0xFFFFFF, 0x0D0D0D),
        thinkingBg: .init(0xF7F7F8, 0x262626), thinkingBorder: .init(0xE5E5E5, 0x3A3A3A),
        success: .init(0x10A37F, 0x19C37D), warning: .init(0xD97706, 0xF59E0B),
        danger: .init(0xE02E2A, 0xF87171), caution: .init(0xCA8A04, 0xFACC15),
        codeChrome: .init(0x8F8F8F, 0x8E8E8E), sheetBg: .init(0xFFFFFF, 0x212121),
        fieldBg: .init(0xF0F0F0, 0x2F2F2F),
        groupedPageBg: .init(0xF2F2F5, 0x171717), groupedCardBg: .init(0xFFFFFF, 0x252525),
        controlTint: .init(0x10A37F, 0x19C37D))

    // Claude (claude.ai): warm paper, clay accent.
    static let claude = ChatTheme(
        id: "claude", name: "Claude",
        background: .init(0xFAF9F5, 0x262624), secondaryBg: .init(0xF0EEE6, 0x30302E),
        inputIconBorder: .init(0xE3E0D3, 0x43423F), inputBg: .init(0xFFFFFF, 0x30302E),
        inputBorder: .init(0xE3E0D3, 0x43423F),
        primaryText: .init(0x141413, 0xF4F3EE), secondaryText: .init(0x73726C, 0xB0AEA5),
        tertiaryText: .init(0xA3A199, 0x7D7B74),
        userBubble: .init(0xEFE9DE, 0x3A3937), toolBg: .init(0xF0EEE6, 0x30302E),
        toolBorder: .init(0xE3E0D3, 0x43423F),
        accent: .init(0xD97757, 0xD97757), sendButton: .init(0xD97757, 0xD97757),
        sendButtonDisabled: .init(0xDDD9CB, 0x43423F),
        codeBg: .init(0xF0EEE6, 0x1F1E1D), codeText: .init(0x3D3929, 0xE6E3D8),
        inlineCodeBg: .init(0xEDE9DD, 0x3A3937), inlineCodeText: .init(0xB8532F, 0xE8956F),
        tableBorder: .init(0xE3E0D3, 0x43423F),
        link: .init(0x2C6FB7, 0x7FB2E5), tint: .init(0xD97757, 0xD97757), onTint: .init(0xFFFFFF, 0xFFFFFF),
        thinkingBg: .init(0xF5F2EA, 0x2C2B29), thinkingBorder: .init(0xE3E0D3, 0x43423F),
        success: .init(0x5A8F4E, 0x7FB069), warning: .init(0xC7802F, 0xE0A458),
        danger: .init(0xC6463A, 0xE07A6E), caution: .init(0xB8962E, 0xD9B95A),
        codeChrome: .init(0x8A8778, 0x8A877E), sheetBg: .init(0xFAF9F5, 0x262624),
        fieldBg: .init(0xF0EEE6, 0x30302E),
        groupedPageBg: .init(0xEFECE4, 0x1B1B19), groupedCardBg: .init(0xFAF9F5, 0x2A2927),
        controlTint: .init(0xC96442, 0xE07A57))

    // DeepSeek: white / graphite with the blue brand accent.
    static let deepseek = ChatTheme(
        id: "deepseek", name: "DeepSeek",
        background: .init(0xFFFFFF, 0x1E1F22), secondaryBg: .init(0xF6F7FA, 0x28292D),
        inputIconBorder: .init(0xE3E6EC, 0x3A3C41), inputBg: .init(0xF4F6FA, 0x2A2B2F),
        inputBorder: .init(0xE3E6EC, 0x3A3C41),
        primaryText: .init(0x0F1115, 0xE8EAED), secondaryText: .init(0x5B6270, 0xA0A5B0),
        tertiaryText: .init(0x9AA1AE, 0x6F7480),
        userBubble: .init(0xEBF0FF, 0x2D3A63), toolBg: .init(0xF6F7FA, 0x28292D),
        toolBorder: .init(0xE3E6EC, 0x3A3C41),
        accent: .init(0x4D6BFE, 0x4D6BFE), sendButton: .init(0x4D6BFE, 0x4D6BFE),
        sendButtonDisabled: .init(0xC9D1F5, 0x3A3C41),
        codeBg: .init(0xF6F7FA, 0x161719), codeText: .init(0x1F2430, 0xE8EAED),
        inlineCodeBg: .init(0xEEF1F7, 0x2B2D33), inlineCodeText: .init(0x4D6BFE, 0x8EA2FF),
        tableBorder: .init(0xE3E6EC, 0x3A3C41),
        link: .init(0x4D6BFE, 0x8EA2FF), tint: .init(0x4D6BFE, 0x4D6BFE), onTint: .init(0xFFFFFF, 0xFFFFFF),
        thinkingBg: .init(0xF4F6FF, 0x23262E), thinkingBorder: .init(0xDCE2FB, 0x353A4A),
        success: .init(0x16A34A, 0x4ADE80), warning: .init(0xEA8A00, 0xF5A524),
        danger: .init(0xE5484D, 0xFF6B6E), caution: .init(0xD4A106, 0xF2C94C),
        codeChrome: .init(0x8A93A3, 0x6F7480), sheetBg: .init(0xFFFFFF, 0x1E1F22),
        fieldBg: .init(0xF0F2F7, 0x2A2B2F),
        groupedPageBg: .init(0xEFF2F8, 0x141519), groupedCardBg: .init(0xFFFFFF, 0x22242A),
        controlTint: .init(0x4D6BFE, 0x6E8AFF))

    // Nagram / Telegram Day: airy white & Telegram blue (#0088FF / #2EA6FF)
    // aligned to Telegram-iOS `DefaultDayPresentationTheme.swift`.
    static let nagramDay = ChatTheme(
        id: "nagram-day", name: "Telegram Day",
        background: .init(0xFFFFFF, 0x1C1C1D), secondaryBg: .init(0xF4F6F9, 0x262628),
        inputIconBorder: .init(0xDDE4EE, 0x3A3A3D), inputBg: .init(0xFFFFFF, 0x242426),
        inputBorder: .init(0xDCE3EC, 0x38383B),
        primaryText: .init(0x0D0D0F, 0xF5F5F7), secondaryText: .init(0x66707D, 0xA1A4AE),
        tertiaryText: .init(0x96A0AD, 0x767A84),
        userBubble: .init(0xDFF1FF, 0x244B73), toolBg: .init(0xF5F7FA, 0x242529),
        toolBorder: .init(0xE1E7F0, 0x383A40),
        accent: .init(0x0088FF, 0x2EA6FF), sendButton: .init(0x0088FF, 0x2EA6FF),
        sendButtonDisabled: .init(0xBDDDFB, 0x364454),
        codeBg: .init(0xF5F7FA, 0x15171A), codeText: .init(0x16202C, 0xEAECEF),
        inlineCodeBg: .init(0xEAF2FA, 0x252D38), inlineCodeText: .init(0x006CD1, 0x70BEFF),
        tableBorder: .init(0xDCE4EE, 0x353940),
        link: .init(0x0088FF, 0x4CB5FF), tint: .init(0x0088FF, 0x2EA6FF), onTint: .init(0xFFFFFF, 0xFFFFFF),
        thinkingBg: .init(0xF2F8FF, 0x1D2733), thinkingBorder: .init(0xD3E6FA, 0x2D4258),
        success: .init(0x28A745, 0x32D74B), warning: .init(0xE68A00, 0xFF9F0A),
        danger: .init(0xE53935, 0xFF453A), caution: .init(0xC99700, 0xFFD60A),
        codeChrome: .init(0x8894A4, 0x7C8492), sheetBg: .init(0xFFFFFF, 0x1C1C1D),
        fieldBg: .init(0xEEF3F8, 0x282A2E),
        groupedPageBg: .init(0xEFEFF4, 0x000000), groupedCardBg: .init(0xFFFFFF, 0x1C1C1D),
        controlTint: .init(0x0088FF, 0x2EA6FF))

    // Nagram Night Tinted: midnight navy surface derived from #2EA6FF
    // aligned to Telegram-iOS `DefaultDarkTintedPresentationTheme.swift`.
    static let nagramNightTinted = ChatTheme(
        id: "nagram-night-tinted", name: "Night Tinted",
        background: .init(0xF9F9FB, 0x141F2B), secondaryBg: .init(0xEFF3F8, 0x1C2B3A),
        inputIconBorder: .init(0xD8E2EE, 0x2E4357), inputBg: .init(0xFFFFFF, 0x111A24),
        inputBorder: .init(0xD6E0EC, 0x2B3F52),
        primaryText: .init(0x0E1520, 0xF2F7FC), secondaryText: .init(0x5B697A, 0x8BA2B8),
        tertiaryText: .init(0x8D9AA8, 0x62788E),
        userBubble: .init(0xDCEFFF, 0x264D73), toolBg: .init(0xF1F5FA, 0x192735),
        toolBorder: .init(0xDCE5F0, 0x2B3F52),
        accent: .init(0x0088FF, 0x2EA6FF), sendButton: .init(0x0088FF, 0x2EA6FF),
        sendButtonDisabled: .init(0xBCDCF8, 0x2B4156),
        codeBg: .init(0xF2F6FA, 0x0F1822), codeText: .init(0x162230, 0xE6EFF8),
        inlineCodeBg: .init(0xE7F0FA, 0x1D3044), inlineCodeText: .init(0x006BD1, 0x6AC0FF),
        tableBorder: .init(0xD6E1EE, 0x2B3F52),
        link: .init(0x007CE8, 0x4FB8FF), tint: .init(0x0088FF, 0x2EA6FF), onTint: .init(0xFFFFFF, 0xFFFFFF),
        thinkingBg: .init(0xEEF6FF, 0x18293A), thinkingBorder: .init(0xCDE2F8, 0x2B445E),
        success: .init(0x239F52, 0x3FD47A), warning: .init(0xE08400, 0xFFA524),
        danger: .init(0xDF3D3A, 0xFF5C58), caution: .init(0xC49400, 0xFFD43B),
        codeChrome: .init(0x7B8C9E, 0x6E859C), sheetBg: .init(0xF9F9FB, 0x141F2B),
        fieldBg: .init(0xECF2F8, 0x1E2F40),
        groupedPageBg: .init(0xEBF0F7, 0x0E1621), groupedCardBg: .init(0xFFFFFF, 0x182533),
        controlTint: .init(0x0088FF, 0x2EA6FF))

    // Nagram Night Pure Black: OLED true-black dark canvas + crisp white light canvas
    // aligned to Telegram-iOS `DefaultDarkPresentationTheme.swift`.
    static let nagramNightPureBlack = ChatTheme(
        id: "nagram-night", name: "Night Pure Black",
        background: .init(0xFFFFFF, 0x000000), secondaryBg: .init(0xF5F5F7, 0x1C1C1D),
        inputIconBorder: .init(0xE2E2E6, 0x343438), inputBg: .init(0xF8F8FA, 0x141415),
        inputBorder: .init(0xE2E2E6, 0x323236),
        primaryText: .init(0x0D0D0F, 0xFFFFFF), secondaryText: .init(0x6D6D72, 0x98989F),
        tertiaryText: .init(0x98989F, 0x68686E),
        userBubble: .init(0xE9F3FF, 0x263448), toolBg: .init(0xF6F6F8, 0x1A1A1C),
        toolBorder: .init(0xE4E4E8, 0x323236),
        accent: .init(0x0088FF, 0x3E88F7), sendButton: .init(0x0088FF, 0x3E88F7),
        sendButtonDisabled: .init(0xC5DDFB, 0x2F3A4C),
        codeBg: .init(0xF5F5F7, 0x121214), codeText: .init(0x121214, 0xF2F2F7),
        inlineCodeBg: .init(0xECECF0, 0x242427), inlineCodeText: .init(0x006FE0, 0x6AA8FF),
        tableBorder: .init(0xE2E2E6, 0x343438),
        link: .init(0x0088FF, 0x5AA0FF), tint: .init(0x0088FF, 0x3E88F7), onTint: .init(0xFFFFFF, 0xFFFFFF),
        thinkingBg: .init(0xF4F6FA, 0x141820), thinkingBorder: .init(0xDDE4F0, 0x283040),
        success: .init(0x28A745, 0x32D74B), warning: .init(0xE08400, 0xFF9F0A),
        danger: .init(0xE02E2A, 0xFF453A), caution: .init(0xC99700, 0xFFD60A),
        codeChrome: .init(0x8E8E93, 0x7A7A80), sheetBg: .init(0xFFFFFF, 0x000000),
        fieldBg: .init(0xEFEFF2, 0x222225),
        groupedPageBg: .init(0xEFEFF4, 0x000000), groupedCardBg: .init(0xFFFFFF, 0x1C1C1D),
        controlTint: .init(0x0088FF, 0x3E88F7))

    static let custom: [ChatTheme] = [
        .chatgpt, .claude, .deepseek,
        .nagramDay, .nagramNightTinted, .nagramNightPureBlack
    ]

    /// Ids of themes that were removed. A preference still holding one is reset
    /// to the default theme (""), so the settings list shows a checked row.
    static let retiredIds: Set<String> = ["codex", "claudecode"]
}

enum ChatThemeStore {
    static let key = "chatThemeId"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cachedId: String? = {
        let v = UserDefaults.standard.string(forKey: key)
        if let v, ChatTheme.retiredIds.contains(v) {
            UserDefaults.standard.set("", forKey: key)
            return ""
        }
        return v
    }()
    nonisolated(unsafe) private static var observer: NSObjectProtocol? = {
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in
            let v = UserDefaults.standard.string(forKey: ChatThemeStore.key)
            ChatThemeStore.lock.lock()
            let changed = ChatThemeStore.cachedId != v
            ChatThemeStore.cachedId = v
            ChatThemeStore.lock.unlock()
            if changed {
                DispatchQueue.main.async { NotificationCenter.default.post(name: .chatThemeChanged, object: nil) }
            }
        }
    }()
    /// Called by the settings picker right after selecting a theme. Updates
    /// `cachedId` BEFORE writing `UserDefaults` so `observer` does not emit a
    /// duplicate delayed async notification, and posts `.chatThemeChanged`
    /// synchronously on the main thread so SwiftUI, AppThemeStore, and UIKit
    /// commit in one single atomic frame with zero label jump or stutter.
    static func select(_ id: String) {
        _ = observer
        lock.lock()
        let changed = (cachedId ?? "") != id
        cachedId = id
        lock.unlock()
        UserDefaults.standard.set(id, forKey: key)
        guard changed else { return }
        if Thread.isMainThread {
            NotificationCenter.default.post(name: .chatThemeChanged, object: nil)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .chatThemeChanged, object: nil)
            }
        }
    }
    /// nil = "Default Theme" (original iOS semantic colours). Reads a cached id
    /// (refreshed on UserDefaults changes) so per-frame colour lookups never hit
    /// the preferences store.
    static var current: ChatTheme? {
        _ = observer
        lock.lock(); let id = cachedId; lock.unlock()
        guard let id, !id.isEmpty else { return nil }
        return ChatTheme.custom.first { $0.id == id }
    }
}

enum ChatColors {
    /// Zero-dependency bridge populated at app launch by the wallpaper bridge
    /// installer. Returns `nil` when no wallpaper is active or in isolated
    /// ShowUI/theme regression harnesses that compile `ChatColors.swift` alone.
    nonisolated(unsafe) static var wallpaperRepresentativeColor: (_ isDark: Bool) -> UIColor? = { _ in nil }
    nonisolated(unsafe) static var wallpaperColorRevision: () -> String = { "" }

    private static let defaultInputBgUIColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.12, alpha: 1) : .white }
    private static let defaultToolCardBg = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.10, alpha: 1) : UIColor(white: 0.94, alpha: 1) })
    private static let defaultToolCardHeaderBg = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.13, alpha: 1) : UIColor(white: 0.92, alpha: 1) })
    private static let defaultToolCardSubtleBg = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.15, alpha: 1) : UIColor(white: 0.95, alpha: 1) })
    private static let defaultToolCardBorder = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.25, alpha: 1) : UIColor(white: 0.82, alpha: 1) })

    private static func srgbRGB(of color: UIColor) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        if let srgb = CGColorSpace(name: CGColorSpace.sRGB),
           let converted = color.cgColor.converted(to: srgb, intent: .defaultIntent, options: nil),
           let comps = converted.components, comps.count >= 3 {
            return (comps[0], comps[1], comps[2])
        }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if color.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return (r, g, b)
        }
        var w: CGFloat = 0
        if color.getWhite(&w, alpha: &a) {
            return (w, w, w)
        }
        return (0.5, 0.5, 0.5)
    }

    /// Opaque sRGB linear interpolation (`base * (1 - t) + tint * t`, alpha = 1.0).
    static func srgbBlend(_ base: UIColor, with tint: UIColor, fraction: CGFloat) -> UIColor {
        let t = min(max(fraction, 0), 1)
        let b = srgbRGB(of: base)
        let c = srgbRGB(of: tint)
        return UIColor(
            red: min(max(b.r + (c.r - b.r) * t, 0), 1),
            green: min(max(b.g + (c.g - b.g) * t, 0), 1),
            blue: min(max(b.b + (c.b - b.b) * t, 0), 1),
            alpha: 1.0
        )
    }

    /// Gently clamps saturation and optional brightness bounds in HSB while
    /// preserving the wallpaper hue for restrained code / inline-code tinting.
    static func clampHSB(_ color: UIColor, maxSat: CGFloat, minBri: CGFloat? = nil, maxBri: CGFloat? = nil) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        guard color.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return color
        }
        let sat = min(max(s, 0), maxSat)
        var bri = b
        if let lo = minBri { bri = max(bri, lo) }
        if let hi = maxBri { bri = min(bri, hi) }
        return UIColor(hue: h, saturation: sat, brightness: bri, alpha: 1.0)
    }

    /// Outer `MUCard` opaque surface color: identical to `secondaryBgUIColor` when
    /// no wallpaper is active; blends 15% (light) / 16% (dark) wallpaper representative
    /// color in sRGB when a chat wallpaper is active so `MUCardSurface` propagates
    /// the real opaque RGB to `\.muSurface` for contrast-safe descendant text.
    static let showUICardSurfaceUIColor: UIColor = UIColor { traits in
        let isDark = traits.userInterfaceStyle == .dark
        let base = ChatColors.secondaryBgUIColor.resolvedColor(with: traits)
        guard let rep = ChatColors.wallpaperRepresentativeColor(isDark) else { return base }
        return ChatColors.srgbBlend(
            base,
            with: rep.resolvedColor(with: traits),
            fraction: isDark ? 0.16 : 0.15
        )
    }
    static let showUICardSurface = Color(showUICardSurfaceUIColor)

    // Native tokens for surfaces: never round-trip a dynamic UIColor through Color.
    static var isCustomThemeActive: Bool { ChatThemeStore.current != nil }
    static var themeRevision: String { ChatThemeStore.current?.id ?? "" }
    static var backgroundUIColor: UIColor { ChatThemeStore.current?.background.uiColor ?? .systemBackground }
    static var secondaryBgUIColor: UIColor { ChatThemeStore.current?.secondaryBg.uiColor ?? .secondarySystemBackground }
    static var groupedPageBgUIColor: UIColor { ChatThemeStore.current?.groupedPageBg.uiColor ?? .systemGroupedBackground }
    static var groupedCardBgUIColor: UIColor { ChatThemeStore.current?.groupedCardBg.uiColor ?? .secondarySystemGroupedBackground }
    static var inputBgUIColor: UIColor { ChatThemeStore.current?.inputBg.uiColor ?? defaultInputBgUIColor }
    static var primaryTextUIColor: UIColor { ChatThemeStore.current?.primaryText.uiColor ?? .label }
    static var secondaryTextUIColor: UIColor { ChatThemeStore.current?.secondaryText.uiColor ?? .secondaryLabel }
    static var tertiaryTextUIColor: UIColor { ChatThemeStore.current?.tertiaryText.uiColor ?? .tertiaryLabel }
    static var onTintUIColor: UIColor { ChatThemeStore.current?.onTint.uiColor ?? .white }
    static var placeholderTextUIColor: UIColor { ChatThemeStore.current?.tertiaryText.uiColor ?? .placeholderText }
    static var dividerUIColor: UIColor { ChatThemeStore.current?.toolBorder.uiColor ?? .separator }
    static var sheetBgUIColor: UIColor { ChatThemeStore.current?.sheetBg.uiColor ?? .systemBackground }
    static var userBubbleUIColor: UIColor { ChatThemeStore.current?.userBubble.uiColor ?? .tertiarySystemFill }
    static var toolBgUIColor: UIColor { ChatThemeStore.current?.toolBg.uiColor ?? .tertiarySystemGroupedBackground }
    static var toolBorderUIColor: UIColor { ChatThemeStore.current?.toolBorder.uiColor ?? .separator }
    static var controlTintUIColor: UIColor {
        ChatThemeStore.current?.controlTint.uiColor ?? (UIColor(named: "AccentColor") ?? .tintColor)
    }
    /// The tint as a UIKit colour, for maths that must agree with the pixels the
    /// renderer paints. `Color.accentColor` bridged back to UIKit came back in
    /// Display P3, so a component read from the SwiftUI value disagreed with the
    /// accent the view actually draws; the bundled asset resolves in sRGB on
    /// both paths. The Default Theme therefore keeps using the app accent.
    static var tintUIColor: UIColor {
        ChatThemeStore.current?.tint.uiColor ?? (UIColor(named: "AccentColor") ?? .tintColor)
    }
    private static func pick(_ f: (ChatTheme) -> ChatThemePair, _ fallback: Color) -> Color {
        ChatThemeStore.current.map { f($0).color } ?? fallback
    }
    static var background: Color { pick({ $0.background }, Color(UIColor.systemBackground)) }
    static var secondaryBg: Color { pick({ $0.secondaryBg }, Color(UIColor.secondarySystemBackground)) }
    static var inputIconBg: Color {
        pick({ $0.secondaryBg }, Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? .secondarySystemBackground
                : UIColor(red: 0.965, green: 0.965, blue: 0.976, alpha: 1.0)
        }))
    }
    static var inputIconBorder: Color {
        pick({ $0.inputIconBorder }, Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.35, alpha: 1) : UIColor(white: 0, alpha: 0) }))
    }
    static var inputBg: Color {
        pick({ $0.inputBg }, Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.12, alpha: 1) : .white }))
    }
    static var inputBorder: Color { pick({ $0.inputBorder }, Color(UIColor.separator)) }
    static var primaryText: Color { pick({ $0.primaryText }, Color(UIColor.label)) }
    static var secondaryText: Color { pick({ $0.secondaryText }, Color(UIColor.secondaryLabel)) }
    static var tertiaryText: Color { pick({ $0.tertiaryText }, Color(UIColor.tertiaryLabel)) }
    static var userBubble: Color { pick({ $0.userBubble }, Color(UIColor.tertiarySystemFill)) }
    static var toolBg: Color { pick({ $0.toolBg }, Color(UIColor.tertiarySystemGroupedBackground)) }
    static var toolBorder: Color { pick({ $0.toolBorder }, Color(UIColor.separator).opacity(0.5)) }
    static var accent: Color { pick({ $0.accent }, Color(UIColor.label)) }
    static var sendButton: Color { pick({ $0.sendButton }, Color(UIColor.label)) }
    static var sendButtonDisabled: Color { pick({ $0.sendButtonDisabled }, Color(UIColor.quaternaryLabel)) }
    // [MOD theme-tokens] Fallbacks are exactly the values these call sites
    // hard-coded before, so the Default Theme is unchanged.
    static var link: Color { pick({ $0.link }, Color(UIColor.systemBlue)) }
    static var tint: Color { pick({ $0.tint }, Color.accentColor) }
    static var controlTint: Color { pick({ $0.controlTint }, Color.accentColor) }
    static var onTint: Color { pick({ $0.onTint }, Color.white) }
    /// Deep Thinking header (icon, title, count, chevron, spinner).
    static var thinkingAccent: Color { pick({ $0.tint }, Color.blue) }
    static var thinkingBg: Color { pick({ $0.thinkingBg }, Color.blue.opacity(0.06)) }
    static var thinkingBorder: Color { pick({ $0.thinkingBorder }, Color.blue.opacity(0.15)) }
    static var success: Color { pick({ $0.success }, Color.green) }
    static var warning: Color { pick({ $0.warning }, Color.orange) }
    static var danger: Color { pick({ $0.danger }, Color.red) }
    static var caution: Color { pick({ $0.caution }, Color.yellow) }
    static var sheetBg: Color { pick({ $0.sheetBg }, Color(UIColor.systemBackground)) }
    static var groupedSheetBg: Color { pick({ $0.groupedPageBg }, Color(UIColor.systemGroupedBackground)) }
    static var groupedCardBg: Color { pick({ $0.groupedCardBg }, Color(UIColor.secondarySystemGroupedBackground)) }
    static func fieldBg(_ fallback: UIColor = .tertiarySystemFill) -> Color { pick({ $0.fieldBg }, Color(fallback)) }
    /// [MOD theme-sync] Surface/chrome tokens whose Default Theme fallbacks match
    /// the original system/neutral colours pixel-for-pixel while following custom
    /// ChatThemes (ChatGPT / Claude / DeepSeek) across tool pills, detail cards,
    /// helper blocks, dividers, and media badges.
    static var toolPillBg: Color { pick({ $0.toolBg }, Color(UIColor.systemGray6)) }
    static var toolCardBg: Color { pick({ $0.toolBg }, defaultToolCardBg) }
    static var toolCardHeaderBg: Color { pick({ $0.fieldBg }, defaultToolCardHeaderBg) }
    static var toolCardSubtleBg: Color { pick({ $0.secondaryBg }, defaultToolCardSubtleBg) }
    static var toolCardBorder: Color { pick({ $0.toolBorder }, defaultToolCardBorder) }
    static var divider: Color { pick({ $0.toolBorder }, Color(UIColor.separator)) }
    /// UIKit status colours (nil-theme = the given system colour).
    static func uiWarning(_ fallback: UIColor = .systemOrange) -> UIColor { ChatThemeStore.current?.warning.uiColor ?? fallback }
    static func uiDanger(_ fallback: UIColor = .systemRed) -> UIColor { ChatThemeStore.current?.danger.uiColor ?? fallback }
    static func uiSuccess(_ fallback: UIColor = .systemGreen) -> UIColor { ChatThemeStore.current?.success.uiColor ?? fallback }
}

/// UIKit-side colours for the Markdown renderer. `nil` = keep the renderer's
/// original (system) colour, so the Default Theme is pixel-identical to before.
enum ChatMarkdownColors {
    static var label: UIColor? { ChatThemeStore.current?.primaryText.uiColor }
    static var secondaryLabel: UIColor? { ChatThemeStore.current?.secondaryText.uiColor }
    static var accent: UIColor? { ChatThemeStore.current?.accent.uiColor }
    static var codeBackground: UIColor? { ChatThemeStore.current?.codeBg.uiColor }
    static var codeText: UIColor? { ChatThemeStore.current?.codeText.uiColor }
    static var inlineCodeBackground: UIColor? { ChatThemeStore.current?.inlineCodeBg.uiColor }
    static var inlineCodeText: UIColor? { ChatThemeStore.current?.inlineCodeText.uiColor }
    static var tableBorder: UIColor? { ChatThemeStore.current?.tableBorder.uiColor }
    static var link: UIColor? { ChatThemeStore.current?.link.uiColor }
    static var tint: UIColor? { ChatThemeStore.current?.tint.uiColor }
    static var success: UIColor? { ChatThemeStore.current?.success.uiColor }
    static var codeChrome: UIColor? { ChatThemeStore.current?.codeChrome.uiColor }
    static var background: UIColor? { ChatThemeStore.current?.background.uiColor }

    /// Single-source fenced code block background. Preserves exact theme / Default
    /// colors when no wallpaper is active; applies a restrained low-saturation sRGB
    /// tint (12%; 10% of brightness-clamped wallpaper tint into `.black` on Default
    /// light black-bg green-text to preserve >8.4:1 readability without double-darkening)
    /// when a chat wallpaper is active.
    static let resolvedCodeBackground: UIColor = UIColor { traits in
        let isDark = traits.userInterfaceStyle == .dark
        let customBase = ChatThemeStore.current?.codeBg.uiColor.resolvedColor(with: traits)
        let defaultBase = isDark ? UIColor(white: 0.15, alpha: 1.0) : UIColor.black
        let base = customBase ?? defaultBase
        guard let rep = ChatColors.wallpaperRepresentativeColor(isDark) else { return base }
        let resolvedRep = rep.resolvedColor(with: traits)
        if customBase == nil && !isDark {
            let tint = ChatColors.clampHSB(resolvedRep, maxSat: 0.40, minBri: 0.20, maxBri: 0.72)
            return ChatColors.srgbBlend(.black, with: tint, fraction: 0.10)
        }
        let muted = ChatColors.clampHSB(
            resolvedRep,
            maxSat: isDark ? 0.32 : 0.28,
            minBri: isDark ? nil : 0.84
        )
        return ChatColors.srgbBlend(base, with: muted, fraction: 0.12)
    }

    /// Single-source fenced code block hairline border matching chat capsules
    /// (`0.5pt`) across Default and custom ChatThemes in both light and dark modes.
    static let resolvedCodeBorder: UIColor = UIColor { traits in
        let isDark = traits.userInterfaceStyle == .dark
        if let theme = ChatThemeStore.current {
            return theme.toolBorder.uiColor.resolvedColor(with: traits)
        }
        return isDark
            ? UIColor.white.withAlphaComponent(0.12)
            : UIColor.black.withAlphaComponent(0.14)
    }

    /// Single-source inline-code pill background shared across `MarkdownTheme`,
    /// `MinisLayoutManager`, and `TableCellViews`. Preserves `[T-inline-code-dark-bg-ios]`
    /// (#F2F2F7 light / #3A3A3C dark) and custom themes when no wallpaper is active;
    /// blends a gentle brightness-guarded wallpaper tint (18% light / 20% dark with
    /// dark brightness floor >= 0.23) when a wallpaper is active.
    static let resolvedInlineCodeBackground: UIColor = UIColor { traits in
        let isDark = traits.userInterfaceStyle == .dark
        let defaultBase = isDark
            ? UIColor(red: 0x3A / 255.0, green: 0x3A / 255.0, blue: 0x3C / 255.0, alpha: 1.0)
            : UIColor.systemGray6.resolvedColor(with: traits)
        let base = ChatThemeStore.current?.inlineCodeBg.uiColor.resolvedColor(with: traits) ?? defaultBase
        guard let rep = ChatColors.wallpaperRepresentativeColor(isDark) else { return base }
        let resolvedRep = rep.resolvedColor(with: traits)
        if isDark {
            let softDark = ChatColors.clampHSB(resolvedRep, maxSat: 0.34, minBri: 0.28, maxBri: 0.42)
            let mixed = ChatColors.srgbBlend(base, with: softDark, fraction: 0.20)
            return ChatColors.clampHSB(mixed, maxSat: 1.0, minBri: 0.23)
        } else {
            let softLight = ChatColors.clampHSB(resolvedRep, maxSat: 0.34, minBri: 0.80, maxBri: 0.94)
            return ChatColors.srgbBlend(base, with: softLight, fraction: 0.18)
        }
    }

    /// Single-source Markdown table hairline border shared across `TableScrollView`,
    /// cell vertical/horizontal separators, and Copy-as-Image export. Subtly infuses
    /// 12% of the active theme's `controlTint` into the neutral grid hairline while
    /// keeping lines crisp and restrained.
    static let resolvedTableBorder: UIColor = UIColor { traits in
        let isDark = traits.userInterfaceStyle == .dark
        let tint = ChatColors.controlTintUIColor.resolvedColor(with: traits)
        let neutralBase: UIColor
        if let theme = ChatThemeStore.current {
            neutralBase = theme.tableBorder.uiColor.resolvedColor(with: traits)
        } else {
            neutralBase = isDark ? UIColor(white: 0.28, alpha: 1.0) : UIColor(white: 0.82, alpha: 1.0)
        }
        return ChatColors.srgbBlend(neutralBase, with: tint, fraction: 0.12)
    }
}

extension Notification.Name {
    /// Posted when the chat theme changes so UIKit cells re-render.
    static let chatThemeChanged = Notification.Name("minis.chatThemeChanged")
}

/// Single source of truth for applying `appearanceMode` (0 = System, 1 = Light,
/// 2 = Dark) directly onto UIKit windows.
///
/// Lives in `ChatColors.swift` (zero-dependency shared core) so both the main
/// app and isolated `AppearanceMenuSettingsSections` regression harnesses
/// (`settings_menu_regression.py`) compile cleanly without extra optics files.
///
/// SwiftUI's `.preferredColorScheme(nil)` has an iOS bug (FB8385094) where
/// transitioning from `.dark`/`.light` back to `nil` fails to clear the
/// hosting controller's override until the process restarts. Driving appearance
/// via `UIWindow.overrideUserInterfaceStyle` updates every SwiftUI root,
/// presented sheet/fullScreenCover, UIKit view, and status bar immediately in
/// both directions (including Dark/Light → System).
@MainActor
enum AppAppearanceSync {
    static let storageKey = "appearanceMode"
    private static var installed = false
    private static var observers: [NSObjectProtocol] = []

    static func userInterfaceStyle(for mode: Int) -> UIUserInterfaceStyle {
        switch mode {
        case 1: return .light
        case 2: return .dark
        default: return .unspecified
        }
    }

    static var currentMode: Int {
        UserDefaults.standard.integer(forKey: storageKey)
    }

    static func installIfNeeded() {
        guard !installed else { return }
        installed = true
        let nc = NotificationCenter.default
        observers.append(
            nc.addObserver(
                forName: UIWindow.didBecomeVisibleNotification,
                object: nil,
                queue: .main
            ) { note in
                MainActor.assumeIsolated {
                    if let window = note.object as? UIWindow {
                        apply(style: userInterfaceStyle(for: currentMode), to: window)
                    } else {
                        applyCurrent()
                    }
                }
            }
        )
        observers.append(
            nc.addObserver(
                forName: UIWindow.didBecomeKeyNotification,
                object: nil,
                queue: .main
            ) { note in
                MainActor.assumeIsolated {
                    if let window = note.object as? UIWindow {
                        apply(style: userInterfaceStyle(for: currentMode), to: window)
                    } else {
                        applyCurrent()
                    }
                }
            }
        )
        applyCurrent()
    }

    static func applyCurrent() {
        apply(mode: currentMode)
    }

    static func apply(mode: Int) {
        let style = userInterfaceStyle(for: mode)
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                apply(style: style, to: window)
            }
        }
    }

    static func apply(style: UIUserInterfaceStyle, to window: UIWindow) {
        // Preserve dedicated always-on pure-black overlay windows.
        if String(describing: type(of: window)) == "AlwaysOnWindow" {
            return
        }
        if window.overrideUserInterfaceStyle != style {
            window.overrideUserInterfaceStyle = style
            var topVC = window.rootViewController
            while let presented = topVC?.presentedViewController {
                topVC = presented
            }
            topVC?.setNeedsStatusBarAppearanceUpdate()
            window.rootViewController?.setNeedsStatusBarAppearanceUpdate()
        }
    }
}
