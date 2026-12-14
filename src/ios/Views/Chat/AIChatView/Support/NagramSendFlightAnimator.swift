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
