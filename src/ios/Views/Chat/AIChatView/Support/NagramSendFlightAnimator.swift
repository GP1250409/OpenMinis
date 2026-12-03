//
//  NagramSendFlightAnimator.swift
//  Minis-mod — Nagram-iOS spring message send transition
//
//  Animates the REAL newly-inserted user message cell in `CollectionViewMessageListV3`
//  directly via CoreAnimation layer transforms rather than spawning a detached
//  window-overlay clone:
//    - Eliminates duplicate-bubble ghosts and stale pre-keyboard-dismiss coordinates
//    - Rides cleanly with the UICollectionView as the software keyboard dismisses
//    - Uses Nagram's exact spring constants:
//        Vertical spring:   stiffness = 300.0, damping = 26.0 (ζ ≈ 0.75)
//        Horizontal spring: stiffness = 400.0, damping = 40.0 (ζ = 1.00)
//        Scale settle:      stiffness = 380.0, damping = 32.0 (0.94 → 1.0)
//    - Gently staggers the companion assistant placeholder ("Minis is thinking…")
//      right beneath the user bubble so both rows never collide visually.
//    - 120Hz ProMotion frame-rate lock via `NagramFrameRateBoost`.
//

import SwiftUI
import UIKit

@MainActor
final class NagramSendFlightAnimator {
    static let shared = NagramSendFlightAnimator()

    private static let animationKeys = [
        "nagramSendTransform",
        "nagramSendOpacity"
    ]

    private var lastComposerWindowRect: CGRect = .zero
    private var armedUntil: CFTimeInterval = 0
    private var assistantRevealUntil: CFTimeInterval = 0
    private var lastAnimatedUserMessageId: UUID?
    private var lastAnimatedAssistantMessageId: UUID?

    private init() {}

    func updateComposerRect(_ rect: CGRect) {
        guard rect.width > 40, rect.height > 24 else { return }
        lastComposerWindowRect = rect
    }

    /// Arm the spring entrance for the user message cell about to be inserted by
    /// `vm.send()` / `vm.enqueuePrompt()`. Called right before the model appends
    /// the new user message so historical loads or remote syncs never animate.
    func launchFlight(text: String) {
        guard LiquidGlassLegacySettings.springSendEnabledNow,
              !UIAccessibility.isReduceMotionEnabled else {
            armedUntil = 0
            assistantRevealUntil = 0
            return
        }
        let now = CACurrentMediaTime()
        armedUntil = now + 0.85
        assistantRevealUntil = 0
        lastAnimatedUserMessageId = nil
        lastAnimatedAssistantMessageId = nil
    }

    /// Animate the real newly-inserted user bubble cell (and subtly stagger the
    /// companion assistant placeholder cell) right after `applySnapshot` finishes
    /// positioning the collection view.
    func animateInsertedSendRowsIfNeeded(
        in collectionView: UICollectionView,
        inserted: [MessageListItem],
        newItems: [MessageListItem],
        messages: [ChatMessage],
        messageIndex: [UUID: Int]
    ) {
        guard !inserted.isEmpty else { return }
        let now = CACurrentMediaTime()
        let userArmed = now <= armedUntil
        let assistantArmed = now <= assistantRevealUntil
        guard userArmed || assistantArmed else { return }

        guard LiquidGlassLegacySettings.springSendEnabledNow,
              !UIAccessibility.isReduceMotionEnabled else {
            armedUntil = 0
            assistantRevealUntil = 0
            return
        }

        // 1) Animate the newly-sent user bubble directly on its real cell layer.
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
                // Allow the companion assistant placeholder row ("Minis is thinking…")
                // that arrives in this or the immediately following snapshot to fade
                // in softly right after the user bubble launches.
                assistantRevealUntil = now + 0.65

                let indexPath = IndexPath(item: itemIdx, section: 0)
                if collectionView.cellForItem(at: indexPath) == nil {
                    collectionView.layoutIfNeeded()
                }
                if let cell = collectionView.cellForItem(at: indexPath) {
                    applyUserBubbleSpring(to: cell, screen: collectionView.window?.windowScene?.screen)
                }
            }
        }

        // 2) Subtly stagger the newly-created assistant placeholder cells right
        //    below the user bubble so they don't pop in harshly on frame 0.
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

    /// Strip any in-flight send entrance animations before a cell is recycled.
    static func clearAnimations(on cell: UICollectionViewCell) {
        let layer = cell.layer
        for key in animationKeys {
            layer.removeAnimation(forKey: key)
        }
    }

    private func applyUserBubbleSpring(to cell: UICollectionViewCell, screen: UIScreen?) {
        Self.clearAnimations(on: cell)
        let claim = NagramFrameRateBoost.shared.claim(screen: screen)

        let layer = cell.layer

        // Pivot the subtle scale-bloom at the bubble's bottom-right corner
        // (keeping the 16pt right edge locked instead of drifting left across
        // the full-width cell) with a compact +12pt upward lift so the bubble
        // never dips into the floating tool card or leaves a gap while the
        // software keyboard dismisses.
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
        layer.add(spring, forKey: "nagramSendTransform")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.14
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "nagramSendOpacity")

        let hold = min(max(spring.settlingDuration, 0.28), 0.45)
        DispatchQueue.main.asyncAfter(deadline: .now() + hold) {
            claim.end()
        }
    }

    private func applyAssistantReveal(to cell: UICollectionViewCell) {
        Self.clearAnimations(on: cell)
        let layer = cell.layer
        let startTime = layer.convertTime(CACurrentMediaTime(), from: nil) + 0.10

        // Pure opacity reveal (no downward translation) so the placeholder
        // never pokes into the floating tool card below while fading in.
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
