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
import GameController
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

    convenience init?(nagramHexString hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return nil }
        self.init(chatHex: val, alpha: 1.0)
    }

    var nagramHexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if getRed(&r, green: &g, blue: &b, alpha: &a) {
            return String(format: "%02X%02X%02X",
                          Int((min(max(r, 0), 1) * 255).rounded()),
                          Int((min(max(g, 0), 1) * 255).rounded()),
                          Int((min(max(b, 0), 1) * 255).rounded()))
        }
        var w: CGFloat = 0
        if getWhite(&w, alpha: &a) {
            let v = Int((min(max(w, 0), 1) * 255).rounded())
            return String(format: "%02X%02X%02X", v, v, v)
        }
        return "0088FF"
    }

    var nagramAlpha: CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if getRed(&r, green: &g, blue: &b, alpha: &a) { return min(max(a, 0), 1) }
        var w: CGFloat = 0
        if getWhite(&w, alpha: &a) { return min(max(a, 0), 1) }
        return min(max(cgColor.alpha, 0), 1)
    }

    var nagramHSB: (h: CGFloat, s: CGFloat, b: CGFloat, a: CGFloat) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if getHue(&h, saturation: &s, brightness: &b, alpha: &a) {
            return (h, s, b, a)
        }
        var w: CGFloat = 0
        if getWhite(&w, alpha: &a) {
            return (0, 0, w, a)
        }
        return (0.58, 0.85, 0.95, 1.0)
    }

    var nagramLightness: CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if getRed(&r, green: &g, blue: &b, alpha: &a) {
            return 0.299 * r + 0.587 * g + 0.114 * b
        }
        var w: CGFloat = 0
        if getWhite(&w, alpha: &a) { return w }
        return 0.5
    }

    /// Exact Telegram / Nagram HSB multiplier (`DefaultDarkTintedPresentationTheme.swift`).
    func nagramWithMultiplied(hue: CGFloat, saturation: CGFloat, brightness: CGFloat, alpha: CGFloat? = nil) -> UIColor {
        let c = nagramHSB
        var nextH = (c.h * hue).truncatingRemainder(dividingBy: 1.0)
        if nextH < 0 { nextH += 1.0 }
        let nextS = min(1.0, max(0.0, c.s * saturation))
        let nextB = min(1.0, max(0.0, c.b * brightness))
        return UIColor(hue: nextH, saturation: nextS, brightness: nextB, alpha: alpha ?? c.a)
    }

    func nagramMixed(with other: UIColor, alpha factor: CGFloat) -> UIColor {
        let t = min(1.0, max(0.0, factor))
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(
            red: r1 * (1 - t) + r2 * t,
            green: g1 * (1 - t) + g2 * t,
            blue: b1 * (1 - t) + b2 * t,
            alpha: a1 * (1 - t) + a2 * t
        )
    }

    /// Exact Nagram contrast guard (`MakePresentationTheme.swift`):
    /// Light mode darkens overly bright accents (`lightness > 0.705`);
    /// Dark mode lifts dim accents (`B >= 0.55`).
    func nagramContrastGuardedAccent(isDark: Bool) -> UIColor {
        let c = nagramHSB
        if isDark {
            return UIColor(hue: c.h, saturation: c.s, brightness: max(c.b, 0.55), alpha: 1.0)
        } else if nagramLightness > 0.705 {
            return UIColor(hue: c.h, saturation: min(1.0, c.s * 1.1), brightness: min(c.b, 0.60), alpha: 1.0)
        }
        return self
    }

    /// Automatic high-contrast foreground text on a filled bubble / button (`0.705` light / `0.735` dark).
    func nagramForegroundOnFill(isDark: Bool) -> UIColor {
        let threshold: CGFloat = isDark ? 0.735 : 0.705
        return nagramLightness > threshold ? UIColor(chatHex: 0x0D0D0D) : UIColor.white
    }

    /// Exact Nagram `bubblelessOutgoingBubbleColors` HSB pastel softening (`BubblelessPresentationTheme.swift`).
    func nagramBubblelessSoftened(isDark: Bool) -> UIColor {
        let c = nagramHSB
        if c.s < 0.06 {
            if !isDark && c.b > 0.94 {
                return UIColor(chatHex: 0xEBEBF0)
            }
            return self
        }
        if isDark {
            return UIColor(hue: c.h, saturation: min(0.45, max(0.20, c.s)), brightness: 0.30, alpha: 1.0)
        } else {
            return UIColor(hue: c.h, saturation: min(0.28, max(0.14, c.s)), brightness: 0.98, alpha: 1.0)
        }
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
    init(light lc: UIColor, dark dc: UIColor) {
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

    // ChatGPT: neutral white / graphite.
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
        fieldBg: .init(0xF0F0F0, 0x2F2F2F))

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
        fieldBg: .init(0xF0EEE6, 0x30302E))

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
        fieldBg: .init(0xF0F2F7, 0x2A2B2F))

    // Telegram / Nagram Day: airy white & Telegram blue (#0088FF / #2EA6FF).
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
        fieldBg: .init(0xEEF3F8, 0x282A2E))

    // Nagram Night Tinted: procedural deep midnight navy derived from #2EA6FF.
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
        fieldBg: .init(0xECF2F8, 0x1E2F40))

    // Nagram Bubbleless Soft: #F9F9FB / #141415 softened canvas + pastel green outgoing bubble.
    static let nagramBubbleless = ChatTheme(
        id: "nagram-bubbleless", name: "Bubbleless Soft",
        background: .init(0xF9F9FB, 0x141415), secondaryBg: .init(0xF2F2F7, 0x1C1C1E),
        inputIconBorder: .init(0xDCDCE1, 0x3A3A3C), inputBg: .init(0xFFFFFF, 0x1C1C1E),
        inputBorder: .init(0xDCDCE1, 0x3A3A3C),
        primaryText: .init(0x111113, 0xF5F5F7), secondaryText: .init(0x6E6E73, 0x98989F),
        tertiaryText: .init(0x8E8E93, 0x6C6C72),
        userBubble: .init(0xE1FFC7, 0x2B5435), toolBg: .init(0xF2F2F7, 0x1C1C1E),
        toolBorder: .init(0xDCDCE1, 0x3A3A3C),
        accent: .init(0x28A745, 0x4CD964), sendButton: .init(0x28A745, 0x4CD964),
        sendButtonDisabled: .init(0xC8DEC9, 0x303832),
        codeBg: .init(0xF2F2F7, 0x101012), codeText: .init(0x1C1C1E, 0xEBEBF0),
        inlineCodeBg: .init(0xEAEAEE, 0x242426), inlineCodeText: .init(0x207E37, 0x6EE084),
        tableBorder: .init(0xDCDCE1, 0x3A3A3C),
        link: .init(0x1F8A3A, 0x5CE075), tint: .init(0x28A745, 0x4CD964), onTint: .init(0xFFFFFF, 0x0A1A0E),
        thinkingBg: .init(0xF2F7F2, 0x1A211C), thinkingBorder: .init(0xD8E6D9, 0x2D3D30),
        success: .init(0x28A745, 0x4CD964), warning: .init(0xD97706, 0xFF9F0A),
        danger: .init(0xE02E2A, 0xFF453A), caution: .init(0xCA8A04, 0xFFD60A),
        codeChrome: .init(0x8E8E93, 0x7E7E85), sheetBg: .init(0xF9F9FB, 0x141415),
        fieldBg: .init(0xEBEBF0, 0x242426))

    // Nagram Neutral: quiet gray bubbles (#F4F4F4 / #2F2F2F) + Telegram blue accents.
    static let nagramNeutral = ChatTheme(
        id: "nagram-neutral", name: "Neutral",
        background: .init(0xFFFFFF, 0x000000), secondaryBg: .init(0xF5F5F7, 0x1C1C1D),
        inputIconBorder: .init(0xE2E2E6, 0x343438), inputBg: .init(0xF8F8FA, 0x1C1C1E),
        inputBorder: .init(0xE2E2E6, 0x323236),
        primaryText: .init(0x0D0D0F, 0xFFFFFF), secondaryText: .init(0x6D6D72, 0x98989F),
        tertiaryText: .init(0x98989F, 0x68686E),
        userBubble: .init(0xF4F4F4, 0x2F2F2F), toolBg: .init(0xF6F6F8, 0x1A1A1C),
        toolBorder: .init(0xE4E4E8, 0x323236),
        accent: .init(0x0088FF, 0x3E88F7), sendButton: .init(0x0088FF, 0x3E88F7),
        sendButtonDisabled: .init(0xC5DDFB, 0x2F3A4C),
        codeBg: .init(0xF5F5F7, 0x141416), codeText: .init(0x121214, 0xF2F2F7),
        inlineCodeBg: .init(0xECECF0, 0x262629), inlineCodeText: .init(0x006FE0, 0x6AA8FF),
        tableBorder: .init(0xE2E2E6, 0x343438),
        link: .init(0x0088FF, 0x5AA0FF), tint: .init(0x0088FF, 0x3E88F7), onTint: .init(0xFFFFFF, 0xFFFFFF),
        thinkingBg: .init(0xF4F6FA, 0x171A21), thinkingBorder: .init(0xDDE4F0, 0x2A3242),
        success: .init(0x28A745, 0x32D74B), warning: .init(0xE08400, 0xFF9F0A),
        danger: .init(0xE02E2A, 0xFF453A), caution: .init(0xC99700, 0xFFD60A),
        codeChrome: .init(0x8E8E93, 0x7A7A80), sheetBg: .init(0xFFFFFF, 0x000000),
        fieldBg: .init(0xEFEFF2, 0x242426))

    static let custom: [ChatTheme] = [
        .chatgpt, .claude, .deepseek,
        .nagramDay, .nagramNightTinted, .nagramBubbleless, .nagramNeutral
    ]

    /// Ids of themes that were removed. A preference still holding one is reset
    /// to the default theme (""), so the settings list shows a checked row.
    static let retiredIds: Set<String> = ["codex", "claudecode"]
}

