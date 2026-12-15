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
    /// Matches the visible grouped-session card / row height (`52pt` in 44pt
    /// chrome mode, `48pt` in 40pt compact chrome mode — within 2pt of Nagram's
    /// `50pt` panelHeight while keeping exact vertical rhythm with Home rows).
    static var barHeight: CGFloat { CompactSidebarRowMetrics.folderCardHeight }
    /// Exact Nagram `HeaderPanelContainerComponent` single-panel full capsule rule.
    static var cornerRadius: CGFloat { barHeight * 0.5 }
    /// Exact Nagram `HeaderPanelContainerComponent.sideInset = 16.0` (matches Home top search pill).
    static let horizontalInset: CGFloat = 16.0
    /// Exact Nagram `ChatControllerNode` gap below navigation bar (`sidePanelTopInset += 8.0`).
    static let topGap: CGFloat = 8.0
    static let bottomGap: CGFloat = 6.0
    static var slotHeight: CGFloat { topGap + barHeight + bottomGap }
}

// MARK: - Tab, Route & Item Models

enum RecentPinnedCapsuleTab: String, Hashable, Codable, CaseIterable {
    case recent
    case pinned
}

struct RecentPinnedListRoute: Hashable, Codable, Identifiable {
    let initialTab: RecentPinnedCapsuleTab
    var id: String { initialTab.rawValue }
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
    private var currentForegroundColor: UIColor = .label
    private var currentBackgroundColor: UIColor = UIColor.label.withAlphaComponent(0.38)
    private var lastLayoutHeight: CGFloat = 0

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
        layer.mask = maskGradient
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        guard h > 1 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stripeContainer.frame = bounds
        maskGradient.frame = bounds
        let fadeFraction = min(0.45, 7.0 / max(1.0, h))
        maskGradient.locations = [
            0.0 as NSNumber,
            fadeFraction as NSNumber,
            (1.0 - fadeFraction) as NSNumber,
            1.0 as NSNumber
        ]
        CATransaction.commit()
        if abs(h - lastLayoutHeight) > 0.25 {
            lastLayoutHeight = h
            applyConfiguration(count: currentCount, index: currentIndex, animated: false, wrapped: false)
        }
    }

    func update(count: Int, index: Int, foreground: UIColor, animated: Bool) {
        let clampedCount = max(1, count)
        let clampedIndex = max(0, min(clampedCount - 1, index))
        let bg = foreground.withAlphaComponent(0.35)

        let colorsChanged = !foreground.isEqual(currentForegroundColor)
        if colorsChanged {
            currentForegroundColor = foreground
            currentBackgroundColor = bg
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            foregroundLayer.backgroundColor = foreground.cgColor
            for (_, bgLayer) in backgroundLayers {
                bgLayer.backgroundColor = bg.cgColor
            }
            CATransaction.commit()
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
        let defaultVerticalInset: CGFloat = 7.0
        let minSegmentHeight: CGFloat = 8.0

        let availableHeight = max(minSegmentHeight, height - defaultVerticalInset * 2.0)
        let proposedHeight = (availableHeight - segmentSpacing * CGFloat(count - 1)) / CGFloat(count)
        let segmentHeight = max(proposedHeight, minSegmentHeight)

        let allItemsHeight = CGFloat(count) * segmentHeight + CGFloat(max(0, count - 1)) * segmentSpacing
        var verticalInset = defaultVerticalInset
        if allItemsHeight > availableHeight && allItemsHeight - 2.0 <= availableHeight {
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

        let duration: CFTimeInterval = animated ? 0.2 : 0.0
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        CATransaction.setDisableActions(!animated)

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
            shake.values = [baseY, baseY - 8.0, baseY]
            shake.keyTimes = [0.0, 0.5, 1.0]
            shake.duration = 0.18
            shake.timingFunction = CAMediaTimingFunction(name: .linear)
            stripeContainer.add(shake, forKey: "cycleShake")
        }
    }
}

private struct NagramNavigationStripeView: UIViewRepresentable {
    let count: Int
    let index: Int
    let foregroundColor: UIColor

    func makeUIView(context: Context) -> NagramNavigationStripeUIView {
        let view = NagramNavigationStripeUIView()
        view.update(count: count, index: index, foreground: foregroundColor, animated: false)
        return view
    }

    func updateUIView(_ uiView: NagramNavigationStripeUIView, context: Context) {
        uiView.update(count: count, index: index, foreground: foregroundColor, animated: true)
    }
}

// MARK: - Nagram Floating Capsule View (Recent & Pinned)

