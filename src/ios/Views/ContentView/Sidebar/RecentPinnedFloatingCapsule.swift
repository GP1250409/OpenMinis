//
//  RecentPinnedFloatingCapsule.swift
//  Minis - home screen (Nagram-style floating glass capsule for Recent & Pinned)
//
//  Ported from NextAlone/Nagram-iOS:
//  - HeaderPanelContainerComponent.swift (sideInset 16pt, single-panel full
//    capsule radius = height * 0.5, scale 0.001 <-> 1.0 + alpha appearance)
//  - ChatPinnedMessageTitlePanelNode.swift (0.2s +/-10pt vertical slide,
//    0.4 press-highlight dimming, right PinnedList push button)
//  - AnimatedNavigationStripeNode.swift (2pt multi-segment vertical indicator
//    with 7pt edge fade mask, minSegmentHeight 8pt, 2pt spacing, cycleShake)
//

import SwiftUI
import UIKit

// MARK: - Settings & Metrics

enum RecentPinnedCapsuleSettings {
    /// Opt-in floating capsule display for Home Recent & Pinned sections.
    /// Defaults to `false` (traditional MinisMod list sections).
    nonisolated static let defaultsKey = "nagramRecentPinnedCapsuleEnabled"

    nonisolated static var isEnabledNow: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }
}

enum RecentPinnedCapsuleMetrics {
    static var isCompact: Bool { LiquidGlassChromeSizeSettings.isCompact40ptNow }
    /// Exact match to leading/trailing Home navigation bar circular capsules
    /// (`44pt` standard default, `40pt` when compact 40pt chrome is enabled).
    static var barHeight: CGFloat { LiquidGlassNavBarMetrics.toolbarCapsuleDiameter }
    /// Exact Nagram `HeaderPanelContainerComponent` single-panel full capsule rule.
    static var cornerRadius: CGFloat { barHeight * 0.5 }
    /// Fixed horizontal width inside the Home navigation bar `.principal` slot,
    /// synchronized with the 44pt / 40pt chrome size setting.
    static var fixedWidth: CGFloat { isCompact ? 216.0 : 228.0 }
    static var avatarSize: CGFloat { isCompact ? 24.0 : 28.0 }
    static var avatarCornerRadius: CGFloat { avatarSize * 0.5 }
    static var avatarIconFontSize: CGFloat { isCompact ? 11.5 : 13.0 }
    static var leadingInset: CGFloat { isCompact ? 11.0 : 12.0 }
    /// In glass / capsule-shell mode, place the left vertical stripe outside
    /// the capsule's semicircular arc (`x >= barHeight * 0.5`) so the straight
    /// top/bottom inner edges sit cleanly above and below it with breathing room.
    static func leadingInset(showsCapsuleShell: Bool) -> CGFloat {
        showsCapsuleShell ? (barHeight * 0.5) : leadingInset
    }
    /// Non-glass: strictly match the circular avatar height (`28pt`/`24pt`) so
    /// the stripe never rises above or below the icon.
    /// Glass: inset `7pt` from both top and bottom capsule borders (`30pt`/`26pt`)
    /// so the stripe never touches or exceeds the capsule's inner border.
    static func stripeHeight(showsCapsuleShell: Bool) -> CGFloat {
        showsCapsuleShell ? (barHeight - 14.0) : avatarSize
    }
    static var trailingInset: CGFloat { isCompact ? 5.0 : 6.0 }
    static var stripeToAvatarGap: CGFloat { isCompact ? 5.5 : 6.0 }
    static var avatarToTextGap: CGFloat { isCompact ? 5.5 : 6.0 }
    static var trailingButtonWidth: CGFloat { isCompact ? 32.0 : 34.0 }
    static var trailingIconSize: CGFloat { isCompact ? 21.5 : 24.0 }
    static var headerFontSize: CGFloat { isCompact ? 11.5 : 12.5 }
    static var previewFontSize: CGFloat { isCompact ? 10.5 : 11.5 }
    static var headerLineHeight: CGFloat { isCompact ? 13.5 : 15.0 }
    static var previewLineHeight: CGFloat { isCompact ? 13.0 : 14.0 }
    /// Retained as `0` because the capsule now lives inside the top navigation
    /// bar `.principal` slot and occupies zero height below the bar.
    static var slotHeight: CGFloat { 0.0 }
}

// MARK: - Tab, Route & Item Models

enum RecentPinnedCapsuleTab: String, Hashable, Codable, CaseIterable {
    case recent
    case pinned
}

struct RecentPinnedListRoute: Hashable, Codable, Identifiable {
    let id: UUID
    let initialTab: RecentPinnedCapsuleTab

    init(initialTab: RecentPinnedCapsuleTab) {
        self.id = UUID()
        self.initialTab = initialTab
    }
}

struct RecentPinnedCapsuleItem: Equatable, Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let category: String?
    let isUnread: Bool
    let isRunning: Bool
    let isDimmed: Bool
    let source: UnreadPartition.Source
    let updatedAt: Date

    var previewLine: String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSub = (subtitle ?? "")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty {
            return trimmedTitle
        }
        if !trimmedSub.isEmpty {
            return trimmedSub
        }
        return AppLocalized("New Chat")
    }
}

struct RecentPinnedCapsuleData: Equatable {
    var recentItems: [RecentPinnedCapsuleItem] = []
    var pinnedItems: [RecentPinnedCapsuleItem] = []
    var recentUnreadCount: Int = 0

    var isEmpty: Bool { recentItems.isEmpty && pinnedItems.isEmpty }
    var hasBothTabs: Bool { !recentItems.isEmpty && !pinnedItems.isEmpty }
}

// MARK: - Nagram Left Segmented Vertical Indicator (AnimatedNavigationStripeNode port)

/// Pure UIKit / CALayer port of Nagram-iOS `AnimatedNavigationStripeNode.swift`:
/// - `2pt` wide rounded segments (`segmentSpacing = 2.0`, `minSegmentHeight = 8.0`,
///   `defaultVerticalInset = 7.0`)
/// - `7pt` top/bottom alpha fade mask (`CAGradientLayer`) so >4 segments scroll
///   cleanly into the edges
/// - `0.2s easeInOut` segment transitions + `0.18s / -8pt` `cycleShake` bounce on wrap-around
final class NagramNavigationStripeUIView: UIView {
    private let stripeContainer = CALayer()
    private let maskGradient = CAGradientLayer()
    private let foregroundLayer = CALayer()
    private var backgroundLayers: [Int: CALayer] = [:]

    private var currentCount: Int = 0
    private var currentIndex: Int = 0
    private var rawForegroundColor: UIColor = .label
    private var currentIsDark: Bool = false
    private var currentForegroundColor: UIColor = .label
    private var currentBackgroundColor: UIColor = UIColor.label.withAlphaComponent(0.38)
    private var lastLayoutHeight: CGFloat = 0
    private var topOverflows: Bool = false
    private var bottomOverflows: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = true

        stripeContainer.delegate = NagramNullActionLayerDelegate.shared
        layer.addSublayer(stripeContainer)

        foregroundLayer.cornerRadius = 1.0
        foregroundLayer.delegate = NagramNullActionLayerDelegate.shared
        stripeContainer.addSublayer(foregroundLayer)