// MARK: - Nagram Procedural Theme Settings (Dark Tinted / Bubbleless / Accent)

enum NagramDarkSurfaceStyle: String, CaseIterable, Identifiable {
    case system = "system"
    case pureBlack = "pureBlack"
    case tinted = "tinted"

    var id: String { rawValue }
}

enum NagramBubbleStyle: String, CaseIterable, Identifiable {
    case standard = "standard"
    case bubbleless = "bubbleless"
    case neutral = "neutral"

    var id: String { rawValue }
}

struct NagramAccentPreset: Identifiable, Equatable {
    let id: String      // "" = theme default, or 6-char uppercase hex
    let nameZh: String
    let nameEn: String
    let previewHex: UInt32?

    static let all: [NagramAccentPreset] = [
        NagramAccentPreset(id: "", nameZh: "跟随主题", nameEn: "Theme", previewHex: nil),
        NagramAccentPreset(id: "0088FF", nameZh: "蔚蓝", nameEn: "Blue", previewHex: 0x0088FF),
        NagramAccentPreset(id: "28A745", nameZh: "薄荷", nameEn: "Mint", previewHex: 0x28A745),
        NagramAccentPreset(id: "8E63F3", nameZh: "紫罗兰", nameEn: "Violet", previewHex: 0x8E63F3),
        NagramAccentPreset(id: "FF7A2F", nameZh: "落日", nameEn: "Sunset", previewHex: 0xFF7A2F),
        NagramAccentPreset(id: "EC5A8E", nameZh: "樱花", nameEn: "Sakura", previewHex: 0xEC5A8E),
        NagramAccentPreset(id: "26A5C4", nameZh: "深海", nameEn: "Cyan", previewHex: 0x26A5C4),
    ]
}

enum NagramThemeSettings {
    static let darkSurfaceStyleKey = "nagramDarkSurfaceStyle"
    static let bubbleStyleKey = "nagramBubbleStyle"
    static let accentColorHexKey = "nagramAccentColorHex"
    static let accentOpacityPercentKey = "nagramAccentOpacityPercent"
    static let gradientBubblesKey = "nagramGradientBubblesEnabled"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cachedDarkStyle: NagramDarkSurfaceStyle = {
        NagramDarkSurfaceStyle(rawValue: UserDefaults.standard.string(forKey: darkSurfaceStyleKey) ?? "") ?? .system
    }()
    nonisolated(unsafe) private static var cachedBubbleStyle: NagramBubbleStyle = {
        NagramBubbleStyle(rawValue: UserDefaults.standard.string(forKey: bubbleStyleKey) ?? "") ?? .standard
    }()
    nonisolated(unsafe) private static var cachedAccentHex: String = {
        UserDefaults.standard.string(forKey: accentColorHexKey) ?? ""
    }()
    nonisolated(unsafe) private static var cachedAccentOpacityPercent: Int = {
        if let v = UserDefaults.standard.object(forKey: accentOpacityPercentKey) as? Int {
            return min(max(v, 0), 100)
        }
        return 100
    }()
    nonisolated(unsafe) private static var cachedGradientBubbles: Bool = {
        if let v = UserDefaults.standard.object(forKey: gradientBubblesKey) as? Bool { return v }
        return true
    }()

