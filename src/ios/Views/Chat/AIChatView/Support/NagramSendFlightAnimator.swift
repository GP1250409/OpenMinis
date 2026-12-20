//
//  NagramSendFlightAnimator.swift
//  Minis-mod — Real-Cell Nagram Spring Entrance for Sent User Bubbles
//
//  Animates the newly-inserted user message cell in `CollectionViewMessageListV3`
//  directly on `cell.layer` after `applySnapshot` finishes positioning the list:
//    - Zero detached ghost overlay, zero layout-attribute or height-cache change
//    - Rides naturally with `UICollectionView` as the software keyboard dismisses
//    - Bottom-trailing corner pivot (`0.92 -> 1.0`, `+12pt -> 0pt`) with Nagram's
//      `CASpringAnimation` (`stiffness: 360, damping: 34`)
//    - Softly fades in the companion assistant placeholder row right below
//

import ObjectiveC
import QuartzCore
import UIKit

@MainActor
final class NagramSendFlightAnimator {
    static let shared = NagramSendFlightAnimator()

    private static let animationKeys = [
        "nagramSendTransform",
        "nagramSendOpacity"
    ]

    private var armedUntil: CFTimeInterval = 0
    private var assistantRevealUntil: CFTimeInterval = 0
    private var lastAnimatedUserMessageId: UUID?
    private var lastAnimatedAssistantMessageId: UUID?

    private init() {}

    func armForNextSend() {
        guard !UIAccessibility.isReduceMotionEnabled else {
            armedUntil = 0
            assistantRevealUntil = 0
            return
        }
        armedUntil = CACurrentMediaTime() + 0.85
        assistantRevealUntil = 0
        lastAnimatedUserMessageId = nil
        lastAnimatedAssistantMessageId = nil
    }

    func animateInsertedSendRowsIfNeeded(
        in collectionView: UICollectionView,
        inserted: [MessageListItem],
        newItems: [MessageListItem],
        messages: [ChatMessage],
        messageIndex: [UUID: Int]
    ) {
        guard !inserted.isEmpty, !UIAccessibility.isReduceMotionEnabled else { return }
        let now = CACurrentMediaTime()
        let userArmed = now <= armedUntil
        let assistantArmed = now <= assistantRevealUntil
        guard userArmed || assistantArmed else { return }

        if userArmed {
            let insertedUserItem = inserted.last { item in
                guard case .wholeMessage(let msgId) = item,
                      let idx = messageIndex[msgId], idx < messages.count else { return false }
                return messages[idx].role == .user
            }
            if case .wholeMessage(let userMsgId) = insertedUserItem,
               userMsgId != lastAnimatedUserMessageId,
               let itemIdx = newItems.lastIndex(of: .wholeMessage(userMsgId)) {
                armedUntil = 0
                lastAnimatedUserMessageId = userMsgId
                assistantRevealUntil = now + 0.65

                let ip = IndexPath(item: itemIdx, section: 0)
                if collectionView.cellForItem(at: ip) == nil {
                    collectionView.layoutIfNeeded()
                }
                if let cell = collectionView.cellForItem(at: ip) {
                    applyUserBubbleSpring(to: cell)
                }
            }
        }

        if now <= assistantRevealUntil {
            let assistantItems = inserted.filter { item in
                switch item {
                case .assistantHeader(let msgId), .assistantFooter(let msgId), .assistantBlock(let msgId, _):
                    guard let idx = messageIndex[msgId], idx < messages.count else { return false }
                    return messages[idx].role == .assistant && msgId != lastAnimatedAssistantMessageId
                case .wholeMessage, .toolGroup:
                    return false
                }
            }
            if let firstAssistantId = assistantItems.first?.messageId {
                lastAnimatedAssistantMessageId = firstAssistantId
                assistantRevealUntil = 0
                var didLayout = false
                for item in assistantItems where item.messageId == firstAssistantId {
                    guard let itemIdx = newItems.lastIndex(of: item) else { continue }
                    let ip = IndexPath(item: itemIdx, section: 0)
                    if collectionView.cellForItem(at: ip) == nil && !didLayout {
                        collectionView.layoutIfNeeded()
                        didLayout = true
                    }
                    if let cell = collectionView.cellForItem(at: ip) {
                        applyAssistantReveal(to: cell)
                    }
                }
            }
        }
    }