        maskGradient.colors = [
            UIColor.clear.cgColor,
            UIColor.white.cgColor,
            UIColor.white.cgColor,
            UIColor.clear.cgColor
        ]
        maskGradient.startPoint = CGPoint(x: 0.5, y: 0.0)
        maskGradient.endPoint = CGPoint(x: 0.5, y: 1.0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func updateOverflowMask(height h: CGFloat) {
        if !topOverflows && !bottomOverflows {
            layer.mask = nil
            return
        }
        let fadePx: CGFloat = h <= 32.0 ? 4.5 : 7.0
        let fadeFraction = min(h <= 32.0 ? 0.32 : 0.45, fadePx / max(1.0, h))
        maskGradient.frame = bounds
        maskGradient.colors = [
            (topOverflows ? UIColor.clear : UIColor.white).cgColor,
            UIColor.white.cgColor,
            UIColor.white.cgColor,
            (bottomOverflows ? UIColor.clear : UIColor.white).cgColor
        ]
        maskGradient.locations = [
            0.0 as NSNumber,
            fadeFraction as NSNumber,
            (1.0 - fadeFraction) as NSNumber,
            1.0 as NSNumber
        ]
        if layer.mask !== maskGradient {
            layer.mask = maskGradient
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        guard h > 1 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stripeContainer.frame = bounds
        updateOverflowMask(height: h)
        CATransaction.commit()
        if abs(h - lastLayoutHeight) > 0.25 {
            lastLayoutHeight = h
            applyConfiguration(count: currentCount, index: currentIndex, animated: false, wrapped: false)
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            applyResolvedColors(foreground: rawForegroundColor, isDark: currentIsDark)
        }
    }

    private func applyResolvedColors(foreground: UIColor, isDark: Bool) {
        let traits = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
        let resolvedFg = foreground.resolvedColor(with: traits)
        let resolvedBg = resolvedFg.withAlphaComponent(isDark ? 0.38 : 0.30)
        currentForegroundColor = resolvedFg
        currentBackgroundColor = resolvedBg
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        foregroundLayer.backgroundColor = resolvedFg.cgColor
        for (_, bgLayer) in backgroundLayers {
            bgLayer.backgroundColor = resolvedBg.cgColor
        }
        CATransaction.commit()
    }

    func update(count: Int, index: Int, foreground: UIColor, isDark: Bool, animated: Bool) {
        let clampedCount = max(1, count)
        let clampedIndex = max(0, min(clampedCount - 1, index))
        let targetStyle: UIUserInterfaceStyle = isDark ? .dark : .light
        if overrideUserInterfaceStyle != targetStyle {
            overrideUserInterfaceStyle = targetStyle
        }

        let styleChanged = (isDark != currentIsDark)
        let traits = UITraitCollection(userInterfaceStyle: targetStyle)
        let resolvedFg = foreground.resolvedColor(with: traits)
        let colorsChanged = styleChanged || !resolvedFg.isEqual(currentForegroundColor)
        rawForegroundColor = foreground
        currentIsDark = isDark
        if colorsChanged {
            applyResolvedColors(foreground: foreground, isDark: isDark)
        }

        let wrapped = animated
            && currentCount == clampedCount
            && clampedCount > 2
            && ((currentIndex == clampedCount - 1 && clampedIndex == 0)
                || (currentIndex == 0 && clampedIndex == clampedCount - 1))

        let configChanged = (currentCount != clampedCount) || (currentIndex != clampedIndex)
        currentCount = clampedCount
        currentIndex = clampedIndex

        if configChanged || lastLayoutHeight <= 0 {
            applyConfiguration(count: clampedCount, index: clampedIndex, animated: animated, wrapped: wrapped)
        }
    }

    private func applyConfiguration(count: Int, index: Int, animated: Bool, wrapped: Bool) {
        let height = bounds.height
        guard height > 1 else { return }
        lastLayoutHeight = height

        let segmentWidth: CGFloat = 2.0
        let segmentSpacing: CGFloat = 2.0
        let isCompactBounded = height <= 32.0
        let defaultVerticalInset: CGFloat = isCompactBounded ? 0.0 : (height <= 44.0 ? 8.5 : 7.0)
        let minSegmentHeight: CGFloat = isCompactBounded ? 4.5 : (height <= 44.0 ? 6.5 : 8.0)

        let availableHeight = max(minSegmentHeight, height - defaultVerticalInset * 2.0)
        let proposedHeight = (availableHeight - segmentSpacing * CGFloat(count - 1)) / CGFloat(count)
        let segmentHeight = max(proposedHeight, minSegmentHeight)

        let allItemsHeight = CGFloat(count) * segmentHeight + CGFloat(max(0, count - 1)) * segmentSpacing
        var verticalInset = defaultVerticalInset
        if !isCompactBounded && allItemsHeight > availableHeight && allItemsHeight - 2.0 <= availableHeight {
            verticalInset -= 2.0
        }

        let topItemsHeight = CGFloat(index) * (segmentHeight + segmentSpacing)
        let bottomItemsHeight = allItemsHeight - topItemsHeight - segmentHeight

        var itemScreenOffset = floor((height - segmentHeight) * 0.5)
        if itemScreenOffset - topItemsHeight > verticalInset {
            itemScreenOffset = topItemsHeight + verticalInset
        }
        if itemScreenOffset + segmentHeight + bottomItemsHeight < height - verticalInset {
            itemScreenOffset = height - verticalInset - (segmentHeight + bottomItemsHeight)
        }

        topOverflows = (itemScreenOffset - topItemsHeight) < -0.5
        bottomOverflows = (itemScreenOffset + segmentHeight + bottomItemsHeight) > (height + 0.5)

        let duration: CFTimeInterval = animated ? 0.26 : 0.0
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0))
        CATransaction.setDisableActions(!animated)
        updateOverflowMask(height: height)

        var validIndices = Set<Int>()
        for i in 0..<count {
            let offsetDistance = CGFloat(i - index) * (segmentHeight + segmentSpacing)
            let frame = CGRect(x: 0, y: itemScreenOffset + offsetDistance, width: segmentWidth, height: segmentHeight)
            if frame.maxY <= 0 || frame.minY >= height {
                continue
            }
            validIndices.insert(i)
            let bgLayer: CALayer
            if let existing = backgroundLayers[i] {
                bgLayer = existing
            } else {
                bgLayer = CALayer()
                bgLayer.cornerRadius = 1.0
                bgLayer.backgroundColor = currentBackgroundColor.cgColor
                bgLayer.delegate = NagramNullActionLayerDelegate.shared
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                bgLayer.frame = frame
                CATransaction.commit()
                stripeContainer.insertSublayer(bgLayer, below: foregroundLayer)
                backgroundLayers[i] = bgLayer
            }
            bgLayer.frame = frame
        }

        for (i, bgLayer) in backgroundLayers where !validIndices.contains(i) {
            bgLayer.removeFromSuperlayer()
            backgroundLayers.removeValue(forKey: i)
        }

        foregroundLayer.backgroundColor = currentForegroundColor.cgColor
        foregroundLayer.frame = CGRect(x: 0, y: itemScreenOffset, width: segmentWidth, height: segmentHeight)

        CATransaction.commit()

        // Exact Nagram AnimatedNavigationStripeNode `cycleShake` on wrap-around
        if animated && wrapped {
            stripeContainer.removeAnimation(forKey: "cycleShake")
            let shake = CAKeyframeAnimation(keyPath: "bounds.origin.y")
            let baseY = stripeContainer.bounds.origin.y
            let bounce: CGFloat = isCompactBounded ? 5.0 : 8.0
            shake.values = [baseY, baseY - bounce, baseY]
            shake.keyTimes = [0.0, 0.5, 1.0]
            shake.duration = 0.22
            shake.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            stripeContainer.add(shake, forKey: "cycleShake")
        }
    }
}

private struct NagramNavigationStripeView: UIViewRepresentable {
    let count: Int
    let index: Int
    let foregroundColor: UIColor
    let isDark: Bool

    func makeUIView(context: Context) -> NagramNavigationStripeUIView {
        let view = NagramNavigationStripeUIView()
        view.update(count: count, index: index, foreground: foregroundColor, isDark: isDark, animated: false)
        return view
    }

    func updateUIView(_ uiView: NagramNavigationStripeUIView, context: Context) {
        uiView.update(count: count, index: index, foreground: foregroundColor, isDark: isDark, animated: true)
    }
}

// MARK: - Nagram PinnedList & Matched RecentList Vector Icons (24x24, 1.33pt stroke)