    nonisolated(unsafe) private static var observer: NSObjectProtocol? = {
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in
            refreshFromDefaults(notifyIfChanged: true)
        }
    }()

    private static func refreshFromDefaults(notifyIfChanged: Bool) {
        let d = NagramDarkSurfaceStyle(rawValue: UserDefaults.standard.string(forKey: darkSurfaceStyleKey) ?? "") ?? .system
        let b = NagramBubbleStyle(rawValue: UserDefaults.standard.string(forKey: bubbleStyleKey) ?? "") ?? .standard
        let a = UserDefaults.standard.string(forKey: accentColorHexKey) ?? ""
        let o = min(max((UserDefaults.standard.object(forKey: accentOpacityPercentKey) as? Int) ?? 100, 0), 100)
        let g = (UserDefaults.standard.object(forKey: gradientBubblesKey) as? Bool) ?? true
        lock.lock()
        let changed = (cachedDarkStyle != d || cachedBubbleStyle != b || cachedAccentHex != a || cachedAccentOpacityPercent != o || cachedGradientBubbles != g)
        cachedDarkStyle = d
        cachedBubbleStyle = b
        cachedAccentHex = a
        cachedAccentOpacityPercent = o
        cachedGradientBubbles = g
        lock.unlock()
        if changed && notifyIfChanged {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .chatThemeChanged, object: nil)
            }
        }
    }

    static var darkSurfaceStyle: NagramDarkSurfaceStyle {
        _ = observer
        lock.lock(); let v = cachedDarkStyle; lock.unlock()
        return v
    }

    static var bubbleStyle: NagramBubbleStyle {
        _ = observer
        lock.lock(); let v = cachedBubbleStyle; lock.unlock()
        return v
    }

    static var accentColorHex: String {
        _ = observer
        lock.lock(); let v = cachedAccentHex; lock.unlock()
        return v
    }

    static var accentOpacityPercent: Int {
        _ = observer
        lock.lock(); let v = cachedAccentOpacityPercent; lock.unlock()
        return v
    }

    static var accentOpacity: CGFloat {
        CGFloat(accentOpacityPercent) / 100.0
    }

    static var gradientBubblesEnabled: Bool {
        _ = observer
        lock.lock(); let v = cachedGradientBubbles; lock.unlock()
        return v
    }

    static func setDarkSurfaceStyle(_ style: NagramDarkSurfaceStyle) {
        _ = observer
        UserDefaults.standard.set(style.rawValue, forKey: darkSurfaceStyleKey)
        lock.lock()
        let changed = cachedDarkStyle != style
        cachedDarkStyle = style
        lock.unlock()
        if changed { NotificationCenter.default.post(name: .chatThemeChanged, object: nil) }
    }

    static func setBubbleStyle(_ style: NagramBubbleStyle) {
        _ = observer
        UserDefaults.standard.set(style.rawValue, forKey: bubbleStyleKey)
        lock.lock()
        let changed = cachedBubbleStyle != style
        cachedBubbleStyle = style
        lock.unlock()
        if changed { NotificationCenter.default.post(name: .chatThemeChanged, object: nil) }
    }

    static func setAccentColorHex(_ hex: String) {
        _ = observer
        let normalized = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted).uppercased()
        let stored = normalized.count == 6 ? normalized : ""
        UserDefaults.standard.set(stored, forKey: accentColorHexKey)
        lock.lock()
        let changed = cachedAccentHex != stored
        cachedAccentHex = stored
        lock.unlock()
        if changed { NotificationCenter.default.post(name: .chatThemeChanged, object: nil) }
    }

    static func setAccentOpacityPercent(_ percent: Int) {
        _ = observer
        let clamped = min(max(percent, 0), 100)
        UserDefaults.standard.set(clamped, forKey: accentOpacityPercentKey)
        lock.lock()
        let changed = cachedAccentOpacityPercent != clamped
        cachedAccentOpacityPercent = clamped
        lock.unlock()
        if changed { NotificationCenter.default.post(name: .chatThemeChanged, object: nil) }
    }

    static func setAccentColor(hex: String, opacityPercent: Int) {
        _ = observer
        let normalized = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted).uppercased()
        let storedHex = normalized.count == 6 ? normalized : ""
        let clampedOpacity = min(max(opacityPercent, 0), 100)
        UserDefaults.standard.set(storedHex, forKey: accentColorHexKey)
        UserDefaults.standard.set(clampedOpacity, forKey: accentOpacityPercentKey)
        lock.lock()
        let changed = (cachedAccentHex != storedHex || cachedAccentOpacityPercent != clampedOpacity)
        cachedAccentHex = storedHex
        cachedAccentOpacityPercent = clampedOpacity
        lock.unlock()
        if changed { NotificationCenter.default.post(name: .chatThemeChanged, object: nil) }
    }

    static func setGradientBubblesEnabled(_ enabled: Bool) {
        _ = observer
        UserDefaults.standard.set(enabled, forKey: gradientBubblesKey)
        lock.lock()
        let changed = cachedGradientBubbles != enabled
        cachedGradientBubbles = enabled
        lock.unlock()
        if changed { NotificationCenter.default.post(name: .chatThemeChanged, object: nil) }
    }

    static func hexString(from color: Color) -> String {
        UIColor(color).nagramHexString
    }

    static func extractHexAndOpacity(from color: Color) -> (hex: String, opacityPercent: Int) {
        let ui = UIColor(color)
        let pct = Int((ui.nagramAlpha * 100.0).rounded())
        return (ui.nagramHexString, min(max(pct, 0), 100))
    }

    static func color(fromHex hex: String, opacityPercent: Int = 100) -> Color {
        let alpha = CGFloat(min(max(opacityPercent, 0), 100)) / 100.0
        if let ui = UIColor(nagramHexString: hex) {
            return Color(ui.withAlphaComponent(alpha))
        }
        return Color(UIColor(chatHex: 0x0088FF, alpha: alpha))
    }

    static var hasAnyOverride: Bool {
        darkSurfaceStyle != .system || bubbleStyle != .standard || !accentColorHex.isEmpty || accentOpacityPercent < 100
    }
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
    /// Called by the settings picker right after writing the preference, so the
    /// cache is already current when SwiftUI re-renders (the UserDefaults
    /// notification alone can arrive after the first redraw).
    static func select(_ id: String) {
        _ = observer
        UserDefaults.standard.set(id, forKey: key)
        lock.lock()
        let changed = cachedId != id
        cachedId = id
        lock.unlock()
        if changed { NotificationCenter.default.post(name: .chatThemeChanged, object: nil) }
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

// MARK: - Nagram Effective Palette Cache (O(1) per-frame color resolution)

private final class NagramEffectivePalette: @unchecked Sendable {
    let signature: String
    let theme: ChatTheme?
    let userBubbleTop: ChatThemePair?
    let userBubbleBottom: ChatThemePair?
    let userBubbleText: ChatThemePair?
    let glassTintUIColor: UIColor?
    let composerGlassTint: Color?
    let sidebarCardEdgeUIColor: UIColor
    let globalAccentUIColor: UIColor?
    let isCustomSurfaceActive: Bool
    let hasCustomUserBubble: Bool

    init(
        signature: String,
        theme: ChatTheme?,
        userBubbleTop: ChatThemePair?,
        userBubbleBottom: ChatThemePair?,
        userBubbleText: ChatThemePair?,
        glassTintUIColor: UIColor?,
        composerGlassTint: Color?,
        sidebarCardEdgeUIColor: UIColor,
        globalAccentUIColor: UIColor?,
        isCustomSurfaceActive: Bool,
        hasCustomUserBubble: Bool
    ) {
        self.signature = signature
        self.theme = theme
        self.userBubbleTop = userBubbleTop
        self.userBubbleBottom = userBubbleBottom
        self.userBubbleText = userBubbleText
        self.glassTintUIColor = glassTintUIColor
        self.composerGlassTint = composerGlassTint
        self.sidebarCardEdgeUIColor = sidebarCardEdgeUIColor
        self.globalAccentUIColor = globalAccentUIColor
        self.isCustomSurfaceActive = isCustomSurfaceActive
        self.hasCustomUserBubble = hasCustomUserBubble
    }
}

private enum NagramThemeEngine {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cached: NagramEffectivePalette?

    static var currentSignature: String {
        let baseId = ChatThemeStore.current?.id ?? ""
        let dark = NagramThemeSettings.darkSurfaceStyle.rawValue
        let bubble = NagramThemeSettings.bubbleStyle.rawValue
        let accent = NagramThemeSettings.accentColorHex
        let accentOpacity = NagramThemeSettings.accentOpacityPercent
        let grad = NagramThemeSettings.gradientBubblesEnabled ? "1" : "0"
        return "\(baseId)|\(dark)|\(bubble)|\(accent)|\(accentOpacity)|\(grad)"
    }

    static var effective: NagramEffectivePalette {
        let sig = currentSignature
        lock.lock()
        if let hit = cached, hit.signature == sig {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let built = build(signature: sig)
        lock.lock()
        cached = built
        lock.unlock()
        return built
    }

    private static func build(signature: String) -> NagramEffectivePalette {
        let base = ChatThemeStore.current
        let darkStyle = NagramThemeSettings.darkSurfaceStyle
        let bubbleStyle = NagramThemeSettings.bubbleStyle
        let accentHex = NagramThemeSettings.accentColorHex
        let accentOpacityPercent = NagramThemeSettings.accentOpacityPercent
        let accentAlpha = CGFloat(accentOpacityPercent) / 100.0
        let customAccent = UIColor(nagramHexString: accentHex)
        let gradEnabled = NagramThemeSettings.gradientBubblesEnabled

        let defaultEdge = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 1, alpha: 0.30)
                : UIColor(white: 0, alpha: 0.08)
        }

        // Fast path 1: pure Default Theme with no Nagram overrides -> 100% original iOS semantic colors.
        if base == nil && darkStyle == .system && bubbleStyle == .standard && customAccent == nil && accentOpacityPercent == 100 {
            return NagramEffectivePalette(
                signature: signature,
                theme: nil,
                userBubbleTop: nil,
                userBubbleBottom: nil,
                userBubbleText: nil,
                glassTintUIColor: nil,
                composerGlassTint: nil,
                sidebarCardEdgeUIColor: defaultEdge,
                globalAccentUIColor: nil,
                isCustomSurfaceActive: false,
                hasCustomUserBubble: false
            )
        }

        // Fast path 2: existing custom theme with NO Nagram overrides -> preserve exact RGB pairs
        // so `ThemeMatrixFixture` stays 100% pixel-identical while adding tasteful glass tint!
        if let base, darkStyle == .system, bubbleStyle == .standard, customAccent == nil, accentOpacityPercent == 100 {
            let isNagramPreset = base.id.hasPrefix("nagram-")
            let glassTint = makeGlassTint(background: base.background, secondary: base.secondaryBg, accent: base.tint, tinted: base.id == "nagram-night-tinted")
            let composerTint = Color(makeComposerGlassTint(inputBg: base.inputBg, accent: base.tint, tinted: base.id == "nagram-night-tinted"))
            let bubbleTop: ChatThemePair
            let bubbleBottom: ChatThemePair
            if gradEnabled && (base.id == "nagram-day" || base.id == "nagram-night-tinted") {
                let topLight = base.userBubble.light.nagramWithMultiplied(hue: 0.98, saturation: 0.72, brightness: 1.03)
                let topDark = base.userBubble.dark.nagramWithMultiplied(hue: 0.966, saturation: 0.61, brightness: 1.15)
                bubbleTop = ChatThemePair(light: topLight, dark: topDark)
                bubbleBottom = base.userBubble
            } else {
                bubbleTop = base.userBubble
                bubbleBottom = base.userBubble
            }
            let bubbleText = ChatThemePair(
                light: base.userBubble.light.nagramForegroundOnFill(isDark: false),
                dark: base.userBubble.dark.nagramForegroundOnFill(isDark: true)
            )
            let edge = UIColor { traits in
                let c = base.toolBorder.uiColor.resolvedColor(with: traits)
                return traits.userInterfaceStyle == .dark
                    ? c.nagramMixed(with: .white, alpha: 0.16)
                    : c
            }
            return NagramEffectivePalette(
                signature: signature,
                theme: base,
                userBubbleTop: bubbleTop,
                userBubbleBottom: bubbleBottom,
                userBubbleText: isNagramPreset ? bubbleText : base.primaryText,
                glassTintUIColor: glassTint,
                composerGlassTint: composerTint,
                sidebarCardEdgeUIColor: edge,
                globalAccentUIColor: isNagramPreset ? base.tint.uiColor : nil,
                isCustomSurfaceActive: true,
                hasCustomUserBubble: true
            )
        }

        // Procedural Nagram synthesis: starts from base theme (or system baseline) and applies
        // Accent Color + Dark Surface Style (Pure Black / Night Tinted) + Bubble Style (Bubbleless / Neutral).
        let seedBgL = base?.background.light ?? UIColor(chatHex: 0xFFFFFF)
        let seedBgD = base?.background.dark ?? UIColor(chatHex: 0x000000)
        let seedSecL = base?.secondaryBg.light ?? UIColor(chatHex: 0xF2F2F7)
        let seedSecD = base?.secondaryBg.dark ?? UIColor(chatHex: 0x1C1C1E)
        let seedInputL = base?.inputBg.light ?? UIColor(chatHex: 0xFFFFFF)
        let seedInputD = base?.inputBg.dark ?? UIColor(chatHex: 0x1E1E1F)
        let seedBorderL = base?.toolBorder.light ?? UIColor(chatHex: 0xE2E2E7)
        let seedBorderD = base?.toolBorder.dark ?? UIColor(chatHex: 0x38383A)
        let seedPrimaryL = base?.primaryText.light ?? UIColor(chatHex: 0x000000)
        let seedPrimaryD = base?.primaryText.dark ?? UIColor(chatHex: 0xFFFFFF)
        let seedSecTextL = base?.secondaryText.light ?? UIColor(chatHex: 0x6C6C70)
        let seedSecTextD = base?.secondaryText.dark ?? UIColor(chatHex: 0x98989F)
        let seedTertTextL = base?.tertiaryText.light ?? UIColor(chatHex: 0xAEAEB2)
        let seedTertTextD = base?.tertiaryText.dark ?? UIColor(chatHex: 0x636366)
        let seedBubbleL = base?.userBubble.light ?? UIColor(chatHex: 0xE9E9EE)
        let seedBubbleD = base?.userBubble.dark ?? UIColor(chatHex: 0x2C2C2E)
        let seedAccentL = base?.tint.light ?? UIColor(chatHex: 0x0088FF)
        let seedAccentD = base?.tint.dark ?? UIColor(chatHex: 0x2EA6FF)

        // 1) Resolve active accent with Nagram contrast guard.
        let accentL: UIColor
        let accentD: UIColor
        if let customAccent {
            accentL = customAccent.nagramContrastGuardedAccent(isDark: false)
            accentD = customAccent.nagramContrastGuardedAccent(isDark: true)
        } else {
            accentL = seedAccentL
            accentD = seedAccentD
        }

        // 2) Resolve dark surfaces according to NagramDarkSurfaceStyle.
        var bgL = seedBgL
        var bgD = seedBgD
        var secL = seedSecL
        var secD = seedSecD
        var inputL = seedInputL
        var inputD = seedInputD
        var borderL = seedBorderL
        var borderD = seedBorderD
        var secTextL = seedSecTextL
        var secTextD = seedSecTextD
        var tertTextL = seedTertTextL
        var tertTextD = seedTertTextD
        var codeBgD = base?.codeBg.dark ?? UIColor(chatHex: 0x161618)

        switch darkStyle {
        case .system:
            break
        case .pureBlack:
            bgD = UIColor(chatHex: 0x000000)
            secD = UIColor(chatHex: 0x1C1C1D)
            inputD = UIColor(chatHex: 0x141415)
            borderD = UIColor(chatHex: 0x2C2C2E)
            codeBgD = UIColor(chatHex: 0x121214)
        case .tinted:
            // Exact HSB multipliers from Nagram's `DefaultDarkTintedPresentationTheme.swift`,
            // smoothly modulated by `accentAlpha` so lowering accent opacity dials midnight tint → sleek charcoal.
            let hsb = accentD.nagramHSB
            let satScale: CGFloat = 0.15 + 0.85 * accentAlpha
            let safeAccent = UIColor(hue: hsb.h, saturation: max(hsb.s, 0.25) * satScale, brightness: max(hsb.b, 0.18), alpha: 1.0)
            bgD = safeAccent.nagramWithMultiplied(hue: 1.024, saturation: 0.573, brightness: 0.18)
            secD = safeAccent.nagramWithMultiplied(hue: 1.024, saturation: 0.585, brightness: 0.25)
            inputD = safeAccent.nagramWithMultiplied(hue: 1.020, saturation: 0.609, brightness: 0.15)
            borderD = safeAccent.nagramWithMultiplied(hue: 1.033, saturation: 0.426, brightness: 0.34)
            secTextD = safeAccent.nagramWithMultiplied(hue: 0.956, saturation: 0.170, brightness: 1.0, alpha: 0.62)
            tertTextD = safeAccent.nagramWithMultiplied(hue: 1.019, saturation: 0.097, brightness: 0.56)
            codeBgD = safeAccent.nagramWithMultiplied(hue: 1.024, saturation: 0.590, brightness: 0.13)
        }

        // 3) Resolve outgoing bubble + canvas softening according to NagramBubbleStyle.
        var bubbleBottomL = seedBubbleL
        var bubbleBottomD = seedBubbleD
        var bubbleTopL = seedBubbleL
        var bubbleTopD = seedBubbleD

        if customAccent != nil {
            // Vivid accent-tinted user bubble (Telegram / Nagram style).
            bubbleBottomL = accentL.nagramWithMultiplied(hue: 1.0, saturation: 0.16, brightness: 0.98)
            bubbleTopL = accentL.nagramWithMultiplied(hue: 0.98, saturation: 0.11, brightness: 1.0)
            bubbleBottomD = accentD.nagramWithMultiplied(hue: 1.019, saturation: 0.731, brightness: 0.52)
            bubbleTopD = bubbleBottomD.nagramWithMultiplied(hue: 0.966, saturation: 0.610, brightness: 1.12)
        } else if darkStyle == .tinted {
            let hsb = accentD.nagramHSB
            let safeAccent = UIColor(hue: hsb.h, saturation: max(hsb.s, 0.25), brightness: max(hsb.b, 0.18), alpha: 1.0)
            bubbleBottomD = safeAccent.nagramWithMultiplied(hue: 1.019, saturation: 0.731, brightness: 0.56)
            bubbleTopD = bubbleBottomD.nagramWithMultiplied(hue: 0.966, saturation: 0.610, brightness: 1.08)
        }

        switch bubbleStyle {
        case .standard:
            break
        case .bubbleless:
            // Exact `BubblelessPresentationTheme.swift` softened canvas & pastel HSB bubbles.
            if bgL.nagramLightness > 0.98 { bgL = UIColor(chatHex: 0xF9F9FB) }
            if darkStyle != .tinted && bgD.nagramLightness < 0.04 { bgD = UIColor(chatHex: 0x141415) }
            if darkStyle != .tinted {
                secL = UIColor(chatHex: 0xF2F2F7)
                secD = UIColor(chatHex: 0x1C1C1E)
                borderL = UIColor(chatHex: 0xDCDCE1)
                borderD = UIColor(chatHex: 0x3A3A3C)
            }
            if customAccent == nil && base == nil {
                bubbleBottomL = UIColor(chatHex: 0xE1FFC7)
                bubbleBottomD = UIColor(chatHex: 0x2B5435)
                bubbleTopL = bubbleBottomL
                bubbleTopD = bubbleBottomD
            } else {
                bubbleBottomL = accentL.nagramBubblelessSoftened(isDark: false)
                bubbleBottomD = accentD.nagramBubblelessSoftened(isDark: true)
                bubbleTopL = bubbleBottomL
                bubbleTopD = bubbleBottomD
            }
        case .neutral:
            bubbleBottomL = UIColor(chatHex: 0xF4F4F4)
            bubbleBottomD = UIColor(chatHex: 0x2F2F2F)
            bubbleTopL = bubbleBottomL
            bubbleTopD = bubbleBottomD
        }

        if !gradEnabled {
            bubbleTopL = bubbleBottomL
            bubbleTopD = bubbleBottomD
        }

        // Apply user-chosen Accent Opacity (`0...100%`) cleanly across bubbles, controls, and tints,
        // computing text contrast against the composited surface so legibility never breaks.
        let controlAlpha: CGFloat = accentOpacityPercent < 100 ? max(0.18, accentAlpha) : 1.0
        let effectiveAccentL = accentL.withAlphaComponent(controlAlpha)
        let effectiveAccentD = accentD.withAlphaComponent(controlAlpha)

        let effectiveBubbleTopL: UIColor
        let effectiveBubbleBottomL: UIColor
        let effectiveBubbleTopD: UIColor
        let effectiveBubbleBottomD: UIColor
        if accentOpacityPercent < 100 && bubbleStyle != .neutral {
            effectiveBubbleTopL = bubbleTopL.withAlphaComponent(accentAlpha)
            effectiveBubbleBottomL = bubbleBottomL.withAlphaComponent(accentAlpha)
            effectiveBubbleTopD = bubbleTopD.withAlphaComponent(accentAlpha)
            effectiveBubbleBottomD = bubbleBottomD.withAlphaComponent(accentAlpha)
        } else {
            effectiveBubbleTopL = bubbleTopL
            effectiveBubbleBottomL = bubbleBottomL
            effectiveBubbleTopD = bubbleTopD
            effectiveBubbleBottomD = bubbleBottomD
        }

        let compositedAccentL = accentL.nagramMixed(with: bgL, alpha: 1.0 - controlAlpha)
        let compositedAccentD = accentD.nagramMixed(with: bgD, alpha: 1.0 - controlAlpha)
        let onTintL = compositedAccentL.nagramForegroundOnFill(isDark: false)
        let onTintD = compositedAccentD.nagramForegroundOnFill(isDark: true)

        let bubbleTextPair: ChatThemePair
        if bubbleStyle == .neutral {
            bubbleTextPair = ChatThemePair(light: seedPrimaryL, dark: seedPrimaryD)
        } else {
            let effBubbleAlpha = accentOpacityPercent < 100 ? accentAlpha : 1.0
            let compositedBubbleL = bubbleBottomL.nagramMixed(with: bgL, alpha: 1.0 - effBubbleAlpha)
            let compositedBubbleD = bubbleBottomD.nagramMixed(with: bgD, alpha: 1.0 - effBubbleAlpha)
            bubbleTextPair = ChatThemePair(
                light: compositedBubbleL.nagramForegroundOnFill(isDark: false),
                dark: compositedBubbleD.nagramForegroundOnFill(isDark: true)
            )
        }

        let bgPair = ChatThemePair(light: bgL, dark: bgD)
        let secPair = ChatThemePair(light: secL, dark: secD)
        let inputPair = ChatThemePair(light: inputL, dark: inputD)
        let borderPair = ChatThemePair(light: borderL, dark: borderD)
        let accentPair = ChatThemePair(light: effectiveAccentL, dark: effectiveAccentD)
        let onTintPair = ChatThemePair(light: onTintL, dark: onTintD)
        let disabledPair = ChatThemePair(
            light: accentL.nagramMixed(with: bgL, alpha: 0.68).withAlphaComponent(max(0.25, controlAlpha)),
            dark: accentD.nagramMixed(with: bgD, alpha: 0.68).withAlphaComponent(max(0.25, controlAlpha))
        )
        let inlineCodeBgL = base?.inlineCodeBg.light ?? secL.nagramMixed(with: borderL, alpha: 0.35)
        let inlineCodeBgD = darkStyle == .tinted ? secD : (base?.inlineCodeBg.dark ?? UIColor(chatHex: 0x262629))
        let thinkingBgL = accentL.nagramMixed(with: bgL, alpha: 1.0 - 0.07 * accentAlpha)
        let thinkingBgD = accentD.nagramMixed(with: bgD, alpha: 1.0 - 0.12 * accentAlpha)
        let thinkingBorderL = accentL.nagramMixed(with: bgL, alpha: 1.0 - 0.22 * accentAlpha)
        let thinkingBorderD = accentD.nagramMixed(with: bgD, alpha: 1.0 - 0.28 * accentAlpha)

        let synthesized = ChatTheme(
            id: base?.id ?? "nagram-custom",
            name: base?.name ?? "Nagram",
            background: bgPair,
            secondaryBg: secPair,
            inputIconBorder: borderPair,
            inputBg: inputPair,
            inputBorder: borderPair,
            primaryText: ChatThemePair(light: seedPrimaryL, dark: seedPrimaryD),
            secondaryText: ChatThemePair(light: secTextL, dark: secTextD),
            tertiaryText: ChatThemePair(light: tertTextL, dark: tertTextD),
            userBubble: ChatThemePair(light: effectiveBubbleBottomL, dark: effectiveBubbleBottomD),
            toolBg: secPair,
            toolBorder: borderPair,
            accent: accentPair,
            sendButton: accentPair,
            sendButtonDisabled: disabledPair,
            codeBg: ChatThemePair(light: base?.codeBg.light ?? UIColor(chatHex: 0xF5F6F8), dark: codeBgD),
            codeText: base?.codeText ?? ChatThemePair(light: seedPrimaryL, dark: seedPrimaryD),
            inlineCodeBg: ChatThemePair(light: inlineCodeBgL, dark: inlineCodeBgD),
            inlineCodeText: ChatThemePair(
                light: accentL.nagramWithMultiplied(hue: 1.0, saturation: 1.0, brightness: 0.78).withAlphaComponent(controlAlpha),
                dark: accentD.nagramWithMultiplied(hue: 1.0, saturation: 0.72, brightness: 1.12).withAlphaComponent(controlAlpha)
            ),
            tableBorder: borderPair,
            link: accentPair,
            tint: accentPair,
            onTint: onTintPair,
            thinkingBg: ChatThemePair(light: thinkingBgL, dark: thinkingBgD),
            thinkingBorder: ChatThemePair(light: thinkingBorderL, dark: thinkingBorderD),
            success: base?.success ?? .init(0x28A745, 0x32D74B),
            warning: base?.warning ?? .init(0xE08400, 0xFF9F0A),
            danger: base?.danger ?? .init(0xE02E2A, 0xFF453A),
            caution: base?.caution ?? .init(0xC99700, 0xFFD60A),
            codeChrome: ChatThemePair(light: tertTextL, dark: tertTextD),
            sheetBg: bgPair,
            fieldBg: secPair
        )

        let isTinted = (darkStyle == .tinted || base?.id == "nagram-night-tinted")
        let hasAccentTint = (customAccent != nil)
        let glassTint = makeGlassTint(
            background: bgPair,
            secondary: secPair,
            accent: ChatThemePair(light: accentL, dark: accentD),
            tinted: isTinted || hasAccentTint,
            accentWeight: hasAccentTint ? accentAlpha : (isTinted ? 0.5 + 0.5 * accentAlpha : 1.0)
        )
        let composerTint = Color(makeComposerGlassTint(
            inputBg: inputPair,
            accent: ChatThemePair(light: accentL, dark: accentD),
            tinted: isTinted || hasAccentTint,
            accentWeight: hasAccentTint ? accentAlpha : (isTinted ? 0.5 + 0.5 * accentAlpha : 1.0)
        ))
        let cardEdge = UIColor { traits in
            let b = borderPair.uiColor.resolvedColor(with: traits)
            return traits.userInterfaceStyle == .dark
                ? b.nagramMixed(with: .white, alpha: 0.16)
                : b
        }

        return NagramEffectivePalette(
            signature: signature,
            theme: synthesized,
            userBubbleTop: ChatThemePair(light: effectiveBubbleTopL, dark: effectiveBubbleTopD),
            userBubbleBottom: ChatThemePair(light: effectiveBubbleBottomL, dark: effectiveBubbleBottomD),
            userBubbleText: bubbleTextPair,
            glassTintUIColor: glassTint,
            composerGlassTint: composerTint,
            sidebarCardEdgeUIColor: cardEdge,
            globalAccentUIColor: accentPair.uiColor,
            isCustomSurfaceActive: true,
            hasCustomUserBubble: true
        )
    }

    private static func makeGlassTint(
        background: ChatThemePair,
        secondary: ChatThemePair,
        accent: ChatThemePair,
        tinted: Bool,
        accentWeight: CGFloat = 1.0
    ) -> UIColor {
        let w = min(max(accentWeight, 0), 1)
        return UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                let base = tinted ? secondary.dark.nagramMixed(with: accent.dark, alpha: 0.16 * w) : secondary.dark
                return base.withAlphaComponent((tinted ? 0.34 : 0.22) * (0.25 + 0.75 * w))
            } else {
                let base = tinted
                    ? secondary.light.nagramMixed(with: accent.light, alpha: 0.12 * w)
                    : secondary.light.nagramMixed(with: background.light, alpha: 0.5)
                return base.withAlphaComponent(0.18 * (0.25 + 0.75 * w))
            }
        }
    }

    private static func makeComposerGlassTint(
        inputBg: ChatThemePair,
        accent: ChatThemePair,
        tinted: Bool,
        accentWeight: CGFloat = 1.0
    ) -> UIColor {
        let w = min(max(accentWeight, 0), 1)
        return UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                let base = tinted ? inputBg.dark.nagramMixed(with: accent.dark, alpha: 0.14 * w) : inputBg.dark
                return base.withAlphaComponent((tinted ? 0.36 : 0.24) * (0.25 + 0.75 * w))
            } else {
                let base = tinted ? inputBg.light.nagramMixed(with: accent.light, alpha: 0.08 * w) : inputBg.light
                return base.withAlphaComponent(0.24 * (0.25 + 0.75 * w))
            }
        }
    }
}

