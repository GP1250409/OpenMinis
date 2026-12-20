//
//  ChatWallpaper.swift
//  Minis-mod — Nagram/Telegram Chat Wallpaper Engine & Coordinate-Synced Renderer
//
//  Keeps `ChatColors.swift` 100% standalone for isolated card/chart/map test
//  targets while providing a unified UIImage-backed wallpaper cache shared by:
//    1. `ChatWallpaperBackdropView` (full-screen background behind MessageListV3)
//    2. `NagramEdgeEffectUIView` (top 80pt & bottom 60pt coordinate-aligned
//       clones reproducing Nagram's `WallpaperEdgeEffectNodeImpl` with zero seam).
//

import Combine
import CoreImage
import SwiftUI
import UIKit

struct TelegramWallpaperPreset: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let patternAsset: String
    let lightColors: [UInt32]
    let darkColors: [UInt32]

    static let presets: [TelegramWallpaperPreset] = [
        .init(
            id: "cats_astronaut",
            title: "Cats & Space",
            patternAsset: "TGPatternAstronautCats",
            lightColors: [0xDBDDBB, 0x6BA587, 0xD5D88D, 0x88B884],
            darkColors: [0x0F1C24, 0x1A333A, 0x152734, 0x203D3B]
        ),
        .init(
            id: "space",
            title: "Cosmos",
            patternAsset: "TGPatternSpace",
            lightColors: [0xDCE7FF, 0x9BB8F8, 0xC9D6FF, 0x8CA6DB],
            darkColors: [0x0D1326, 0x1B264F, 0x141B38, 0x243062]
        ),
        .init(
            id: "magic",
            title: "Aurora",
            patternAsset: "TGPatternMagic",
            lightColors: [0xF6E6FF, 0xB8C6FF, 0xFFE3EC, 0xC2E9FB],
            darkColors: [0x1A132B, 0x2B1E4A, 0x152238, 0x243B55]
        ),
        .init(
            id: "snowflakes",
            title: "Nordic Frost",
            patternAsset: "TGPatternSnowflakes",
            lightColors: [0xE6F0FA, 0xBBD7F0, 0xDDF3F5, 0xA6C8E8],
            darkColors: [0x0E1A26, 0x182C3F, 0x122334, 0x1F3B52]
        ),
        .init(
            id: "paris",
            title: "Warm Sand",
            patternAsset: "TGPatternParis",
            lightColors: [0xFAF0E4, 0xE8D3B9, 0xF5E1CA, 0xDFC3A3],
            darkColors: [0x1F1A17, 0x332922, 0x29211C, 0x3A2E26]
        ),
        .init(
            id: "animals",
            title: "Meadow",
            patternAsset: "TGPatternAnimals",
            lightColors: [0xE4F5E8, 0xA8DBA8, 0xD6F0C8, 0x8AC99A],
            darkColors: [0x0F1F18, 0x1B3629, 0x142920, 0x224434]
        ),
        .init(
            id: "beach",
            title: "Lagoon",
            patternAsset: "TGPatternBeach",
            lightColors: [0xE0F7FA, 0x80DEEA, 0xFFF3E0, 0x81D4FA],
            darkColors: [0x0C1E26, 0x153542, 0x102833, 0x1D4654]
        ),
        .init(
            id: "underwater",
            title: "Deep Sea",
            patternAsset: "TGPatternUnderwater",
            lightColors: [0xDFF2FF, 0x90CAF9, 0xB2EBF2, 0x80CBC4],
            darkColors: [0x0A1622, 0x12293D, 0x0E2030, 0x17374F]
        )
    ]
}

@MainActor
final class ChatWallpaperStore: ObservableObject {
    static let shared = ChatWallpaperStore()

    nonisolated static let selectionDefaultsKey = "nagramChatWallpaperId"
    nonisolated static let blurDefaultsKey = "nagramChatWallpaperBlur"
    nonisolated static let blurRadiusDefaultsKey = "nagramChatWallpaperBlurRadius"
    nonisolated static let defaultBlurRadius: Int = 14
    nonisolated static let minBlurRadius: Int = 2
    nonisolated static let maxBlurRadius: Int = 40
    nonisolated static let dimDefaultsKey = "nagramChatWallpaperDimPercent"
    nonisolated static let applyToHomeDefaultsKey = "nagramHomeWallpaperEnabled"
    static let didChangeNotification = Notification.Name("NagramChatWallpaperDidChange")

    @Published var selectedId: String {
        didSet {
            guard selectedId != oldValue else { return }
            UserDefaults.standard.set(selectedId, forKey: Self.selectionDefaultsKey)
            invalidateRenderedCache()
            notifyChange()
        }
    }

    @Published var blurEnabled: Bool {
        didSet {
            guard blurEnabled != oldValue else { return }
            UserDefaults.standard.set(blurEnabled, forKey: Self.blurDefaultsKey)
            invalidateRenderedCache()
            notifyChange()
        }
    }

    @Published var blurRadius: Int {
        didSet {
            let clamped = min(max(blurRadius, Self.minBlurRadius), Self.maxBlurRadius)
            if clamped != blurRadius {
                blurRadius = clamped
                return
            }
            guard blurRadius != oldValue else { return }
            UserDefaults.standard.set(blurRadius, forKey: Self.blurRadiusDefaultsKey)
            invalidateRenderedCache()
            notifyChange()
        }
    }

    @Published var dimOpacityPercent: Int {
        didSet {
            let clamped = min(max(dimOpacityPercent, 0), 60)
            if clamped != dimOpacityPercent {
                dimOpacityPercent = clamped
                return
            }
            guard dimOpacityPercent != oldValue else { return }
            UserDefaults.standard.set(dimOpacityPercent, forKey: Self.dimDefaultsKey)
            invalidateRenderedCache()
            notifyChange()
        }
    }

