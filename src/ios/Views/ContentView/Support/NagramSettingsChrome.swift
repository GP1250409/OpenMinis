//
//  NagramSettingsChrome.swift
//  Minis-mod — Full-Screen Nagram Settings Chrome & System-Scale Iconography
//
//  Complements `NagramGroupedListStyle.swift` (26pt continuous grouped cards,
//  52pt min row height, 16pt side inset, 24pt section spacing) by providing:
//    1. `NagramSettingsIconBadge` / `NagramSettingsAssetIconBadge`: 29×29pt
//       continuous rounded-rectangle icon badges matching iOS System Settings
//       (29×29pt) and Nagram Settings (30×30pt), replacing the tiny 21×21pt
//       circles across Settings and secondary settings screens.
//    2. `NagramSettingsChrome`: installs a transparent navigation bar with the
//       Nagram Option-A top `NagramEdgeEffectUIView` feather veil directly on
//       `SettingsSheet`'s enclosing `UINavigationController`, automatically
//       covering the root Settings screen and every pushed secondary/tertiary
//       settings page without per-page boilerplate or duplicate cell swizzles.
//

import ObjectiveC
import SwiftUI
import UIKit

// MARK: - Settings Iconography Metrics

// BEGIN NagramSettingsIconMetrics
enum NagramSettingsIconMetrics {
    /// Leading icon badge size matching iOS System Settings (29×29pt; Nagram 30×30pt).
    static let badgeSize: CGFloat = 29.0
    /// Continuous corner radius for the 29×29pt rounded-rectangle icon badge.
    static let badgeCornerRadius: CGFloat = 7.5
    /// Default SF Symbol point size inside the 29×29pt icon badge.
    static let symbolPointSize: CGFloat = 15.0
    /// Default asset glyph size inside the 29×29pt icon badge.
    static let assetGlyphSize: CGFloat = 16.0
    /// Diameter of the unified `<` circular glass back capsule in settings nav bars,
    /// matching Nagram-iOS and `LiquidGlassNavBarMetrics.toolbarCapsuleDiameter` (44pt).
    static let backCapsuleDiameter: CGFloat = LiquidGlassNavBarMetrics.toolbarCapsuleDiameter
}
// END NagramSettingsIconMetrics

// MARK: - System-Settings-Scale Icon Badges (29×29pt)

/// Unified 29×29pt continuous rounded-rectangle icon badge matching iOS System
/// Settings and Nagram Settings iconography.
struct NagramSettingsIconBadge: View {
    let systemName: String
    let color: Color
    var symbolSize: CGFloat = NagramSettingsIconMetrics.symbolPointSize

    var body: some View {
        ZStack {
            RoundedRectangle(
                cornerRadius: NagramSettingsIconMetrics.badgeCornerRadius,
                style: .continuous
            )
            .fill(color.gradient)
            Image(systemName: systemName)
                .font(.system(size: symbolSize, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(
            width: NagramSettingsIconMetrics.badgeSize,
            height: NagramSettingsIconMetrics.badgeSize
        )
    }
}

/// Asset-image variant for settings rows whose glyph comes from the asset catalog
/// (e.g. template icons such as `"ThinkingIcon"`).
struct NagramSettingsAssetIconBadge: View {
    let assetName: String
    let color: Color
    var glyphSize: CGFloat = NagramSettingsIconMetrics.assetGlyphSize

    var body: some View {
        ZStack {
            RoundedRectangle(
                cornerRadius: NagramSettingsIconMetrics.badgeCornerRadius,
                style: .continuous
            )
            .fill(color.gradient)
            Image(assetName)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .foregroundStyle(.white)
                .frame(width: glyphSize, height: glyphSize)
        }
        .frame(
            width: NagramSettingsIconMetrics.badgeSize,
            height: NagramSettingsIconMetrics.badgeSize
        )
    }
}

// MARK: - Full-Screen Settings Top Chrome (NavigationStack Root + All Secondary Screens)

/// Applied to `SettingsSheet`'s root `NavigationStack`.
/// On iOS 16–25 when legacy Liquid Glass is active, makes the settings
/// navigation bar transparent and installs a Nagram Option-A top feathered
/// `NagramEdgeEffectUIView` directly beneath `navigationBar`, so scrolling
/// grouped cards glide softly beneath the title bar across both Settings and
/// every pushed secondary settings page. Grouped card geometry (26pt corners,
/// 52pt min row height, 16pt inset, 24pt section spacing) is owned centrally
/// by `NagramGroupedListStyle.swift`.
struct NagramSettingsChrome: ViewModifier {
    var installsTopFeather: Bool = true
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var usesLegacyGlassNavFeather: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassEnabled
    }

    func body(content: Content) -> some View {
        let _ = colorScheme
        let _ = reduceTransparency
        content
            .background(
                NagramSettingsNavBackdropInstaller(
                    enabled: usesLegacyGlassNavFeather,
                    installsTopFeather: installsTopFeather
                )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            )
    }
}

private struct NagramSettingsNavBackdropInstaller: UIViewRepresentable {
    let enabled: Bool
    let installsTopFeather: Bool

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.styleEnabled = enabled
        view.installsTopFeather = installsTopFeather
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.styleEnabled = enabled
        uiView.installsTopFeather = installsTopFeather
        uiView.syncAttachment()
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.detach()
    }

    final class ProbeView: UIView {
        var styleEnabled: Bool = true
        var installsTopFeather: Bool = true
        private weak var attachedNav: UINavigationController?
        private var attachment: NagramSettingsNavBackdropAttachment?
        private var pendingRetryToken: Int = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                detach()
            } else {
                syncAttachment()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if window != nil && attachedNav == nil {
                syncAttachment()
            }
        }

        func syncAttachment() {
            guard window != nil else { return }
            guard let nav = findNavigationController() else {
                scheduleDiscoveryRetries()
                return
            }
            pendingRetryToken &+= 1
            if attachedNav !== nav {
                detach()
                attachedNav = nav
                attachment = NagramSettingsNavBackdropAttachment(
                    nav: nav,
                    enabled: styleEnabled,
                    installsTopFeather: installsTopFeather
                )
            } else {
                attachment?.apply(enabled: styleEnabled)
            }
        }

        private func scheduleDiscoveryRetries() {
            pendingRetryToken &+= 1
            let token = pendingRetryToken
            let delays: [TimeInterval] = [0.0, 0.05, 0.15]
            for delay in delays {
                let work: @Sendable () -> Void = { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.pendingRetryToken == token, self.window != nil else { return }
                        if let nav = self.findNavigationController() {
                            self.pendingRetryToken &+= 1
                            if self.attachedNav !== nav {
                                self.detach()
                                self.attachedNav = nav
                                self.attachment = NagramSettingsNavBackdropAttachment(
                                    nav: nav,
                                    enabled: self.styleEnabled,
                                    installsTopFeather: self.installsTopFeather
                                )
                            } else {
                                self.attachment?.apply(enabled: self.styleEnabled)
                            }
                        }
                    }
                }
                if delay == 0.0 {
                    DispatchQueue.main.async(execute: work)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
                }
            }
        }