enum ChatColors {
    static var themeRevisionSignature: String { NagramThemeEngine.currentSignature }
    static var isCustomSurfaceActive: Bool { NagramThemeEngine.effective.isCustomSurfaceActive }
    static var hasCustomUserBubbleAppearance: Bool { NagramThemeEngine.effective.hasCustomUserBubble }
    static var glassTintUIColor: UIColor? { NagramThemeEngine.effective.glassTintUIColor }
    static var composerGlassTint: Color? { NagramThemeEngine.effective.composerGlassTint }
    static var globalAccentUIColor: UIColor? { NagramThemeEngine.effective.globalAccentUIColor }
    static var sidebarCardEdgeUIColor: UIColor { NagramThemeEngine.effective.sidebarCardEdgeUIColor }

    static var userBubbleGradientColors: [Color] {
        let eff = NagramThemeEngine.effective
        if let top = eff.userBubbleTop, let bottom = eff.userBubbleBottom {
            return [top.color, bottom.color]
        }
        return [userBubble, userBubble]
    }

    static var userBubbleTextColor: Color {
        NagramThemeEngine.effective.userBubbleText?.color ?? primaryText
    }

    // Native tokens for surfaces: never round-trip a dynamic UIColor through Color.
    static var backgroundUIColor: UIColor { NagramThemeEngine.effective.theme?.background.uiColor ?? .systemBackground }
    static var secondaryBgUIColor: UIColor { NagramThemeEngine.effective.theme?.secondaryBg.uiColor ?? .secondarySystemBackground }
    static var inputBgUIColor: UIColor {
        NagramThemeEngine.effective.theme?.inputBg.uiColor
            ?? UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.12, alpha: 1) : .white }
    }
    /// The tint as a UIKit colour, for maths that must agree with the pixels the
    /// renderer paints. `Color.accentColor` bridged back to UIKit came back in
    /// Display P3, so a component read from the SwiftUI value disagreed with the
    /// accent the view actually draws; the bundled asset resolves in sRGB on
    /// both paths. The Default Theme therefore keeps using the app accent.
    static var tintUIColor: UIColor {
        NagramThemeEngine.effective.theme?.tint.uiColor ?? (UIColor(named: "AccentColor") ?? .tintColor)
    }
    private static func pick(_ f: (ChatTheme) -> ChatThemePair, _ fallback: Color) -> Color {
        NagramThemeEngine.effective.theme.map { f($0).color } ?? fallback
    }
    static var background: Color { pick({ $0.background }, Color(UIColor.systemBackground)) }
    static var secondaryBg: Color { pick({ $0.secondaryBg }, Color(UIColor.secondarySystemBackground)) }
    static var inputIconBg: Color { pick({ $0.secondaryBg }, Color(UIColor.secondarySystemBackground)) }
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
    static var groupedSheetBg: Color { pick({ $0.sheetBg }, Color(UIColor.systemGroupedBackground)) }
    static func fieldBg(_ fallback: UIColor = .tertiarySystemFill) -> Color { pick({ $0.fieldBg }, Color(fallback)) }
    /// UIKit status colours (nil-theme = the given system colour).
    static func uiWarning(_ fallback: UIColor = .systemOrange) -> UIColor { NagramThemeEngine.effective.theme?.warning.uiColor ?? fallback }
    static func uiDanger(_ fallback: UIColor = .systemRed) -> UIColor { NagramThemeEngine.effective.theme?.danger.uiColor ?? fallback }
}