    private func applyUserBubbleSpring(to cell: UICollectionViewCell) {
        let layer = cell.layer
        for key in Self.animationKeys { layer.removeAnimation(forKey: key) }

        let pivotX = max(0, cell.bounds.width * 0.5 - 20)
        let pivotY = cell.bounds.height * 0.5
        let startScale: CGFloat = 0.92
        let startY: CGFloat = 12.0
        var fromTransform = CATransform3DIdentity
        fromTransform = CATransform3DTranslate(fromTransform, pivotX, pivotY + startY, 0)
        fromTransform = CATransform3DScale(fromTransform, startScale, startScale, 1.0)
        fromTransform = CATransform3DTranslate(fromTransform, -pivotX, -pivotY, 0)

        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: fromTransform)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.mass = 1.0
        spring.stiffness = 360.0
        spring.damping = 34.0
        spring.duration = spring.settlingDuration
        spring.fillMode = .backwards
        spring.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        layer.add(spring, forKey: "nagramSendTransform")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.14
        fade.fillMode = .backwards
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "nagramSendOpacity")
    }

    private func applyAssistantReveal(to cell: UICollectionViewCell) {
        let layer = cell.layer
        for key in Self.animationKeys { layer.removeAnimation(forKey: key) }
        let startTime = layer.convertTime(CACurrentMediaTime(), from: nil) + 0.10

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.beginTime = startTime
        fade.duration = 0.18
        fade.fillMode = .backwards
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "nagramSendOpacity")
    }
}

/// Pure presentation-layer 120Hz critically-damped spring motion for chat
/// tool-call group expand/collapse (`ToolGroupOriginalToggle` keeps atomic
/// model layout, height caches, and anchored `contentOffset` untouched).
@MainActor
enum NagramToolGroupMotion {
    static let animationKeys = [
        "nagramToolFoldTransform",
        "nagramToolFoldTranslateY",
        "nagramToolFoldOpacity",
    ]

    private static var ghostContainerKey: UInt8 = 0

    struct ExitingGhost {
        let view: UIView
        let screenFrame: CGRect
    }

    struct Snapshot {
        let screenMinY: [MessageListItem: CGFloat]
        let exitingGhosts: [ExitingGhost]
        var isEmpty: Bool { screenMinY.isEmpty && exitingGhosts.isEmpty }
    }