    @Published var applyToHome: Bool {
        didSet {
            guard applyToHome != oldValue else { return }
            UserDefaults.standard.set(applyToHome, forKey: Self.applyToHomeDefaultsKey)
            notifyChange()
        }
    }

    @Published private(set) var customImage: UIImage?
    @Published private(set) var cacheRevision: Int = 0

    private struct CacheKey: Equatable {
        let selectedId: String
        let isDark: Bool
        let blurEnabled: Bool
        let blurRadius: Int
        let dimPercent: Int
        let widthPx: Int
        let heightPx: Int
        let revision: Int
    }

    private var cachedLight: (key: CacheKey, image: UIImage)?
    private var cachedDark: (key: CacheKey, image: UIImage)?
    private var cachedTintLight: (revision: Int, color: UIColor)?
    private var cachedTintDark: (revision: Int, color: UIColor)?
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private init() {
        let d = UserDefaults.standard
        self.selectedId = d.string(forKey: Self.selectionDefaultsKey) ?? "none"
        self.blurEnabled = d.bool(forKey: Self.blurDefaultsKey)
        let savedBlurRadius = d.object(forKey: Self.blurRadiusDefaultsKey) as? Int ?? Self.defaultBlurRadius
        self.blurRadius = min(max(savedBlurRadius, Self.minBlurRadius), Self.maxBlurRadius)
        self.dimOpacityPercent = min(max(d.integer(forKey: Self.dimDefaultsKey), 0), 60)
        self.applyToHome = d.bool(forKey: Self.applyToHomeDefaultsKey)
        if let data = try? Data(contentsOf: Self.customWallpaperFileURL),
           let img = UIImage(data: data) {
            self.customImage = img
        }
    }

    nonisolated static var hasActiveWallpaperNow: Bool {
        let id = UserDefaults.standard.string(forKey: selectionDefaultsKey) ?? "none"
        return !id.isEmpty && id != "none"
    }

    var hasActiveWallpaper: Bool {
        activePreset != nil || (selectedId == "custom" && customImage != nil)
    }

    var hasActiveHomeWallpaper: Bool {
        applyToHome && hasActiveWallpaper
    }

    var activePreset: TelegramWallpaperPreset? {
        TelegramWallpaperPreset.presets.first(where: { $0.id == selectedId })
    }

    var isCustomActive: Bool {
        selectedId == "custom" && customImage != nil
    }