/// UIKit-side colours for the Markdown renderer. `nil` = keep the renderer's
/// original (system) colour, so the Default Theme is pixel-identical to before.
enum ChatMarkdownColors {
    static var label: UIColor? { NagramThemeEngine.effective.theme?.primaryText.uiColor }
    static var secondaryLabel: UIColor? { NagramThemeEngine.effective.theme?.secondaryText.uiColor }
    static var accent: UIColor? { NagramThemeEngine.effective.theme?.accent.uiColor }
    static var codeBackground: UIColor? { NagramThemeEngine.effective.theme?.codeBg.uiColor }
    static var codeText: UIColor? { NagramThemeEngine.effective.theme?.codeText.uiColor }
    static var inlineCodeBackground: UIColor? { NagramThemeEngine.effective.theme?.inlineCodeBg.uiColor }
    static var inlineCodeText: UIColor? { NagramThemeEngine.effective.theme?.inlineCodeText.uiColor }
    static var tableBorder: UIColor? { NagramThemeEngine.effective.theme?.tableBorder.uiColor }
    static var link: UIColor? { NagramThemeEngine.effective.theme?.link.uiColor }
    static var tint: UIColor? { NagramThemeEngine.effective.theme?.tint.uiColor }
    static var success: UIColor? { NagramThemeEngine.effective.theme?.success.uiColor }
    static var codeChrome: UIColor? { NagramThemeEngine.effective.theme?.codeChrome.uiColor }
    static var background: UIColor? { NagramThemeEngine.effective.theme?.background.uiColor }
}