/// Nagram-style floating Liquid Glass capsule for Home's Recent & Pinned sessions.
/// - Height matches `CompactSidebarRowMetrics.folderCardHeight` (`52pt` / `48pt`)
/// - Left: 2pt multi-segment vertical indicator (`AnimatedNavigationStripeNode` port)
///   + rounded-square session category avatar (`barHeight - 16`, concentric)
/// - Middle: two-line content (Line 1 active tab title + `#N`, Line 2 `0.2s +/-10pt`
///   vertical sliding preview)
/// - Right: one theme-accent circle (clock / pin), opening the current list.
/// - Swipe left: Recent → Pinned; swipe right: Pinned → Recent. Short drags cancel.
/// - Tap body: cycles next item (`0.2s +/-10pt` vertical slide + left stripe slide);
///   opens session directly when only 1 item exists
/// - Long-press body: haptic + immediately opens the currently displayed session
struct RecentPinnedFloatingCapsule: View {
    let data: RecentPinnedCapsuleData
    @ObservedObject var searchBarModel: SidebarTopSearchBarModel
    let topSearchBarEnabled: Bool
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
    @State private var isCategoryTransition: Bool = false
    @GestureState(resetTransaction: Transaction(animation: .easeOut(duration: 0.2)))
    private var horizontalDrag: CGFloat = 0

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

    private var activeOnAccentColor: Color {
        appTheme.isDefault ? Color.white : appTheme.textOnAccent
    }

    private var stripeUIColor: UIColor {
        if let item = currentItem, item.isRunning {
            return UIColor(activeAccentColor)
        }
        return UIColor(appTheme.isDefault ? Color.primary : appTheme.textPrimary)
    }

    private var searchDownwardOffset: CGFloat {
        guard topSearchBarEnabled else { return 0 }
        return SidebarTopSearchMetrics.slotHeight * searchBarModel.expansionProgress
    }

