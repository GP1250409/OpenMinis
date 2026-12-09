//
//  MinisToast.swift
//  Minis - markdown renderer module (Views/Chat/Markdown)
//
//  App-wide one-shot toast ("Saved", "Table copied", ...). Not markdown
//  specific: screens outside this module call it too. It lives here because
//  it was born in SelectableMarkdownView.swift (the table copy actions were
//  its first user); it can move to a shared UI folder without other changes.
//
//  Module map and conventions: Bridge/SelectableMarkdownView.swift.
//

import AVFoundation
import Combine
import CoreText
import Photos
import SwiftUI
import UIKit

// MARK: - MinisToast

/// [T-toast-feedback] Lightweight, self-dismissing toast for one-shot action
/// feedback ("Saved", "Table copied", …). Window-level so it works from both
/// SwiftUI screens and UIKit views (e.g. the markdown table copy actions,
/// which run in a UILabel subclass with no SwiftUI context). Mirrors the
/// capsule style FileBrowserView already uses for its "Copied" toast.
enum MinisToast {
    /// Show a toast with an already-localized message. Safe from any thread.
    /// `systemImage` sets the leading icon (default: success checkmark); pass an
    /// error glyph like "exclamationmark.triangle.fill" for failures.
    static func show(_ message: String, duration: TimeInterval = 1.6,
                     systemImage: String = "checkmark.circle.fill") {
        if Thread.isMainThread {
            present(message, duration: duration, systemImage: systemImage)
        } else {
            DispatchQueue.main.async { present(message, duration: duration, systemImage: systemImage) }
        }
    }

    private static func present(_ message: String, duration: TimeInterval,
                                systemImage: String = "checkmark.circle.fill") {
        guard let window = keyWindow() else { return }

        let usesLegacyGlass = LiquidGlassLegacySettings.isEnabledNow

        let label = UILabel()
        label.text = message
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = usesLegacyGlass ? ChatColors.primaryTextUIColor : .white
        // Wraps instead of truncating: a hint that names where to find a
        // setting is useless cut off. Short messages still take one line.
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false

        let check = UIImageView(image: UIImage(systemName: systemImage))
        check.tintColor = usesLegacyGlass ? ChatColors.primaryTextUIColor : .white
        check.contentMode = .scaleAspectFit
        check.translatesAutoresizingMaskIntoConstraints = false

        let capsule = GlassToastCapsuleView()
        capsule.layer.cornerRadius = 18
        capsule.layer.cornerCurve = .continuous
        capsule.translatesAutoresizingMaskIntoConstraints = false
        capsule.alpha = 0

        if usesLegacyGlass {
            let reduceTransparency = UIAccessibility.isReduceTransparencyEnabled
            capsule.backgroundColor = .clear
            capsule.layer.shadowColor = UIColor.black.cgColor
            capsule.layer.shadowOpacity = 0.16
            capsule.layer.shadowRadius = 12
            capsule.layer.shadowOffset = CGSize(width: 0, height: 4)
            capsule.updatesShadowPath = true

            if reduceTransparency {
                capsule.backgroundColor = UIColor { traits in
                    if let themed = ChatThemeStore.current {
                        return (traits.userInterfaceStyle == .dark ? themed.secondaryBg.dark : themed.background.light)
                    }
                    return traits.userInterfaceStyle == .dark
                        ? .secondarySystemBackground
                        : .systemBackground
                }
                capsule.layer.borderWidth = 0.75
                capsule.layer.borderColor = ChatColors.dividerUIColor.cgColor
            } else {
                let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
                blur.layer.cornerRadius = 18
                blur.layer.cornerCurve = .continuous
                blur.clipsToBounds = true
                blur.layer.borderWidth = 0.85
                blur.layer.borderColor = UIColor { traits in
                    traits.userInterfaceStyle == .dark
                        ? UIColor(white: 1, alpha: 0.30)
                        : UIColor(white: 1, alpha: 0.85)
                }.cgColor
                blur.translatesAutoresizingMaskIntoConstraints = false
                capsule.addSubview(blur)
                NSLayoutConstraint.activate([
                    blur.topAnchor.constraint(equalTo: capsule.topAnchor),
                    blur.bottomAnchor.constraint(equalTo: capsule.bottomAnchor),
                    blur.leadingAnchor.constraint(equalTo: capsule.leadingAnchor),
                    blur.trailingAnchor.constraint(equalTo: capsule.trailingAnchor),
                ])

                // Subtle outer dark hairline in light mode so white specular rim
                // stays crisp over pure white chat/list backgrounds.
                let outerHairline = UIView()
                outerHairline.isUserInteractionEnabled = false
                outerHairline.backgroundColor = .clear
                outerHairline.layer.cornerRadius = 18
                outerHairline.layer.cornerCurve = .continuous
                outerHairline.layer.borderWidth = 0.5
                outerHairline.layer.borderColor = UIColor { traits in
                    traits.userInterfaceStyle == .dark
                        ? .clear
                        : UIColor(white: 0, alpha: 0.08)
                }.cgColor
                outerHairline.translatesAutoresizingMaskIntoConstraints = false
                capsule.addSubview(outerHairline)
                NSLayoutConstraint.activate([
                    outerHairline.topAnchor.constraint(equalTo: capsule.topAnchor),
                    outerHairline.bottomAnchor.constraint(equalTo: capsule.bottomAnchor),
                    outerHairline.leadingAnchor.constraint(equalTo: capsule.leadingAnchor),
                    outerHairline.trailingAnchor.constraint(equalTo: capsule.trailingAnchor),
                ])
            }
        } else {
            capsule.backgroundColor = UIColor.black.withAlphaComponent(0.8)
        }

        capsule.addSubview(check)
        capsule.addSubview(label)
        window.addSubview(capsule)

        NSLayoutConstraint.activate([
            check.leadingAnchor.constraint(equalTo: capsule.leadingAnchor, constant: 16),
            check.centerYAnchor.constraint(equalTo: capsule.centerYAnchor),
            check.widthAnchor.constraint(equalToConstant: 16),
            check.heightAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: check.trailingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: capsule.trailingAnchor, constant: -16),
            label.topAnchor.constraint(equalTo: capsule.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: capsule.bottomAnchor, constant: -10),
            capsule.centerXAnchor.constraint(equalTo: window.centerXAnchor),
            capsule.bottomAnchor.constraint(equalTo: window.safeAreaLayoutGuide.bottomAnchor, constant: -48),
            capsule.leadingAnchor.constraint(greaterThanOrEqualTo: window.leadingAnchor, constant: 24),
            capsule.trailingAnchor.constraint(lessThanOrEqualTo: window.trailingAnchor, constant: -24),
        ])

        UIView.animate(withDuration: 0.25) { capsule.alpha = 1 }
        UIView.animate(withDuration: 0.3, delay: duration, options: [.curveEaseIn]) {
            capsule.alpha = 0
        } completion: { _ in
            capsule.removeFromSuperview()
        }
    }

    private static func keyWindow() -> UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
        return windows.first { $0.isKeyWindow } ?? windows.first
    }
}

private final class GlassToastCapsuleView: UIView {
    var updatesShadowPath: Bool = false

    override func layoutSubviews() {
        super.layoutSubviews()
        if updatesShadowPath {
            layer.shadowPath = UIBezierPath(
                roundedRect: bounds,
                cornerRadius: min(18, min(bounds.width, bounds.height) / 2)
            ).cgPath
        }
    }
}