    static func clearTransientOverlays(in collectionView: UICollectionView) {
        if let container = objc_getAssociatedObject(collectionView, &ghostContainerKey) as? UIView {
            container.layer.removeAllAnimations()
            container.removeFromSuperview()
            objc_setAssociatedObject(collectionView, &ghostContainerKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    static func capture(
        in collectionView: UICollectionView,
        items: [MessageListItem],
        memberItems: [MessageListItem],
        expanding: Bool
    ) -> Snapshot {
        clearTransientOverlays(in: collectionView)
        NagramCardFoldMotion.clearTransientOverlays(in: collectionView)
        guard !UIAccessibility.isReduceMotionEnabled, collectionView.window != nil else {
            return Snapshot(screenMinY: [:], exitingGhosts: [])
        }
        let offsetY = collectionView.contentOffset.y
        let memberSet = Set(memberItems)
        var screenMinY: [MessageListItem: CGFloat] = [:]
        var indexedGhosts: [(Int, ExitingGhost)] = []

        for cell in collectionView.visibleCells {
            guard let ip = collectionView.indexPath(for: cell),
                  items.indices.contains(ip.item) else { continue }
            let item = items[ip.item]
            screenMinY[item] = cell.frame.minY - offsetY
            if !expanding, memberSet.contains(item), indexedGhosts.count < 10,
               let snap = cell.snapshotView(afterScreenUpdates: false) {
                snap.isUserInteractionEnabled = false
                indexedGhosts.append((ip.item, ExitingGhost(
                    view: snap,
                    screenFrame: cell.frame.offsetBy(dx: 0, dy: -offsetY)
                )))
            }
        }
        indexedGhosts.sort { $0.0 < $1.0 }
        return Snapshot(
            screenMinY: screenMinY,
            exitingGhosts: indexedGhosts.map(\.1)
        )
    }

    static func animate(
        in collectionView: UICollectionView,
        items: [MessageListItem],
        headerItem: MessageListItem,
        memberItems: [MessageListItem],
        expanding: Bool,
        snapshot: Snapshot
    ) {
        guard !UIAccessibility.isReduceMotionEnabled,
              !snapshot.isEmpty,
              collectionView.window != nil else { return }

        let newOffsetY = collectionView.contentOffset.y
        let memberSet = Set(memberItems)

        let headerFrame: CGRect? = {
            guard let idx = items.firstIndex(of: headerItem) else { return nil }
            let ip = IndexPath(item: idx, section: 0)
            return collectionView.cellForItem(at: ip)?.frame
                ?? collectionView.layoutAttributesForItem(at: ip)?.frame
        }()
        let headerMaxY = headerFrame?.maxY

        var revealedMembers: [(Int, UICollectionViewCell)] = []
        let maxShift = max(collectionView.bounds.height * 2.5, 800.0)

        for cell in collectionView.visibleCells {
            guard let ip = collectionView.indexPath(for: cell),
                  items.indices.contains(ip.item) else { continue }
            let item = items[ip.item]
            if expanding && memberSet.contains(item) {
                revealedMembers.append((ip.item, cell))
                continue
            }
            guard let oldScreenY = snapshot.screenMinY[item] else { continue }
            let newScreenY = cell.frame.minY - newOffsetY
            let deltaY = oldScreenY - newScreenY
            guard abs(deltaY) > 0.75, abs(deltaY) < maxShift else { continue }
            applyVerticalGlide(to: cell, fromDeltaY: deltaY)
        }

        if expanding {
            revealedMembers.sort { $0.0 < $1.0 }
            for (order, pair) in revealedMembers.enumerated() {
                let cell = pair.1
                let dist = headerMaxY.map { max(0, cell.frame.minY - $0) } ?? CGFloat(order) * 32.0
                let startShiftY = -min(dist + 14.0, 96.0)
                applyMemberUnfurl(to: cell, startShiftY: startShiftY, order: order)
            }
        } else if !snapshot.exitingGhosts.isEmpty {
            animateExitingGhosts(snapshot.exitingGhosts, in: collectionView, headerMaxY: headerMaxY)
        }
    }

    private static func makeSilkySpring(keyPath: String) -> CASpringAnimation {
        // Critically damped (zeta = 1.0): zero overshoot, ~0.36s velvety settle,
        // matching Nagram-iOS & the home sidebar accordion at 120Hz.
        let spring = CASpringAnimation(keyPath: keyPath)
        spring.mass = 1.0
        spring.stiffness = 256.0
        spring.damping = 32.0
        spring.duration = spring.settlingDuration
        spring.fillMode = .backwards
        spring.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        return spring
    }

    private static func applyVerticalGlide(to cell: UICollectionViewCell, fromDeltaY deltaY: CGFloat, beginMediaTime: CFTimeInterval? = nil) {
        let layer = cell.layer
        for key in animationKeys { layer.removeAnimation(forKey: key) }

        let spring = makeSilkySpring(keyPath: "transform.translation.y")
        spring.fromValue = deltaY
        spring.toValue = 0.0
        if let beginMediaTime {
            let localBegin = layer.convertTime(beginMediaTime, from: nil)
            if localBegin.isFinite && localBegin > 0 {
                spring.beginTime = localBegin
            }
        }
        layer.add(spring, forKey: "nagramToolFoldTranslateY")
    }

    private static func applyMemberUnfurl(to cell: UICollectionViewCell, startShiftY: CGFloat, order: Int) {
        let layer = cell.layer
        for key in animationKeys { layer.removeAnimation(forKey: key) }

        let pivotX = cell.bounds.width * 0.5
        let startScale: CGFloat = 0.985
        var fromTransform = CATransform3DIdentity
        fromTransform = CATransform3DTranslate(fromTransform, pivotX, startShiftY, 0)
        fromTransform = CATransform3DScale(fromTransform, startScale, startScale, 1.0)
        fromTransform = CATransform3DTranslate(fromTransform, -pivotX, 0, 0)

        let delay = TimeInterval(min(order, 5)) * 0.014
        let beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay

        let spring = makeSilkySpring(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: fromTransform)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        if delay > 0 {
            spring.beginTime = beginTime
            spring.fillMode = .backwards
        }
        layer.add(spring, forKey: "nagramToolFoldTransform")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.24
        fade.fillMode = .backwards
        fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        if delay > 0 {
            fade.beginTime = beginTime
        }
        layer.add(fade, forKey: "nagramToolFoldOpacity")
    }

    private static func animateExitingGhosts(
        _ ghosts: [ExitingGhost],
        in collectionView: UICollectionView,
        headerMaxY: CGFloat?
    ) {
        let offsetY = collectionView.contentOffset.y
        let clipTop = headerMaxY ?? offsetY
        let clipHeight = max(1.0, (offsetY + collectionView.bounds.height) - clipTop)
        let container = UIView(frame: CGRect(
            x: 0,
            y: clipTop,
            width: collectionView.bounds.width,
            height: clipHeight
        ))
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = false
        container.clipsToBounds = true
        container.layer.zPosition = -1

        for ghost in ghosts {
            let localY = (ghost.screenFrame.minY + offsetY) - clipTop
            ghost.view.frame = CGRect(
                x: ghost.screenFrame.minX,
                y: localY,
                width: ghost.screenFrame.width,
                height: ghost.screenFrame.height
            )
            container.addSubview(ghost.view)
        }
        collectionView.addSubview(container)
        objc_setAssociatedObject(collectionView, &ghostContainerKey, container, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        let animator = UIViewPropertyAnimator(
            duration: 0.24,
            controlPoint1: CGPoint(x: 0.22, y: 1.0),
            controlPoint2: CGPoint(x: 0.36, y: 1.0)
        ) {
            for (idx, ghost) in ghosts.enumerated() {
                let tuckY = -min(18.0 + CGFloat(idx) * 8.0, 48.0)
                ghost.view.transform = CGAffineTransform(translationX: 0, y: tuckY)
                    .scaledBy(x: 0.985, y: 0.985)
                ghost.view.alpha = 0.0
            }
        }
        animator.addCompletion { _ in
            if (objc_getAssociatedObject(collectionView, &ghostContainerKey) as? UIView) === container {
                objc_setAssociatedObject(collectionView, &ghostContainerKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            }
            container.removeFromSuperview()
        }
        animator.startAnimation()
    }
}

/// Pure presentation-layer 120Hz critically-damped spring motion for in-place
/// chat card expand/collapse (standalone thinking blocks, answered `user_ask`
/// cards, and pending `user_ask` long-question / page height changes).
///
/// Runs strictly OUTSIDE the shipping atomic layout/anchor transactions
/// (`thinkingToggleAnchored`, `remeasureKeepingTop`, `remeasureInPlace`),
/// leaving layout height caches, token-owned anchors, and `contentOffset`
/// math 100% untouched.
@MainActor
enum NagramCardFoldMotion {
    static let animationKeys = [
        "nagramCardFoldTranslateY",
        "nagramCardFoldOpacity",
    ]
    static let maskLayerName = "nagramCardFoldMask"
    private static let cardCornerRadius: CGFloat = 20.0

    private static var activeStateKey: UInt8 = 0
    private static var nextToken: UInt64 = 0

    @MainActor
    private final class ActiveState {
        let token: UInt64
        weak var maskedCell: UICollectionViewCell?
        weak var maskLayer: CALayer?
        weak var overlayContainer: UIView?
        var cleanupTask: Task<Void, Never>?

        init(
            token: UInt64,
            maskedCell: UICollectionViewCell?,
            maskLayer: CALayer?,
            overlayContainer: UIView?
        ) {
            self.token = token
            self.maskedCell = maskedCell
            self.maskLayer = maskLayer
            self.overlayContainer = overlayContainer
        }

        func tearDown() {
            cleanupTask?.cancel()
            cleanupTask = nil
            if let maskLayer {
                maskLayer.removeAllAnimations()
                if let maskedCell, maskedCell.layer.mask === maskLayer {
                    maskedCell.layer.mask = nil
                }
            }
            if let overlayContainer {
                overlayContainer.layer.removeAllAnimations()
                for subview in overlayContainer.subviews {
                    subview.layer.removeAllAnimations()
                }
                overlayContainer.removeFromSuperview()
            }
        }
    }

    struct Snapshot {
        let screenMinY: [MessageListItem: CGFloat]
        let targetScreenFrame: CGRect?
        let targetSnapshot: UIView?
        var isEmpty: Bool { targetScreenFrame == nil && screenMinY.isEmpty }
    }

    struct RowShiftSnapshot {
        let screenMinY: [MessageListItem: CGFloat]
        var isEmpty: Bool { screenMinY.isEmpty }
    }

    static func clearTransientOverlays(in collectionView: UICollectionView) {
        if let state = objc_getAssociatedObject(collectionView, &activeStateKey) as? ActiveState {
            state.tearDown()
            objc_setAssociatedObject(collectionView, &activeStateKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    /// Captures each visible cell's current on-screen `minY` (including any
    /// in-flight `nagramCardFoldTranslateY` presentation offset so rapid
    /// double-taps retarget seamlessly without snapping).
    static func captureVisibleRowPositions(
        in collectionView: UICollectionView,
        items: [MessageListItem]
    ) -> RowShiftSnapshot {
        clearTransientOverlays(in: collectionView)
        NagramToolGroupMotion.clearTransientOverlays(in: collectionView)
        guard !UIAccessibility.isReduceMotionEnabled, collectionView.window != nil else {
            return RowShiftSnapshot(screenMinY: [:])
        }
        let offsetY = collectionView.contentOffset.y
        var screenMinY: [MessageListItem: CGFloat] = [:]
        for cell in collectionView.visibleCells {
            guard let ip = collectionView.indexPath(for: cell),
                  items.indices.contains(ip.item) else { continue }
            let presShiftY: CGFloat = {
                guard cell.layer.animation(forKey: "nagramCardFoldTranslateY") != nil,
                      let pres = cell.layer.presentation() else { return 0 }
                return pres.transform.m42
            }()
            screenMinY[items[ip.item]] = (cell.frame.minY + presShiftY) - offsetY
        }
        return RowShiftSnapshot(screenMinY: screenMinY)
    }

    /// Pure presentation-layer 120Hz critically-damped spring glide for rows
    /// shifted by an atomic in-place or structural height change (e.g. toggling
    /// assistant usage footers or user bubble timestamps). Leaves layout height
    /// caches, anchors, and `contentOffset` math completely untouched.
    static func animateRowShift(
        in collectionView: UICollectionView,
        items: [MessageListItem],
        snapshot: RowShiftSnapshot,
        insertedItems: [MessageListItem] = []
    ) {
        guard !UIAccessibility.isReduceMotionEnabled,
              !snapshot.isEmpty,
              collectionView.window != nil else { return }

        let newOffsetY = collectionView.contentOffset.y
        let maxShift = max(collectionView.bounds.height * 2.5, 800.0)
        let insertedSet = Set(insertedItems)
        let beginMediaTime = CACurrentMediaTime()

        var deltaByIndex: [Int: CGFloat] = [:]
        for cell in collectionView.visibleCells {
            guard let ip = collectionView.indexPath(for: cell),
                  items.indices.contains(ip.item) else { continue }
            let item = items[ip.item]
            guard !insertedSet.contains(item),
                  let oldScreenY = snapshot.screenMinY[item] else { continue }
            let newScreenY = cell.frame.minY - newOffsetY
            let deltaY = oldScreenY - newScreenY
            guard abs(deltaY) > 0.75, abs(deltaY) < maxShift else { continue }
            deltaByIndex[ip.item] = deltaY
            applyVerticalGlide(to: cell, fromDeltaY: deltaY, beginMediaTime: beginMediaTime)
        }

        for item in insertedItems {
            guard let idx = items.firstIndex(of: item),
                  let cell = collectionView.cellForItem(at: IndexPath(item: idx, section: 0)) else { continue }
            let aboveDelta = deltaByIndex[idx - 1] ?? 0.0
            let belowDelta = deltaByIndex[idx + 1] ?? 0.0
            let startShiftY: CGFloat
            if belowDelta < -0.75 {
                startShiftY = max(belowDelta * 0.35, -8.0)
            } else if aboveDelta > 0.75 {
                startShiftY = min(aboveDelta * 0.25, 6.0)
            } else {
                startShiftY = -6.0
            }
            applyVerticalGlide(to: cell, fromDeltaY: startShiftY, beginMediaTime: beginMediaTime)
        }
    }

    static func capture(
        in collectionView: UICollectionView,
        items: [MessageListItem],
        targetItem: MessageListItem,
        captureCollapseGhost: Bool = true
    ) -> Snapshot {
        clearTransientOverlays(in: collectionView)
        NagramToolGroupMotion.clearTransientOverlays(in: collectionView)
        guard !UIAccessibility.isReduceMotionEnabled, collectionView.window != nil else {
            return Snapshot(screenMinY: [:], targetScreenFrame: nil, targetSnapshot: nil)
        }
        let offsetY = collectionView.contentOffset.y
        var screenMinY: [MessageListItem: CGFloat] = [:]
        var targetScreenFrame: CGRect?
        var targetSnapshot: UIView?

        for cell in collectionView.visibleCells {
            guard let ip = collectionView.indexPath(for: cell),
                  items.indices.contains(ip.item) else { continue }
            let item = items[ip.item]
            screenMinY[item] = cell.frame.minY - offsetY
            if item == targetItem {
                targetScreenFrame = cell.frame.offsetBy(dx: 0, dy: -offsetY)
                if captureCollapseGhost, cell.bounds.height > 1.0, cell.bounds.width > 1.0,
                   let snap = cell.snapshotView(afterScreenUpdates: false) {
                    snap.isUserInteractionEnabled = false
                    targetSnapshot = snap
                }
            }
        }
        return Snapshot(
            screenMinY: screenMinY,
            targetScreenFrame: targetScreenFrame,
            targetSnapshot: targetSnapshot
        )
    }

    static func animate(
        in collectionView: UICollectionView,
        items: [MessageListItem],
        targetItem: MessageListItem,
        maxContentWidth: CGFloat,
        snapshot: Snapshot
    ) {
        guard !UIAccessibility.isReduceMotionEnabled,
              let oldTargetFrame = snapshot.targetScreenFrame,
              collectionView.window != nil,
              let targetIdx = items.firstIndex(of: targetItem),
              let targetCell = collectionView.cellForItem(at: IndexPath(item: targetIdx, section: 0)) else {
            return
        }

        let oldHeight = oldTargetFrame.height
        let newHeight = targetCell.frame.height
        let heightDelta = newHeight - oldHeight
        guard oldHeight > 1.0, newHeight > 1.0, abs(heightDelta) > 0.75 else { return }

        let newOffsetY = collectionView.contentOffset.y
        let maxShift = max(collectionView.bounds.height * 2.5, 800.0)

        // 1. Glide every other visible cell from its pre-toggle screen Y into place.
        for cell in collectionView.visibleCells {
            guard let ip = collectionView.indexPath(for: cell),
                  items.indices.contains(ip.item) else { continue }
            let item = items[ip.item]
            guard item != targetItem,
                  let oldScreenY = snapshot.screenMinY[item] else { continue }
            let newScreenY = cell.frame.minY - newOffsetY
            let deltaY = oldScreenY - newScreenY
            guard abs(deltaY) > 0.75, abs(deltaY) < maxShift else { continue }
            applyVerticalGlide(to: cell, fromDeltaY: deltaY)
        }

        // 2. If clamping shifted the toggled card itself (e.g. bottom-clamp on
        //    collapse), glide the card together with its neighbors.
        let newTargetScreenMinY = targetCell.frame.minY - newOffsetY
        let rawTargetDeltaY = oldTargetFrame.minY - newTargetScreenMinY
        let targetDeltaY = (abs(rawTargetDeltaY) > 0.75 && abs(rawTargetDeltaY) < maxShift) ? rawTargetDeltaY : 0.0
        if targetDeltaY != 0.0 {
            applyVerticalGlide(to: targetCell, fromDeltaY: targetDeltaY)
        } else {
            clearSlideAnimations(on: targetCell.layer)
        }

        let boundsInfo = cardHorizontalBounds(cellWidth: targetCell.bounds.width, maxContentWidth: maxContentWidth)
        nextToken &+= 1
        let token = nextToken

        // 3. Reveal or tuck the card body in exact 120Hz spring lockstep with the neighbors.
        if heightDelta > 0 {
            let maskLayer = CALayer()
            maskLayer.name = maskLayerName
            maskLayer.backgroundColor = UIColor.black.cgColor
            maskLayer.cornerRadius = min(cardCornerRadius, min(oldHeight, newHeight) * 0.5, boundsInfo.width * 0.5)
            maskLayer.cornerCurve = .continuous
            maskLayer.anchorPoint = CGPoint(x: 0.5, y: 0.0)
            maskLayer.position = CGPoint(x: targetCell.bounds.width * 0.5, y: 0.0)
            maskLayer.bounds = CGRect(x: 0, y: 0, width: boundsInfo.width, height: newHeight)
            targetCell.layer.mask = maskLayer

            let heightSpring = makeSilkySpring(keyPath: "bounds.size.height")
            heightSpring.fromValue = oldHeight
            heightSpring.toValue = newHeight
            maskLayer.add(heightSpring, forKey: "nagramCardFoldMaskHeight")

            registerCleanup(
                in: collectionView,
                token: token,
                duration: heightSpring.settlingDuration + 0.04,
                maskedCell: targetCell,
                maskLayer: maskLayer,
                overlayContainer: nil
            )
        } else if let oldSnap = snapshot.targetSnapshot {
            let cellWidth = targetCell.bounds.width
            let overlap = min(cardCornerRadius, newHeight * 0.4)
            let topOffset = max(0.0, newHeight - overlap)
            let startContainerHeight = max(1.0, oldHeight - topOffset)
            let endContainerHeight = max(1.0, newHeight - topOffset)

            let overlay = UIView()
            overlay.backgroundColor = .clear
            overlay.isUserInteractionEnabled = false
            overlay.clipsToBounds = true
            overlay.layer.zPosition = -1
            overlay.layer.cornerRadius = min(cardCornerRadius, endContainerHeight, boundsInfo.width * 0.5)
            overlay.layer.cornerCurve = .continuous
            overlay.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            overlay.layer.anchorPoint = CGPoint(x: 0.5, y: 0.0)
            overlay.layer.position = CGPoint(
                x: targetCell.frame.minX + cellWidth * 0.5,
                y: targetCell.frame.minY + topOffset
            )
            overlay.layer.bounds = CGRect(x: 0, y: 0, width: boundsInfo.width, height: endContainerHeight)

            oldSnap.frame = CGRect(
                x: -boundsInfo.inset,
                y: -topOffset,
                width: cellWidth,
                height: oldHeight
            )
            overlay.addSubview(oldSnap)
            collectionView.addSubview(overlay)

            let heightSpring = makeSilkySpring(keyPath: "bounds.size.height")
            heightSpring.fromValue = startContainerHeight
            heightSpring.toValue = endContainerHeight
            overlay.layer.add(heightSpring, forKey: "nagramCardFoldOverlayHeight")

            if targetDeltaY != 0.0 {
                let shiftSpring = makeSilkySpring(keyPath: "transform.translation.y")
                shiftSpring.fromValue = targetDeltaY
                shiftSpring.toValue = 0.0
                overlay.layer.add(shiftSpring, forKey: "nagramCardFoldTranslateY")
            }

            let tuckY = -min((oldHeight - newHeight) * 0.16, 26.0)
            let tuckSpring = makeSilkySpring(keyPath: "transform.translation.y")
            tuckSpring.fromValue = 0.0
            tuckSpring.toValue = tuckY
            oldSnap.layer.transform = CATransform3DMakeTranslation(0, tuckY, 0)
            oldSnap.layer.add(tuckSpring, forKey: "nagramCardFoldTuckY")

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1.0
            fade.toValue = 0.0
            fade.duration = 0.28
            fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            overlay.layer.opacity = 0.0
            overlay.layer.add(fade, forKey: "nagramCardFoldOpacity")

            registerCleanup(
                in: collectionView,
                token: token,
                duration: max(heightSpring.settlingDuration, 0.30) + 0.04,
                maskedCell: nil,
                maskLayer: nil,
                overlayContainer: overlay
            )
        }
    }

    private static func cardHorizontalBounds(cellWidth: CGFloat, maxContentWidth: CGFloat) -> (inset: CGFloat, width: CGFloat) {
        let available = max(1.0, cellWidth - 32.0)
        let cardWidth = maxContentWidth > 0 ? min(available, maxContentWidth) : available
        let maskWidth = min(cellWidth, cardWidth + 1.0)
        let inset = max(0.0, (cellWidth - maskWidth) * 0.5)
        return (inset, maskWidth)
    }

    private static func makeSilkySpring(keyPath: String) -> CASpringAnimation {
        // Matches `NagramToolGroupMotion` (zeta = 1.0, zero overshoot, ~0.36s settle at 120Hz).
        let spring = CASpringAnimation(keyPath: keyPath)
        spring.mass = 1.0
        spring.stiffness = 256.0
        spring.damping = 32.0
        spring.duration = spring.settlingDuration
        spring.fillMode = .backwards
        spring.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        return spring
    }

    private static func clearSlideAnimations(on layer: CALayer) {
        for key in animationKeys { layer.removeAnimation(forKey: key) }
        layer.removeAnimation(forKey: "nagramToolFoldTranslateY")
    }

    private static func applyVerticalGlide(
        to cell: UICollectionViewCell,
        fromDeltaY deltaY: CGFloat,
        beginMediaTime: CFTimeInterval? = nil
    ) {
        let layer = cell.layer
        clearSlideAnimations(on: layer)

        let spring = makeSilkySpring(keyPath: "transform.translation.y")
        spring.fromValue = deltaY
        spring.toValue = 0.0
        if let beginMediaTime {
            let localBegin = layer.convertTime(beginMediaTime, from: nil)
            if localBegin.isFinite && localBegin > 0 {
                spring.beginTime = localBegin
            }
        }
        layer.add(spring, forKey: "nagramCardFoldTranslateY")
    }

    private static func registerCleanup(
        in collectionView: UICollectionView,
        token: UInt64,
        duration: CFTimeInterval,
        maskedCell: UICollectionViewCell?,
        maskLayer: CALayer?,
        overlayContainer: UIView?
    ) {
        let state = ActiveState(
            token: token,
            maskedCell: maskedCell,
            maskLayer: maskLayer,
            overlayContainer: overlayContainer
        )
        objc_setAssociatedObject(collectionView, &activeStateKey, state, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        let delayNs = UInt64(max(0.25, min(duration, 1.2)) * 1_000_000_000)
        state.cleanupTask = Task { @MainActor [weak collectionView] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, let collectionView else { return }
            if let current = objc_getAssociatedObject(collectionView, &activeStateKey) as? ActiveState,
               current.token == token {
                current.tearDown()
                objc_setAssociatedObject(collectionView, &activeStateKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            }
        }
    }
}