    var body: some View {
        let _ = compact40ptEnabled
        let _ = wallpaperId
        let _ = homeWallpaperEnabled
        let barHeight = RecentPinnedCapsuleMetrics.barHeight
        let shouldShow = isVisible && !data.isEmpty

        Group {
            if let item = currentItem, shouldShow {
                capsuleBody(item: item, barHeight: barHeight)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .scale(scale: 0.001).combined(with: .opacity)
                    )
            }
        }
        .padding(.horizontal, RecentPinnedCapsuleMetrics.horizontalInset)
        .padding(.top, RecentPinnedCapsuleMetrics.topGap + searchDownwardOffset)
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.86), value: shouldShow)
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

    private func capsuleBody(item: RecentPinnedCapsuleItem, barHeight: CGFloat) -> some View {
        let controlSize = max(30, barHeight - 16)
        return HStack(spacing: 0) {
            // Left: Nagram 2pt segmented vertical indicator
            NagramNavigationStripeView(
                count: currentItems.count,
                index: safeIndex,
                foregroundColor: stripeUIColor
            )
            .frame(width: 2, height: barHeight)
            .padding(.leading, 18)
            .opacity(isBodyPressed ? 0.4 : 1.0)

            // Left-middle: squircle category avatar + two-line sliding content
            HStack(spacing: 9) {
                sessionAvatarTile(item: item, size: controlSize)

                VStack(alignment: .leading, spacing: 1.5) {
                    headerTitleLine(item: item)
                    previewSlidingLine(item: item)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(resolvedTab)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .offset(x: slideDirection > 0 ? 48 : -48).combined(with: .opacity),
                removal: .offset(x: slideDirection > 0 ? -48 : 48).combined(with: .opacity)
            ))
            .padding(.leading, 9)
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(isBodyPressed ? 0.4 : 1.0)
            .contentShape(Rectangle())
            .onTapGesture {
                handleBodyTap(item: item)
            }
            .onLongPressGesture(minimumDuration: 0.35, pressing: { pressing in
                if pressing {
                    isBodyPressed = true
                } else {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isBodyPressed = false
                    }
                }
            }, perform: {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onOpenSession(item.id)
            })

            // One theme-coloured button, always representing the current category.
            currentCategoryButton(diameter: controlSize)
                .padding(.trailing, 8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: barHeight)
        .modifier(RecentCapsuleGlassSurface(
            liquidGlassEnabled: liquidGlassEnabled,
            reduceTransparency: reduceTransparency,
            appTheme: appTheme,
            colorScheme: colorScheme
        ))
        .offset(x: reduceMotion ? 0 : horizontalDrag * 0.35)
        .contentShape(Capsule(style: .continuous))
        .simultaneousGesture(horizontalSwipeGesture)
    }

    private func sessionAvatarTile(item: RecentPinnedCapsuleItem, size: CGFloat) -> some View {
        let icon = sessionCategoryIcon(for: item.category)
        let cornerRadius: CGFloat = size >= 35 ? 9 : 8
        let tileShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dim = item.isDimmed && !item.isRunning && !item.isUnread

        return ZStack {
            tileShape
                .fill(icon.color.opacity(colorScheme == .dark ? 0.24 : 0.16))
            tileShape
                .strokeBorder(
                    item.isRunning ? activeAccentColor.opacity(0.85) : icon.color.opacity(colorScheme == .dark ? 0.32 : 0.22),
                    lineWidth: item.isRunning ? 1.5 : 0.6
                )
            Image(systemName: icon.systemName)
                .font(.system(size: size >= 35 ? 16 : 14.5, weight: .semibold))
                .foregroundStyle(icon.color.opacity(dim ? RecentSectionPlanner.dimOpacity : 1.0))
        }
        .frame(width: size, height: size)
        .overlay(alignment: .topTrailing) {
            if item.isUnread {
                Circle()
                    .fill(appTheme.isDefault ? Color.red : appTheme.danger)
                    .frame(width: 8, height: 8)
                    .overlay(
                        Circle().stroke(
                            colorScheme == .dark ? Color.black.opacity(0.6) : Color.white.opacity(0.9),
                            lineWidth: 1.2
                        )
                    )
                    .offset(x: 2, y: -2)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: item.id)
    }

    @ViewBuilder
    private func headerTitleLine(item: RecentPinnedCapsuleItem) -> some View {
        let title = resolvedTab == .recent ? AppLocalized("Recent") : AppLocalized("Pinned")
        let showIndex = currentItems.count > 1 && safeIndex > 0
        let unreadBadgeCount = resolvedTab == .recent ? data.recentUnreadCount : 0
        HStack(spacing: 5) {
            Text(verbatim: showIndex ? "\(title) #\(safeIndex + 1)" : title)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(appTheme.textPrimary)
                .lineLimit(1)

            if unreadBadgeCount > 0 {
                Text(verbatim: unreadBadgeCount > 99 ? "99+" : "\(unreadBadgeCount)")
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4.5)
                    .frame(minWidth: 15, minHeight: 15)
                    .background(Capsule().fill(appTheme.isDefault ? Color.red : appTheme.danger))
            }

            if item.isRunning {
                Circle()
                    .fill(activeAccentColor)
                    .frame(width: 6, height: 6)
            }

            Spacer(minLength: 0)
        }
        .frame(height: 18)
    }

    private func currentCategoryButton(diameter: CGFloat) -> some View {
        Button {
            onOpenFullList(resolvedTab)
        } label: {
            // Nagram's PinnedList affordance: three staggered horizontal
            // strokes plus the current category, still ONE button/hit target.
            HStack(spacing: 2) {
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().frame(width: 8, height: 1.5)
                    Capsule().frame(width: 6, height: 1.5)
                    Capsule().frame(width: 4, height: 1.5)
                }
                Image(systemName: resolvedTab == .recent ? "clock.arrow.circlepath" : "pin.fill")
                    .font(.system(size: diameter >= 35 ? 14 : 12, weight: .semibold))
            }
                .foregroundStyle(activeOnAccentColor)
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(activeAccentColor))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(resolvedTab == .recent ? AppLocalized("Recent") : AppLocalized("Pinned"))
        .accessibilityHint(AppLocalized("Show All"))
    }

    private func previewSlidingLine(item: RecentPinnedCapsuleItem) -> some View {
        let slideOffset: CGFloat = slideDirection >= 0 ? 10 : -10
        let dim = item.isDimmed && !item.isRunning && !item.isUnread
        return ZStack(alignment: .leading) {
            HStack(spacing: 5) {
                // Do not leak a locked chat's title through the mirror capsule.
                Text(verbatim: lockStore.isVisuallyLocked(item.id) ? AppLocalized("New Chat") : item.previewLine)
                    .font(.system(size: 13.5, weight: .regular))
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
        .frame(height: 18)
        .clipped()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: "\(resolvedTab.rawValue)-\(safeIndex)-\(transitionRevision)")
    }

    private var horizontalSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 16)
            .updating($horizontalDrag) { value, state, _ in
                guard data.hasBothTabs,
                      abs(value.translation.width) > abs(value.translation.height) * 1.4 else { return }
                let dx = value.translation.width
                // Resist the unavailable outer edge; returning to the origin cancels.
                let canSwitch = (dx < 0 && resolvedTab == .recent) || (dx > 0 && resolvedTab == .pinned)
                state = max(-100, min(100, dx)) * (canSwitch ? 1 : 0.2)
            }
            .onEnded { value in
                guard data.hasBothTabs else { return }
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > abs(dy) * 1.4, abs(dx) > 44 else { return }
                if dx < 0 && resolvedTab == .recent {
                    switchTab(to: .pinned)
                } else if dx > 0 && resolvedTab == .pinned {
                    switchTab(to: .recent)
                }
            }
    }

    private func switchTab(to target: RecentPinnedCapsuleTab) {
        guard resolvedTab != target else { return }
        isCategoryTransition = true
        slideDirection = target == .pinned ? 1 : -1
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            activeTab = target
            transitionRevision &+= 1
        }
    }

    private func handleBodyTap(item: RecentPinnedCapsuleItem) {
        // Exact Nagram tap feedback flash (0.4 -> 1.0 over 0.2s)
        if !reduceMotion {
            isBodyPressed = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isBodyPressed = false
                }
            }
        }

        // Single item: tap enters session directly.
        // Multiple items: tap cycles to next item with Nagram 0.2s +/-10pt slide.
        guard currentItems.count > 1 else {
            onOpenSession(item.id)
            return
        }

        isCategoryTransition = false
        slideDirection = 1
        let next = (safeIndex + 1) % currentItems.count
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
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

    func body(content: Content) -> some View {
        let shape = Capsule(style: .continuous)
        if !reduceTransparency {
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular, in: shape)
            } else if liquidGlassEnabled {
                content.background {
                    NagramGlassSwiftUIBackdrop(
                        cornerMode: .capsule,
                        showsShadow: colorScheme != .light,
                        usesWallpaperTint: true
                    )
                    .allowsHitTesting(false)
                }
            } else {
                fallbackSurface(content: content, shape: shape)
            }
        } else {
            fallbackSurface(content: content, shape: shape)
        }
    }

    private func fallbackSurface(content: Content, shape: Capsule) -> some View {
        content
            .background(
                shape.fill(appTheme.isDefault ? Color(UIColor.secondarySystemBackground) : appTheme.groupedCardBg)
            )
            .overlay(
                shape.strokeBorder(appTheme.separator.opacity(0.6), lineWidth: 0.5)
            )
    }
}