    private static var customWallpaperFileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return dir.appendingPathComponent("nagram-chat-wallpaper.jpg")
    }

    func saveCustomWallpaper(_ image: UIImage) {
        let maxSide: CGFloat = 2048
        let srcSize = image.size
        let ratio = min(1.0, maxSide / max(srcSize.width, srcSize.height, 1))
        let targetSize = CGSize(width: floor(srcSize.width * ratio), height: floor(srcSize.height * ratio))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let scaled = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        if let jpg = scaled.jpegData(compressionQuality: 0.86) {
            try? jpg.write(to: Self.customWallpaperFileURL, options: .atomic)
        }
        customImage = scaled
        selectedId = "custom"
        invalidateRenderedCache()
        notifyChange()
    }

    func clearWallpaper() {
        selectedId = "none"
    }

    func removeCustomPhoto() {
        try? FileManager.default.removeItem(at: Self.customWallpaperFileURL)
        customImage = nil
        if selectedId == "custom" {
            selectedId = "none"
        } else {
            invalidateRenderedCache()
            notifyChange()
        }
    }

    private func invalidateRenderedCache() {
        cachedLight = nil
        cachedDark = nil
        cachedTintLight = nil
        cachedTintDark = nil
        cacheRevision &+= 1
    }

    /// Revision key reflecting active wallpaper color parameters. Empty when
    /// no wallpaper is selected so listeners can skip redundant cache clears.
    var wallpaperColorRevision: String {
        guard hasActiveWallpaper else { return "" }
        return "\(selectedId):\(dimOpacityPercent):\(blurEnabled ? blurRadius : 0):\(cacheRevision)"
    }

    /// Returns a representative hue-matched base color for the currently active
    /// chat wallpaper (cached per `isDark` + `cacheRevision`), or `nil` when no
    /// wallpaper is active (`selectedId == "none"`).
    func representativeColor(isDark: Bool) -> UIColor? {
        guard hasActiveWallpaper else { return nil }
        if isDark, let hit = cachedTintDark, hit.revision == cacheRevision {
            return hit.color
        }
        if !isDark, let hit = cachedTintLight, hit.revision == cacheRevision {
            return hit.color
        }

        let baseColor: UIColor?
        if let preset = activePreset {
            let hexes = isDark ? preset.darkColors : preset.lightColors
            baseColor = Self.averageColor(ofHexes: hexes)
        } else if isCustomActive, let photo = customImage {
            baseColor = Self.normalizedPhotoTint(from: photo, isDark: isDark)
        } else {
            baseColor = nil
        }

        guard var tint = baseColor else { return nil }
        if dimOpacityPercent > 0 {
            let dimTarget: UIColor = isDark ? .black : .white
            let dimFraction = min(CGFloat(dimOpacityPercent) / 100.0 * 0.70, 0.50)
            tint = ChatColors.srgbBlend(tint, with: dimTarget, fraction: dimFraction)
        }

        if isDark {
            cachedTintDark = (cacheRevision, tint)
        } else {
            cachedTintLight = (cacheRevision, tint)
        }
        return tint
    }

    /// Legacy alias used by Tier 1–3 glass surface harmonizers; shares the exact
    /// same cache and representative color computation.
    func representativeTintColor(isDark: Bool) -> UIColor? {
        representativeColor(isDark: isDark)
    }

    /// Tier 1 (Floating Chrome: top capsules, composer input bar, floating tool
    /// status bar, chat popovers): visibly hue-matched frosted surface slightly
    /// brighter than inline cards so floating controls read cleanly above content.
    func harmonizedChromeSurfaceColor(isDark: Bool) -> UIColor? {
        guard let tint = representativeTintColor(isDark: isDark) else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        guard tint.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return isDark
                ? NagramGlassUIView.blend(UIColor(white: 0.12, alpha: 1.0), with: tint, fraction: 0.65).withAlphaComponent(0.82)
                : NagramGlassUIView.blend(.white, with: tint, fraction: 0.55).withAlphaComponent(0.80)
        }
        if isDark {
            let chromeSat = s > 0.05 ? min(max(s * 0.80, 0.32), 0.48) : s
            let chromeBri = min(max(b * 0.95, 0.16), 0.23)
            return UIColor(hue: h, saturation: chromeSat, brightness: chromeBri, alpha: 0.82)
        } else {
            let chromeSat = s > 0.05 ? min(max(s * 0.95, 0.15), 0.22) : s
            let chromeBri: CGFloat = 0.96
            return UIColor(hue: h, saturation: chromeSat, brightness: chromeBri, alpha: 0.80)
        }
    }

    /// Tier 2 (Inline Chat Cards: tool call pills, deep thinking pills, UserAsk
    /// & sub-agent cards): calm hue-matched translucent fill one tonal step deeper
    /// than floating chrome so inline pills blend naturally into the wallpaper.
    func harmonizedCardSurfaceColor(isDark: Bool) -> UIColor? {
        guard let tint = representativeTintColor(isDark: isDark) else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        guard tint.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return isDark
                ? NagramGlassUIView.blend(UIColor(white: 0.14, alpha: 1.0), with: tint, fraction: 0.70).withAlphaComponent(0.82)
                : NagramGlassUIView.blend(.white, with: tint, fraction: 0.65).withAlphaComponent(0.82)
        }
        if isDark {
            let cardSat = s > 0.05 ? min(max(s * 0.85, 0.36), 0.50) : s
            let cardBri = min(max(b + 0.05, 0.21), 0.28)
            return UIColor(hue: h, saturation: cardSat, brightness: cardBri, alpha: 0.82)
        } else {
            let cardSat = s > 0.05 ? min(max(s * 1.10, 0.18), 0.26) : s
            let cardBri: CGFloat = 0.94
            return UIColor(hue: h, saturation: cardSat, brightness: cardBri, alpha: 0.82)
        }
    }

    /// Tier 3 (User Message Bubble): richest hue-matched surface in the same
    /// wallpaper family so outgoing user bubbles stand out clearly with >10:1 text contrast.
    func harmonizedBubbleColor(isDark: Bool) -> UIColor? {
        guard let tint = representativeTintColor(isDark: isDark) else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        guard tint.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return isDark
                ? NagramGlassUIView.blend(UIColor(white: 0.16, alpha: 1.0), with: tint, fraction: 0.45).withAlphaComponent(0.92)
                : NagramGlassUIView.blend(.white, with: tint, fraction: 0.32).withAlphaComponent(0.90)
        }
        if isDark {
            let bubbleSat = s > 0.05 ? min(max(s * 0.90, 0.40), 0.54) : s
            let bubbleBri = min(max(b + 0.11, 0.26), 0.35)
            return UIColor(hue: h, saturation: bubbleSat, brightness: bubbleBri, alpha: 0.92)
        } else {
            let bubbleSat = s > 0.05 ? min(max(s * 1.25, 0.22), 0.30) : s
            let bubbleBri: CGFloat = 0.91
            return UIColor(hue: h, saturation: bubbleSat, brightness: bubbleBri, alpha: 0.90)
        }
    }

    /// Recessed translucent wallpaper-tinted fill for secondary circular controls
    /// inside the composer and inline voice panel (`+`, `/`, `⌨`, `∨`, `🌐`).
    func harmonizedControlSurfaceColor(isDark: Bool) -> UIColor? {
        guard let tint = representativeTintColor(isDark: isDark) else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        guard tint.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return isDark
                ? UIColor(white: 0.22, alpha: 0.68)
                : UIColor(white: 0.90, alpha: 0.55)
        }
        if isDark {
            let ctrlSat = s > 0.05 ? min(max(s * 0.85, 0.34), 0.50) : s
            let ctrlBri = min(max(b + 0.08, 0.24), 0.32)
            return UIColor(hue: h, saturation: ctrlSat, brightness: ctrlBri, alpha: 0.72)
        } else {
            let ctrlSat = s > 0.05 ? min(max(s * 1.15, 0.20), 0.28) : s
            return UIColor(hue: h, saturation: ctrlSat, brightness: 0.89, alpha: 0.58)
        }
    }

    /// Subtle hue-matched border for composer / voice circular controls.
    func harmonizedControlBorderColor(isDark: Bool) -> UIColor? {
        guard let tint = representativeTintColor(isDark: isDark) else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        guard tint.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return isDark ? UIColor(white: 1.0, alpha: 0.16) : UIColor(white: 0.0, alpha: 0.08)
        }
        if isDark {
            let edgeSat = s > 0.05 ? min(max(s * 0.70, 0.22), 0.36) : s
            return UIColor(hue: h, saturation: edgeSat, brightness: 0.65, alpha: 0.26)
        } else {
            let edgeSat = s > 0.05 ? min(max(s * 1.25, 0.24), 0.36) : s
            return UIColor(hue: h, saturation: edgeSat, brightness: 0.72, alpha: 0.24)
        }
    }

    /// Softly luminous focal disc for the center voice-input mic CTA button.
    func harmonizedMicFocalColor(isDark: Bool) -> UIColor? {
        guard let tint = representativeTintColor(isDark: isDark) else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        guard tint.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return isDark ? UIColor(white: 0.94, alpha: 0.96) : UIColor(white: 0.98, alpha: 0.96)
        }
        if isDark {
            let focalSat = s > 0.05 ? min(max(s * 0.40, 0.14), 0.26) : 0
            return UIColor(hue: h, saturation: focalSat, brightness: 0.94, alpha: 0.96)
        } else {
            let focalSat = s > 0.05 ? min(max(s * 0.55, 0.08), 0.14) : 0
            return UIColor(hue: h, saturation: focalSat, brightness: 0.99, alpha: 0.96)
        }
    }

    /// Cohesive disabled send button tone harmonized to the active wallpaper.
    func harmonizedSendDisabledColor(isDark: Bool) -> UIColor? {
        guard let tint = representativeTintColor(isDark: isDark) else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        guard tint.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return isDark ? UIColor(white: 0.28, alpha: 0.72) : UIColor(white: 0.84, alpha: 0.70)
        }
        if isDark {
            let disSat = s > 0.05 ? min(max(s * 0.80, 0.30), 0.44) : s
            let disBri = min(max(b + 0.10, 0.28), 0.36)
            return UIColor(hue: h, saturation: disSat, brightness: disBri, alpha: 0.74)
        } else {
            let disSat = s > 0.05 ? min(max(s * 1.20, 0.22), 0.30) : s
            return UIColor(hue: h, saturation: disSat, brightness: 0.84, alpha: 0.72)
        }
    }

    private static func averageColor(ofHexes hexes: [UInt32]) -> UIColor? {
        guard !hexes.isEmpty else { return nil }
        var rSum: CGFloat = 0
        var gSum: CGFloat = 0
        var bSum: CGFloat = 0
        for hex in hexes {
            rSum += CGFloat((hex >> 16) & 0xFF) / 255.0
            gSum += CGFloat((hex >> 8) & 0xFF) / 255.0
            bSum += CGFloat(hex & 0xFF) / 255.0
        }
        let count = CGFloat(hexes.count)
        return UIColor(red: rSum / count, green: gSum / count, blue: bSum / count, alpha: 1.0)
    }

    private static func normalizedPhotoTint(from image: UIImage, isDark: Bool) -> UIColor? {
        guard let cgImage = image.cgImage else { return nil }
        let raw: UIColor? = areaAverageColor(from: cgImage) ?? downsampleAverageColor(from: cgImage)
        guard let raw else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        guard raw.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return raw
        }
        if isDark {
            let normSat = min(s, 0.45)
            let normBri = min(max(b * 0.58, 0.16), 0.34)
            return UIColor(hue: h, saturation: normSat, brightness: normBri, alpha: 1.0)
        } else {
            let normSat = min(s, 0.45)
            let normBri = min(max(b, 0.65), 0.88)
            return UIColor(hue: h, saturation: normSat, brightness: normBri, alpha: 1.0)
        }
    }

    private static func areaAverageColor(from cgImage: CGImage) -> UIColor? {
        let ciImage = CIImage(cgImage: cgImage)
        let extent = ciImage.extent
        guard extent.width > 0, extent.height > 0,
              let filter = CIFilter(name: "CIAreaAverage") else {
            return nil
        }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgRect: extent), forKey: kCIInputExtentKey)
        guard let output = filter.outputImage else { return nil }
        var bitmap = [UInt8](repeating: 0, count: 4)
        ciContext.render(
            output,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        )
        return UIColor(
            red: CGFloat(bitmap[0]) / 255.0,
            green: CGFloat(bitmap[1]) / 255.0,
            blue: CGFloat(bitmap[2]) / 255.0,
            alpha: 1.0
        )
    }

    private static func downsampleAverageColor(from cgImage: CGImage) -> UIColor? {
        let sampleSize = 16
        var pixels = [UInt8](repeating: 0, count: sampleSize * sampleSize * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: sampleSize * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

        var rSum: CGFloat = 0
        var gSum: CGFloat = 0
        var bSum: CGFloat = 0
        let total = sampleSize * sampleSize
        for idx in 0..<total {
            let offset = idx * 4
            rSum += CGFloat(pixels[offset]) / 255.0
            gSum += CGFloat(pixels[offset + 1]) / 255.0
            bSum += CGFloat(pixels[offset + 2]) / 255.0
        }
        return UIColor(
            red: rSum / CGFloat(total),
            green: gSum / CGFloat(total),
            blue: bSum / CGFloat(total),
            alpha: 1.0
        )
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        NotificationCenter.default.post(name: Notification.Name("messageListNeedsResnapshot"), object: nil)
    }

    /// Produces a single screen-sized UIImage for the active wallpaper so both
    /// the full-screen chat backdrop and the top/bottom `NagramEdgeEffectUIView`
    /// clones display the exact same bitmap in window coordinates with zero
    /// per-frame SwiftUI radial-gradient recomposition.
    func renderedWallpaperImage(size: CGSize, isDark: Bool, scale: CGFloat = UIScreen.main.scale) -> UIImage? {
        guard hasActiveWallpaper else { return nil }
        let safeW = max(64, ceil(size.width))
        let safeH = max(64, ceil(size.height))
        let key = CacheKey(
            selectedId: selectedId,
            isDark: isDark,
            blurEnabled: blurEnabled,
            blurRadius: blurEnabled ? blurRadius : 0,
            dimPercent: dimOpacityPercent,
            widthPx: Int(safeW * min(scale, 2.0)),
            heightPx: Int(safeH * min(scale, 2.0)),
            revision: cacheRevision
        )
        if isDark, let hit = cachedDark, hit.key == key { return hit.image }
        if !isDark, let hit = cachedLight, hit.key == key { return hit.image }

        let renderSize = CGSize(width: safeW, height: safeH)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = min(scale, 2.0)
        fmt.opaque = true

        var baseImage = UIGraphicsImageRenderer(size: renderSize, format: fmt).image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(origin: .zero, size: renderSize)

            if let preset = activePreset {
                Self.drawPresetMeshAndPattern(preset: preset, in: rect, isDark: isDark, cg: cg)
            } else if isCustomActive, let photo = customImage {
                let imgSize = photo.size
                let aspect = max(rect.width / max(imgSize.width, 1), rect.height / max(imgSize.height, 1))
                let drawW = imgSize.width * aspect
                let drawH = imgSize.height * aspect
                let drawRect = CGRect(
                    x: (rect.width - drawW) * 0.5,
                    y: (rect.height - drawH) * 0.5,
                    width: drawW,
                    height: drawH
                )
                photo.draw(in: drawRect)
            }

            if dimOpacityPercent > 0 {
                let dimColor = (isDark ? UIColor.black : UIColor.white)
                    .withAlphaComponent(CGFloat(dimOpacityPercent) / 100.0)
                cg.setFillColor(dimColor.cgColor)
                cg.fill(rect)
            }
        }

        if blurEnabled, let ciInput = CIImage(image: baseImage) {
            let clamped = ciInput.clampedToExtent()
            if let filter = CIFilter(name: "CIGaussianBlur") {
                filter.setValue(clamped, forKey: kCIInputImageKey)
                filter.setValue(Double(blurRadius) as NSNumber, forKey: kCIInputRadiusKey)
                if let out = filter.outputImage?.cropped(to: ciInput.extent),
                   let cgOut = Self.ciContext.createCGImage(out, from: ciInput.extent) {
                    baseImage = UIImage(cgImage: cgOut, scale: baseImage.scale, orientation: .up)
                }
            }
        }

        if isDark {
            cachedDark = (key, baseImage)
        } else {
            cachedLight = (key, baseImage)
        }
        return baseImage
    }

    nonisolated static func drawPresetMeshAndPattern(
        preset: TelegramWallpaperPreset,
        in rect: CGRect,
        isDark: Bool,
        cg: CGContext,
        patternAlphaMultiplier: CGFloat = 1.0
    ) {
        let hexes = isDark ? preset.darkColors : preset.lightColors
        let c = hexes.map { v -> UIColor in
            UIColor(
                red: CGFloat((v >> 16) & 0xFF) / 255.0,
                green: CGFloat((v >> 8) & 0xFF) / 255.0,
                blue: CGFloat(v & 0xFF) / 255.0,
                alpha: 1.0
            )
        }
        guard c.count >= 4 else { return }
        let cs = CGColorSpaceCreateDeviceRGB()

        if let baseGrad = CGGradient(
            colorsSpace: cs,
            colors: [c[0].cgColor, c[3].cgColor] as CFArray,
            locations: [0.0, 1.0]
        ) {
            cg.drawLinearGradient(
                baseGrad,
                start: CGPoint(x: rect.minX, y: rect.minY),
                end: CGPoint(x: rect.maxX, y: rect.maxY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        let maxDim = max(rect.width, rect.height) * 0.88
        let blobs: [(UIColor, CGFloat, CGPoint, CGFloat)] = [
            (c[1], 0.90, CGPoint(x: rect.width * 0.84, y: rect.height * 0.15), maxDim),
            (c[2], 0.86, CGPoint(x: rect.width * 0.16, y: rect.height * 0.84), maxDim),
            (c[0], 0.62, CGPoint(x: rect.width * 0.78, y: rect.height * 0.76), maxDim * 0.78)
        ]
        for (color, peakAlpha, center, radius) in blobs {
            let colors = [color.withAlphaComponent(peakAlpha).cgColor, color.withAlphaComponent(0.0).cgColor] as CFArray
            if let rad = CGGradient(colorsSpace: cs, colors: colors, locations: [0.0, 1.0]) {
                cg.drawRadialGradient(rad, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
            }
        }

        if let rawPattern = UIImage(named: preset.patternAsset)?.withRenderingMode(.alwaysTemplate) {
            let pSize = rawPattern.size
            let aspect = max(rect.width / max(pSize.width, 1), rect.height / max(pSize.height, 1))
            let drawW = pSize.width * aspect
            let drawH = pSize.height * aspect
            let drawRect = CGRect(
                x: rect.minX + (rect.width - drawW) * 0.5,
                y: rect.minY + (rect.height - drawH) * 0.5,
                width: drawW,
                height: drawH
            )
            let tint = isDark
                ? UIColor(white: 1.0, alpha: 0.13 * patternAlphaMultiplier)
                : UIColor(white: 0.0, alpha: 0.11 * patternAlphaMultiplier)
            UIGraphicsPushContext(cg)
            tint.set()
            rawPattern.draw(in: drawRect, blendMode: isDark ? .plusLighter : .multiply, alpha: 1.0)
            UIGraphicsPopContext()
        }
    }
}

/// Wallpaper-aware color helpers for inner composer and inline voice controls.
/// Falls back pixel-identically to `ChatColors` when no wallpaper is active.
@MainActor
enum ChatWallpaperControlColors {
    static func iconBg(isDark: Bool) -> Color {
        if let c = ChatWallpaperStore.shared.harmonizedControlSurfaceColor(isDark: isDark) {
            return Color(c)
        }
        return ChatColors.inputIconBg
    }

    static func iconBorder(isDark: Bool) -> Color {
        if let c = ChatWallpaperStore.shared.harmonizedControlBorderColor(isDark: isDark) {
            return Color(c)
        }
        return ChatColors.inputIconBorder
    }

    static func micFocalFill(isDark: Bool) -> Color {
        if let c = ChatWallpaperStore.shared.harmonizedMicFocalColor(isDark: isDark) {
            return Color(c)
        }
        return .white
    }

    static func sendDisabled(isDark: Bool) -> Color {
        if let c = ChatWallpaperStore.shared.harmonizedSendDisabledColor(isDark: isDark) {
            return Color(c)
        }
        return ChatColors.sendButtonDisabled
    }
}

/// Pure UIKit full-bleed wallpaper view aligned to window coordinates.
final class NagramWallpaperHostUIView: UIView {
    @MainActor
    private static let liveHosts = NSHashTable<NagramWallpaperHostUIView>.weakObjects()

    private let imageView = UIImageView()
    private nonisolated(unsafe) var observer: NSObjectProtocol?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        imageView.contentMode = .scaleAspectFill
        imageView.isUserInteractionEnabled = false
        addSubview(imageView)
        Self.liveHosts.add(self)

        observer = NotificationCenter.default.addObserver(
            forName: ChatWallpaperStore.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshWallpaper()
            }
        }
    }

    @MainActor
    static func isVisibleWallpaperActive(in window: UIWindow) -> Bool {
        guard ChatWallpaperStore.shared.hasActiveWallpaper else { return false }
        if window.rootViewController?.presentedViewController != nil {
            return false
        }
        let winBounds = window.bounds
        guard winBounds.width > 1, winBounds.height > 1 else { return false }
        for host in liveHosts.allObjects {
            guard host.window === window,
                  !host.isHidden,
                  host.alpha > 0.05,
                  !host.imageView.isHidden,
                  host.imageView.image != nil else {
                continue
            }
            let frameInWindow = host.convert(host.bounds, to: window)
            let intersection = frameInWindow.intersection(winBounds)
            if intersection.width >= winBounds.width * 0.45 && intersection.height >= winBounds.height * 0.45 {
                return true
            }
        }
        return false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refreshWallpaper()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Keep the wallpaper anchored to this page's own horizontal origin (`x = 0`)
        // instead of converting `window.bounds`. During UINavigationController push/pop
        // parallax (`fromView.frame.origin.x = -0.3 * width`), `convert(window.bounds, from: window)`
        // reads the model-layer offset and pushes `imageView` right, exposing a blank white
        // strip along the leading edge of the home/chat screen mid-transition.
        let targetHeight = max(bounds.height, window?.bounds.height ?? bounds.height)
        imageView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: targetHeight)
        if imageView.image == nil && ChatWallpaperStore.shared.hasActiveWallpaper {
            refreshWallpaper()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            refreshWallpaper()
        }
    }

    @MainActor
    func refreshWallpaper() {
        let store = ChatWallpaperStore.shared
        let refSize = window?.bounds.size ?? (bounds.size.width > 1 ? bounds.size : UIScreen.main.bounds.size)
        let isDark = traitCollection.userInterfaceStyle == .dark
        if let rendered = store.renderedWallpaperImage(size: refSize, isDark: isDark) {
            imageView.image = rendered
            imageView.isHidden = false
            backgroundColor = .clear
        } else {
            imageView.image = nil
            imageView.isHidden = true
            backgroundColor = ChatColors.backgroundUIColor
        }
        setNeedsLayout()
    }
}

