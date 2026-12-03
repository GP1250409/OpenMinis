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
        "nagramSendPosY",
        "nagramSendPosX",
        "nagramSendScale",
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

        // Relative presentation-only spring transforms: the model layer stays at
        // identity / opacity 1.0, so UICollectionView layout, self-sizing, and
        // concurrent keyboard dismissal remain 100% consistent with zero ghosting.
        let posY = CASpringAnimation(keyPath: "transform.translation.y")
        posY.fromValue = 44.0
        posY.toValue = 0.0
        posY.mass = 1.0
        posY.stiffness = 300.0
        posY.damping = 26.0
        posY.duration = posY.settlingDuration
        layer.add(posY, forKey: "nagramSendPosY")

        let posX = CASpringAnimation(keyPath: "transform.translation.x")
        posX.fromValue = -10.0
        posX.toValue = 0.0
        posX.mass = 1.0
        posX.stiffness = 400.0
        posX.damping = 40.0
        posX.duration = posX.settlingDuration
        layer.add(posX, forKey: "nagramSendPosX")

        let scale = CASpringAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.94
        scale.toValue = 1.0
        scale.mass = 1.0
        scale.stiffness = 380.0
        scale.damping = 32.0
        scale.duration = scale.settlingDuration
        layer.add(scale, forKey: "nagramSendScale")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.14
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "nagramSendOpacity")

        let hold = min(max(posY.settlingDuration, 0.36), 0.58)
        DispatchQueue.main.asyncAfter(deadline: .now() + hold) {
            claim.end()
        }
    }

    private func applyAssistantReveal(to cell: UICollectionViewCell) {
        Self.clearAnimations(on: cell)
        let layer = cell.layer
        let startTime = layer.convertTime(CACurrentMediaTime(), from: nil) + 0.09

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.beginTime = startTime
        fade.duration = 0.20
        fade.fillMode = .backwards
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "nagramSendOpacity")

        let slide = CASpringAnimation(keyPath: "transform.translation.y")
        slide.fromValue = 10.0
        slide.toValue = 0.0
        slide.mass = 1.0
        slide.stiffness = 320.0
        slide.damping = 30.0
        slide.beginTime = startTime
        slide.duration = slide.settlingDuration
        slide.fillMode = .backwards
        layer.add(slide, forKey: "nagramSendPosY")
    }
}