/// Exact vector port of NextAlone/Nagram-iOS `ic_menu_pinnedlist.pdf`
/// (`Chat/Input/Accessory Panels/PinnedList`, 24x24 viewBox, shifted +1pt
/// vertically to center optically in 0...24, rendered with even-odd fill).
private struct NagramPinnedListIconShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        let s = min(sx, sy)
        let ox = rect.minX + (rect.width - 24.0 * s) * 0.5
        let oy = rect.minY + (rect.height - 24.0 * s) * 0.5
        @inline(__always) func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: ox + x * s, y: oy + y * s)
        }
        var p = Path()
        p.move(to: pt(13.5000, 18.3350))
        p.addCurve(to: pt(14.1650, 19.0000), control1: pt(13.8673, 18.3350), control2: pt(14.1650, 18.6327))
        p.addCurve(to: pt(13.5983, 19.6578), control1: pt(14.1650, 19.3339), control2: pt(13.9189, 19.6103))
        p.addLine(to: pt(13.5000, 19.6650))
        p.addLine(to: pt(3.0000, 19.6650))
        p.addCurve(to: pt(2.3350, 19.0000), control1: pt(2.6327, 19.6650), control2: pt(2.3350, 19.3673))
        p.addCurve(to: pt(2.9017, 18.3422), control1: pt(2.3350, 18.6661), control2: pt(2.5811, 18.3897))
        p.addLine(to: pt(3.0000, 18.3350))
        p.addLine(to: pt(13.5000, 18.3350))
        p.closeSubpath()
        p.move(to: pt(19.8780, 4.3350))
        p.addCurve(to: pt(21.3727, 5.7398), control1: pt(20.7198, 4.3350), control2: pt(21.3727, 4.9222))
        p.addCurve(to: pt(20.9632, 6.8185), control1: pt(21.3727, 6.1089), control2: pt(21.2278, 6.4788))
        p.addCurve(to: pt(19.4924, 8.0338), control1: pt(20.6677, 7.1847), control2: pt(20.1416, 7.6165))
        p.addLine(to: pt(19.2433, 8.1895))
        p.addLine(to: pt(19.1420, 8.2490))
        p.addLine(to: pt(19.2880, 10.2700))
        p.addLine(to: pt(19.3261, 10.2861))
        p.addCurve(to: pt(22.1410, 13.6456), control1: pt(20.9028, 10.9969), control2: pt(21.9705, 12.2597))
        p.addLine(to: pt(22.1592, 13.8444))
        p.addLine(to: pt(22.1650, 14.0358))
        p.addCurve(to: pt(20.6286, 15.6594), control1: pt(22.1650, 14.9395), control2: pt(21.5247, 15.5931))
        p.addLine(to: pt(20.4769, 15.6650))
        p.addLine(to: pt(17.1640, 15.6650))
        p.addLine(to: pt(17.1650, 19.0000))
        p.addCurve(to: pt(16.5000, 19.6650), control1: pt(17.1650, 19.3673), control2: pt(16.8673, 19.6650))
        p.addCurve(to: pt(15.8422, 19.0983), control1: pt(16.1661, 19.6650), control2: pt(15.8897, 19.4189))
        p.addLine(to: pt(15.8350, 19.0000))
        p.addLine(to: pt(15.8340, 15.6650))
        p.addLine(to: pt(12.5231, 15.6650))
        p.addCurve(to: pt(10.8409, 14.1840), control1: pt(11.5997, 15.6650), control2: pt(10.9108, 15.0589))
        p.addLine(to: pt(10.8350, 14.0358))
        p.addCurve(to: pt(13.4669, 10.3861), control1: pt(10.8350, 12.5626), control2: pt(11.8606, 11.1821))
        p.addLine(to: pt(13.7160, 10.2690))
        p.addLine(to: pt(13.8580, 8.2490))
        p.addLine(to: pt(13.7589, 8.1905))
        p.addCurve(to: pt(12.2935, 7.0922), control1: pt(13.1606, 7.8262), control2: pt(12.6477, 7.4415))
        p.addLine(to: pt(12.1516, 6.9448))
        p.addLine(to: pt(12.0428, 6.8182))
        p.addCurve(to: pt(11.6273, 5.7398), control1: pt(11.7763, 6.4877), control2: pt(11.6273, 6.1141))
        p.addCurve(to: pt(12.9817, 4.3410), control1: pt(11.6273, 4.9697), control2: pt(12.2112, 4.4048))
        p.addLine(to: pt(13.1282, 4.3350))
        p.addLine(to: pt(19.8780, 4.3350))
        p.closeSubpath()
        p.move(to: pt(9.0000, 14.3350))
        p.addCurve(to: pt(9.6650, 15.0000), control1: pt(9.3673, 14.3350), control2: pt(9.6650, 14.6327))
        p.addCurve(to: pt(9.0983, 15.6578), control1: pt(9.6650, 15.3339), control2: pt(9.4189, 15.6103))
        p.addLine(to: pt(9.0000, 15.6650))
        p.addLine(to: pt(3.0000, 15.6650))
        p.addCurve(to: pt(2.3350, 15.0000), control1: pt(2.6327, 15.6650), control2: pt(2.3350, 15.3673))
        p.addCurve(to: pt(2.9017, 14.3422), control1: pt(2.3350, 14.6661), control2: pt(2.5811, 14.3897))
        p.addLine(to: pt(3.0000, 14.3350))
        p.addLine(to: pt(9.0000, 14.3350))
        p.closeSubpath()
        p.move(to: pt(19.8780, 5.6650))
        p.addLine(to: pt(13.1282, 5.6650))
        p.addCurve(to: pt(12.9573, 5.7398), control1: pt(12.9887, 5.6650), control2: pt(12.9573, 5.6930))
        p.addCurve(to: pt(13.0780, 5.9832), control1: pt(12.9573, 5.7895), control2: pt(12.9920, 5.8765))
        p.addCurve(to: pt(14.8710, 7.2979), control1: pt(13.3525, 6.3233), control2: pt(14.0387, 6.8401))
        p.addCurve(to: pt(15.2137, 7.8308), control1: pt(15.0698, 7.4072), control2: pt(15.1971, 7.6089))
        p.addLine(to: pt(15.2139, 7.9270))
        p.addLine(to: pt(15.0143, 10.7772))
        p.addCurve(to: pt(14.5777, 11.3559), control1: pt(14.9959, 11.0394), control2: pt(14.8248, 11.2662))
        p.addCurve(to: pt(12.1650, 14.0358), control1: pt(13.0865, 11.8969), control2: pt(12.1650, 12.9847))
        p.addCurve(to: pt(12.4342, 14.3305), control1: pt(12.1650, 14.2130), control2: pt(12.2432, 14.3092))
        p.addLine(to: pt(12.5231, 14.3350))
        p.addLine(to: pt(20.4769, 14.3350))
        p.addCurve(to: pt(20.8350, 14.0358), control1: pt(20.7329, 14.3350), control2: pt(20.8350, 14.2384))
        p.addCurve(to: pt(18.4278, 11.3556), control1: pt(20.8350, 12.9854), control2: pt(19.9143, 11.8969))
        p.addCurve(to: pt(18.0061, 10.8748), control1: pt(18.2124, 11.2772), control2: pt(18.0548, 11.0944))
        p.addLine(to: pt(17.9921, 10.7787))
        p.addLine(to: pt(17.7862, 7.9284))
        p.addCurve(to: pt(18.1290, 7.2979), control1: pt(17.7675, 7.6693), control2: pt(17.9014, 7.4230))
        p.addCurve(to: pt(19.9210, 5.9923), control1: pt(18.9660, 6.8375), control2: pt(19.6565, 6.3198))
        p.addCurve(to: pt(20.0427, 5.7398), control1: pt(20.0070, 5.8818), control2: pt(20.0427, 5.7907))
        p.addCurve(to: pt(19.9477, 5.6680), control1: pt(20.0427, 5.7000), control2: pt(20.0249, 5.6760))
        p.addLine(to: pt(19.8780, 5.6650))
        p.closeSubpath()
        p.move(to: pt(9.5000, 10.3350))
        p.addCurve(to: pt(10.1650, 11.0000), control1: pt(9.8673, 10.3350), control2: pt(10.1650, 10.6327))
        p.addCurve(to: pt(9.5983, 11.6578), control1: pt(10.1650, 11.3339), control2: pt(9.9189, 11.6103))
        p.addLine(to: pt(9.5000, 11.6650))
        p.addLine(to: pt(3.0000, 11.6650))
        p.addCurve(to: pt(2.3350, 11.0000), control1: pt(2.6327, 11.6650), control2: pt(2.3350, 11.3673))
        p.addCurve(to: pt(2.9017, 10.3422), control1: pt(2.3350, 10.6661), control2: pt(2.5811, 10.3897))
        p.addLine(to: pt(3.0000, 10.3350))
        p.addLine(to: pt(9.5000, 10.3350))
        p.closeSubpath()
        return p
    }
}

