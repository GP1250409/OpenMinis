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
        spring.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        layer.add(spring, forKey: "nagramSendTransform")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.14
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
        spring.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        return spring
    }

    private static func applyVerticalGlide(to cell: UICollectionViewCell, fromDeltaY deltaY: CGFloat) {
        let layer = cell.layer
        for key in animationKeys { layer.removeAnimation(forKey: key) }

        let spring = makeSilkySpring(keyPath: "transform.translation.y")
        spring.fromValue = deltaY
        spring.toValue = 0.0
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
        fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        if delay > 0 {
            fade.beginTime = beginTime
            fade.fillMode = .backwards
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