extension Notification.Name {
    /// Posted when the chat theme changes so UIKit cells re-render.
    static let chatThemeChanged = Notification.Name("minis.chatThemeChanged")
    /// Posted when chat wallpaper selection or options change.
    static let chatWallpaperChanged = Notification.Name("minis.chatWallpaperChanged")
}

// MARK: - Chat Wallpapers (Telegram Built-in + Custom Photo)

/// Official Telegram 4-color gradient palettes paired with bundled Telegram
/// vector-rasterized pattern overlays (`Assets.xcassets/TGPattern*.imageset`).
struct TelegramWallpaperPreset: Identifiable, Hashable {
    let id: String
    let nameZh: String
    let nameEn: String
    let patternAsset: String
    let lightHex: [UInt32]
    let darkHex: [UInt32]

    static let all: [TelegramWallpaperPreset] = [
        TelegramWallpaperPreset(
            id: "tg-classic",
            nameZh: "经典浅绿",
            nameEn: "TG Classic",
            patternAsset: "TGPatternAnimals",
            lightHex: [0xDBDDBB, 0x6BA587, 0xD5D88D, 0x88B884],
            darkHex: [0x14261E, 0x1D3B2C, 0x11221B, 0x234636]
        ),
        TelegramWallpaperPreset(
            id: "tg-space-cats",
            nameZh: "宇航猫",
            nameEn: "Space Cats",
            patternAsset: "TGPatternAstronautCats",
            lightHex: [0xB9E2FF, 0xECCBFF, 0xA2B4FF, 0xDAEACB],
            darkHex: [0x18223D, 0x27345A, 0x1F2B4D, 0x2C3F66]
        ),
        TelegramWallpaperPreset(
            id: "tg-amethyst",
            nameZh: "紫晶晚霞",
            nameEn: "Amethyst",
            patternAsset: "TGPatternMagic",
            lightHex: [0xF3C8E8, 0xD5A3E8, 0xFEC496, 0xB9A3F0],
            darkHex: [0x2A193D, 0x3D1F4F, 0x231838, 0x4B244A]
        ),
        TelegramWallpaperPreset(
            id: "tg-malibu",
            nameZh: "海风晴空",
            nameEn: "Malibu",
            patternAsset: "TGPatternBeach",
            lightHex: [0xA5CEF8, 0xE8BCEF, 0xA4B2F5, 0xB3E8F7],
            darkHex: [0x14283D, 0x1B3B54, 0x172E4A, 0x1E4459]
        ),
        TelegramWallpaperPreset(
            id: "tg-ice",
            nameZh: "冰雪极光",
            nameEn: "Ice",
            patternAsset: "TGPatternSnowflakes",
            lightHex: [0xB2E3DD, 0xBBEAD5, 0x9FB0EA, 0xB0CDEB],
            darkHex: [0x122B30, 0x193840, 0x14263B, 0x1D3E45]
        ),
        TelegramWallpaperPreset(
            id: "tg-paris",
            nameZh: "巴黎午后",
            nameEn: "Paris",
            patternAsset: "TGPatternParis",
            lightHex: [0xFFE7B2, 0xE2C0FF, 0xFFC3B2, 0xF7D1E4],
            darkHex: [0x33202B, 0x2E1F38, 0x382328, 0x2A2033]
        ),
        TelegramWallpaperPreset(
            id: "tg-pine",
            nameZh: "松林晨雾",
            nameEn: "Pine Glade",
            patternAsset: "TGPatternUnderwater",
            lightHex: [0xFBE37D, 0x83B89E, 0xFFF5C5, 0x9EC29F],
            darkHex: [0x162920, 0x1F3A2D, 0x192E22, 0x264334]
        ),
        TelegramWallpaperPreset(
            id: "tg-cosmos",
            nameZh: "深空星夜",
            nameEn: "Cosmos",
            patternAsset: "TGPatternSpace",
            lightHex: [0xB8C8EB, 0xC5B3EB, 0xA7D4EB, 0xD0C5F0],
            darkHex: [0x0F172A, 0x1E3A5F, 0x2E1E59, 0x0D3B32]
        ),
    ]