/// Matched line-art icon for the Recent category (Scheme A):
/// shares Nagram `PinnedList`'s 24x24 grid, 1.33pt rounded stroke weight,
/// and three staggered lower-left list lines paired with a counter-clockwise
/// history clock (9-o'clock arrowhead + 12:00 / 4:00 hands).
private struct NagramRecentListIconShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24.0
        let ox = rect.minX + (rect.width - 24.0 * s) * 0.5
        let oy = rect.minY + (rect.height - 24.0 * s) * 0.5
        @inline(__always) func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: ox + x * s, y: oy + y * s)
        }
        var p = Path()
        // Counter-clockwise 316-degree history clock arc (140 deg -> 184 deg).
        // In SwiftUI's flipped screen space, `clockwise: true` sweeps in
        // decreasing angle (visually counter-clockwise around bottom->right->top->left).
        p.addArc(
            center: pt(16.2, 10.6),
            radius: 5.25 * s,
            startAngle: .degrees(140),
            endAngle: .degrees(184),
            clockwise: true
        )
        // Arrowhead barbs at 184 deg pointing downward (96 deg).
        p.move(to: pt(9.7046, 8.3684))
        p.addLine(to: pt(10.9628, 10.2338))
        p.addLine(to: pt(12.5813, 8.6708))
        // Clock hands (12:00 vertical to center -> 4:00 diagonal).
        p.move(to: pt(16.2, 7.9))
        p.addLine(to: pt(16.2, 10.6))
        p.addLine(to: pt(18.3, 11.95))
        // Three staggered lower-left horizontal list lines matching PinnedList baseline.
        p.move(to: pt(3.0, 11.0))
        p.addLine(to: pt(7.5, 11.0))
        p.move(to: pt(3.0, 15.0))
        p.addLine(to: pt(9.6, 15.0))
        p.move(to: pt(3.0, 19.0))
        p.addLine(to: pt(15.0, 19.0))
        return p
    }
}

/// Borderless, backgroundless vector icon floating directly on the glass capsule.
private struct RecentPinnedCategoryGlyph: View {
    let tab: RecentPinnedCapsuleTab
    let size: CGFloat