        func detach() {
            pendingRetryToken &+= 1
            attachment?.teardown()
            attachment = nil
            attachedNav = nil
        }

        /// Resolves `SettingsSheet` or modal sheet's `UINavigationController`
        /// whether this probe sits inside the stack (walk up responder chain,
        /// stopping at any modal presentation boundary) OR on the outer
        /// `NavigationStack` wrapper (walk down the hosting `UIViewController`'s
        /// `children` via BFS so the probe stays alive across every push & pop).
        private func findNavigationController() -> UINavigationController? {
            var firstHostVC: UIViewController?
            var responder: UIResponder? = next
            while let current = responder {
                if let nav = current as? UINavigationController {
                    return nav
                }
                if let vc = current as? UIViewController {
                    if let nav = vc.navigationController {
                        return nav
                    }
                    if firstHostVC == nil {
                        firstHostVC = vc
                    }
                    if vc.presentingViewController != nil {
                        break
                    }
                }
                responder = current.next
            }
            if let host = firstHostVC {
                return Self.findDescendantNavigationController(in: host)
            }
            return nil
        }

        private static func findDescendantNavigationController(in root: UIViewController) -> UINavigationController? {
            var queue: [UIViewController] = root.children
            var index = 0
            while index < queue.count {
                let vc = queue[index]
                index += 1
                if let nav = vc as? UINavigationController {
                    return nav
                }
                if !vc.children.isEmpty {
                    queue.append(contentsOf: vc.children)
                }
            }
            return nil
        }
    }
}

// MARK: - Unified Circular Glass Back Button (All Pushed Settings Pages)

/// Pure-UIKit 44×44pt circular Liquid Glass `<` back button for all pushed
/// secondary/tertiary screens inside `SettingsSheet`'s `NavigationStack` on
/// iOS 16–25. Replaces the legacy `< Settings` / `< Providers` blue text back
/// button with a clean Nagram-style `<` glass circle matching home/chat/Nagram
/// 44pt capsules with spring lift feedback.
final class NagramSettingsBackCapsuleButton: UIControl {
    private let glassView = NagramGlassUIView()
    private let chevronView = UIImageView()
    private var touchAnimator: NagramTouchAnimator?
    private nonisolated(unsafe) var themeObserver: NSObjectProtocol?
    private let onTap: () -> Void