struct ChatWallpaperBackdropView: UIViewRepresentable {
    @ObservedObject private var store = ChatWallpaperStore.shared
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> NagramWallpaperHostUIView {
        let v = NagramWallpaperHostUIView()
        v.refreshWallpaper()
        return v
    }

    func updateUIView(_ uiView: NagramWallpaperHostUIView, context: Context) {
        _ = store.selectedId
        _ = store.blurEnabled
        _ = store.blurRadius
        _ = store.dimOpacityPercent
        _ = store.cacheRevision
        _ = colorScheme
        uiView.refreshWallpaper()
    }
}

/// Compact tile preview for Appearance Settings wallpaper picker.
/// Uses a thread-safe `NSCache` + off-main async rendering (plus background
/// prewarm when Settings opens) so pushing Appearance Settings never decodes
/// `TGPattern*` PNG textures or draws radial gradients on the main thread.
struct TelegramWallpaperPreviewTile: View {
    let preset: TelegramWallpaperPreset
    @Environment(\.colorScheme) private var colorScheme
    @State private var renderedImage: UIImage?

    /// Process-wide cache keyed by preset + color scheme + pixel size.
    /// `NSCache` is thread-safe in Foundation so background prewarm tasks can
    /// populate it without touching the main thread.
    private nonisolated(unsafe) static let tileCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 48
        return cache
    }()

    private nonisolated static func cacheKey(
        presetId: String,
        size: CGSize,
        isDark: Bool
    ) -> NSString {
        let w = Int(size.width.rounded())
        let h = Int(size.height.rounded())
        return "\(presetId)|\(isDark ? 1 : 0)|\(w)x\(h)" as NSString
    }

    private nonisolated static func cachedTile(
        preset: TelegramWallpaperPreset,
        size: CGSize,
        isDark: Bool
    ) -> UIImage? {
        tileCache.object(forKey: cacheKey(presetId: preset.id, size: size, isDark: isDark))
    }

    private nonisolated static func renderAndCacheTile(
        preset: TelegramWallpaperPreset,
        size: CGSize,
        isDark: Bool
    ) -> UIImage {
        let key = cacheKey(presetId: preset.id, size: size, isDark: isDark)
        if let hit = tileCache.object(forKey: key) {
            return hit
        }
        let img = UIGraphicsImageRenderer(size: size).image { ctx in
            ChatWallpaperStore.drawPresetMeshAndPattern(
                preset: preset,
                in: CGRect(origin: .zero, size: size),
                isDark: isDark,
                cg: ctx.cgContext,
                patternAlphaMultiplier: 1.5
            )
        }
        tileCache.setObject(img, forKey: key)
        return img
    }

    /// Prewarms the visible wallpaper picker thumbnails off the main thread
    /// when Settings opens so pushing Appearance hits the cache at 0ms.
    static func prewarmVisiblePresets(
        isDark: Bool,
        size: CGSize = CGSize(width: 60, height: 82)
    ) {
        let targets = Array(TelegramWallpaperPreset.presets.prefix(6))
        Task.detached(priority: .utility) {
            for preset in targets {
                _ = renderAndCacheTile(preset: preset, size: size, isDark: isDark)
            }
        }
    }

    private var placeholderGradient: LinearGradient {
        let hexes = colorScheme == .dark ? preset.darkColors : preset.lightColors
        let c0 = hexes.first ?? 0x808080
        let c1 = hexes.last ?? c0
        func makeColor(_ v: UInt32) -> Color {
            Color(
                red: Double((v >> 16) & 0xFF) / 255.0,
                green: Double((v >> 8) & 0xFF) / 255.0,
                blue: Double(v & 0xFF) / 255.0
            )
        }
        return LinearGradient(
            colors: [makeColor(c0), makeColor(c1)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        let isDark = (colorScheme == .dark)
        GeometryReader { geo in
            let size = CGSize(width: max(40, geo.size.width), height: max(40, geo.size.height))
            let cached = Self.cachedTile(preset: preset, size: size, isDark: isDark)
            Group {
                if let img = cached ?? renderedImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    placeholderGradient
                }
            }
            .task(id: "\(preset.id)-\(isDark ? 1 : 0)-\(Int(size.width.rounded()))x\(Int(size.height.rounded()))") {
                if let hit = Self.cachedTile(preset: preset, size: size, isDark: isDark) {
                    if renderedImage !== hit { renderedImage = hit }
                    return
                }
                let presetCopy = preset
                let img = await Task.detached(priority: .userInitiated) {
                    Self.renderAndCacheTile(preset: presetCopy, size: size, isDark: isDark)
                }.value
                renderedImage = img
            }
        }
    }
}