    var body: some View {
        Group {
            if tab == .pinned {
                NagramPinnedListIconShape()
                    .fill(style: FillStyle(eoFill: true))
            } else {
                NagramRecentListIconShape()
                    .stroke(
                        style: StrokeStyle(
                            lineWidth: 1.33 * (size / 24.0),
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Capsule Gesture Bridge (Nagram ContextGesture Feel + Haptics + Instant Mid-Drag Flip)

/// Pure UIKit gesture overlay for `RecentPinnedFloatingCapsule`, ported from
/// `NextAlone/Nagram-iOS` (`ContextGesture.swift`, `ContextControllerSourceNode.swift`,
/// `ChatPinnedMessageTitlePanelNode.swift`, `HapticFeedback.swift`):
/// - Conforms to `ChatSwipeBackExcluded` so horizontal drags starting on the
///   capsule immediately veto Home <-> Settings `ChatSwipeBackPanRecognizer` on
///   `touchesBegan` before a single pixel moves.
/// - Horizontal swipe (either direction): circularly toggles Recent <-> Pinned
///   immediately mid-drag once threshold is crossed, without triggering Home <-> Settings.
/// - Vertical swipe: steps to the next (swipe up) / previous (swipe down) item
///   inside the current Recent/Pinned list immediately mid-drag, wrapping around.
/// - Quick tap: fires pre-warmed `UISelectionFeedbackGenerator.selectionChanged()`
///   and opens the currently displayed session. No long-press gesture.
/// - Body / trailing icon touch-down immediately dims to `0.4` alpha and fades
///   back over `0.24s` on release (`ChatPinnedMessageTitlePanelNode.swift`).
@MainActor
private final class RecentCapsuleGestureUIView: UIView, ChatSwipeBackExcluded {
    var trailingButtonWidth: CGFloat = 48
    var onTouchesBegan: ((UITouch) -> Void)?
    var onTouchesMoved: ((UITouch) -> Void)?
    var onTouchesEnded: ((UITouch?) -> Void)?
    var onTouchesCancelled: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isExclusiveTouch = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func chatSwipeBackExcluded(at point: CGPoint) -> Bool {
        true
    }

    func isTrailingZone(_ point: CGPoint) -> Bool {
        guard bounds.width > 0 else { return false }
        if effectiveUserInterfaceLayoutDirection == .rightToLeft {
            return point.x <= trailingButtonWidth
        }
        return point.x >= bounds.width - trailingButtonWidth
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        if let touch = touches.first {
            onTouchesBegan?(touch)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesMoved(touches, with: event)
        if let touch = touches.first {
            onTouchesMoved?(touch)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        onTouchesEnded?(touches.first)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        onTouchesCancelled?()
    }
}

private struct RecentCapsuleGestureOverlay: UIViewRepresentable {
    let hasBothTabs: Bool
    let trailingButtonWidth: CGFloat
    let onBodyTap: () -> Void
    let onTrailingTap: () -> Void
    let onBodyPressChanged: (Bool) -> Void
    let onTrailingPressChanged: (Bool) -> Void
    let onDragOffsetChanged: (CGPoint) -> Void
    let onSwipeSwitch: (Int) -> Void
    let onMessageStep: (Int) -> Void

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private enum DragAxis { case horizontal, vertical }
        private static let allowableMovement: CGFloat = 10.0

        var hasBothTabs: Bool = false
        var onBodyTap: (() -> Void)?
        var onTrailingTap: (() -> Void)?
        var onBodyPressChanged: ((Bool) -> Void)?
        var onTrailingPressChanged: ((Bool) -> Void)?
        var onDragOffsetChanged: ((CGPoint) -> Void)?
        var onSwipeSwitch: ((Int) -> Void)?
        var onMessageStep: ((Int) -> Void)?

        weak var hostView: RecentCapsuleGestureUIView?
        private weak var panRecognizer: UIPanGestureRecognizer?
        private weak var tapRecognizer: UITapGestureRecognizer?

        // Pre-warmed `UISelectionFeedbackGenerator` on tap
        // (mirrors Nagram HapticFeedback.tap()), plus a soft impact for the
        // horizontal/vertical swipe detents so each swipe step feels the same.
        private let selectionGenerator = UISelectionFeedbackGenerator()
        private let swipeGenerator = UIImpactFeedbackGenerator(style: .soft)

        private var hasSwitchedThisDrag: Bool = false
        private var activeAxis: DragAxis?
        private var touchDownWindowPoint: CGPoint?
        private var touchStartedInTrailing: Bool = false
        private var didExceedMovementSlop: Bool = false

        func attach(to view: RecentCapsuleGestureUIView) {
            hostView = view

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = true
            view.addGestureRecognizer(pan)
            panRecognizer = pan

            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            tap.delegate = self
            tap.require(toFail: pan)
            view.addGestureRecognizer(tap)
            tapRecognizer = tap
        }

        func handleTouchesBegan(_ touch: UITouch) {
            guard let hostView else { return }

            let localPoint = touch.location(in: hostView)
            touchDownWindowPoint = touch.location(in: nil)
            didExceedMovementSlop = false
            touchStartedInTrailing = hostView.isTrailingZone(localPoint)

            // Pre-warm Taptic Engine for zero-latency response.
            selectionGenerator.prepare()
            swipeGenerator.prepare()

            if touchStartedInTrailing {
                onTrailingPressChanged?(true)
                return
            }

            onBodyPressChanged?(true)
        }

        func handleTouchesMoved(_ touch: UITouch) {
            guard let start = touchDownWindowPoint else { return }
            // Measure in window space so the capsule's own drag offset never
            // triggers false movement cancellation.
            let current = touch.location(in: nil)
            let dist = hypot(current.x - start.x, current.y - start.y)
            if dist > Self.allowableMovement {
                didExceedMovementSlop = true
                onBodyPressChanged?(false)
                onTrailingPressChanged?(false)
            }
        }

        func handleTouchesEnded(_ touch: UITouch?) {
            onBodyPressChanged?(false)
            onTrailingPressChanged?(false)
            touchDownWindowPoint = nil
        }

        func handleTouchesCancelled() {
            onBodyPressChanged?(false)
            onTrailingPressChanged?(false)
            touchDownWindowPoint = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === panRecognizer,
                  let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let hostView else {
                return true
            }
            let coordView = hostView.superview ?? hostView
            let v = pan.velocity(in: coordView)
            let t = pan.translation(in: coordView)
            let dx = abs(v.x) + abs(v.y) > 1 ? abs(v.x) : abs(t.x)
            let dy = abs(v.x) + abs(v.y) > 1 ? abs(v.y) : abs(t.y)
            // Both axes are live: horizontal switches Recent/Pinned, vertical
            // steps through the current list. Ignore ambiguous diagonal drags.
            return dx > dy * 1.25 || dy > dx * 1.25
        }

        private func resolvedAxis(dx: CGFloat, dy: CGFloat, vx: CGFloat, vy: CGFloat) -> DragAxis {
            let ax = abs(vx) + abs(vy) > 1 ? abs(vx) : abs(dx)
            let ay = abs(vx) + abs(vy) > 1 ? abs(vy) : abs(dy)
            return ax >= ay ? .horizontal : .vertical
        }

        @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
            guard let hostView else { return }
            let coordView = hostView.superview ?? hostView
            let translation = pan.translation(in: coordView)
            let velocity = pan.velocity(in: coordView)

            switch pan.state {
            case .began:
                hasSwitchedThisDrag = false
                didExceedMovementSlop = true
                onBodyPressChanged?(false)
                onTrailingPressChanged?(false)
                selectionGenerator.prepare()
                swipeGenerator.prepare()
                activeAxis = resolvedAxis(dx: translation.x, dy: translation.y,
                                          vx: velocity.x, vy: velocity.y)
                evaluateMidDragSwitch(dx: translation.x, dy: translation.y,
                                      vx: velocity.x, vy: velocity.y)
            case .changed:
                if activeAxis == nil {
                    activeAxis = resolvedAxis(dx: translation.x, dy: translation.y,
                                              vx: velocity.x, vy: velocity.y)
                }
                evaluateMidDragSwitch(dx: translation.x, dy: translation.y,
                                      vx: velocity.x, vy: velocity.y)
            case .ended, .cancelled, .failed:
                hasSwitchedThisDrag = false
                activeAxis = nil
                onDragOffsetChanged?(.zero)
            default:
                break
            }
        }

        private func evaluateMidDragSwitch(dx: CGFloat, dy: CGFloat, vx: CGFloat, vy: CGFloat) {
            switch activeAxis ?? .horizontal {
            case .horizontal:
                guard hasBothTabs else {
                    onDragOffsetChanged?(CGPoint(x: max(-6, min(6, dx * 0.12)), y: 0))
                    return
                }
                if hasSwitchedThisDrag {
                    return
                }
                // Trigger immediately mid-drag once horizontal intent crosses threshold
                // (24pt travel or a crisp flick >= 340pt/s with >= 10pt travel).
                // Keep rubber-band travel subtle so the centered nav bar capsule stays
                // clear of leading/trailing circular nav buttons.
                if abs(dx) >= 24 || (abs(vx) >= 340 && abs(dx) >= 10) {
                    hasSwitchedThisDrag = true
                    swipeGenerator.impactOccurred()
                    onDragOffsetChanged?(.zero)
                    onSwipeSwitch?(dx < 0 ? 1 : -1)
                } else {
                    onDragOffsetChanged?(CGPoint(x: max(-10, min(10, dx * 0.35)), y: 0))
                }
            case .vertical:
                if hasSwitchedThisDrag {
                    return
                }
                // Swipe up (negative dy) steps forward to the next item; swipe
                // down (positive dy) steps back; both wrap inside the current list.
                // Same mid-drag threshold as the horizontal tab detent.
                if abs(dy) >= 24 || (abs(vy) >= 340 && abs(dy) >= 10) {
                    hasSwitchedThisDrag = true
                    swipeGenerator.impactOccurred()
                    onDragOffsetChanged?(.zero)
                    onMessageStep?(dy < 0 ? 1 : -1)
                } else {
                    onDragOffsetChanged?(CGPoint(x: 0, y: max(-10, min(10, dy * 0.35))))
                }
            }
        }

        @objc private func handleTap(_ tap: UITapGestureRecognizer) {
            guard let hostView, !didExceedMovementSlop else { return }
            let point = tap.location(in: hostView)
            onBodyPressChanged?(false)
            onTrailingPressChanged?(false)
            selectionGenerator.selectionChanged()
            if hostView.isTrailingZone(point) {
                onTrailingTap?()
            } else {
                onBodyTap?()
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> RecentCapsuleGestureUIView {
        let view = RecentCapsuleGestureUIView()
        context.coordinator.attach(to: view)
        sync(view: view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ uiView: RecentCapsuleGestureUIView, context: Context) {
        sync(view: uiView, coordinator: context.coordinator)
    }

    private func sync(view: RecentCapsuleGestureUIView, coordinator: Coordinator) {
        view.trailingButtonWidth = trailingButtonWidth
        view.onTouchesBegan = { [weak coordinator] touch in
            coordinator?.handleTouchesBegan(touch)
        }
        view.onTouchesMoved = { [weak coordinator] touch in
            coordinator?.handleTouchesMoved(touch)
        }
        view.onTouchesEnded = { [weak coordinator] touch in
            coordinator?.handleTouchesEnded(touch)
        }
        view.onTouchesCancelled = { [weak coordinator] in
            coordinator?.handleTouchesCancelled()
        }

        coordinator.hasBothTabs = hasBothTabs
        coordinator.onBodyTap = onBodyTap
        coordinator.onTrailingTap = onTrailingTap
        coordinator.onBodyPressChanged = onBodyPressChanged
        coordinator.onTrailingPressChanged = onTrailingPressChanged
        coordinator.onDragOffsetChanged = onDragOffsetChanged
        coordinator.onSwipeSwitch = onSwipeSwitch
        coordinator.onMessageStep = onMessageStep
    }
}

// MARK: - Nagram Floating Capsule View (Recent & Pinned)

/// Nagram-style Liquid Glass capsule for Home's Recent & Pinned sessions,
/// hosted directly in the Home navigation bar's centered `.principal` slot
/// (replacing `"Minis"` while active).
/// - Height matches the leading/trailing circular Home nav capsules
///   (`LiquidGlassNavBarMetrics.toolbarCapsuleDiameter`: `44pt` standard / `40pt` compact)
/// - Width uses a fixed size (`228pt` in 44pt mode / `216pt` in 40pt mode),
///   gracefully clamping if narrow (e.g. alarms button visible or narrow iPad sidebar)
/// - Left: 2pt multi-segment vertical indicator (`AnimatedNavigationStripeNode` port)
///   + rounded-square session category avatar (`28pt` / `24pt`)
/// - Middle: two-line content (Line 1 active tab title + `#N`, Line 2 `0.2s +/-10pt`
///   vertical sliding preview)
/// - Right: borderless Nagram-style line-art list icon (`PinnedList` / Scheme-A `RecentList`),
///   floating directly on the glass capsule and opening the full list sheet.
/// - Horizontal swipe (either direction): circularly toggles Recent <-> Pinned
///   immediately mid-drag once threshold is crossed, without triggering Home <-> Settings.
/// - Vertical swipe: steps to the next (swipe up) / previous (swipe down) item
///   inside the current list immediately mid-drag, wrapping around
///   (`0.2s +/-10pt` vertical slide + left stripe slide).
/// - Tap body: opens the currently displayed session directly. No long-press gesture.
struct RecentPinnedFloatingCapsule: View {
    let data: RecentPinnedCapsuleData
    let isVisible: Bool
    let onOpenSession: (String) -> Void
    let onOpenFullList: (RecentPinnedCapsuleTab) -> Void

    @ObservedObject private var lockStore = SessionLockStore.shared
    @State private var activeTab: RecentPinnedCapsuleTab = .recent
    @State private var recentIndex: Int = 0
    @State private var pinnedIndex: Int = 0
    @State private var slideDirection: Int = 1
    @State private var transitionRevision: Int = 0
    @State private var isBodyPressed: Bool = false
    @State private var isTrailingPressed: Bool = false
    @State private var isCategoryTransition: Bool = false
    @State private var horizontalDrag: CGFloat = 0
    @State private var verticalDrag: CGFloat = 0

    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @AppStorage(LiquidGlassChromeSizeSettings.defaultsKey) private var compact40ptEnabled: Bool = false
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false
    @Environment(\.appTheme) private var appTheme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var resolvedTab: RecentPinnedCapsuleTab {
        if activeTab == .recent && data.recentItems.isEmpty && !data.pinnedItems.isEmpty {
            return .pinned
        }
        if activeTab == .pinned && data.pinnedItems.isEmpty && !data.recentItems.isEmpty {
            return .recent
        }
        return activeTab
    }

    private var currentItems: [RecentPinnedCapsuleItem] {
        resolvedTab == .recent ? data.recentItems : data.pinnedItems
    }

    private var safeIndex: Int {
        guard !currentItems.isEmpty else { return 0 }
        let raw = resolvedTab == .recent ? recentIndex : pinnedIndex
        return max(0, min(currentItems.count - 1, raw))
    }

    private var currentItem: RecentPinnedCapsuleItem? {
        guard currentItems.indices.contains(safeIndex) else { return nil }
        return currentItems[safeIndex]
    }

    private var activeAccentColor: Color {
        appTheme.isDefault ? Color.accentColor : appTheme.accent
    }

    private var trailingIconColor: Color {
        if colorScheme == .dark {
            return appTheme.isDefault ? Color.white : appTheme.textPrimary
        }
        return appTheme.isDefault ? Color.primary : appTheme.textPrimary
    }

    private var stripeUIColor: UIColor {
        if let item = currentItem, item.isRunning {
            return UIColor(activeAccentColor)
        }
        if colorScheme == .dark {
            return appTheme.isDefault ? UIColor.white : appTheme.textPrimaryUIColor
        }
        return appTheme.isDefault
            ? UIColor.label.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            : appTheme.textPrimaryUIColor
    }

    var body: some View {
        let _ = compact40ptEnabled
        let _ = wallpaperId
        let _ = homeWallpaperEnabled
        let barHeight = RecentPinnedCapsuleMetrics.barHeight
        let fixedWidth = RecentPinnedCapsuleMetrics.fixedWidth
        let shouldShow = isVisible && !data.isEmpty

        ZStack {
            if let item = currentItem, shouldShow {
                capsuleBody(item: item, barHeight: barHeight)
                    .frame(idealWidth: fixedWidth, maxWidth: fixedWidth)
                    .frame(height: barHeight)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .scale(scale: 0.90).combined(with: .opacity)
                    )
            }
        }
        .frame(idealWidth: fixedWidth, maxWidth: fixedWidth)
        .frame(height: LiquidGlassNavBarMetrics.navSlotDiameter)
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.88), value: shouldShow)
        .onChange(of: data.recentItems.count) { newCount in
            if newCount == 0 {
                recentIndex = 0
            } else if recentIndex >= newCount {
                recentIndex = newCount - 1
            }
        }
        .onChange(of: data.pinnedItems.count) { newCount in
            if newCount == 0 {
                pinnedIndex = 0
            } else if pinnedIndex >= newCount {
                pinnedIndex = newCount - 1
            }
        }
    }

    private var showsCapsuleShell: Bool {
        if #available(iOS 26.0, *) { return true }
        return liquidGlassEnabled
    }

    private func capsuleBody(item: RecentPinnedCapsuleItem, barHeight: CGFloat) -> some View {
        let isCompact = RecentPinnedCapsuleMetrics.isCompact
        let avatarSize = RecentPinnedCapsuleMetrics.avatarSize
        let hasShell = showsCapsuleShell
        let stripeHeight = RecentPinnedCapsuleMetrics.stripeHeight(showsCapsuleShell: hasShell)
        let stripeLeadingInset = RecentPinnedCapsuleMetrics.leadingInset(showsCapsuleShell: hasShell)
        let trailingZoneWidth = RecentPinnedCapsuleMetrics.trailingButtonWidth
        let trailingInset = RecentPinnedCapsuleMetrics.trailingInset
        return HStack(spacing: 0) {
            // Left: Nagram 2pt segmented vertical indicator
            NagramNavigationStripeView(
                count: currentItems.count,
                index: safeIndex,
                foregroundColor: stripeUIColor,
                isDark: colorScheme == .dark
            )
            .frame(width: 2, height: stripeHeight)
            .padding(.leading, stripeLeadingInset)
            .opacity(isBodyPressed ? 0.4 : 1.0)

            // Left-middle: circular category avatar + two-line sliding content
            HStack(spacing: RecentPinnedCapsuleMetrics.avatarToTextGap) {
                sessionAvatarTile(item: item, size: avatarSize)

                VStack(alignment: .leading, spacing: isCompact ? 0 : 0.5) {
                    headerTitleLine(item: item)
                    previewSlidingLine(item: item)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .offset(x: reduceMotion ? 0 : horizontalDrag, y: reduceMotion ? 0 : verticalDrag)
                .frame(height: barHeight)
                .clipped()
            }
            .id(resolvedTab)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .offset(x: slideDirection > 0 ? 24 : -24).combined(with: .opacity),
                removal: .offset(x: slideDirection > 0 ? -24 : 24).combined(with: .opacity)
            ))
            .padding(.leading, RecentPinnedCapsuleMetrics.stripeToAvatarGap)
            .padding(.trailing, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(isBodyPressed ? 0.4 : 1.0)
            .contentShape(Rectangle())
            .accessibilityAction {
                handleBodyTap(item: item)
            }

            // Borderless Nagram-style line-art icon floating directly on the glass capsule.
            currentCategoryButton(barHeight: barHeight, width: trailingZoneWidth)
                .padding(.trailing, trailingInset)
        }
        .frame(maxWidth: .infinity)
        .frame(height: barHeight)
        .modifier(RecentCapsuleGlassSurface(
            liquidGlassEnabled: liquidGlassEnabled,
            reduceTransparency: reduceTransparency,
            appTheme: appTheme,
            colorScheme: colorScheme
        ))
        .contentShape(Capsule(style: .continuous))
        .overlay {
            RecentCapsuleGestureOverlay(
                hasBothTabs: data.hasBothTabs,
                trailingButtonWidth: trailingZoneWidth + trailingInset,
                onBodyTap: {
                    handleBodyTap(item: item)
                },
                onTrailingTap: {
                    onOpenFullList(resolvedTab)
                },
                onBodyPressChanged: { pressing in
                    if pressing {
                        isBodyPressed = true
                    } else {
                        withAnimation(.easeOut(duration: 0.24)) {
                            isBodyPressed = false
                        }
                    }
                },
                onTrailingPressChanged: { pressing in
                    if pressing {
                        isTrailingPressed = true
                    } else {
                        withAnimation(.easeOut(duration: 0.24)) {
                            isTrailingPressed = false
                        }
                    }
                },
                onDragOffsetChanged: { offset in
                    if offset == .zero {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86)) {
                            horizontalDrag = 0
                            verticalDrag = 0
                        }
                    } else {
                        horizontalDrag = offset.x
                        verticalDrag = offset.y
                    }
                },
                onSwipeSwitch: { direction in
                    toggleTab(direction: direction)
                },
                onMessageStep: { direction in
                    stepMessage(direction: direction)
                }
            )
            .clipShape(Capsule(style: .continuous))
            .accessibilityHidden(true)
        }
        .accessibilityIdentifier("home.nav.recentPinnedCapsule")
    }

    private func sessionAvatarTile(item: RecentPinnedCapsuleItem, size: CGFloat) -> some View {
        let icon = sessionCategoryIcon(for: item.category)
        let isCompact = RecentPinnedCapsuleMetrics.isCompact
        let tileShape = Circle()
        let dim = item.isDimmed && !item.isRunning && !item.isUnread

        return ZStack {
            tileShape
                .fill(icon.color.opacity(colorScheme == .dark ? 0.24 : 0.18))
            if item.isRunning {
                FolderLoadingBorder(
                    cornerRadius: size * 0.5,
                    lineWidth: isCompact ? 1.4 : 1.5,
                    color: icon.color
                )
            } else {
                tileShape
                    .strokeBorder(
                        icon.color.opacity(colorScheme == .dark ? 0.32 : 0.22),
                        lineWidth: 0.6
                    )
            }
            Image(systemName: icon.systemName)
                .font(.system(size: RecentPinnedCapsuleMetrics.avatarIconFontSize, weight: .semibold))
                .foregroundStyle(icon.color.opacity(dim ? RecentSectionPlanner.dimOpacity : 1.0))
        }
        .frame(width: size, height: size)
        .overlay(alignment: .topTrailing) {
            if item.isUnread {
                Circle()
                    .fill(appTheme.isDefault ? Color.red : appTheme.danger)
                    .frame(width: isCompact ? 6 : 6.5, height: isCompact ? 6 : 6.5)
                    .overlay(
                        Circle().stroke(
                            colorScheme == .dark ? Color.black.opacity(0.6) : Color.white.opacity(0.9),
                            lineWidth: 1.0
                        )
                    )
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.90), value: item.id)
    }

    @ViewBuilder
    private func headerTitleLine(item: RecentPinnedCapsuleItem) -> some View {
        let isCompact = RecentPinnedCapsuleMetrics.isCompact
        let title = resolvedTab == .recent ? AppLocalized("Recent") : AppLocalized("Pinned")
        let showIndex = currentItems.count > 1 && safeIndex > 0
        let unreadBadgeCount = resolvedTab == .recent ? data.recentUnreadCount : 0
        HStack(spacing: isCompact ? 3.5 : 4) {
            Text(verbatim: showIndex ? "\(title) #\(safeIndex + 1)" : title)
                .font(.system(size: RecentPinnedCapsuleMetrics.headerFontSize, weight: .semibold))
                .foregroundStyle(appTheme.textPrimary)
                .lineLimit(1)

            if unreadBadgeCount > 0 {
                Text(verbatim: unreadBadgeCount > 99 ? "99+" : "\(unreadBadgeCount)")
                    .font(.system(size: isCompact ? 8.5 : 9, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, isCompact ? 3.5 : 4)
                    .frame(minWidth: isCompact ? 12 : 13, minHeight: isCompact ? 12 : 13)
                    .background(Capsule().fill(appTheme.isDefault ? Color.red : appTheme.danger))
            }

            if item.isRunning {
                Circle()
                    .fill(activeAccentColor)
                    .frame(width: isCompact ? 4.5 : 5.5, height: isCompact ? 4.5 : 5.5)
            }

            Spacer(minLength: 0)
        }
        .frame(height: RecentPinnedCapsuleMetrics.headerLineHeight)
    }

    private func currentCategoryButton(barHeight: CGFloat, width: CGFloat) -> some View {
        let iconSize = RecentPinnedCapsuleMetrics.trailingIconSize
        return Button {
            onOpenFullList(resolvedTab)
        } label: {
            RecentPinnedCategoryGlyph(tab: resolvedTab, size: iconSize)
                .foregroundStyle(trailingIconColor)
                .opacity(isTrailingPressed ? 0.4 : 1.0)
                .frame(width: width, height: barHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(resolvedTab == .recent ? AppLocalized("Recent") : AppLocalized("Pinned"))
        .accessibilityHint(AppLocalized("Show All"))
    }

    private func previewSlidingLine(item: RecentPinnedCapsuleItem) -> some View {
        let slideOffset: CGFloat = slideDirection >= 0 ? 10 : -10
        let dim = item.isDimmed && !item.isRunning && !item.isUnread
        return ZStack(alignment: .leading) {
            HStack(spacing: 4) {
                // Do not leak a locked chat's title through the mirror capsule.
                Text(verbatim: lockStore.isVisuallyLocked(item.id) ? AppLocalized("New Chat") : item.previewLine)
                    .font(.system(size: RecentPinnedCapsuleMetrics.previewFontSize, weight: .regular))
                    .foregroundStyle(appTheme.textPrimary.opacity(dim ? RecentSectionPlanner.dimOpacity : 0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .id("\(resolvedTab.rawValue)-\(item.id)-\(safeIndex)-\(transitionRevision)")
            .transition(
                (reduceMotion || isCategoryTransition)
                    ? .opacity
                    : .asymmetric(
                        insertion: .offset(y: slideOffset).combined(with: .opacity),
                        removal: .offset(y: -slideOffset).combined(with: .opacity)
                    )
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: RecentPinnedCapsuleMetrics.previewLineHeight)
        .clipped()
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.90), value: "\(resolvedTab.rawValue)-\(safeIndex)-\(transitionRevision)")
    }

    private func toggleTab(direction: Int) {
        guard data.hasBothTabs else { return }
        let target: RecentPinnedCapsuleTab = (resolvedTab == .recent) ? .pinned : .recent
        isCategoryTransition = true
        slideDirection = direction >= 0 ? 1 : -1
        withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.90)) {
            activeTab = target
            transitionRevision &+= 1
        }
    }

    private func handleBodyTap(item: RecentPinnedCapsuleItem) {
        // Single tap opens the currently displayed session directly.
        isBodyPressed = false
        onOpenSession(item.id)
    }

    /// Vertical swipe steps through the current Recent/Pinned list and wraps.
    /// `direction == 1` (swipe up) advances to the next item; `-1` (swipe down)
    /// goes back. Never crosses between Recent and Pinned.
    private func stepMessage(direction: Int) {
        let count = currentItems.count
        guard count > 1 else { return }
        isCategoryTransition = false
        slideDirection = direction >= 0 ? 1 : -1
        let next = ((safeIndex + direction) % count + count) % count
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.90)) {
            if resolvedTab == .recent {
                recentIndex = next
            } else {
                pinnedIndex = next
            }
            transitionRevision &+= 1
        }
    }
}

private struct RecentCapsuleGlassSurface: ViewModifier {
    let liquidGlassEnabled: Bool
    let reduceTransparency: Bool
    let appTheme: AppTheme
    let colorScheme: ColorScheme
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0
    @State private var wallpaperRevision: Int = 0

    func body(content: Content) -> some View {
        let _ = wallpaperId
        let _ = homeWallpaperEnabled
        let _ = wallpaperDimPercent
        let _ = wallpaperRevision
        let shape = Capsule(style: .continuous)
        let usesHomeWallpaper = NagramOpticsThemeBridge.hasActiveHomeWallpaper()
        Group {
            if #available(iOS 26.0, *) {
                if !reduceTransparency {
                    if usesHomeWallpaper,
                       let tint = NagramOpticsThemeBridge.activeWallpaperTintColor(colorScheme == .dark) {
                        content.glassEffect(.regular.tint(Color(tint).opacity(0.55)), in: shape)
                    } else {
                        content.glassEffect(.regular, in: shape)
                    }
                } else {
                    fallbackSurface(content: content, shape: shape)
                }
            } else {
                let showLegacyGlass = !reduceTransparency && liquidGlassEnabled
                let showReducedTransparencyFallback = reduceTransparency && liquidGlassEnabled
                let wallpaperFill = usesHomeWallpaper
                    ? NagramOpticsThemeBridge.activeWallpaperTintColor(colorScheme == .dark)
                    : nil
                let fill = wallpaperFill.map { Color($0.withAlphaComponent(1)) }
                    ?? (appTheme.isDefault ? Color(UIColor.secondarySystemBackground) : appTheme.groupedCardBg)
                // Keep `content` identity-stable inside `ToolbarItem(placement: .principal)`
                // so toggling `liquidGlassEnabled` while Home is off-window never tears
                // down `NagramNavigationStripeView` or `BarCentreLayout`'s child graph.
                // When Liquid Glass is OFF (`!liquidGlassEnabled`), omit the capsule
                // fill and border completely so the centered Recent/Pinned control
                // sits flat on the navigation bar alongside the bare icon buttons.
                content
                    .background {
                        if showLegacyGlass {
                            // Match leading/trailing Home top navigation bar capsules
                            // (`SidebarSettingsCapsuleButton` / `SidebarToolsMenuButton`):
                            // identical glass tint, rim, and light-mode shadow policy.
                            NagramGlassSwiftUIBackdrop(
                                cornerMode: .capsule,
                                showsShadow: colorScheme != .light,
                                usesWallpaperTint: NagramOpticsThemeBridge.hasActiveHomeWallpaper(),
                                refreshRevision: wallpaperRevision
                            )
                            .allowsHitTesting(false)
                        } else if showReducedTransparencyFallback {
                            shape.fill(fill)
                        }
                    }
                    .overlay {
                        if showReducedTransparencyFallback {
                            shape.strokeBorder(appTheme.separator.opacity(0.6), lineWidth: 0.5)
                                .allowsHitTesting(false)
                        }
                    }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("NagramChatWallpaperDidChange"))) { _ in
            wallpaperRevision &+= 1
        }
    }

    private func fallbackSurface(content: Content, shape: Capsule) -> some View {
        let wallpaperFill = NagramOpticsThemeBridge.hasActiveHomeWallpaper()
            ? NagramOpticsThemeBridge.activeWallpaperTintColor(colorScheme == .dark)
            : nil
        let fill = wallpaperFill.map { Color($0.withAlphaComponent(1)) }
            ?? (appTheme.isDefault ? Color(UIColor.secondarySystemBackground) : appTheme.groupedCardBg)
        return content
            .background(shape.fill(fill))
            .overlay(
                shape.strokeBorder(appTheme.separator.opacity(0.6), lineWidth: 0.5)
            )
    }
}

// MARK: - Full-Screen Recent & Pinned List Page (Nagram `openPinnedList` equivalent)

// A passive observer: never wins or delays List's native swipe, scroll or tap.
private struct ListSwipeFeedbackProbe: UIViewRepresentable {
    final class Observer: UIGestureRecognizer {
        private let feedback = UIImpactFeedbackGenerator(style: .light)
        private var start = CGPoint.zero
        private var origin: CGFloat = 0
        weak var anchor: UIView?
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard numberOfTouches <= 1, let touch = touches.first, let anchor, let view,
                  anchor.window != nil else { state = .failed; return }
            start = touch.location(in: anchor.window)
            origin = anchor.convert(anchor.bounds, to: view).minX
            feedback.prepare()
        }
        private func check(_ touch: UITouch, ending: Bool) {
            guard state == .possible, let anchor, let view else { return }
            let point = touch.location(in: anchor.window)
            let dx = start.x - point.x
            let dy = abs(start.y - point.y)
            if dx < -6 || (dy > 8 && dy > abs(dx)) { state = .failed; return }
            let displacement = origin - anchor.convert(anchor.bounds, to: view).minX
            if dx > dy * 1.4 && (displacement >= 35 || (ending && dx >= 37)) {
                feedback.impactOccurred()
                state = .failed
            }
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            if let touch = touches.first { check(touch, ending: false) }
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            if let touch = touches.first { check(touch, ending: true) }
            if state == .possible { state = .failed }
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    }
    final class Probe: UIView {
        private let observer = Observer(target: nil, action: nil)
        override func didMoveToWindow() {
            super.didMoveToWindow()
            observer.view?.removeGestureRecognizer(observer)
            guard window != nil else { return }
            var parent = superview
            while let node = parent {
                if node is UICollectionViewCell || node is UITableViewCell {
                    observer.anchor = self
                    observer.cancelsTouchesInView = false
                    observer.delaysTouchesBegan = false
                    observer.delaysTouchesEnded = false
                    node.addGestureRecognizer(observer)
                    break
                }
                parent = node.superview
            }
        }
    }
    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        return probe
    }
    func updateUIView(_ view: Probe, context: Context) {}
}

struct RecentPinnedFullListView: View {
    let initialTab: RecentPinnedCapsuleTab
    let recentItems: [RecentPinnedCapsuleItem]
    let pinnedItems: [RecentPinnedCapsuleItem]
    let recentUnreadCount: Int
    let resolveSession: (String) -> ChatSession?
    let onSelectSession: (String) -> Void
    let onMarkAllRead: () -> Void
    var isPresentedAsSheet: Bool = true
    var menuActions: SessionMenuActionChannel? = nil

    @State private var selectedTab: RecentPinnedCapsuleTab
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassLegacyEnabled: Bool = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var appTheme

    private var usesGlassPillSwitcher: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassLegacyEnabled
    }

    init(
        initialTab: RecentPinnedCapsuleTab,
        recentItems: [RecentPinnedCapsuleItem],
        pinnedItems: [RecentPinnedCapsuleItem],
        recentUnreadCount: Int,
        resolveSession: @escaping (String) -> ChatSession?,
        onSelectSession: @escaping (String) -> Void,
        onMarkAllRead: @escaping () -> Void,
        isPresentedAsSheet: Bool = true,
        menuActions: SessionMenuActionChannel? = nil
    ) {
        self.initialTab = initialTab
        self.recentItems = recentItems
        self.pinnedItems = pinnedItems
        self.recentUnreadCount = recentUnreadCount
        self.resolveSession = resolveSession
        self.onSelectSession = onSelectSession
        self.onMarkAllRead = onMarkAllRead
        self.isPresentedAsSheet = isPresentedAsSheet
        self.menuActions = menuActions
        _selectedTab = State(initialValue: initialTab)
    }

    private var activeItems: [RecentPinnedCapsuleItem] {
        selectedTab == .recent ? recentItems : pinnedItems
    }

    var body: some View {
        // Keep `List` permanently mounted inside a `ZStack` instead of
        // structurally swapping `List` <-> `VStack` on `if activeItems.isEmpty`:
        // on iOS 16, tearing down the root `List` inside a sheet `NavigationStack`
        // when switching from a non-empty Pinned tab to an empty Recent tab
        // stalls the root hosting view's structural update until a scenePhase
        // pass forces a full refresh.
        ZStack {
            List {
                ForEach(activeItems) { item in
                    if let session = resolveSession(item.id) {
                        Button {
                            guard !LiquidGlassPopoverMenu.wasJustPresented else { return }
                            if isPresentedAsSheet { dismiss() }
                            onSelectSession(session.id)
                        } label: {
                            SessionRow(
                                session: session,
                                compactSidebar: true,
                                isActive: item.isRunning,
                                topInset: CompactSidebarRowMetrics.normalRowVerticalInset,
                                bottomInset: CompactSidebarRowMetrics.normalRowVerticalInset,
                                unreadSource: selectedTab == .recent ? item.source : nil
                            )
                            .opacity(
                                (selectedTab == .recent && item.isDimmed && !item.isRunning && !item.isUnread)
                                    ? RecentSectionPlanner.dimOpacity
                                    : 1.0
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(SessionRowPressStyle(inFolder: false, isLast: false, compactSidebar: true))
                        .background { if menuActions != nil { ListSwipeFeedbackProbe() } }
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowSeparatorTint(.clear)
                        .listRowBackground(Color.clear)
                        .modifier(OptionalSessionRowContextMenu(
                            session: session,
                            isUnread: item.isUnread,
                            menuActions: menuActions
                        ))
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if let menuActions {
                                Button(role: .destructive) {
                                    Haptics.impact(.medium)
                                    menuActions.send(.delete(session.id))
                                } label: {
                                    Label(AppLocalized("Delete"), systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .opacity(activeItems.isEmpty ? 0 : 1)
            .allowsHitTesting(!activeItems.isEmpty)

            if activeItems.isEmpty {
                VStack(spacing: 10) {
                    RecentPinnedCategoryGlyph(tab: selectedTab, size: 36)
                        .foregroundStyle(appTheme.textTertiary)
                    Text(selectedTab == .recent ? AppLocalized("Recent") : AppLocalized("Pinned"))
                        .font(.headline)
                        .foregroundStyle(appTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
            }
        }
        .modifier(HomeWallpaperTintEnvironmentModifier())
        .background {
            ZStack {
                ThemedSidebarPageBackground()
                HomeWallpaperBackdrop()
            }
            .ignoresSafeArea()
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                let pinnedTitle = pinnedItems.isEmpty
                    ? AppLocalized("Pinned")
                    : "\(AppLocalized("Pinned")) (\(pinnedItems.count))"
                let recentTitle = recentUnreadCount > 0
                    ? "\(AppLocalized("Recent")) (\(recentUnreadCount))"
                    : AppLocalized("Recent")
                if usesGlassPillSwitcher {
                    LiquidGlassSegmentedControl(
                        selection: $selectedTab,
                        segments: [
                            .init(option: RecentPinnedCapsuleTab.pinned, title: LocalizedStringKey(pinnedTitle)),
                            .init(option: RecentPinnedCapsuleTab.recent, title: LocalizedStringKey(recentTitle)),
                        ],
                        size: .pageHeader
                    )
                    .frame(width: 224)
                    .modifier(HomeWallpaperTintEnvironmentModifier())
                } else {
                    Picker("", selection: $selectedTab) {
                        Text(verbatim: pinnedTitle)
                            .tag(RecentPinnedCapsuleTab.pinned)
                        Text(verbatim: recentTitle)
                            .tag(RecentPinnedCapsuleTab.recent)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 224)
                }
            }

            if selectedTab == .recent && recentUnreadCount > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onMarkAllRead()
                    } label: {
                        Image(systemName: "checkmark.circle")
                            .modifier(LiquidGlassNavBarIconChrome())
                            .modifier(HomeWallpaperTintEnvironmentModifier())
                    }
                    .accessibilityLabel(AppLocalized("Mark All as Read"))
                }
            }

            if isPresentedAsSheet {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Haptics.impact(.light)
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .modifier(LiquidGlassNavBarIconChrome())
                            .modifier(HomeWallpaperTintEnvironmentModifier())
                    }
                    .accessibilityLabel(AppLocalized("Close"))
                }
            }
        }
    }
}

private struct OptionalSessionRowContextMenu: ViewModifier {
    let session: ChatSession
    let isUnread: Bool
    let menuActions: SessionMenuActionChannel?

    func body(content: Content) -> some View {
        if let menuActions {
            content.modifier(SessionRowContextMenu(
                key: MenuKey(
                    sid: session.id,
                    pinned: session.isPinned,
                    title: session.title,
                    filed: session.isFiled,
                    unread: isUnread,
                    autoFiled: session.isAutoFiled
                ),
                actions: menuActions,
                inFolder: false,
                compactSidebar: true
            ))
        } else {
            content
        }
    }
}