    init(onTap: @escaping () -> Void) {
        self.onTap = onTap
        let d = NagramSettingsIconMetrics.backCapsuleDiameter
        super.init(frame: CGRect(x: 0, y: 0, width: d, height: d))

        backgroundColor = .clear
        clipsToBounds = false
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: d),
            heightAnchor.constraint(equalToConstant: d),
        ])

        glassView.cornerMode = .capsule
        glassView.showsShadow = true
        glassView.suppressesShadowInLightMode = true
        glassView.isUserInteractionEnabled = false
        addSubview(glassView)

        let cfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        chevronView.image = UIImage(systemName: "chevron.left", withConfiguration: cfg)
        chevronView.tintColor = NagramOpticsThemeBridge.primaryTextColor()
        chevronView.contentMode = .center
        chevronView.isUserInteractionEnabled = false
        addSubview(chevronView)

        themeObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.themeDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.chevronView.tintColor = NagramOpticsThemeBridge.primaryTextColor()
            }
        }

        isAccessibilityElement = true
        accessibilityTraits = [.button]
        accessibilityLabel = AppLocalized("Back")

        touchAnimator = NagramTouchAnimator(targetView: self, pressedScale: 1.08)
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let themeObserver { NotificationCenter.default.removeObserver(themeObserver) }
    }

    override var intrinsicContentSize: CGSize {
        let d = NagramSettingsIconMetrics.backCapsuleDiameter
        return CGSize(width: d, height: d)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glassView.frame = bounds
        // Optical -0.5pt shift centers `<` inside the circular glass silhouette.
        chevronView.frame = CGRect(
            x: -0.5,
            y: 0,
            width: bounds.width,
            height: bounds.height
        )
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // Expand interactive hit slop to 44×44pt around the 34×34pt visual circle.
        let pad = max(0, (44.0 - min(bounds.width, bounds.height)) * 0.5)
        return bounds.insetBy(dx: -pad, dy: -pad).contains(point)
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            touchAnimator?.updateTracking(isHighlighted, animated: true)
            let targetAlpha: CGFloat = isHighlighted ? 0.6 : 1.0
            UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.chevronView.alpha = targetAlpha
            }
        }
    }

    @objc private func handleTap() {
        onTap()
    }
}

/// Keeps `UINavigationController.interactivePopGestureRecognizer` working when
/// pushed settings controllers hide the system back button in favor of
/// `NagramSettingsBackCapsuleButton`, while respecting explicit pop-gesture
/// locks (such as `AppearanceSettingsView`'s slider/preview lock).
@MainActor
private final class NagramSettingsPopGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var nav: UINavigationController?
    weak var previousDelegate: UIGestureRecognizerDelegate?

    init(nav: UINavigationController, previousDelegate: UIGestureRecognizerDelegate?) {
        self.nav = nav
        self.previousDelegate = previousDelegate
        super.init()
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let nav else { return false }
        guard gestureRecognizer.isEnabled else { return false }
        guard nav.viewControllers.count > 1 else { return false }
        guard nav.transitionCoordinator == nil else { return false }
        return true
    }
}

/// Scoped O(1) registry associating only `SettingsSheet`'s `UINavigationController`
/// with its `NagramSettingsNavBackdropAttachment`, so non-settings navigation
/// controllers incur a single pointer lookup and zero side effects.
@MainActor
private enum NagramSettingsNavRegistry {
    private final class WeakAttachmentBox: NSObject {
        weak var attachment: NagramSettingsNavBackdropAttachment?
        init(_ attachment: NagramSettingsNavBackdropAttachment) {
            self.attachment = attachment
        }
    }

    private final class ManagedNavItemBox: NSObject {
        weak var attachment: NagramSettingsNavBackdropAttachment?
        weak var vc: UIViewController?
        init(attachment: NagramSettingsNavBackdropAttachment, vc: UIViewController) {
            self.attachment = attachment
            self.vc = vc
        }
    }

    private static var didSwizzle = false
    nonisolated(unsafe) private static var attachmentKey: UInt8 = 0
    nonisolated(unsafe) private static var managedNavItemKey: UInt8 = 0