// MARK: - Bridge Installation & Chat Edge Effect Wrapper

enum NagramOpticsBridgeInstaller {
    private nonisolated(unsafe) static var didInstall = false
    private nonisolated(unsafe) static var themeObserver: NSObjectProtocol?
    private nonisolated(unsafe) static var wallpaperObserver: NSObjectProtocol?

    @MainActor
    static func installIfNeeded() {
        guard !didInstall else { return }
        didInstall = true
        ChatColors.wallpaperRepresentativeColor = { isDark in
            MainActor.assumeIsolated { ChatWallpaperStore.shared.representativeColor(isDark: isDark) }
        }
        ChatColors.wallpaperColorRevision = {
            MainActor.assumeIsolated { ChatWallpaperStore.shared.wallpaperColorRevision }
        }
        NagramOpticsThemeBridge.isCustomThemeActive = {
            ChatColors.isCustomThemeActive
        }
        NagramOpticsThemeBridge.themeRevision = {
            let base = ChatColors.themeRevision
            let wp = ChatColors.wallpaperColorRevision()
            return wp.isEmpty ? base : "\(base)|wp:\(wp)"
        }
        NagramOpticsThemeBridge.customThemeSurfaceColor = { isDark in
            guard let theme = ChatThemeStore.current else { return nil }
            return isDark ? theme.inputBg.dark : theme.inputBg.light
        }
        NagramOpticsThemeBridge.customThemeInputBorderColor = { isDark in
            guard let theme = ChatThemeStore.current else { return nil }
            return isDark ? theme.inputBorder.dark : theme.inputBorder.light
        }
        NagramOpticsThemeBridge.customThemeBubbleSurfaceColor = { isDark in
            guard let theme = ChatThemeStore.current else { return nil }
            return isDark ? theme.userBubble.dark : theme.userBubble.light
        }
        NagramOpticsThemeBridge.fallbackInputBackground = {
            ChatThemeStore.current?.inputBg.uiColor ?? .secondarySystemBackground
        }
        NagramOpticsThemeBridge.fallbackPageBackground = {
            ChatColors.backgroundUIColor
        }
        NagramOpticsThemeBridge.groupedPageBackground = {
            ChatColors.groupedPageBgUIColor
        }
        NagramOpticsThemeBridge.groupedCardBackground = {
            ChatColors.groupedCardBgUIColor
        }
        NagramOpticsThemeBridge.sidebarCardBackground = {
            ChatColors.secondaryBgUIColor
        }
        NagramOpticsThemeBridge.sidebarCardEdgeColor = {
            guard let theme = ChatThemeStore.current else {
                return UIColor { traits in
                    traits.userInterfaceStyle == .dark
                        ? UIColor(white: 1, alpha: 0.30)
                        : UIColor(white: 0, alpha: 0.08)
                }
            }
            return SidebarFolderPalette.outerEdge(theme.toolBorder.uiColor,
                                                  card: theme.secondaryBg.uiColor,
                                                  page: theme.background.uiColor)
        }
        NagramOpticsThemeBridge.primaryTextColor = {
            ChatColors.primaryTextUIColor
        }
        NagramOpticsThemeBridge.secondaryTextColor = {
            ChatColors.secondaryTextUIColor
        }
        NagramOpticsThemeBridge.tertiaryTextColor = {
            ChatColors.tertiaryTextUIColor
        }
        NagramOpticsThemeBridge.onAccentTextColor = {
            ChatColors.onTintUIColor
        }
        NagramOpticsThemeBridge.dangerColor = {
            ChatColors.uiDanger()
        }
        NagramOpticsThemeBridge.tintColor = {
            ChatColors.tintUIColor
        }
        NagramOpticsThemeBridge.controlTintColor = {
            ChatColors.controlTintUIColor
        }
        NagramOpticsThemeBridge.borderColor = {
            ChatColors.dividerUIColor
        }
        NagramOpticsThemeBridge.hasActiveWallpaper = {
            MainActor.assumeIsolated { ChatWallpaperStore.shared.hasActiveWallpaper }
        }
        NagramOpticsThemeBridge.hasActiveHomeWallpaper = {
            MainActor.assumeIsolated { ChatWallpaperStore.shared.hasActiveHomeWallpaper }
        }
        NagramOpticsThemeBridge.isCustomImageWallpaper = {
            MainActor.assumeIsolated { ChatWallpaperStore.shared.isCustomActive }
        }
        NagramOpticsThemeBridge.activeWallpaperImage = { size, isDark in
            MainActor.assumeIsolated { ChatWallpaperStore.shared.renderedWallpaperImage(size: size, isDark: isDark) }
        }
        NagramOpticsThemeBridge.activeWallpaperTintColor = { isDark in
            MainActor.assumeIsolated { ChatWallpaperStore.shared.harmonizedChromeSurfaceColor(isDark: isDark) }
        }
        NagramOpticsThemeBridge.activeWallpaperCardColor = { isDark in
            MainActor.assumeIsolated { ChatWallpaperStore.shared.harmonizedCardSurfaceColor(isDark: isDark) }
        }
        NagramOpticsThemeBridge.activeWallpaperBubbleColor = { isDark in
            MainActor.assumeIsolated { ChatWallpaperStore.shared.harmonizedBubbleColor(isDark: isDark) }
        }
        NagramOpticsThemeBridge.isChatWallpaperVisibleInWindow = { window in
            MainActor.assumeIsolated { NagramWallpaperHostUIView.isVisibleWallpaperActive(in: window) }
        }

        syncAppThemeStore()
        themeObserver = NotificationCenter.default.addObserver(
            forName: .chatThemeChanged,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                syncAppThemeStore()
            }
        }
        wallpaperObserver = NotificationCenter.default.addObserver(
            forName: ChatWallpaperStore.didChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                syncThemeRevisionBridge()
            }
        }
    }

    @MainActor
    private static func syncThemeRevisionBridge() {
        NagramOpticsThemeBridge.themeRevision = {
            let base = ChatColors.themeRevision
            let wp = ChatColors.wallpaperColorRevision()
            return wp.isEmpty ? base : "\(base)|wp:\(wp)"
        }
    }

    @MainActor
    static func syncAppThemeStore() {
        guard let theme = ChatThemeStore.current else {
            syncThemeRevisionBridge()
            AppThemeStore.shared.apply(.systemDefault)
            return
        }
        let snapshot = AppTheme(
            revision: theme.id,
            isDefault: false,
            pageBg: theme.background.uiColor,
            secondaryBg: theme.secondaryBg.uiColor,
            groupedPageBg: theme.groupedPageBg.uiColor,
            groupedCardBg: theme.groupedCardBg.uiColor,
            elevatedBg: theme.inputBg.uiColor,
            textPrimary: theme.primaryText.uiColor,
            textSecondary: theme.secondaryText.uiColor,
            textTertiary: theme.tertiaryText.uiColor,
            textOnAccent: theme.onTint.uiColor,
            controlFill: theme.fieldBg.uiColor,
            separator: theme.toolBorder.uiColor,
            cardEdge: theme.toolBorder.uiColor,
            accent: theme.tint.uiColor,
            controlTint: theme.controlTint.uiColor,
            link: theme.link.uiColor,
            success: theme.success.uiColor,
            warning: theme.warning.uiColor,
            danger: theme.danger.uiColor,
            caution: theme.caution.uiColor
        )
        syncThemeRevisionBridge()
        AppThemeStore.shared.apply(snapshot)
    }
}