// MARK: - Full-Screen Recent & Pinned List Page (Nagram `openPinnedList` equivalent)

struct RecentPinnedFullListView: View {
    let initialTab: RecentPinnedCapsuleTab
    let recentItems: [RecentPinnedCapsuleItem]
    let pinnedItems: [RecentPinnedCapsuleItem]
    let recentUnreadCount: Int
    let resolveSession: (String) -> ChatSession?
    let onSelectSession: (String) -> Void
    let onMarkAllRead: () -> Void
    var isPresentedAsSheet: Bool = true

    @State private var selectedTab: RecentPinnedCapsuleTab
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var appTheme

    init(
        initialTab: RecentPinnedCapsuleTab,
        recentItems: [RecentPinnedCapsuleItem],
        pinnedItems: [RecentPinnedCapsuleItem],
        recentUnreadCount: Int,
        resolveSession: @escaping (String) -> ChatSession?,
        onSelectSession: @escaping (String) -> Void,
        onMarkAllRead: @escaping () -> Void,
        isPresentedAsSheet: Bool = true
    ) {
        self.initialTab = initialTab
        self.recentItems = recentItems
        self.pinnedItems = pinnedItems
        self.recentUnreadCount = recentUnreadCount
        self.resolveSession = resolveSession
        self.onSelectSession = onSelectSession
        self.onMarkAllRead = onMarkAllRead
        self.isPresentedAsSheet = isPresentedAsSheet
        _selectedTab = State(initialValue: initialTab)
    }

    private var activeItems: [RecentPinnedCapsuleItem] {
        selectedTab == .recent ? recentItems : pinnedItems
    }

    var body: some View {
        Group {
            if activeItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: selectedTab == .recent ? "clock.arrow.circlepath" : "pin.fill")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(appTheme.textTertiary)
                    Text(selectedTab == .recent ? AppLocalized("Recent") : AppLocalized("Pinned"))
                        .font(.headline)
                        .foregroundStyle(appTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(activeItems) { item in
                        if let session = resolveSession(item.id) {
                            Button {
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
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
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
                Picker("", selection: $selectedTab) {
                    Text(
                        pinnedItems.isEmpty
                            ? AppLocalized("Pinned")
                            : "\(AppLocalized("Pinned")) (\(pinnedItems.count))"
                    )
                    .tag(RecentPinnedCapsuleTab.pinned)
                    Text(
                        recentUnreadCount > 0
                            ? "\(AppLocalized("Recent")) (\(recentUnreadCount))"
                            : AppLocalized("Recent")
                    )
                    .tag(RecentPinnedCapsuleTab.recent)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
            }

            if selectedTab == .recent && recentUnreadCount > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onMarkAllRead()
                    } label: {
                        Image(systemName: "checkmark.circle")
                            .modifier(LiquidGlassNavBarIconChrome())
                    }
                    .accessibilityLabel(AppLocalized("Mark All as Read"))
                }
            }

            if isPresentedAsSheet {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .modifier(LiquidGlassNavBarIconChrome())
                    }
                    .accessibilityLabel(AppLocalized("Close"))
                }
            }
        }
    }
}
