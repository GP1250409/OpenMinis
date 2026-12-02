//
//  NagramSendFlightAnimator.swift
//  Minis-mod — Nagram-iOS spring message send transition
//
//  Faithful port of Nagram's `ChatMessageTransitionNode.swift` `.spring` flight:
//    - Vertical spring:   stiffness = 300.0, damping = 26.0 (ζ ≈ 0.75, ~0.50s)
//    - Horizontal spring: stiffness = 400.0, damping = 40.0 (ζ = 1.00, ~0.25s)
//    - 2-phase scale dip: 1.0 → 0.90 (first 30%) → 1.0 (k = 400, c = 40)
//    - 120Hz ProMotion frame-rate lock via `NagramFrameRateBoost`
//

import SwiftUI
import UIKit

@MainActor
final class NagramSendFlightAnimator {
    static let shared = NagramSendFlightAnimator()

    private var lastComposerWindowRect: CGRect = .zero
    private var activeFlightView: UIView?
    private var flightGeneration: Int = 0

    private init() {}

    func updateComposerRect(_ rect: CGRect) {
        guard rect.width > 40, rect.height > 24 else { return }
        lastComposerWindowRect = rect
    }

    func launchFlight(text: String) {
        guard LiquidGlassLegacySettings.springSendEnabledNow,
              !UIAccessibility.isReduceMotionEnabled else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let window = activeKeyWindow() else { return }

        let composerRect: CGRect
        if lastComposerWindowRect.width > 40 && lastComposerWindowRect.height > 24 {
            composerRect = lastComposerWindowRect
        } else {
            let w = window.bounds.width
            let h = window.bounds.height
            composerRect = CGRect(x: 12, y: h - window.safeAreaInsets.bottom - 96, width: w - 24, height: 84)
        }

        // Clean up any superseded flight immediately.
        activeFlightView?.removeFromSuperview()
        activeFlightView = nil
        flightGeneration &+= 1
        let gen = flightGeneration

        // Build a lightweight bubble matching `ChatMessageRow.userRow` geometry & active theme.
        let maxBubbleW = max(140, min(window.bounds.width - 92, 320))
        let displaySnippet = trimmed.count > 260 ? String(trimmed.prefix(260)) + "…" : trimmed
        let font = UIFont.systemFont(ofSize: FontSettings.shared.scaledMessage(16.5))

        let label = UILabel()
        label.text = displaySnippet
        label.font = font
        label.numberOfLines = 4
        label.lineBreakMode = .byTruncatingTail
        label.textColor = UIColor(ChatColors.userBubbleTextColor)

        let measured = label.sizeThatFits(CGSize(width: maxBubbleW - 28, height: 112))
        let bubbleSize = CGSize(
            width: min(maxBubbleW, max(54, ceil(measured.width) + 28)),
            height: min(124, max(40, ceil(measured.height) + 20))
        )

        let bubbleView = UIView(frame: CGRect(origin: .zero, size: bubbleSize))
        bubbleView.isUserInteractionEnabled = false
        bubbleView.layer.cornerRadius = 18
        bubbleView.layer.cornerCurve = .circular
        bubbleView.clipsToBounds = true

        let traits = window.traitCollection
        let gradientColors = ChatColors.userBubbleGradientColors.map { UIColor($0).resolvedColor(with: traits) }
        if gradientColors.count >= 2 && ChatColors.hasCustomUserBubbleAppearance {
            let grad = CAGradientLayer()
            grad.frame = bubbleView.bounds
            grad.colors = gradientColors.map(\.cgColor)
            grad.startPoint = CGPoint(x: 0, y: 0)
            grad.endPoint = CGPoint(x: 1, y: 1)
            bubbleView.layer.insertSublayer(grad, at: 0)
        } else {
            let isDark = traits.userInterfaceStyle == .dark
            bubbleView.backgroundColor = ChatColors.hasCustomUserBubbleAppearance
                ? UIColor(ChatColors.userBubble).resolvedColor(with: traits)
                : (isDark
                   ? UIColor(red: 44/255.0, green: 44/255.0, blue: 46/255.0, alpha: 0.94)
                   : UIColor(red: 242/255.0, green: 242/255.0, blue: 247/255.0, alpha: 0.94))
        }

        // Subtle glass top rim for visual continuity.
        bubbleView.layer.borderWidth = 0.75
        bubbleView.layer.borderColor = UIColor.white.withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.24 : 0.55).cgColor

        label.frame = CGRect(x: 14, y: 10, width: bubbleSize.width - 28, height: bubbleSize.height - 20)
        bubbleView.addSubview(label)

        // Start inside composer text area; land right-aligned just above composer top.
        let startCenter = CGPoint(
            x: min(composerRect.maxX - bubbleSize.width / 2 - 16, composerRect.minX + 20 + bubbleSize.width / 2),
            y: composerRect.minY + min(composerRect.height * 0.42, 34)
        )
        let endCenter = CGPoint(
            x: window.bounds.width - 16 - bubbleSize.width / 2,
            y: max(window.safeAreaInsets.top + 88, composerRect.minY - 18 - bubbleSize.height / 2)
        )

        bubbleView.center = endCenter
        window.addSubview(bubbleView)
        activeFlightView = bubbleView

        let claim = NagramFrameRateBoost.shared.claim(screen: window.windowScene?.screen)

        // 1) Vertical spring: exact Nagram `k = 300, c = 26` (ζ ≈ 0.75).
        let posY = CASpringAnimation(keyPath: "position.y")
        posY.fromValue = startCenter.y
        posY.toValue = endCenter.y
        posY.mass = 1.0
        posY.stiffness = 300.0
        posY.damping = 26.0
        posY.duration = posY.settlingDuration
        bubbleView.layer.add(posY, forKey: "nagramSendPosY")

        // 2) Horizontal spring: exact Nagram `k = 400, c = 40` (ζ = 1.0).
        let posX = CASpringAnimation(keyPath: "position.x")
        posX.fromValue = startCenter.x
        posX.toValue = endCenter.x
        posX.mass = 1.0
        posX.stiffness = 400.0
        posX.damping = 40.0
        posX.duration = posX.settlingDuration
        bubbleView.layer.add(posX, forKey: "nagramSendPosX")

        // 3) 2-phase scale dip (`1.0 → 0.90` over first 30%, spring back to `1.0` with `k = 400, c = 40`).
        let scaleDip = CAKeyframeAnimation(keyPath: "transform.scale")
        scaleDip.values = [0.96, 0.90, 1.02, 1.0]
        scaleDip.keyTimes = [0.0, 0.28, 0.72, 1.0]
        scaleDip.duration = 0.34
        scaleDip.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeOut)
        ]
        bubbleView.layer.add(scaleDip, forKey: "nagramSendScale")

        // 4) Smooth opacity handoff into the settled CollectionView cell.
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.85, 1.0, 1.0, 0.0]
        fade.keyTimes = [0.0, 0.14, 0.62, 1.0]
        fade.duration = 0.34
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        bubbleView.layer.add(fade, forKey: "nagramSendOpacity")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self, weak bubbleView] in
            claim.end()
            guard let self, self.flightGeneration == gen else { return }
            bubbleView?.removeFromSuperview()
            if self.activeFlightView === bubbleView {
                self.activeFlightView = nil
            }
        }
    }

    private func activeKeyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first
    }
}