struct NagramChatEdgeEffect: UIViewRepresentable {
    let edge: NagramEdgeEffectUIView.Edge
    let featherHeight: CGFloat
    let blur: Bool
    var usesChatWallpaper: Bool = true
    var trimsBlurFeather: Bool = false
    @ObservedObject private var wallpaperStore = ChatWallpaperStore.shared
    @AppStorage(ChatThemeStore.key) private var chatThemeId: String = ""
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func makeUIView(context: Context) -> NagramEdgeEffectUIView {
        NagramOpticsBridgeInstaller.installIfNeeded()
        let v = NagramEdgeEffectUIView()
        v.edge = edge
        v.featherHeight = featherHeight
        v.blurEnabled = blur
        v.usesChatWallpaper = usesChatWallpaper
        v.trimsBlurFeather = trimsBlurFeather
        v.solidColorProvider = { ChatColors.backgroundUIColor }
        v.refresh()
        return v
    }

    func updateUIView(_ uiView: NagramEdgeEffectUIView, context: Context) {
        NagramOpticsBridgeInstaller.installIfNeeded()
        _ = wallpaperStore.selectedId
        _ = wallpaperStore.blurEnabled
        _ = wallpaperStore.blurRadius
        _ = wallpaperStore.dimOpacityPercent
        _ = wallpaperStore.cacheRevision
        _ = chatThemeId
        _ = colorScheme
        _ = reduceTransparency
        uiView.edge = edge
        uiView.featherHeight = featherHeight
        uiView.blurEnabled = blur
        uiView.usesChatWallpaper = usesChatWallpaper
        uiView.trimsBlurFeather = trimsBlurFeather
        uiView.solidColorProvider = { ChatColors.backgroundUIColor }
        uiView.refresh()
    }
}