    static func preset(for id: String) -> TelegramWallpaperPreset? {
        all.first { $0.id == id }
    }
}

@MainActor
final class ChatWallpaperStore: ObservableObject {
    static let shared = ChatWallpaperStore()

    static let selectionKey = "minis.chatWallpaperId"
    static let blurKey = "minis.chatWallpaperBlur"
    static let dimOpacityKey = "minis.chatWallpaperDimOpacity"
    static let customSelectionId = "custom"

    @Published private(set) var selectionId: String
    @Published var blurEnabled: Bool {
        didSet {
            UserDefaults.standard.set(blurEnabled, forKey: Self.blurKey)
            NotificationCenter.default.post(name: .chatWallpaperChanged, object: nil)
        }
    }
    /// Soft readability veil over the wallpaper (0...60%) so plain-text assistant
    /// messages remain crisp over any photo or vibrant Telegram gradient.
    @Published var dimOpacityPercent: Int {
        didSet {
            let clamped = min(60, max(0, dimOpacityPercent))
            if clamped != dimOpacityPercent {
                dimOpacityPercent = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.dimOpacityKey)
            NotificationCenter.default.post(name: .chatWallpaperChanged, object: nil)
        }
    }
    @Published private(set) var customImage: UIImage?

    private init() {
        let d = UserDefaults.standard
        selectionId = d.string(forKey: Self.selectionKey) ?? ""
        blurEnabled = d.bool(forKey: Self.blurKey)
        if d.object(forKey: Self.dimOpacityKey) != nil {
            dimOpacityPercent = min(60, max(0, d.integer(forKey: Self.dimOpacityKey)))
        } else {
            dimOpacityPercent = 15
        }
        customImage = Self.loadStoredCustomImage()
        if selectionId == Self.customSelectionId && customImage == nil {
            selectionId = ""
            d.set("", forKey: Self.selectionKey)
        }
    }

    var activePreset: TelegramWallpaperPreset? {
        TelegramWallpaperPreset.preset(for: selectionId)
    }

    var isCustomActive: Bool {
        selectionId == Self.customSelectionId && customImage != nil
    }