    static func register(_ attachment: NagramSettingsNavBackdropAttachment, for nav: UINavigationController) {
        installHooksIfNeeded()
        objc_setAssociatedObject(nav, &attachmentKey, WeakAttachmentBox(attachment), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func unregister(for nav: UINavigationController) {
        objc_setAssociatedObject(nav, &attachmentKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func registerNavItem(
        _ navItem: UINavigationItem,
        vc: UIViewController,
        attachment: NagramSettingsNavBackdropAttachment
    ) {
        installHooksIfNeeded()
        objc_setAssociatedObject(
            navItem,
            &managedNavItemKey,
            ManagedNavItemBox(attachment: attachment, vc: vc),
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
    }

    static func unregisterNavItem(_ navItem: UINavigationItem) {
        objc_setAssociatedObject(navItem, &managedNavItemKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func prepareBeforePush(_ viewController: UIViewController, on nav: UINavigationController) {
        if #available(iOS 26.0, *) { return }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.prepareBeforePush(viewController, in: nav)
    }

    static func prepareBeforeSetViewControllers(_ viewControllers: [UIViewController], on nav: UINavigationController) {
        if #available(iOS 26.0, *) { return }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.prepareBeforeSetViewControllers(viewControllers, in: nav)
    }

    static func shouldSuppressBackButton(for navItem: UINavigationItem) -> Bool {
        if #available(iOS 26.0, *) { return false }
        guard let box = objc_getAssociatedObject(navItem, &managedNavItemKey) as? ManagedNavItemBox,
              let attachment = box.attachment,
              let vc = box.vc else {
            return false
        }
        return attachment.shouldInterceptNavItem(for: vc)
    }

    static func sanitizedLeftBarButtonItems(
        _ items: [UIBarButtonItem]?,
        for navItem: UINavigationItem
    ) -> [UIBarButtonItem]? {
        if #available(iOS 26.0, *) { return nil }
        guard let box = objc_getAssociatedObject(navItem, &managedNavItemKey) as? ManagedNavItemBox,
              let attachment = box.attachment,
              let vc = box.vc,
              attachment.shouldInterceptNavItem(for: vc) else {
            return nil
        }
        return attachment.sanitizedLeftBarButtonItems(items, for: vc, navItem: navItem)
    }

    static func syncIfManaged(_ nav: UINavigationController) {
        if #available(iOS 26.0, *) { return }
        guard let box = objc_getAssociatedObject(nav, &attachmentKey) as? WeakAttachmentBox,
              let attachment = box.attachment else {
            return
        }
        attachment.syncBackButtons()
        attachment.layoutBackdrop()
    }

    private static func installHooksIfNeeded() {
        if #available(iOS 26.0, *) { return }
        guard !didSwizzle else { return }
        didSwizzle = true

        swizzle(
            on: UINavigationController.self,
            original: #selector(UINavigationController.pushViewController(_:animated:)),
            replacement: #selector(UINavigationController.nagramSettings_pushViewController(_:animated:))
        )
        swizzle(
            on: UINavigationController.self,
            original: #selector(UINavigationController.setViewControllers(_:animated:)),
            replacement: #selector(UINavigationController.nagramSettings_setViewControllers(_:animated:))
        )
        swizzle(
            on: UINavigationController.self,
            original: #selector(UINavigationController.viewWillLayoutSubviews),
            replacement: #selector(UINavigationController.nagramSettings_viewWillLayoutSubviews)
        )
        // Synchronous UINavigationItem guards eliminate 1–2 frame `< Settings` /
        // `< AI Providers` flashes when SwiftUI updates toolbar / `.searchable` items.
        swizzle(
            on: UINavigationItem.self,
            original: #selector(UINavigationItem.setHidesBackButton(_:animated:)),
            replacement: #selector(UINavigationItem.nagramSettings_setHidesBackButton(_:animated:))
        )
        swizzle(
            on: UINavigationItem.self,
            original: #selector(setter: UINavigationItem.hidesBackButton),
            replacement: #selector(UINavigationItem.nagramSettings_setHidesBackButtonDirect(_:))
        )
        swizzle(
            on: UINavigationItem.self,
            original: #selector(setter: UINavigationItem.leftItemsSupplementBackButton),
            replacement: #selector(UINavigationItem.nagramSettings_setLeftItemsSupplementBackButton(_:))
        )
        swizzle(
            on: UINavigationItem.self,
            original: #selector(UINavigationItem.setLeftBarButtonItems(_:animated:)),
            replacement: #selector(UINavigationItem.nagramSettings_setLeftBarButtonItems(_:animated:))
        )
        swizzle(
            on: UINavigationItem.self,
            original: #selector(setter: UINavigationItem.leftBarButtonItems),
            replacement: #selector(UINavigationItem.nagramSettings_setLeftBarButtonItemsDirect(_:))
        )
    }

    private static func swizzle(on targetClass: AnyClass, original: Selector, replacement: Selector) {
        guard let origMethod = class_getInstanceMethod(targetClass, original),
              let replMethod = class_getInstanceMethod(targetClass, replacement) else {
            return
        }
        let added = class_addMethod(
            targetClass,
            original,
            method_getImplementation(replMethod),
            method_getTypeEncoding(replMethod)
        )
        if added {
            class_replaceMethod(
                targetClass,
                replacement,
                method_getImplementation(origMethod),
                method_getTypeEncoding(origMethod)
            )
        } else {
            method_exchangeImplementations(origMethod, replMethod)
        }
    }
}

private extension UINavigationController {
    @objc func nagramSettings_pushViewController(_ viewController: UIViewController, animated: Bool) {
        NagramSettingsNavRegistry.prepareBeforePush(viewController, on: self)
        self.nagramSettings_pushViewController(viewController, animated: animated)
        NagramSettingsNavRegistry.syncIfManaged(self)
    }

    @objc func nagramSettings_setViewControllers(_ viewControllers: [UIViewController], animated: Bool) {
        NagramSettingsNavRegistry.prepareBeforeSetViewControllers(viewControllers, on: self)
        self.nagramSettings_setViewControllers(viewControllers, animated: animated)
        NagramSettingsNavRegistry.syncIfManaged(self)
    }

    @objc func nagramSettings_viewWillLayoutSubviews() {
        self.nagramSettings_viewWillLayoutSubviews()
        NagramSettingsNavRegistry.syncIfManaged(self)
    }
}

private extension UINavigationItem {
    @objc func nagramSettings_setHidesBackButton(_ hidesBackButton: Bool, animated: Bool) {
        if !hidesBackButton && NagramSettingsNavRegistry.shouldSuppressBackButton(for: self) {
            self.nagramSettings_setHidesBackButton(true, animated: false)
            return
        }
        self.nagramSettings_setHidesBackButton(hidesBackButton, animated: animated)
    }

    @objc func nagramSettings_setHidesBackButtonDirect(_ hidesBackButton: Bool) {
        if !hidesBackButton && NagramSettingsNavRegistry.shouldSuppressBackButton(for: self) {
            self.nagramSettings_setHidesBackButtonDirect(true)
            return
        }
        self.nagramSettings_setHidesBackButtonDirect(hidesBackButton)
    }

    @objc func nagramSettings_setLeftItemsSupplementBackButton(_ supplement: Bool) {
        if supplement && NagramSettingsNavRegistry.shouldSuppressBackButton(for: self) {
            self.nagramSettings_setLeftItemsSupplementBackButton(false)
            return
        }
        self.nagramSettings_setLeftItemsSupplementBackButton(supplement)
    }

    @objc func nagramSettings_setLeftBarButtonItems(_ items: [UIBarButtonItem]?, animated: Bool) {
        if let sanitized = NagramSettingsNavRegistry.sanitizedLeftBarButtonItems(items, for: self) {
            self.nagramSettings_setLeftBarButtonItems(sanitized, animated: animated)
            return
        }
        self.nagramSettings_setLeftBarButtonItems(items, animated: animated)
    }

    @objc func nagramSettings_setLeftBarButtonItemsDirect(_ items: [UIBarButtonItem]?) {
        if let sanitized = NagramSettingsNavRegistry.sanitizedLeftBarButtonItems(items, for: self) {
            self.nagramSettings_setLeftBarButtonItemsDirect(sanitized)
            return
        }
        self.nagramSettings_setLeftBarButtonItemsDirect(items)
    }
}

@MainActor
private final class NagramSettingsNavBackdropAttachment {
    private final class TrackedController {
        weak var vc: UIViewController?
        let savedHidesBackButton: Bool
        let savedLeftItemsSupplementBackButton: Bool
        var leftItemsObservation: NSKeyValueObservation?
        var hidesBackObservation: NSKeyValueObservation?
        var supplementBackObservation: NSKeyValueObservation?

        init(
            vc: UIViewController,
            savedHidesBackButton: Bool,
            savedLeftItemsSupplementBackButton: Bool
        ) {
            self.vc = vc
            self.savedHidesBackButton = savedHidesBackButton
            self.savedLeftItemsSupplementBackButton = savedLeftItemsSupplementBackButton
        }

        func invalidateObservations() {
            leftItemsObservation?.invalidate()
            leftItemsObservation = nil
            hidesBackObservation?.invalidate()
            hidesBackObservation = nil
            supplementBackObservation?.invalidate()
            supplementBackObservation = nil
        }
    }

    weak var nav: UINavigationController?
    private let installsTopFeather: Bool
    private var enabled: Bool = false
    private var edgeEffectView: NagramEdgeEffectUIView?
    private var transparentAppearance: UINavigationBarAppearance?
    private var savedStandardAppearance: UINavigationBarAppearance?
    private var savedScrollEdgeAppearance: UINavigationBarAppearance?
    private var savedCompactAppearance: UINavigationBarAppearance?
    private var savedCompactScrollEdgeAppearance: UINavigationBarAppearance?
    private var hasSavedAppearance = false
    private var popGestureDelegate: NagramSettingsPopGestureDelegate?
    private var trackedControllers: [ObjectIdentifier: TrackedController] = [:]
    private var isMutatingNavItems = false
    private nonisolated(unsafe) var observations: [NSKeyValueObservation] = []
    private nonisolated(unsafe) var settingsObserver: NSObjectProtocol?

    init(nav: UINavigationController, enabled: Bool, installsTopFeather: Bool = true) {
        self.nav = nav
        self.enabled = enabled
        self.installsTopFeather = installsTopFeather
        NagramSettingsNavRegistry.register(self, for: nav)
        installObservers(on: nav)
        apply(enabled: enabled)
    }

    deinit {
        observations.forEach { $0.invalidate() }
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
    }

    private func installObservers(on nav: UINavigationController) {
        let bar = nav.navigationBar
        observations = [
            bar.observe(\.frame, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
            bar.observe(\.bounds, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
            bar.observe(\.center, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
            bar.observe(\.isHidden, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
            bar.observe(\.alpha, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
            nav.view.observe(\.bounds, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layoutBackdrop() }
            },
        ]
        settingsObserver = NotificationCenter.default.addObserver(
            forName: LiquidGlassLegacySettings.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.apply(enabled: LiquidGlassLegacySettings.isEnabledNow)
            }
        }
    }

    private static let emptyBackIndicatorImage: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in }
    }()

    private func ensureTransparentAppearance(on bar: UINavigationBar) {
        let transparent = transparentAppearance ?? {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithTransparentBackground()
            appearance.shadowColor = .clear
            appearance.backgroundColor = .clear
            // Make UIKit's native system back indicator and title invisible while
            // Liquid Glass manages the `<` capsule, so transient UIKit transition
            // frames can never flash a blue `< Settings` / `< AI Providers` label.
            let clearImage = Self.emptyBackIndicatorImage
            appearance.setBackIndicatorImage(clearImage, transitionMaskImage: clearImage)
            let clearBackAttrs: [NSAttributedString.Key: Any] = [.foregroundColor: UIColor.clear]
            let backAppearance = UIBarButtonItemAppearance(style: .plain)
            backAppearance.normal.titleTextAttributes = clearBackAttrs
            backAppearance.highlighted.titleTextAttributes = clearBackAttrs
            backAppearance.disabled.titleTextAttributes = clearBackAttrs
            backAppearance.focused.titleTextAttributes = clearBackAttrs
            appearance.backButtonAppearance = backAppearance
            transparentAppearance = appearance
            return appearance
        }()
        if bar.standardAppearance !== transparent {
            bar.standardAppearance = transparent
        }
        if bar.scrollEdgeAppearance !== transparent {
            bar.scrollEdgeAppearance = transparent
        }
        if bar.compactAppearance !== transparent {
            bar.compactAppearance = transparent
        }
        if bar.compactScrollEdgeAppearance !== transparent {
            bar.compactScrollEdgeAppearance = transparent
        }
    }

    func apply(enabled: Bool) {
        self.enabled = enabled
        guard let nav else { return }
        let bar = nav.navigationBar

        if enabled {
            if !hasSavedAppearance {
                savedStandardAppearance = bar.standardAppearance
                savedScrollEdgeAppearance = bar.scrollEdgeAppearance
                savedCompactAppearance = bar.compactAppearance
                savedCompactScrollEdgeAppearance = bar.compactScrollEdgeAppearance
                hasSavedAppearance = true
            }
            ensureTransparentAppearance(on: bar)

            if installsTopFeather {
                if edgeEffectView == nil {
                    let v = NagramEdgeEffectUIView()
                    v.edge = .top
                    v.featherHeight = 80
                    v.blurEnabled = true
                    v.usesChatWallpaper = false
                    v.solidColorProvider = { .systemGroupedBackground }
                    edgeEffectView = v
                }
                if let v = edgeEffectView {
                    if v.superview !== nav.view {
                        nav.view.insertSubview(v, belowSubview: bar)
                    }
                    layoutBackdrop()
                }
            } else {
                edgeEffectView?.isHidden = true
            }
            installPopGestureDelegateIfNeeded(on: nav)
            syncBackButtons()
            syncNavBarGlassCapsules(on: bar, suppressLightShadow: true)
        } else {
            if hasSavedAppearance {
                if let std = savedStandardAppearance { bar.standardAppearance = std }
                bar.scrollEdgeAppearance = savedScrollEdgeAppearance
                bar.compactAppearance = savedCompactAppearance
                bar.compactScrollEdgeAppearance = savedCompactScrollEdgeAppearance
            }
            edgeEffectView?.isHidden = true
            syncNavBarGlassCapsules(on: bar, suppressLightShadow: false)
            restoreAllBackButtons()
            restorePopGestureDelegate(on: nav)
        }
    }

    func teardown() {
        if let nav {
            NagramSettingsNavRegistry.unregister(for: nav)
        }
        apply(enabled: false)
        edgeEffectView?.removeFromSuperview()
        edgeEffectView = nil
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
            self.settingsObserver = nil
        }
    }

    private func installPopGestureDelegateIfNeeded(on nav: UINavigationController) {
        guard let pop = nav.interactivePopGestureRecognizer else { return }
        if let existing = popGestureDelegate {
            if pop.delegate !== existing {
                existing.previousDelegate = pop.delegate
                pop.delegate = existing
            }
            return
        }
        let bridge = NagramSettingsPopGestureDelegate(nav: nav, previousDelegate: pop.delegate)
        popGestureDelegate = bridge
        pop.delegate = bridge
    }

    private func restorePopGestureDelegate(on nav: UINavigationController) {
        guard let bridge = popGestureDelegate else { return }
        if let pop = nav.interactivePopGestureRecognizer, pop.delegate === bridge {
            pop.delegate = bridge.previousDelegate
        }
        popGestureDelegate = nil
    }

    func prepareBeforePush(_ viewController: UIViewController, in nav: UINavigationController) {
        guard enabled, !nav.viewControllers.isEmpty, nav.viewControllers.first !== viewController else {
            return
        }
        ensureBackCapsule(on: viewController, in: nav)
    }

    func prepareBeforeSetViewControllers(_ viewControllers: [UIViewController], in nav: UINavigationController) {
        guard enabled else { return }
        for (index, vc) in viewControllers.enumerated() {
            if index == 0 {
                removeBackCapsule(from: vc)
            } else {
                ensureBackCapsule(on: vc, in: nav)
            }
        }
    }

    func shouldInterceptNavItem(for vc: UIViewController) -> Bool {
        guard enabled, !isMutatingNavItems else { return false }
        if let nav, !nav.viewControllers.isEmpty, nav.viewControllers.first === vc {
            return false
        }
        return true
    }

    func sanitizedLeftBarButtonItems(
        _ items: [UIBarButtonItem]?,
        for vc: UIViewController,
        navItem: UINavigationItem
    ) -> [UIBarButtonItem]? {
        guard let nav else { return nil }
        let incoming = items ?? []
        let hasValidLeadingBack = (incoming.first?.customView is NagramSettingsBackCapsuleButton)
            && incoming.dropFirst().allSatisfy { !($0.customView is NagramSettingsBackCapsuleButton) }
        if hasValidLeadingBack {
            return nil
        }
        let nonBackItems = incoming.filter { !($0.customView is NagramSettingsBackCapsuleButton) }
        let existingBackItem = incoming.first(where: { $0.customView is NagramSettingsBackCapsuleButton })
            ?? (navItem.leftBarButtonItems ?? []).first(where: { $0.customView is NagramSettingsBackCapsuleButton })
        let backItem = existingBackItem ?? makeBackBarButtonItem(for: vc, in: nav)
        return [backItem] + nonBackItems
    }

    func syncBackButtons() {
        guard let nav else { return }
        guard enabled else {
            restoreAllBackButtons()
            return
        }
        installPopGestureDelegateIfNeeded(on: nav)

        let stack = nav.viewControllers
        let activeIDs = Set(stack.map { ObjectIdentifier($0) })
        // Prune popped or deallocated controllers.
        for (id, entry) in trackedControllers where !activeIDs.contains(id) || entry.vc == nil {
            entry.invalidateObservations()
            if let vc = entry.vc {
                NagramSettingsNavRegistry.unregisterNavItem(vc.navigationItem)
            }
            trackedControllers.removeValue(forKey: id)
        }

        for (index, vc) in stack.enumerated() {
            if index == 0 {
                // Root Settings screen never displays a back capsule.
                removeBackCapsule(from: vc)
            } else {
                ensureBackCapsule(on: vc, in: nav)
            }
        }
    }

    private func ensureBackCapsule(on vc: UIViewController, in nav: UINavigationController) {
        guard !isMutatingNavItems else { return }
        let id = ObjectIdentifier(vc)
        let entry: TrackedController
        if let existing = trackedControllers[id] {
            entry = existing
        } else {
            entry = TrackedController(
                vc: vc,
                savedHidesBackButton: vc.navigationItem.hidesBackButton,
                savedLeftItemsSupplementBackButton: vc.navigationItem.leftItemsSupplementBackButton
            )
            trackedControllers[id] = entry
        }

        let navItem = vc.navigationItem
        NagramSettingsNavRegistry.registerNavItem(navItem, vc: vc, attachment: self)
        let scheduleResync: () -> Void = { [weak self, weak vc] in
            Task { @MainActor [weak self, weak vc] in
                guard let self, self.enabled, !self.isMutatingNavItems,
                      let nav = self.nav, let vc,
                      let idx = nav.viewControllers.firstIndex(of: vc), idx > 0 else {
                    return
                }
                self.ensureBackCapsule(on: vc, in: nav)
            }
        }
        if entry.leftItemsObservation == nil {
            entry.leftItemsObservation = navItem.observe(\.leftBarButtonItems, options: [.new]) { _, _ in
                scheduleResync()
            }
        }
        if entry.hidesBackObservation == nil {
            // SwiftUI `.searchable` and toolbar updates can reset `hidesBackButton`
            // back to `false` without touching `leftBarButtonItems`, which would
            // render BOTH `< Settings` and our circular `[<]` button side-by-side.
            entry.hidesBackObservation = navItem.observe(\.hidesBackButton, options: [.new]) { _, _ in
                scheduleResync()
            }
        }
        if entry.supplementBackObservation == nil {
            entry.supplementBackObservation = navItem.observe(\.leftItemsSupplementBackButton, options: [.new]) { _, _ in
                scheduleResync()
            }
        }

        let currentItems = navItem.leftBarButtonItems ?? []
        let hasValidLeadingBack = (currentItems.first?.customView is NagramSettingsBackCapsuleButton)
            && currentItems.dropFirst().allSatisfy { !($0.customView is NagramSettingsBackCapsuleButton) }

        if hasValidLeadingBack && navItem.hidesBackButton && !navItem.leftItemsSupplementBackButton {
            return
        }

        isMutatingNavItems = true
        defer { isMutatingNavItems = false }

        if navItem.leftItemsSupplementBackButton {
            navItem.leftItemsSupplementBackButton = false
        }
        if !navItem.hidesBackButton {
            navItem.setHidesBackButton(true, animated: false)
        }
        let nonBackItems = currentItems.filter { !($0.customView is NagramSettingsBackCapsuleButton) }
        let existingBackItem = currentItems.first(where: { $0.customView is NagramSettingsBackCapsuleButton })
        let backItem = existingBackItem ?? makeBackBarButtonItem(for: vc, in: nav)
        navItem.leftBarButtonItems = [backItem] + nonBackItems
    }

    private func removeBackCapsule(from vc: UIViewController) {
        let id = ObjectIdentifier(vc)
        let entry = trackedControllers.removeValue(forKey: id)
        entry?.invalidateObservations()

        let navItem = vc.navigationItem
        NagramSettingsNavRegistry.unregisterNavItem(navItem)
        let currentItems = navItem.leftBarButtonItems ?? []
        let hadCustomBack = currentItems.contains { $0.customView is NagramSettingsBackCapsuleButton }
        guard hadCustomBack || entry != nil else { return }

        isMutatingNavItems = true
        defer { isMutatingNavItems = false }

        if hadCustomBack {
            let remaining = currentItems.filter { !($0.customView is NagramSettingsBackCapsuleButton) }
            navItem.leftBarButtonItems = remaining.isEmpty ? nil : remaining
        }
        if let entry {
            navItem.hidesBackButton = entry.savedHidesBackButton
            navItem.leftItemsSupplementBackButton = entry.savedLeftItemsSupplementBackButton
        }
    }

    private func restoreAllBackButtons() {
        let entries = trackedControllers
        trackedControllers.removeAll()
        for (_, entry) in entries {
            entry.invalidateObservations()
            guard let vc = entry.vc else { continue }
            let navItem = vc.navigationItem
            NagramSettingsNavRegistry.unregisterNavItem(navItem)
            let currentItems = navItem.leftBarButtonItems ?? []
            let remaining = currentItems.filter { !($0.customView is NagramSettingsBackCapsuleButton) }
            isMutatingNavItems = true
            navItem.leftBarButtonItems = remaining.isEmpty ? nil : remaining
            navItem.hidesBackButton = entry.savedHidesBackButton
            navItem.leftItemsSupplementBackButton = entry.savedLeftItemsSupplementBackButton
            isMutatingNavItems = false
        }
    }

    private func makeBackBarButtonItem(for vc: UIViewController, in nav: UINavigationController) -> UIBarButtonItem {
        let button = NagramSettingsBackCapsuleButton { [weak nav, weak vc] in
            guard let nav, nav.viewControllers.count > 1 else { return }
            if let vc, nav.topViewController === vc {
                nav.popViewController(animated: true)
            } else if let vc, let idx = nav.viewControllers.firstIndex(of: vc), idx > 0 {
                nav.popToViewController(nav.viewControllers[idx - 1], animated: true)
            } else {
                nav.popViewController(animated: true)
            }
        }
        return UIBarButtonItem(customView: button)
    }

    private func syncNavBarGlassCapsules(on bar: UINavigationBar, suppressLightShadow: Bool) {
        bar.nagramSuppressesLightModeGlassShadow = suppressLightShadow
        var queue: [UIView] = bar.subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if let glass = current as? NagramGlassUIView {
                if glass.suppressesShadowInLightMode != suppressLightShadow {
                    glass.suppressesShadowInLightMode = suppressLightShadow
                }
                continue
            }
            queue.append(contentsOf: current.subviews)
        }
    }

    private func hasVisibleSearchBar(in bar: UINavigationBar) -> Bool {
        var queue: [UIView] = bar.subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if let searchBar = current as? UISearchBar,
               !searchBar.isHidden,
               searchBar.alpha > 0.01,
               searchBar.bounds.height > 10 {
                return true
            }
            queue.append(contentsOf: current.subviews)
        }
        return false
    }

    func layoutBackdrop() {
        guard enabled, let nav else { return }
        let bar = nav.navigationBar
        ensureTransparentAppearance(on: bar)
        syncNavBarGlassCapsules(on: bar, suppressLightShadow: true)
        guard let v = edgeEffectView else { return }
        let shouldHide = nav.isNavigationBarHidden || bar.isHidden || bar.alpha < 0.01
        if v.isHidden != shouldHide {
            v.isHidden = shouldHide
        }
        guard !shouldHide else { return }
        let width = nav.view.bounds.width
        guard width > 1 else { return }
        let barBottom = bar.frame.maxY > 1 ? bar.frame.maxY : (nav.view.safeAreaInsets.top + 44)
        let showingSearchBar = hasVisibleSearchBar(in: bar)
        let targetFeather: CGFloat = showingSearchBar ? 32 : 80
        let targetAlphaOverride: CGFloat? = showingSearchBar ? 0.98 : nil
        let targetExtend: CGFloat = showingSearchBar ? 28 : 24
        if abs(v.featherHeight - targetFeather) > 0.5 {
            v.featherHeight = targetFeather
        }
        if v.solidTopAlphaOverride != targetAlphaOverride {
            v.solidTopAlphaOverride = targetAlphaOverride
        }
        let targetFrame = CGRect(x: 0, y: 0, width: width, height: barBottom + targetExtend)
        if abs(v.frame.width - targetFrame.width) > 0.5
            || abs(v.frame.height - targetFrame.height) > 0.5
            || abs(v.frame.minY - targetFrame.minY) > 0.5 {
            v.frame = targetFrame
        }
        if let barIdx = nav.view.subviews.firstIndex(of: bar),
           let vIdx = nav.view.subviews.firstIndex(of: v) {
            if vIdx != barIdx - 1 {
                nav.view.insertSubview(v, belowSubview: bar)
            }
        } else if v.superview !== nav.view {
            nav.view.insertSubview(v, belowSubview: bar)
        }
        v.refresh()
    }
}