    var hasActiveWallpaper: Bool {
        activePreset != nil || isCustomActive
    }

    func selectPreset(_ id: String) {
        selectionId = id
        UserDefaults.standard.set(id, forKey: Self.selectionKey)
        NotificationCenter.default.post(name: .chatWallpaperChanged, object: nil)
    }

    func clearWallpaper() {
        selectPreset("")
    }

    @discardableResult
    func saveCustomPhoto(data: Data) -> Bool {
        guard let decoded = UIImage(data: data) else { return false }
        let normalized = Self.downscaledImage(decoded, maxDimension: 2048)
        guard let jpeg = normalized.jpegData(compressionQuality: 0.88),
              let url = Self.customPhotoURL(createDirectory: true) else { return false }
        do {
            try jpeg.write(to: url, options: .atomic)
            customImage = normalized
            selectPreset(Self.customSelectionId)
            return true
        } catch {
            return false
        }
    }

    func removeCustomPhoto() {
        if let url = Self.customPhotoURL(createDirectory: false) {
            try? FileManager.default.removeItem(at: url)
        }
        customImage = nil
        if selectionId == Self.customSelectionId {
            clearWallpaper()
        }
    }

    private static func customPhotoURL(createDirectory: Bool) -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = appSupport.appendingPathComponent("ChatWallpapers", isDirectory: true)
        if createDirectory {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("custom_wallpaper.jpg")
    }

    private static func loadStoredCustomImage() -> UIImage? {
        guard let url = customPhotoURL(createDirectory: false),
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    private static func downscaledImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let longest = max(size.width, size.height)
        let targetSize: CGSize
        if longest > maxDimension {
            let scale = maxDimension / longest
            targetSize = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        } else {
            targetSize = size
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}

/// Telegram-style 4-point organic multi-color gradient + bundled Telegram SVG-derived
/// monochrome pattern overlay. Renders cleanly on iOS 16–26+ with zero shaders.
struct TelegramWallpaperCanvas: View {
    let preset: TelegramWallpaperPreset
    var compactPreview: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let hexes = colorScheme == .dark ? preset.darkHex : preset.lightHex
        let c0 = Color(UIColor(chatHex: hexes[0]))
        let c1 = Color(UIColor(chatHex: hexes[1]))
        let c2 = Color(UIColor(chatHex: hexes[2]))
        let c3 = Color(UIColor(chatHex: hexes[3]))

        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let radius = max(w, h) * 0.85

            ZStack {
                LinearGradient(
                    colors: [c0, c1],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [c2.opacity(0.92), c2.opacity(0.0)],
                    center: UnitPoint(x: 0.85, y: 0.14),
                    startRadius: 0,
                    endRadius: radius
                )

                RadialGradient(
                    colors: [c3.opacity(0.88), c3.opacity(0.0)],
                    center: UnitPoint(x: 0.16, y: 0.86),
                    startRadius: 0,
                    endRadius: radius
                )

                RadialGradient(
                    colors: [c1.opacity(0.65), c1.opacity(0.0)],
                    center: UnitPoint(x: 0.78, y: 0.78),
                    startRadius: 0,
                    endRadius: radius * 0.78
                )

                Image(preset.patternAsset)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFill()
                    .frame(width: w, height: h)
                    .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
                    .opacity(colorScheme == .dark ? (compactPreview ? 0.22 : 0.14) : (compactPreview ? 0.20 : 0.13))
                    .clipped()
            }
            .frame(width: w, height: h)
            .clipped()
        }
    }
}

/// Full-bleed reactive chat wallpaper layer behind `CollectionViewMessageListV3`.
/// Falls back to `ChatColors.background` when no wallpaper is selected.
struct ChatWallpaperBackdropView: View {
    @ObservedObject private var store = ChatWallpaperStore.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let preset = store.activePreset {
            ZStack {
                TelegramWallpaperCanvas(preset: preset)
                    .blur(radius: store.blurEnabled ? 10 : 0)
                    .scaleEffect(store.blurEnabled ? 1.06 : 1.0)
                if store.dimOpacityPercent > 0 {
                    (colorScheme == .dark ? Color.black : Color.white)
                        .opacity(Double(store.dimOpacityPercent) / 100.0)
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else if store.isCustomActive, let image = store.customImage {
            GeometryReader { geo in
                ZStack {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .blur(radius: store.blurEnabled ? 12 : 0)
                        .scaleEffect(store.blurEnabled ? 1.06 : 1.0)
                    if store.dimOpacityPercent > 0 {
                        (colorScheme == .dark ? Color.black : Color.white)
                            .opacity(Double(store.dimOpacityPercent) / 100.0)
                    }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            ChatColors.background
                .ignoresSafeArea()
        }
    }
}

// MARK: - Classic Frosted Surface over Chat Wallpaper (Non-Glass Mode)

/// Decoupled live-tweak bridge for classic frosted surfaces over chat wallpaper,
/// keeping `ChatColors.swift` standalone-compilable in unit/UI regression targets.
enum ChatWallpaperClassicTweakBridge {
    nonisolated(unsafe) static var veilOpacityOverride: (Bool) -> Double? = { _ in nil }
    nonisolated(unsafe) static var hairlineAlphaOverride: (Bool) -> Double? = { _ in nil }
    nonisolated(unsafe) static var shadowAlphaOverride: (Bool) -> Double? = { _ in nil }
}

/// [MOD wallpaper-classic-surface] 经典非玻璃模式下启用聊天壁纸时的统一磨砂卡片参数（方案 A）：
/// 统一顶栏、输入框、底部安全区遮罩、工具实时条、滚屏悬浮按钮、提问卡片、深度思考条与工具胶囊的
/// 材质层级，消除「全透明漏花纹 / 半透明漏字 / 硬切纯色块」混排割裂感；无壁纸时完全保持原样。
enum ChatWallpaperClassicStyle {
    /// 磨砂层之上叠加的统一可读性底色不透明度（保证文字锐利同时透出柔和壁纸色调）。
    static func veilOpacity(for colorScheme: ColorScheme) -> Double {
        let isDark = colorScheme == .dark
        return ChatWallpaperClassicTweakBridge.veilOpacityOverride(isDark) ?? (isDark ? 0.56 : 0.74)
    }

    /// 卡片外缘统一细描边（深色微高光 / 浅色细分隔）。
    static func hairlineBorder(for colorScheme: ColorScheme) -> Color {
        let isDark = colorScheme == .dark
        let alpha = ChatWallpaperClassicTweakBridge.hairlineAlphaOverride(isDark) ?? (isDark ? 0.14 : 0.09)
        return isDark ? Color.white.opacity(alpha) : Color.black.opacity(alpha)
    }

    /// 卡片阴影色。
    static func shadowColor(for colorScheme: ColorScheme) -> Color {
        let isDark = colorScheme == .dark
        let alpha = ChatWallpaperClassicTweakBridge.shadowAlphaOverride(isDark) ?? (isDark ? 0.36 : 0.10)
        return Color.black.opacity(alpha)
    }
}

/// [MOD wallpaper-classic-surface] 统一经典壁纸磨砂填充层（直接填充于 `shape` 内部，
/// 遵循 `[T-popup-white-patch]` 不在宿主 CALayer 设置矩形底色的约束）。
struct ChatWallpaperClassicFill<S: Shape>: View {
    let shape: S
    var accentTint: Color? = nil
    var accentTintOpacity: Double = 0.0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if reduceTransparency {
                shape.fill(ChatColors.inputBg)
            } else {
                shape.fill(.regularMaterial)
                shape.fill(ChatColors.inputBg.opacity(ChatWallpaperClassicStyle.veilOpacity(for: colorScheme)))
            }
            if let accentTint, accentTintOpacity > 0 {
                shape.fill(accentTint.opacity(accentTintOpacity))
            }
        }
    }
}
