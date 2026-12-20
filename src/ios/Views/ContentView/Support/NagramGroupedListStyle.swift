//
//  NagramGroupedListStyle.swift
//  Minis-mod — Nagram-aligned 26pt insetGrouped card geometry for iOS 16–25 Liquid Glass
//
//  Aligns all system `.insetGrouped` grouped-card pages (Settings, sub-settings,
//  forms, pickers, sheets) to the measured Nagram-iOS glass list specification
//  when Liquid Glass legacy mode is enabled on iOS 16–25:
//    - Corner radius:    26.0 pt (`.continuous`), clamped to `height / 2` on single-row pills
//    - Min row height:   52.0 pt (single-row cards form exact 26pt-radius pills)
//    - Horizontal inset: 16.0 pt (matching Nagram 48px @3x -> 358pt card on 390pt screen)
//    - Section spacing:  24.0 pt (matching Nagram 72px @3x inter-section gap)
//
//  Strict non-interference guarantees:
//    1. No-op on iOS 26+ (native Liquid Glass owns grouped list geometry).
//    2. Instant restore to native iOS 16–18 geometry when `liquidGlassLegacyEnabled`
//       is turned OFF (no app restart required).
//    3. Leaves all already-customized corners untouched:
//       - Never touches `NativeAccordionList` (`AccordionHostingCell`), `MessageList`
//         (`SelfSizingCell`), `.plain` lists, or custom `UICollectionViewFlowLayout`.
//       - Never touches any subview inside `cell.contentView` (icons, thumbnails, badges).
//       - Preserves any custom non-system corner radius already applied to a cell background.
//

import ObjectiveC
import QuartzCore
import SwiftUI
import UIKit

// MARK: - Nagram Grouped List Metrics (Pure Value Spec)

// BEGIN NagramGroupedListMetrics
enum NagramGroupedListMetrics {
    /// Unified 20pt continuous card corner radius matching chat cards, tool bar,
    /// and input/context menus across Minis-mod.
    static let cornerRadius: CGFloat = 20.0
    /// Roomy grouped-list minimum row height (`56pt`).
    static let minRowHeight: CGFloat = 56.0
    /// Horizontal outer card inset (`48px @3x = 16pt`).
    static let horizontalInset: CGFloat = 16.0
    /// Inter-section vertical spacing (`72px @3x = 24pt`).
    static let sectionSpacing: CGFloat = 24.0

    /// Native iOS 16–18 default `.insetGrouped` corner radius.
    static let legacySystemCornerRadius: CGFloat = 10.0
    /// Native iOS 16–18 default SwiftUI list row minimum height.
    static let systemDefaultMinRowHeight: CGFloat = 44.0
    /// On iOS 16, `UICollectionViewCompositionalLayout` renders a per-section
    /// `_UICollectionViewListLayoutSectionBackgroundColorDecorationView`.
    /// Injecting a non-zero `interSectionSpacing` splits those decoration views
    /// apart and exposes a faint horizontal stripe across every inter-section
    /// gap. Keep `0.0` so grouped section canvases stay 100% seamless.
    static let iOS16InterSectionSpacingDelta: CGFloat = 0.0
    /// Minimum symmetric horizontal gap (pt) distinguishing `.insetGrouped` from `.plain`.
    static let minInsetGroupedSideGap: CGFloat = 12.0
    /// Maximum tolerated left/right asymmetry (pt) for `.insetGrouped` identification.
    static let maxInsetGroupedAsymmetry: CGFloat = 4.0

    struct RowCornerSpec: Equatable, Sendable {
        let radius: CGFloat
        let maskedCorners: CACornerMask
        let isSingleRow: Bool

        var clipsToBounds: Bool { radius > 0.0 }
    }

    /// Computes exact per-row corner radius and `CACornerMask` for a grouped section.
    /// - Single-row section (`rowCount == 1`): all 4 corners, `min(26, height * 0.5)`.
    /// - Multi-row first row: top 2 corners only, `min(26, height)`.
    /// - Multi-row last row: bottom 2 corners only, `min(26, height)`.
    /// - Multi-row middle row: square (`0pt`, empty mask) — prevents UIKit's
    ///   per-row capsule bug when overriding grouped cell corners.
    static func cornerSpec(
        row: Int,
        rowCount: Int,
        cellHeight: CGFloat,
        targetRadius: CGFloat = cornerRadius
    ) -> RowCornerSpec {
        guard rowCount > 0, row >= 0, row < rowCount, cellHeight > 0.0, targetRadius > 0.0 else {
            return RowCornerSpec(radius: 0.0, maskedCorners: [], isSingleRow: false)
        }
        let isFirst = (row == 0)
        let isLast = (row == rowCount - 1)
        if isFirst && isLast {
            return RowCornerSpec(
                radius: min(targetRadius, cellHeight * 0.5),
                maskedCorners: [
                    .layerMinXMinYCorner, .layerMaxXMinYCorner,
                    .layerMinXMaxYCorner, .layerMaxXMaxYCorner
                ],
                isSingleRow: true
            )
        } else if isFirst {
            return RowCornerSpec(
                radius: min(targetRadius, cellHeight),
                maskedCorners: [.layerMinXMinYCorner, .layerMaxXMinYCorner],
                isSingleRow: false
            )
        } else if isLast {
            return RowCornerSpec(
                radius: min(targetRadius, cellHeight),
                maskedCorners: [.layerMinXMaxYCorner, .layerMaxXMaxYCorner],
                isSingleRow: false
            )
        } else {
            return RowCornerSpec(radius: 0.0, maskedCorners: [], isSingleRow: false)
        }
    }

    /// Distinguishes `.insetGrouped` list cells (symmetric >= 12pt side margins
    /// inside safe area) from `.plain` full-bleed rows (0pt side margins).
    static func isInsetGroupedGeometry(
        cellFrame: CGRect,
        collectionBounds: CGRect,
        safeAreaInsets: UIEdgeInsets
    ) -> Bool {
        guard cellFrame.width > 0.0, collectionBounds.width > 0.0 else { return false }
        let safeWidth = collectionBounds.width - safeAreaInsets.left - safeAreaInsets.right
        guard safeWidth > minInsetGroupedSideGap * 2.0 else { return false }
        let leftGap = cellFrame.minX - safeAreaInsets.left
        let rightGap = (collectionBounds.width - safeAreaInsets.right) - cellFrame.maxX
        guard leftGap >= minInsetGroupedSideGap, rightGap >= minInsetGroupedSideGap else {
            return false
        }
        return abs(leftGap - rightGap) <= maxInsetGroupedAsymmetry
    }

    /// Returns `true` when an existing layer already has an explicitly customized
    /// corner radius that is neither square (`0`) nor iOS's native grouped-card
    /// default (`~10–12pt`), so already-customized corners are never overwritten.
    static func shouldPreserveCustomCornerRadius(
        _ existingRadius: CGFloat,
        wasAppliedByStyler: Bool,
        targetRadius: CGFloat = cornerRadius
    ) -> Bool {
        if wasAppliedByStyler { return false }
        if existingRadius <= 0.5 { return false }
        // Native iOS 16–18 insetGrouped default is 10pt (11–12pt on some grouped sheets).
        if existingRadius >= 8.0 && existingRadius <= 13.0 { return false }
        if abs(existingRadius - targetRadius) <= 0.5 { return false }
        return true
    }

    /// Returns `true` when `section` is within `currentCounts` and either did not
    /// exist in `previousCounts` or changed its item count. Returns `false` for
    /// negative or out-of-bounds sections (e.g. departing cells still present in
    /// `visibleCells` while a dynamic `.insetGrouped` `List` such as
    /// `AddProviderView` shrinks its section count).
    static func shouldRestyleVisibleCellSection(
        _ section: Int,
        previousCounts: [Int],
        currentCounts: [Int]
    ) -> Bool {
        guard section >= 0, section < currentCounts.count else {
            return false
        }
        return section >= previousCounts.count || previousCounts[section] != currentCounts[section]
    }
}
// END NagramGroupedListMetrics

// MARK: - SwiftUI Root Environment Modifier (Row Height + Section Spacing)

/// Injects Nagram grouped-list row height (`52pt`) and section spacing (`24pt`
/// on iOS 17–25) from the app root when iOS 16–25 Liquid Glass is enabled.
/// Erases `content` once before `#available` branching to avoid Release WMO
/// generic-tree multiplication on `WindowGroup`.
struct NagramGroupedListEnvironmentModifier: ViewModifier {
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var glassEnabled: Bool = true

    private var isLegacyGlassActive: Bool {
        if #available(iOS 26.0, *) { return false }
        return glassEnabled
    }

    func body(content: Content) -> some View {
        let erased = AnyView(content)
        if #available(iOS 26.0, *) {
            erased
        } else if #available(iOS 17.0, *) {
            erased
                .environment(
                    \.defaultMinListRowHeight,
                    isLegacyGlassActive
                        ? NagramGroupedListMetrics.minRowHeight
                        : NagramGroupedListMetrics.systemDefaultMinRowHeight
                )
                .listSectionSpacing(
                    isLegacyGlassActive
                        ? .custom(NagramGroupedListMetrics.sectionSpacing)
                        : .default
                )
        } else {
            erased
                .environment(
                    \.defaultMinListRowHeight,
                    isLegacyGlassActive
                        ? NagramGroupedListMetrics.minRowHeight
                        : NagramGroupedListMetrics.systemDefaultMinRowHeight
                )
        }
    }
}

// MARK: - UIKit Runtime Styler (iOS 16–25 Only)

@MainActor
enum NagramGroupedListStyler {
    private static var didInstall = false
    private static var toggleObserver: NSObjectProtocol?
    private static var themeObserver: NSObjectProtocol?
    private static var chromeSizeObserver: NSObjectProtocol?

    nonisolated(unsafe) private static var layerBackupKey: UInt8 = 0
    nonisolated(unsafe) private static var collectionBackupKey: UInt8 = 0
    nonisolated(unsafe) private static var sectionCountSnapshotKey: UInt8 = 0
    nonisolated(unsafe) private static var insetGroupedFlagKey: UInt8 = 0
    nonisolated(unsafe) private static var sheetCornerBackupKey: UInt8 = 0
    nonisolated(unsafe) private static var searchBarBackupKey: UInt8 = 0
    nonisolated(unsafe) private static var searchTextFieldBackupKey: UInt8 = 0
    nonisolated(unsafe) private static var searchTopInsetBackupKey: UInt8 = 0

    @MainActor
    private final class SearchTopInsetBackup: NSObject {
        var appliedTopCompensation: CGFloat = 0.0
    }

    @MainActor
    private final class SearchBarStyleBackup: NSObject {
        let originalBackgroundImage: UIImage?
        let originalBackgroundPositionAdjustment: UIOffset
        let originalSearchIconAdjustment: UIOffset
        let originalClearIconAdjustment: UIOffset
        let originalSearchTextAdjustment: UIOffset
        var didApplyBackgroundImage: Bool = false
        var appliedInterfaceStyle: UIUserInterfaceStyle = .unspecified
        var appliedThemeRevision: String = ""
        var didAdjustPosition: Bool = false
        var didAdjustIconAndTextOffsets: Bool = false
        weak var styledCancelButton: UIButton?
        var originalCancelTitleAlpha: CGFloat = 1.0
        var originalCancelTitleHidden: Bool = false
        var originalCancelNormalTitleColor: UIColor?
        var originalCancelHighlightedTitleColor: UIColor?
        var originalCancelDisabledTitleColor: UIColor?
        var originalCancelSelectedTitleColor: UIColor?
        var originalCancelTintColor: UIColor?
        var originalCancelConfiguration: UIButton.Configuration?

        init(
            originalBackgroundImage: UIImage?,
            originalBackgroundPositionAdjustment: UIOffset,
            originalSearchIconAdjustment: UIOffset,
            originalClearIconAdjustment: UIOffset,
            originalSearchTextAdjustment: UIOffset
        ) {
            self.originalBackgroundImage = originalBackgroundImage
            self.originalBackgroundPositionAdjustment = originalBackgroundPositionAdjustment
            self.originalSearchIconAdjustment = originalSearchIconAdjustment
            self.originalClearIconAdjustment = originalClearIconAdjustment
            self.originalSearchTextAdjustment = originalSearchTextAdjustment
        }
    }

    /// Nagram `SearchBarPlaceholderNode`-matched `44×44pt` circular Liquid Glass
    /// close (`×`) overlay mounted inside `UISearchBar`'s native Cancel button.
    @MainActor
    private final class NagramSearchCancelGlassOverlay: UIView {
        let glassView = NagramGlassUIView()
        let iconView = UIImageView()
        private nonisolated(unsafe) var themeObserver: NSObjectProtocol?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
            clipsToBounds = false

            glassView.cornerMode = .capsule
            glassView.isClearStyle = false
            glassView.showsShadow = true
            glassView.suppressesShadowInLightMode = true
            glassView.isUserInteractionEnabled = false
            addSubview(glassView)

            let cfg = UIImage.SymbolConfiguration(pointSize: 16.0, weight: .medium)
            iconView.image = UIImage(systemName: "xmark", withConfiguration: cfg)?.withRenderingMode(.alwaysTemplate)
            iconView.contentMode = .center
            iconView.isUserInteractionEnabled = false
            addSubview(iconView)
            syncColors()

            themeObserver = NotificationCenter.default.addObserver(
                forName: NagramOpticsThemeBridge.themeDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.syncColors()
                }
            }
        }

        required init?(coder: NSCoder) { fatalError() }

        deinit {
            if let themeObserver { NotificationCenter.default.removeObserver(themeObserver) }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            glassView.frame = bounds
            iconView.frame = bounds
            suppressSiblingTitleLabels()
        }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            suppressSiblingTitleLabels()
        }

        override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
            super.traitCollectionDidChange(previousTraitCollection)
            if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
                syncColors()
            }
        }

        func suppressSiblingTitleLabels() {
            guard let host = superview else { return }
            for sub in host.subviews where sub !== self {
                if let label = sub as? UILabel {
                    if label.alpha > 0.01 { label.alpha = 0.0 }
                    if !label.isHidden { label.isHidden = true }
                }
            }
        }

        func syncColors() {
            let resolved = NagramOpticsThemeBridge.primaryTextColor().resolvedColor(with: traitCollection)
            iconView.tintColor = resolved
            glassView.applyColors()
        }
    }

    @MainActor
    private final class SearchTextFieldBackup: NSObject {
        let backgroundColor: UIColor?
        let cornerRadius: CGFloat
        let cornerCurve: CALayerCornerCurve
        let masksToBounds: Bool
        let borderWidth: CGFloat
        let borderColor: CGColor?
        var didApplyBackgroundColor: Bool = false

        init(textField: UISearchTextField) {
            self.backgroundColor = textField.backgroundColor
            self.cornerRadius = textField.layer.cornerRadius
            self.cornerCurve = textField.layer.cornerCurve
            self.masksToBounds = textField.layer.masksToBounds
            self.borderWidth = textField.layer.borderWidth
            self.borderColor = textField.layer.borderColor
        }
    }

    private final class RearCorner {
        weak var layer: CALayer?
        let original: CGFloat
        let originalCurve: CALayerCornerCurve
        var applied: CGFloat
        init(_ layer: CALayer, target: CGFloat) {
            self.layer = layer
            original = layer.cornerRadius
            originalCurve = layer.cornerCurve
            applied = target
        }
    }

    private final class SheetCornerBackup: NSObject {
        let originalRadius: CGFloat?
        let originalAdditionalTopInset: CGFloat
        var didApplyConcentricTopInset: Bool = false
        var rearCorners: [RearCorner] = []
        var settled = false
        var isDismissing = false

        init(originalRadius: CGFloat?, originalAdditionalTopInset: CGFloat) {
            self.originalRadius = originalRadius
            self.originalAdditionalTopInset = originalAdditionalTopInset
        }
    }

    private final class LayerCornerBackup: NSObject {
        let cornerRadius: CGFloat
        let cornerCurve: CALayerCornerCurve
        let maskedCorners: CACornerMask
        let masksToBounds: Bool

        init(layer: CALayer) {
            self.cornerRadius = layer.cornerRadius
            self.cornerCurve = layer.cornerCurve
            self.maskedCorners = layer.maskedCorners
            self.masksToBounds = layer.masksToBounds
        }
    }

    private final class CollectionLayoutBackup: NSObject {
        let directionalLayoutMargins: NSDirectionalEdgeInsets
        let preservesSuperviewLayoutMargins: Bool
        let iOS16InterSectionSpacing: CGFloat?

        init(
            directionalLayoutMargins: NSDirectionalEdgeInsets,
            preservesSuperviewLayoutMargins: Bool,
            iOS16InterSectionSpacing: CGFloat?
        ) {
            self.directionalLayoutMargins = directionalLayoutMargins
            self.preservesSuperviewLayoutMargins = preservesSuperviewLayoutMargins
            self.iOS16InterSectionSpacing = iOS16InterSectionSpacing
        }
    }

    static func installIfNeeded() {
        if #available(iOS 26.0, *) { return }
        guard !didInstall else { return }
        didInstall = true

        NagramSystemMenuInterceptor.installIfNeeded()
        NagramGlassActionSheetInterceptor.installIfNeeded()

        swizzleInstanceMethod(
            on: UICollectionViewListCell.self,
            original: #selector(UICollectionViewListCell.layoutSubviews),
            swizzled: #selector(UICollectionViewListCell.nagramGrouped_layoutSubviews),
            from: UICollectionViewListCell.self
        )
        swizzleInstanceMethod(
            on: UICollectionViewListCell.self,
            original: #selector(UICollectionViewListCell.apply(_:)),
            swizzled: #selector(UICollectionViewListCell.nagramGrouped_apply(_:)),
            from: UICollectionViewListCell.self
        )
        swizzleInstanceMethod(
            on: UICollectionView.self,
            original: #selector(UICollectionView.layoutSubviews),
            swizzled: #selector(UICollectionView.nagramGrouped_collectionLayoutSubviews),
            from: UICollectionView.self
        )
        let bgClassName = ("_UISystem" as NSString).appendingFormat("BackgroundView") as String
        if let systemBgClass = NSClassFromString(bgClassName) {
            swizzleInstanceMethod(
                on: systemBgClass,
                original: #selector(UIView.layoutSubviews),
                swizzled: #selector(UIView.nagramGrouped_systemBgLayoutSubviews),
                from: UIView.self
            )
            // Hook `-[_UISystemBackgroundView setConfiguration:]` (verified at runtime
            // as taking a single ObjC object argument) so cell highlight/selection/reuse
            // configuration updates never flash back to 10pt corners before layout.
            let setConfigSel = NSSelectorFromString("setConfiguration:")
            if let method = class_getInstanceMethod(systemBgClass, setConfigSel),
               method_getNumberOfArguments(method) == 3 {
                var argType = [CChar](repeating: 0, count: 16)
                method_getArgumentType(method, 2, &argType, argType.count)
                if argType[0] == CChar(UnicodeScalar("@").value) {
                    swizzleInstanceMethod(
                        on: systemBgClass,
                        original: setConfigSel,
                        swizzled: #selector(UIView.nagramGrouped_systemBgSetConfiguration(_:)),
                        from: UIView.self
                    )
                }
            }
        }
        swizzleInstanceMethod(
            on: UISheetPresentationController.self,
            original: #selector(UIPresentationController.presentationTransitionWillBegin),
            swizzled: #selector(UISheetPresentationController.nagramGrouped_presentationTransitionWillBegin),
            from: UISheetPresentationController.self
        )
        swizzleInstanceMethod(
            on: UISheetPresentationController.self,
            original: #selector(UIPresentationController.containerViewWillLayoutSubviews),
            swizzled: #selector(UISheetPresentationController.nagramGrouped_containerViewWillLayoutSubviews),
            from: UISheetPresentationController.self
        )
        swizzleInstanceMethod(
            on: UISheetPresentationController.self,
            original: #selector(UIPresentationController.containerViewDidLayoutSubviews),
            swizzled: #selector(UISheetPresentationController.nagramGrouped_containerViewDidLayoutSubviews),
            from: UISheetPresentationController.self
        )
        swizzleInstanceMethod(
            on: UISheetPresentationController.self,
            original: #selector(UIPresentationController.presentationTransitionDidEnd(_:)),
            swizzled: #selector(UISheetPresentationController.nagramGrouped_presentationTransitionDidEnd(_:)),
            from: UISheetPresentationController.self
        )
        swizzleInstanceMethod(
            on: UISheetPresentationController.self,
            original: #selector(UIPresentationController.dismissalTransitionWillBegin),
            swizzled: #selector(UISheetPresentationController.nagramGrouped_dismissalTransitionWillBegin),
            from: UISheetPresentationController.self
        )
        swizzleInstanceMethod(
            on: UISheetPresentationController.self,
            original: #selector(UIPresentationController.dismissalTransitionDidEnd(_:)),
            swizzled: #selector(UISheetPresentationController.nagramGrouped_dismissalTransitionDidEnd(_:)),
            from: UISheetPresentationController.self
        )
        swizzleInstanceMethod(
            on: UISearchBar.self,
            original: #selector(UISearchBar.layoutSubviews),
            swizzled: #selector(UISearchBar.nagramGrouped_searchBarLayoutSubviews),
            from: UISearchBar.self
        )
        swizzleInstanceMethod(
            on: UISearchBar.self,
            original: #selector(UISearchBar.setShowsCancelButton(_:animated:)),
            swizzled: #selector(UISearchBar.nagramGrouped_setShowsCancelButton(_:animated:)),
            from: UISearchBar.self
        )
        swizzleInstanceMethod(
            on: UISearchBar.self,
            original: #selector(setter: UISearchBar.showsCancelButton),
            swizzled: #selector(UISearchBar.nagramGrouped_setShowsCancelButton(_:)),
            from: UISearchBar.self
        )
        swizzleInstanceMethod(
            on: UISearchBar.self,
            original: #selector(UIView.point(inside:with:)),
            swizzled: #selector(UISearchBar.nagramGrouped_searchBarPointInside(_:with:)),
            from: UISearchBar.self
        )
        swizzleInstanceMethod(
            on: UISearchBar.self,
            original: #selector(UIView.sizeThatFits(_:)),
            swizzled: #selector(UISearchBar.nagramGrouped_searchBarSizeThatFits(_:)),
            from: UISearchBar.self
        )
        swizzleInstanceMethod(
            on: UISearchBar.self,
            original: #selector(getter: UIView.intrinsicContentSize),
            swizzled: #selector(getter: UISearchBar.nagramGrouped_searchBarIntrinsicContentSize),
            from: UISearchBar.self
        )
        swizzleInstanceMethod(
            on: UISearchTextField.self,
            original: #selector(UISearchTextField.layoutSubviews),
            swizzled: #selector(UISearchTextField.nagramGrouped_searchTextFieldLayoutSubviews),
            from: UISearchTextField.self
        )
        if let searchContainerClass: AnyClass = NSClassFromString("_UISearchBarSearchContainerView") {
            swizzleInstanceMethod(
                on: searchContainerClass,
                original: #selector(UIView.layoutSubviews),
                swizzled: #selector(UIView.nagramGrouped_searchContainerLayoutSubviews),
                from: UIView.self
            )
        }

        toggleObserver = NotificationCenter.default.addObserver(
            forName: LiquidGlassLegacySettings.didChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                refreshAllActiveCollectionViews(animated: false)
            }
        }
        themeObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.themeDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                themedSearchCapsuleCache.removeAll()
                refreshAllActiveCollectionViews(animated: false)
            }
        }
        chromeSizeObserver = NotificationCenter.default.addObserver(
            forName: LiquidGlassChromeSizeSettings.didChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                defaultSearchCapsuleCache.removeAll()
                themedSearchCapsuleCache.removeAll()
                refreshAllActiveCollectionViews(animated: false)
            }
        }
    }

    // MARK: Swizzle Helper (never mutates superclass IMP)

    fileprivate static func swizzleInstanceMethod(
        on targetClass: AnyClass,
        original originalSelector: Selector,
        swizzled swizzledSelector: Selector,
        from sourceClass: AnyClass
    ) {
        guard let originalMethod = class_getInstanceMethod(targetClass, originalSelector),
              let swizzledMethod = class_getInstanceMethod(sourceClass, swizzledSelector) else {
            return
        }
        if targetClass !== sourceClass {
            let added = class_addMethod(
                targetClass,
                swizzledSelector,
                method_getImplementation(swizzledMethod),
                method_getTypeEncoding(swizzledMethod)
            )
            guard added else { return }
        }
        guard let targetSwizzled = class_getInstanceMethod(targetClass, swizzledSelector) else {
            return
        }
        let didAddOriginal = class_addMethod(
            targetClass,
            originalSelector,
            method_getImplementation(targetSwizzled),
            method_getTypeEncoding(targetSwizzled)
        )
        if didAddOriginal {
            class_replaceMethod(
                targetClass,
                swizzledSelector,
                method_getImplementation(originalMethod),
                method_getTypeEncoding(originalMethod)
            )
        } else {
            method_exchangeImplementations(originalMethod, targetSwizzled)
        }
    }

    // MARK: Collection & Cell Styling

    static func styleCollectionViewIfNeeded(_ collectionView: UICollectionView) {
        if #available(iOS 26.0, *) { return }
        guard collectionView.collectionViewLayout is UICollectionViewCompositionalLayout else {
            return
        }
        if !LiquidGlassLegacySettings.isEnabledNow {
            restoreCollectionViewIfNeeded(collectionView)
            return
        }
        syncSearchBarBottomSpacingIfNeeded(for: collectionView)
        guard isInsetGroupedCollectionView(collectionView) else {
            return
        }

        let backup: CollectionLayoutBackup
        if let existing = objc_getAssociatedObject(collectionView, &collectionBackupKey) as? CollectionLayoutBackup {
            backup = existing
        } else {
            let spacingBackup: CGFloat?
            if #available(iOS 17.0, *) {
                spacingBackup = nil
            } else if let compLayout = collectionView.collectionViewLayout as? UICollectionViewCompositionalLayout {
                spacingBackup = compLayout.configuration.interSectionSpacing
            } else {
                spacingBackup = nil
            }
            backup = CollectionLayoutBackup(
                directionalLayoutMargins: collectionView.directionalLayoutMargins,
                preservesSuperviewLayoutMargins: collectionView.preservesSuperviewLayoutMargins,
                iOS16InterSectionSpacing: spacingBackup
            )
            objc_setAssociatedObject(collectionView, &collectionBackupKey, backup, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }

        let desiredInset = NagramGroupedListMetrics.horizontalInset
        if collectionView.traitCollection.horizontalSizeClass == .compact {
            var margins = collectionView.directionalLayoutMargins
            if abs(margins.leading - desiredInset) > 0.5 || abs(margins.trailing - desiredInset) > 0.5 {
                collectionView.preservesSuperviewLayoutMargins = false
                margins.leading = desiredInset
                margins.trailing = desiredInset
                collectionView.directionalLayoutMargins = margins
            }
        }

        if #available(iOS 17.0, *) {
            // iOS 17–25 section spacing is driven natively by `.listSectionSpacing(.custom(24))`.
        } else if NagramGroupedListMetrics.iOS16InterSectionSpacingDelta > 0.5,
                  let compLayout = collectionView.collectionViewLayout as? UICollectionViewCompositionalLayout,
                  let origSpacing = backup.iOS16InterSectionSpacing,
                  origSpacing == 0.0 {
            let targetSpacing = NagramGroupedListMetrics.iOS16InterSectionSpacingDelta
            if abs(compLayout.configuration.interSectionSpacing - targetSpacing) > 0.5 {
                let updated = compLayout.configuration
                updated.interSectionSpacing = targetSpacing
                compLayout.configuration = updated
            }
        }

        // When an insetGrouped section expands or collapses dynamically (e.g.
        // UnifiedModelPicker, AppearanceSettingsView preview, AddProviderView steps),
        // surviving rows (first/last) may not receive a separate layoutSubviews pass
        // immediately. Detect per-section item-count changes and re-apply corners on
        // visible cells in those sections on the same layout pass, skipping departing
        // cells whose old section index is out of bounds of `currentCounts`.
        let sectionCount = max(0, collectionView.numberOfSections)
        var currentCounts: [Int] = []
        currentCounts.reserveCapacity(sectionCount)
        for s in 0..<sectionCount {
            currentCounts.append(collectionView.numberOfItems(inSection: s))
        }
        let previousCounts = objc_getAssociatedObject(collectionView, &sectionCountSnapshotKey) as? [Int]
        if previousCounts != currentCounts {
            objc_setAssociatedObject(collectionView, &sectionCountSnapshotKey, currentCounts, .OBJC_ASSOCIATION_COPY_NONATOMIC)
            if let prev = previousCounts {
                for cell in collectionView.visibleCells {
                    guard let listCell = cell as? UICollectionViewListCell,
                          let ip = collectionView.indexPath(for: listCell) else { continue }
                    let changed = NagramGroupedListMetrics.shouldRestyleVisibleCellSection(
                        ip.section,
                        previousCounts: prev,
                        currentCounts: currentCounts
                    )
                    if changed, isDataRowListCell(listCell, in: collectionView), isInsetGroupedCell(listCell, in: collectionView),
                       let spec = resolveCornerSpec(for: listCell, in: collectionView) {
                        let customView = listCell.backgroundConfiguration?.customView
                        for bg in resolveCellBackgroundViews(of: listCell) {
                            applyCornerSpec(spec, toBackgroundView: bg, customView: customView)
                        }
                        applyCellLayerIfNativeGrouped(spec, to: listCell)
                    }
                }
            }
        }
    }

    /// Returns all active background views attached directly to `cell`.
    /// Important: `UICollectionViewCell.h` guarantees `cell.backgroundView` and
    /// `cell.selectedBackgroundView` return `nil` whenever `cell.backgroundConfiguration`
    /// is non-nil (the default for `UICollectionViewListCell` and SwiftUI `List`).
    /// In that mode UIKit mounts `_UISystemBackgroundView` directly in `cell.subviews`
    /// behind `cell.contentView`, so we must discover it from `cell.subviews`.
    fileprivate static func resolveCellBackgroundViews(of cell: UICollectionViewListCell) -> [UIView] {
        var views: [UIView] = []
        if let bg = cell.backgroundView {
            views.append(bg)
        }
        if let selBg = cell.selectedBackgroundView, !views.contains(where: { $0 === selBg }) {
            views.append(selBg)
        }
        for subview in cell.subviews {
            guard subview !== cell.contentView else { continue }
            if views.contains(where: { $0 === subview }) { continue }
            let className = NSStringFromClass(type(of: subview))
            if className.contains("SystemBackgroundView") || className.contains("ListCellBackground") {
                views.append(subview)
            }
        }
        return views
    }

    fileprivate static func isDataRowListCell(
        _ cell: UICollectionViewListCell,
        in collectionView: UICollectionView,
        allowHintIndexPath: Bool = false
    ) -> Bool {
        let className = NSStringFromClass(type(of: cell))
        if className.contains("Header") || className.contains("Footer") {
            return false
        }
        if collectionView.indexPath(for: cell) != nil {
            return true
        }
        return allowHintIndexPath
    }

    static func styleListCellIfNeeded(
        _ cell: UICollectionViewListCell,
        hintIndexPath: IndexPath? = nil
    ) {
        if #available(iOS 26.0, *) { return }
        if !LiquidGlassLegacySettings.isEnabledNow {
            restoreCellBackgroundsIfNeeded(cell)
            return
        }
        guard let collectionView = enclosingCollectionView(of: cell),
              collectionView.collectionViewLayout is UICollectionViewCompositionalLayout else {
            return
        }
        guard isDataRowListCell(cell, in: collectionView, allowHintIndexPath: hintIndexPath != nil) else {
            return
        }
        guard isInsetGroupedCell(cell, in: collectionView) else {
            return
        }
        markInsetGrouped(collectionView)
        styleCollectionViewIfNeeded(collectionView)

        guard let spec = resolveCornerSpec(for: cell, in: collectionView, hintIndexPath: hintIndexPath) else {
            return
        }
        let customView = cell.backgroundConfiguration?.customView
        for bg in resolveCellBackgroundViews(of: cell) {
            applyCornerSpec(spec, toBackgroundView: bg, customView: customView)
        }
        applyCellLayerIfNativeGrouped(spec, to: cell)
    }

    static func styleSystemBackgroundViewIfNeeded(_ backgroundView: UIView) {
        if #available(iOS 26.0, *) { return }
        // `cell.backgroundView` is nil when `backgroundConfiguration != nil`, so identify
        // configuration-driven `_UISystemBackgroundView` by direct superview ownership.
        guard let cell = backgroundView.superview as? UICollectionViewListCell,
              backgroundView !== cell.contentView else {
            return
        }
        if !LiquidGlassLegacySettings.isEnabledNow {
            restoreCellBackgroundsIfNeeded(cell)
            return
        }
        guard let collectionView = enclosingCollectionView(of: cell),
              collectionView.collectionViewLayout is UICollectionViewCompositionalLayout,
              isDataRowListCell(cell, in: collectionView, allowHintIndexPath: false),
              isInsetGroupedCell(cell, in: collectionView) else {
            return
        }
        markInsetGrouped(collectionView)
        styleCollectionViewIfNeeded(collectionView)
        guard let spec = resolveCornerSpec(for: cell, in: collectionView) else {
            return
        }
        let customView = cell.backgroundConfiguration?.customView
        applyCornerSpec(spec, toBackgroundView: backgroundView, customView: customView)
        applyCellLayerIfNativeGrouped(spec, to: cell)
    }

    /// Synchronizes `cell.layer` only when UIKit itself already applied native
    /// grouped corners (~10pt) to `cell.layer` (or we styled it earlier). Leaves
    /// cells with unrounded `cell.layer` (such as `.listRowBackground(Color.clear)`
    /// custom banners) unclipped.
    private static func applyCellLayerIfNativeGrouped(
        _ spec: NagramGroupedListMetrics.RowCornerSpec,
        to cell: UICollectionViewListCell
    ) {
        let alreadyStyled = objc_getAssociatedObject(cell, &layerBackupKey) != nil
        let existingRadius = cell.layer.cornerRadius
        if alreadyStyled || (existingRadius >= 8.0 && existingRadius <= 13.0) {
            applyLayerSpec(spec, to: cell)
        }
    }

    // MARK: Corner Application & Restoration

    private static func resolveCornerSpec(
        for cell: UICollectionViewListCell,
        in collectionView: UICollectionView,
        hintIndexPath: IndexPath? = nil
    ) -> NagramGroupedListMetrics.RowCornerSpec? {
        let liveIndexPath = collectionView.indexPath(for: cell)
        let alreadyStyled = objc_getAssociatedObject(cell, &layerBackupKey) != nil
        // During animated section collapse, exiting cells detach from the data
        // source (`liveIndexPath == nil`) while UIKit still calls `apply(_:)` with
        // their old `hintIndexPath`. Preserve their existing corners instead of
        // clobbering them with an out-of-bounds 0pt square spec.
        if liveIndexPath == nil && alreadyStyled {
            return nil
        }
        guard let indexPath = liveIndexPath ?? hintIndexPath else {
            return nil
        }
        let section = indexPath.section
        guard section >= 0, section < collectionView.numberOfSections else {
            return nil
        }
        let rowCount = collectionView.numberOfItems(inSection: section)
        guard indexPath.item >= 0, indexPath.item < rowCount else {
            return nil
        }
        let height = cell.bounds.height
        if height < 12.0 && alreadyStyled {
            return nil
        }
        return NagramGroupedListMetrics.cornerSpec(
            row: indexPath.item,
            rowCount: rowCount,
            cellHeight: height
        )
    }

    private static func applyCornerSpec(
        _ spec: NagramGroupedListMetrics.RowCornerSpec,
        toBackgroundView backgroundView: UIView,
        customView: UIView?
    ) {
        // Respect any background view that already defines a custom non-system corner radius.
        let alreadyStyled = objc_getAssociatedObject(backgroundView, &layerBackupKey) != nil
        if NagramGroupedListMetrics.shouldPreserveCustomCornerRadius(
            backgroundView.layer.cornerRadius,
            wasAppliedByStyler: alreadyStyled
        ) {
            return
        }
        // If SwiftUI supplied a custom view that already sets its own custom radius,
        // leave that custom view untouched.
        if let customView,
           NagramGroupedListMetrics.shouldPreserveCustomCornerRadius(
               customView.layer.cornerRadius,
               wasAppliedByStyler: false
           ) {
            return
        }

        applyLayerSpec(spec, to: backgroundView)

        // Update internal UIKit system fill/effect subviews (e.g. `_colorView`,
        // `UIVisualEffectView`), never descending into SwiftUI hosting or custom views.
        for subview in backgroundView.subviews {
            if let customView, subview === customView { continue }
            let className = NSStringFromClass(type(of: subview))
            if className.contains("Hosting") { continue }
            let subStyled = objc_getAssociatedObject(subview, &layerBackupKey) != nil
            if NagramGroupedListMetrics.shouldPreserveCustomCornerRadius(
                subview.layer.cornerRadius,
                wasAppliedByStyler: subStyled
            ) {
                continue
            }
            applyLayerSpec(spec, to: subview)
        }
    }

    private static var isAnimatingToggleTransition = false

    private static func applyLayerSpec(
        _ spec: NagramGroupedListMetrics.RowCornerSpec,
        to view: UIView
    ) {
        if objc_getAssociatedObject(view, &layerBackupKey) == nil {
            let backup = LayerCornerBackup(layer: view.layer)
            objc_setAssociatedObject(view, &layerBackupKey, backup, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        let layer = view.layer
        let previousRadius = layer.cornerRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.cornerRadius = spec.radius
        layer.cornerCurve = .continuous
        layer.maskedCorners = spec.maskedCorners
        // Keep `masksToBounds = true` on `UICollectionViewListCell` even for middle
        // rows (`radius == 0`) so dynamically expanding/collapsing rows clip cleanly
        // to their animating bounds instead of spilling text over neighboring rows.
        layer.masksToBounds = (view is UICollectionViewListCell) ? true : spec.clipsToBounds
        CATransaction.commit()
        if isAnimatingToggleTransition && abs(previousRadius - spec.radius) > 0.5 {
            let anim = CABasicAnimation(keyPath: "cornerRadius")
            anim.fromValue = previousRadius
            anim.toValue = spec.radius
            anim.duration = 0.28
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(anim, forKey: "nagramGlassCornerTransition")
        }
    }

    private static func restoreCellBackgroundsIfNeeded(_ cell: UICollectionViewListCell) {
        let nativeSpec: NagramGroupedListMetrics.RowCornerSpec?
        if let collectionView = enclosingCollectionView(of: cell),
           isMarkedInsetGrouped(collectionView),
           let indexPath = collectionView.indexPath(for: cell),
           indexPath.section >= 0,
           indexPath.section < collectionView.numberOfSections {
            nativeSpec = NagramGroupedListMetrics.cornerSpec(
                row: indexPath.item,
                rowCount: collectionView.numberOfItems(inSection: indexPath.section),
                cellHeight: cell.bounds.height,
                targetRadius: NagramGroupedListMetrics.legacySystemCornerRadius
            )
        } else {
            nativeSpec = nil
        }

        for bg in resolveCellBackgroundViews(of: cell) {
            restoreBackgroundViewIfNeeded(bg, nativeSpec: nativeSpec)
        }
        restoreLayerIfNeeded(on: cell, nativeSpec: nativeSpec)
    }

    private static func restoreBackgroundViewIfNeeded(
        _ backgroundView: UIView,
        nativeSpec: NagramGroupedListMetrics.RowCornerSpec? = nil
    ) {
        restoreLayerIfNeeded(on: backgroundView, nativeSpec: nativeSpec)
        for subview in backgroundView.subviews {
            restoreLayerIfNeeded(on: subview, nativeSpec: nativeSpec)
        }
    }

    private static func restoreLayerIfNeeded(
        on view: UIView,
        nativeSpec: NagramGroupedListMetrics.RowCornerSpec?
    ) {
        guard let backup = objc_getAssociatedObject(view, &layerBackupKey) as? LayerCornerBackup else {
            return
        }
        let layer = view.layer
        let previousRadius = layer.cornerRadius
        let targetRadius = nativeSpec?.radius ?? backup.cornerRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let nativeSpec {
            layer.cornerRadius = nativeSpec.radius
            layer.cornerCurve = .continuous
            layer.maskedCorners = nativeSpec.maskedCorners
            layer.masksToBounds = nativeSpec.clipsToBounds
        } else {
            layer.cornerRadius = backup.cornerRadius
            layer.cornerCurve = backup.cornerCurve
            layer.maskedCorners = backup.maskedCorners
            layer.masksToBounds = backup.masksToBounds
        }
        CATransaction.commit()
        if isAnimatingToggleTransition && abs(previousRadius - targetRadius) > 0.5 {
            let anim = CABasicAnimation(keyPath: "cornerRadius")
            anim.fromValue = previousRadius
            anim.toValue = targetRadius
            anim.duration = 0.28
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(anim, forKey: "nagramGlassCornerTransition")
        }
        objc_setAssociatedObject(view, &layerBackupKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    private static func restoreCollectionViewIfNeeded(_ collectionView: UICollectionView) {
        restoreSearchTopInsetIfNeeded(collectionView)
        guard let backup = objc_getAssociatedObject(collectionView, &collectionBackupKey) as? CollectionLayoutBackup else {
            return
        }
        collectionView.preservesSuperviewLayoutMargins = backup.preservesSuperviewLayoutMargins
        collectionView.directionalLayoutMargins = backup.directionalLayoutMargins
        if let origSpacing = backup.iOS16InterSectionSpacing,
           let compLayout = collectionView.collectionViewLayout as? UICollectionViewCompositionalLayout {
            let updated = compLayout.configuration
            updated.interSectionSpacing = origSpacing
            compLayout.configuration = updated
        }
        objc_setAssociatedObject(collectionView, &collectionBackupKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    // MARK: Identification & Live Refresh

    fileprivate static func enclosingCollectionView(of view: UIView) -> UICollectionView? {
        var cursor: UIView? = view.superview
        while let current = cursor {
            if let cv = current as? UICollectionView { return cv }
            cursor = current.superview
        }
        return nil
    }

    fileprivate static func markInsetGrouped(_ collectionView: UICollectionView) {
        objc_setAssociatedObject(collectionView, &insetGroupedFlagKey, NSNumber(value: true), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    fileprivate static func isMarkedInsetGrouped(_ collectionView: UICollectionView) -> Bool {
        (objc_getAssociatedObject(collectionView, &insetGroupedFlagKey) as? NSNumber)?.boolValue == true
    }

    fileprivate static func isInsetGroupedCollectionView(_ collectionView: UICollectionView) -> Bool {
        if isMarkedInsetGrouped(collectionView) { return true }
        for cell in collectionView.visibleCells {
            if let listCell = cell as? UICollectionViewListCell,
               isInsetGroupedCell(listCell, in: collectionView) {
                markInsetGrouped(collectionView)
                return true
            }
        }
        return false
    }

    fileprivate static func isInsetGroupedCell(
        _ cell: UICollectionViewListCell,
        in collectionView: UICollectionView
    ) -> Bool {
        if NagramGroupedListMetrics.isInsetGroupedGeometry(
            cellFrame: cell.frame,
            collectionBounds: collectionView.bounds,
            safeAreaInsets: collectionView.safeAreaInsets
        ) {
            return true
        }
        // Fallback for layouts where `cell.frame` is full-width while `_UISystemBackgroundView`
        // itself carries the symmetric 16pt insetGrouped card margins.
        for bg in resolveCellBackgroundViews(of: cell) {
            let bgFrameInCV = cell.convert(bg.frame, to: collectionView)
            if NagramGroupedListMetrics.isInsetGroupedGeometry(
                cellFrame: bgFrameInCV,
                collectionBounds: collectionView.bounds,
                safeAreaInsets: collectionView.safeAreaInsets
            ) {
                return true
            }
        }
        // During transient swipe-action animations, `cell.frame` may shift slightly;
        // trust the cached classification once the collection view is known insetGrouped.
        return isMarkedInsetGrouped(collectionView)
    }

    // MARK: Global Sheet Corner Radius & Concentric Top Inset (36pt Concentric with 40pt Capsules)

    /// Returns `true` only for app-owned sheets (SwiftUI `PresentationHostingController` /
    /// `UIHostingController` or app-bundle view controllers) so system sheets such as
    /// `UIDocumentPickerViewController`, `UIActivityViewController`, `QLPreviewController`,
    /// or `SFSafariViewController` are never modified.
    private static func isAppOwnedSheet(_ sheet: UISheetPresentationController) -> Bool {
        let vc = sheet.presentedViewController
        let className = NSStringFromClass(type(of: vc))
        if className.contains("UIHostingController") || className.contains("PresentationHostingController") {
            return true
        }
        return Bundle(for: type(of: vc)) == Bundle.main
    }

    /// Locates a visible `UINavigationController` hosted by a modal sheet so we can
    /// align its `40pt` top-corner capsules concentrically with the `36pt` sheet corners.
    private static func findVisibleNavigationController(
        in vc: UIViewController,
        depth: Int = 0
    ) -> UINavigationController? {
        if let nav = vc as? UINavigationController {
            return (!nav.isNavigationBarHidden && !nav.navigationBar.isHidden) ? nav : nil
        }
        guard depth < 4 else { return nil }
        for child in vc.children {
            if let nav = findVisibleNavigationController(in: child, depth: depth + 1) {
                return nav
            }
        }
        return nil
    }

    /// Aligns all app-owned `UISheetPresentationController` sheets across the app to
    /// `LiquidGlassSheetMetrics.cornerRadius` (`36.0pt`, concentric with `40pt`
    /// top-corner circular buttons via `additionalSafeAreaInsets.top`) on
    /// iOS 16–25 when Liquid Glass is enabled. Preserves any sheet that explicitly
    /// set a custom radius `>= 16pt`, and restores both corner radius and safe-area
    /// inset immediately when Liquid Glass is turned OFF.
    static func styleSheetPresentationIfNeeded(_ sheet: UISheetPresentationController) {
        if #available(iOS 26.0, *) { return }
        guard isAppOwnedSheet(sheet) else { return }
        if !LiquidGlassLegacySettings.isEnabledNow {
            restoreSheetPresentationIfNeeded(sheet)
            return
        }
        let target = LiquidGlassSheetMetrics.cornerRadius
        let presentedVC = sheet.presentedViewController
        let backup: SheetCornerBackup
        if let existingBackup = objc_getAssociatedObject(sheet, &sheetCornerBackupKey) as? SheetCornerBackup {
            backup = existingBackup
        } else {
            if let existing = sheet.preferredCornerRadius,
               existing >= 16.0,
               abs(existing - target) > 0.5 {
                // Respect explicitly customized sheet radii.
                return
            }
            let created = SheetCornerBackup(
                originalRadius: sheet.preferredCornerRadius,
                originalAdditionalTopInset: presentedVC.additionalSafeAreaInsets.top
            )
            objc_setAssociatedObject(sheet, &sheetCornerBackupKey, created, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            backup = created
        }
        if sheet.preferredCornerRadius != target {
            sheet.preferredCornerRadius = target
        }

        // Shift navigation-bar sheets down so 40pt top-corner capsules sit at exact
        // `36 - 20 = 16pt` from the top edge (concentric with the 36pt sheet corners).
        // Skip full-height presentations that already extend under the status bar.
        if let nav = findVisibleNavigationController(in: presentedVC) {
            nav.navigationBar.nagramSuppressesLightModeGlassShadow = true
            let baseTopSafeArea = presentedVC.isViewLoaded
                ? max(0.0, presentedVC.view.safeAreaInsets.top - presentedVC.additionalSafeAreaInsets.top)
                : 0.0
            if baseTopSafeArea <= 4.0 {
                let topRowHeight = navContentRowHeight(of: nav.navigationBar)
                let delta = LiquidGlassSheetMetrics.concentricTopInset(forNavBarHeight: topRowHeight)
                let desiredTop = backup.originalAdditionalTopInset + delta
                if abs(presentedVC.additionalSafeAreaInsets.top - desiredTop) > 0.5 {
                    presentedVC.additionalSafeAreaInsets.top = desiredTop
                }
                backup.didApplyConcentricTopInset = true
            } else if backup.didApplyConcentricTopInset {
                if abs(presentedVC.additionalSafeAreaInsets.top - backup.originalAdditionalTopInset) > 0.5 {
                    presentedVC.additionalSafeAreaInsets.top = backup.originalAdditionalTopInset
                }
                backup.didApplyConcentricTopInset = false
            }
        }
    }

    // A page sheet rounds the foreground only. Match the *visible* radius
    // of the UIKit-scaled presenter. Do not mask a window or touch descendants.
    static func rearRadius(width: CGFloat, rendered: CGFloat, window: CGFloat,
                           top: CGFloat, frontTop: CGFloat, target: CGFloat) -> CGFloat? {
        guard width > 0, window > 0, rendered > window * 0.80,
              rendered < window - 1, top > 0, top < frontTop - 1 else { return nil }
        let scale = rendered / width
        guard scale >= 0.80, scale <= 1.001 else { return nil }
        return target / scale
    }

    /// Pure decision helper for live-transition rear-corner retargeting:
    /// returns `true` when an active non-additive `"cornerRadius"` animation is
    /// still aiming at a different radius (e.g. UIKit's 10pt default) and should
    /// be retargeted in place while preserving its native `fromValue` and spring
    /// physics.
    static func shouldRetargetRearCornerAnimation(
        existingTo: CGFloat?,
        modelRadius: CGFloat,
        target: CGFloat
    ) -> Bool {
        if let existingTo {
            return abs(existingTo - target) > 0.01
        }
        return abs(modelRadius - target) > 0.01
    }

    /// Computes retargeted `(from, to)` values for BOTH non-additive and
    /// additive (`UIViewPropertyAnimator` / `CASpringAnimation`) `"cornerRadius"`
    /// animations, preserving the visible starting radius while moving the
    /// destination directly to `target` with zero snap. Returns `nil` when the
    /// animation already targets `target`.
    static func retargetRearCornerAnimationValues(
        isAdditive: Bool,
        existingFrom: CGFloat?,
        existingTo: CGFloat?,
        modelRadius: CGFloat,
        presentationRadius: CGFloat?,
        target: CGFloat
    ) -> (from: CGFloat, to: CGFloat)? {
        if isAdditive {
            let oldToDelta = existingTo ?? 0
            guard abs((modelRadius + oldToDelta) - target) > 0.01 else { return nil }
            let startVisible = existingFrom.map { modelRadius + $0 }
                ?? presentationRadius
                ?? modelRadius
            return (from: startVisible - target, to: 0)
        }
        guard shouldRetargetRearCornerAnimation(
            existingTo: existingTo,
            modelRadius: modelRadius,
            target: target
        ) else { return nil }
        let startVisible = existingFrom ?? presentationRadius ?? modelRadius
        return (from: startVisible, to: target)
    }

    /// Pure decision helper for dismissal transitions: if UIKit explicitly seeded
    /// a dismissal `"cornerRadius"` animation (non-additive or additive) from
    /// `original` (10pt) instead of our applied concentric radius, patch
    /// `fromValue` so dismissal smoothly interpolates back to full-screen corners.
    static func patchedDismissalFromValue(
        isAdditive: Bool = false,
        existingFrom: CGFloat?,
        modelRadius: CGFloat = 0,
        original: CGFloat,
        applied: CGFloat
    ) -> CGFloat? {
        guard let existingFrom, abs(applied - original) > 0.5 else { return nil }
        if isAdditive {
            let startVisible = modelRadius + existingFrom
            guard abs(startVisible - original) < 0.5 else { return nil }
            return applied - modelRadius
        }
        guard abs(existingFrom - original) < 0.5 else { return nil }
        return applied
    }

    static func refreshRearIfSettled(_ sheet: UISheetPresentationController) {
        guard let backup = objc_getAssociatedObject(sheet, &sheetCornerBackupKey) as? SheetCornerBackup,
              backup.settled, !backup.isDismissing else { return }
        syncRear(sheet, preserveAnimation: true)
    }

    static func beginRearPresentation(_ sheet: UISheetPresentationController) {
        guard let backup = objc_getAssociatedObject(sheet, &sheetCornerBackupKey) as? SheetCornerBackup else { return }
        backup.isDismissing = false
        backup.settled = true
        syncRear(sheet, preserveAnimation: true)
        sheet.presentedViewController.transitionCoordinator?.animate(alongsideTransition: { _ in
            syncRear(sheet, preserveAnimation: true)
        }, completion: nil)
        DispatchQueue.main.async { [weak sheet] in
            guard let sheet else { return }
            refreshRearIfSettled(sheet)
        }
    }

    static func beginRearDismissal(_ sheet: UISheetPresentationController) {
        guard let backup = objc_getAssociatedObject(sheet, &sheetCornerBackupKey) as? SheetCornerBackup else { return }
        backup.isDismissing = true
        // Keep the concentric rear radius during dismissal instead of snapping
        // back to UIKit's 10pt before the sheet slides down; if UIKit seeds a
        // dismissal animation from 10pt, patch its `fromValue` to our applied
        // concentric radius so it un-rounds seamlessly.
        sheet.presentedViewController.transitionCoordinator?.animate(alongsideTransition: { _ in
            patchDismissalRearAnimations(sheet)
        }, completion: nil)
        DispatchQueue.main.async { [weak sheet] in
            guard let sheet else { return }
            patchDismissalRearAnimations(sheet)
        }
    }

    static func finishRearDismissal(_ sheet: UISheetPresentationController, completed: Bool) {
        guard let backup = objc_getAssociatedObject(sheet, &sheetCornerBackupKey) as? SheetCornerBackup else { return }
        backup.isDismissing = false
        if completed {
            settleRear(sheet, visible: false)
        } else {
            backup.settled = true
            syncRear(sheet, preserveAnimation: true)
        }
    }

    private static func patchDismissalRearAnimations(_ sheet: UISheetPresentationController) {
        guard let backup = objc_getAssociatedObject(sheet, &sheetCornerBackupKey) as? SheetCornerBackup,
              backup.isDismissing else { return }
        for entry in backup.rearCorners {
            guard let layer = entry.layer, let keys = layer.animationKeys() else { continue }
            for key in keys {
                guard let anim = layer.animation(forKey: key) as? CABasicAnimation,
                      anim.keyPath == "cornerRadius",
                      let fromNum = anim.fromValue as? NSNumber,
                      let patchedFrom = patchedDismissalFromValue(
                        isAdditive: anim.isAdditive,
                        existingFrom: CGFloat(fromNum.doubleValue),
                        modelRadius: layer.cornerRadius,
                        original: entry.original,
                        applied: entry.applied
                      ),
                      let copy = anim.copy() as? CABasicAnimation else { continue }
                copy.fromValue = patchedFrom
                layer.add(copy, forKey: key)
            }
        }
    }

    private static func applyRearCornerRadius(
        _ target: CGFloat,
        to layer: CALayer,
        preserveAnimation: Bool
    ) {
        var retargeted = false
        if preserveAnimation, let keys = layer.animationKeys() {
            for key in keys {
                guard let anim = layer.animation(forKey: key) as? CABasicAnimation,
                      anim.keyPath == "cornerRadius" else { continue }
                let existingFrom = (anim.fromValue as? NSNumber).map { CGFloat($0.doubleValue) }
                let existingTo = (anim.toValue as? NSNumber).map { CGFloat($0.doubleValue) }
                guard let retargetedValues = retargetRearCornerAnimationValues(
                    isAdditive: anim.isAdditive,
                    existingFrom: existingFrom,
                    existingTo: existingTo,
                    modelRadius: layer.cornerRadius,
                    presentationRadius: layer.presentation()?.cornerRadius,
                    target: target
                ), let copy = anim.copy() as? CABasicAnimation else {
                    retargeted = true
                    continue
                }
                copy.fromValue = retargetedValues.from
                copy.toValue = retargetedValues.to
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.cornerRadius = target
                layer.cornerCurve = .continuous
                CATransaction.commit()
                layer.add(copy, forKey: key)
                retargeted = true
            }
        }
        guard !retargeted else { return }
        if abs(layer.cornerRadius - target) > 0.01 || layer.cornerCurve != .continuous {
            if preserveAnimation && UIView.inheritedAnimationDuration > 0 {
                layer.cornerCurve = .continuous
                layer.cornerRadius = target
            } else {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.cornerRadius = target
                layer.cornerCurve = .continuous
                CATransaction.commit()
            }
        }
    }

    private static func syncRear(_ sheet: UISheetPresentationController, preserveAnimation: Bool) {
        guard let backup = objc_getAssociatedObject(sheet, &sheetCornerBackupKey) as? SheetCornerBackup else { return }
        guard LiquidGlassLegacySettings.isEnabledNow,
              UIDevice.current.userInterfaceIdiom == .phone,
              let front = sheet.presentedView, let window = front.window,
              let rear = sheet.presentingViewController.viewIfLoaded, rear.window === window,
              !backup.isDismissing,
              !sheet.presentedViewController.isBeingDismissed else { return }
        let frontFrame = front.convert(front.bounds, to: window)
        guard frontFrame.width >= window.bounds.width - 2 else { return }
        var cursor: UIView? = rear
        while let v = cursor, v !== window, v !== sheet.containerView {
            cursor = v.superview
            let layer = v.layer
            guard layer.cornerRadius > 0, layer.masksToBounds,
                  layer.maskedCorners.contains(.layerMinXMinYCorner),
                  layer.maskedCorners.contains(.layerMaxXMinYCorner) else { continue }
            let frame = v.convert(v.bounds, to: window)
            guard abs(frame.midX - window.bounds.midX) < 2,
                  frame.height > window.bounds.height * 0.7,
                  let r = rearRadius(width: v.bounds.width, rendered: frame.width,
                    window: window.bounds.width, top: frame.minY, frontTop: frontFrame.minY,
                    target: LiquidGlassSheetMetrics.cornerRadius) else { continue }
            if let entry = backup.rearCorners.first(where: { $0.layer === layer }) {
                entry.applied = r
            } else {
                backup.rearCorners.append(RearCorner(layer, target: r))
            }
            applyRearCornerRadius(r, to: layer, preserveAnimation: preserveAnimation)
        }
    }

    static func settleRear(_ sheet: UISheetPresentationController, visible: Bool) {
        guard let backup = objc_getAssociatedObject(sheet, &sheetCornerBackupKey) as? SheetCornerBackup else { return }
        backup.settled = visible
        if !visible {
            backup.isDismissing = false
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            for entry in backup.rearCorners {
                if let layer = entry.layer, abs(layer.cornerRadius - entry.applied) < 0.01 {
                    layer.cornerRadius = entry.original
                    layer.cornerCurve = entry.originalCurve
                }
            }
            backup.rearCorners.removeAll()
            return
        }
        syncRear(sheet, preserveAnimation: false)
    }

    private static func restoreSheetPresentationIfNeeded(_ sheet: UISheetPresentationController) {
        settleRear(sheet, visible: false)
        guard let backup = objc_getAssociatedObject(sheet, &sheetCornerBackupKey) as? SheetCornerBackup else {
            return
        }
        sheet.preferredCornerRadius = backup.originalRadius
        let presentedVC = sheet.presentedViewController
        if let nav = findVisibleNavigationController(in: presentedVC) {
            nav.navigationBar.nagramSuppressesLightModeGlassShadow = false
        }
        if backup.didApplyConcentricTopInset {
            if abs(presentedVC.additionalSafeAreaInsets.top - backup.originalAdditionalTopInset) > 0.5 {
                presentedVC.additionalSafeAreaInsets.top = backup.originalAdditionalTopInset
            }
        }
        objc_setAssociatedObject(sheet, &sheetCornerBackupKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    private static func refreshPresentedSheets(from rootVC: UIViewController?, enabled: Bool) {
        var current = rootVC
        while let vc = current {
            if let sheet = vc.sheetPresentationController {
                if enabled {
                    styleSheetPresentationIfNeeded(sheet)
                    settleRear(sheet, visible: true)
                } else {
                    restoreSheetPresentationIfNeeded(sheet)
                }
            }
            current = vc.presentedViewController
        }
    }

    static func refreshAllActiveCollectionViews(animated: Bool = false) {
        if #available(iOS 26.0, *) { return }
        let enabled = LiquidGlassLegacySettings.isEnabledNow
        // Animate ONLY the in-place `cornerRadius` CABasicAnimation on grouped
        // cards rather than wrapping window-wide layout passes in a UIView
        // animation (which slides shrinking list sections & safe-area layers
        // downward at the bottom of the screen when toggling Liquid Glass off).
        isAnimatingToggleTransition = animated
        defer { isAnimatingToggleTransition = false }
        UIView.performWithoutAnimation {
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                for window in windowScene.windows {
                    refreshCollectionViews(in: window, enabled: enabled)
                    refreshPresentedSheets(from: window.rootViewController, enabled: enabled)
                }
            }
        }
    }

    // MARK: Global Liquid Glass Capsule Search Bars (`.searchable`, Nagram 44pt / 22pt radius)

    /// Nagram `SearchBarNode(.glass)` & `NavigationBarSearchContentNode` specs:
    /// `44pt` pill (`22pt` full-capsule radius, matching 44pt top nav & `×` close
    /// capsules), `14pt` breathing gap below the 44pt top nav capsules (so the
    /// pill never crowds `<`, sort, or `+` circles even inside UIKit's 52pt
    /// `_UINavigationBarSearchContainer`), `+6pt` search loupe leading inset
    /// (~14–16pt from left rim), and `8pt` gap before the `44×44pt` `×` glass pill.
    static var searchFieldTargetHeight: CGFloat { LiquidGlassChromeSizeSettings.controlDiameter }
    static var searchFieldCornerRadius: CGFloat { searchFieldTargetHeight * 0.5 }
    static let searchBarTopCapsuleGap: CGFloat = 14.0
    /// Extra `contentInset.top` applied to `.searchable` SwiftUI lists so the
    /// `6pt` bottom overhang of our `44pt` pill inside UIKit's `52pt` search
    /// drawer never crushes the gap to the first grouped card (`0.33pt` → `14pt`,
    /// strictly symmetric with `searchBarTopCapsuleGap = 14pt`).
    static let searchBarDrawerBottomCompensation: CGFloat = 14.0
    /// Smaller compensation while search is active (nav title row collapsed,
    /// pill centered inside the bar without overhanging its bottom edge).
    static let searchBarActiveBottomCompensation: CGFloat = 3.0
    static let searchBarBottomPadding: CGFloat = 8.0
    static let searchBarExpandedHeight: CGFloat = 60.0 // Nagram NavigationBarSearchContentNode.nominalHeight
    static let searchIconHorizontalOffset: CGFloat = 6.0
    static let searchTextHorizontalOffset: CGFloat = 4.0
    static let searchClearHorizontalOffset: CGFloat = -4.0
    static var searchCancelCapsuleDiameter: CGFloat { LiquidGlassChromeSizeSettings.controlDiameter }
    static let searchCancelGap: CGFloat = 8.0
    private static var isStylingSearchBar = false

    /// Fallback frosted capsule surface for standalone `UISearchTextField`s.
    private static let searchCapsuleBackgroundColor = UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(white: 0.16, alpha: 0.96)
        } else {
            return UIColor(white: 1.0, alpha: 0.96)
        }
    }

    private static var defaultSearchCapsuleCache: [String: UIImage] = [:]
    private static var themedSearchCapsuleCache: [String: UIImage] = [:]

    private static func resolvedSearchCapsuleImage(isDark: Bool, themeRevision: String) -> UIImage {
        let sizeTag = LiquidGlassChromeSizeSettings.isCompact40ptNow ? "40" : "44"
        guard NagramOpticsThemeBridge.isCustomThemeActive(), !themeRevision.isEmpty else {
            let key = "\(sizeTag)|\(isDark ? "d" : "l")"
            if let hit = defaultSearchCapsuleCache[key] {
                return hit
            }
            let built = makeSearchCapsuleImage(isDark: isDark, fillOverride: nil, strokeOverride: nil)
            defaultSearchCapsuleCache[key] = built
            return built
        }
        let cacheKey = "\(sizeTag)|\(themeRevision)|\(isDark ? "d" : "l")"
        if let hit = themedSearchCapsuleCache[cacheKey] {
            return hit
        }
        let traits = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
        let fill = NagramOpticsThemeBridge.groupedCardBackground()
            .resolvedColor(with: traits)
            .withAlphaComponent(0.96)
        let stroke = NagramOpticsThemeBridge.borderColor()
            .resolvedColor(with: traits)
            .withAlphaComponent(isDark ? 0.55 : 0.45)
        let built = makeSearchCapsuleImage(isDark: isDark, fillOverride: fill, strokeOverride: stroke)
        themedSearchCapsuleCache[cacheKey] = built
        return built
    }

    private static func makeSearchCapsuleImage(
        isDark: Bool,
        fillOverride: UIColor?,
        strokeOverride: UIColor?
    ) -> UIImage {
        let h = searchFieldTargetHeight
        let r = searchFieldCornerRadius
        let w = h + 1.0
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { _ in
            let rect = CGRect(x: 0.25, y: 0.25, width: w - 0.5, height: h - 0.5)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: r - 0.25)
            let fill = fillOverride ?? (isDark
                ? UIColor(white: 0.16, alpha: 0.96)
                : UIColor(white: 1.0, alpha: 0.96))
            let stroke = strokeOverride ?? (isDark
                ? UIColor(white: 1.0, alpha: 0.14)
                : UIColor(white: 0.0, alpha: 0.08))
            fill.setFill()
            path.fill()
            stroke.setStroke()
            path.lineWidth = 0.5
            path.stroke()
        }
        return img.resizableImage(
            withCapInsets: UIEdgeInsets(top: 0, left: r, bottom: 0, right: r),
            resizingMode: .stretch
        )
    }

    private static func enclosingNavigationBar(of view: UIView) -> UINavigationBar? {
        var current = view.superview
        var depth = 0
        while let parent = current, depth < 8 {
            if let navBar = parent as? UINavigationBar {
                return navBar
            }
            current = parent.superview
            depth += 1
        }
        return nil
    }

    private static func navigationBarContentView(in bar: UINavigationBar) -> UIView? {
        for subview in bar.subviews {
            let name = NSStringFromClass(type(of: subview))
            if name.contains("NavigationBarContentView") || (name.contains("ContentView") && !name.contains("Search")) {
                return subview
            }
        }
        return nil
    }

    private static func navContentRowHeight(of bar: UINavigationBar) -> CGFloat {
        if let cv = navigationBarContentView(in: bar), cv.bounds.height > 1.0 {
            return cv.bounds.height
        }
        let h = bar.bounds.height
        return h > 1.0 ? min(h, 56.0) : 56.0
    }

    private static func isInsideNavigationBar(_ view: UIView) -> Bool {
        if enclosingNavigationBar(of: view) != nil {
            return true
        }
        var current = view.superview
        var depth = 0
        while let parent = current, depth < 8 {
            let name = NSStringFromClass(type(of: parent))
            if name.contains("NavigationBar") {
                return true
            }
            current = parent.superview
            depth += 1
        }
        return false
    }

    private static func isCancelCandidateButton(_ button: UIButton) -> Bool {
        let name = NSStringFromClass(type(of: button))
        if name.contains("NagramSettingsBackCapsule") {
            return false
        }
        if name.contains("NavigationButton") || name.contains("Cancel") || name.contains("BarButton") {
            return true
        }
        if !(button.title(for: .normal) ?? "").isEmpty { return true }
        if !(button.titleLabel?.text ?? "").isEmpty { return true }
        if !(button.configuration?.title ?? "").isEmpty { return true }
        if button.attributedTitle(for: .normal) != nil { return true }
        if button.configuration?.attributedTitle != nil { return true }
        return false
    }

    private static func findCancelButton(
        in searchBar: UISearchBar,
        excluding textField: UIView,
        navBar: UINavigationBar?
    ) -> UIButton? {
        func scan(root: UIView, skip: Set<ObjectIdentifier>) -> UIButton? {
            var queue: [UIView] = root.subviews
            var idx = 0
            while idx < queue.count {
                let v = queue[idx]
                idx += 1
                if skip.contains(ObjectIdentifier(v)) || v is UISegmentedControl {
                    continue
                }
                if let btn = v as? UIButton, isCancelCandidateButton(btn) {
                    return btn
                }
                queue.append(contentsOf: v.subviews)
            }
            return nil
        }

        let skipBase: Set<ObjectIdentifier> = [ObjectIdentifier(textField)]
        if let inside = scan(root: searchBar, skip: skipBase) {
            return inside
        }
        if let wrapper = searchBar.superview, wrapper !== navBar {
            let wrapperClass = NSStringFromClass(type(of: wrapper))
            if wrapperClass.contains("Search") {
                var skipWrapper = skipBase
                skipWrapper.insert(ObjectIdentifier(searchBar))
                if let sibling = scan(root: wrapper, skip: skipWrapper) {
                    return sibling
                }
            }
        }
        return nil
    }

    private static func isSearchBarActiveInNav(_ searchBar: UISearchBar, navBar: UINavigationBar?) -> Bool {
        if searchBar.showsCancelButton || searchBar.searchTextField.isFirstResponder {
            return true
        }
        if let navBar, let contentView = navigationBarContentView(in: navBar),
           contentView.frame.height > 1.0 {
            let barFrameInNav = searchBar.convert(searchBar.bounds, to: navBar)
            if barFrameInNav.height >= 36.0 && barFrameInNav.minY < contentView.frame.midY {
                return true
            }
        }
        return false
    }

    private static func styleCancelButtonAsGlassClose(
        _ button: UIButton,
        in container: UIView,
        searchBar: UISearchBar,
        textField: UISearchTextField,
        backup: SearchBarStyleBackup
    ) {
        if backup.styledCancelButton !== button {
            if let old = backup.styledCancelButton {
                restoreCancelButton(old, backup: backup)
            }
            backup.styledCancelButton = button
            backup.originalCancelTitleAlpha = button.titleLabel?.alpha ?? 1.0
            backup.originalCancelTitleHidden = button.titleLabel?.isHidden ?? false
            backup.originalCancelNormalTitleColor = button.titleColor(for: .normal)
            backup.originalCancelHighlightedTitleColor = button.titleColor(for: .highlighted)
            backup.originalCancelDisabledTitleColor = button.titleColor(for: .disabled)
            backup.originalCancelSelectedTitleColor = button.titleColor(for: .selected)
            backup.originalCancelTintColor = button.tintColor
            backup.originalCancelConfiguration = button.configuration
        }

        if (button.accessibilityLabel ?? "").isEmpty {
            let labelText = button.title(for: .normal)
                ?? button.titleLabel?.text
                ?? button.configuration?.title
                ?? "Cancel"
            button.accessibilityLabel = labelText
        }

        button.clipsToBounds = false
        button.superview?.clipsToBounds = false
        button.setTitleColor(.clear, for: .normal)
        button.setTitleColor(.clear, for: .highlighted)
        button.setTitleColor(.clear, for: .disabled)
        button.setTitleColor(.clear, for: .selected)
        button.tintColor = .clear
        if var cfg = button.configuration {
            cfg.baseForegroundColor = .clear
            if var attr = cfg.attributedTitle {
                attr.uiKit.foregroundColor = UIColor.clear
                cfg.attributedTitle = attr
            }
            button.configuration = cfg
        }
        if let titleLabel = button.titleLabel {
            if titleLabel.alpha > 0.01 { titleLabel.alpha = 0.0 }
            if !titleLabel.isHidden { titleLabel.isHidden = true }
        }
        for sub in button.subviews where !(sub is NagramSearchCancelGlassOverlay) {
            if let lbl = sub as? UILabel {
                if lbl.alpha > 0.01 { lbl.alpha = 0.0 }
                if !lbl.isHidden { lbl.isHidden = true }
            }
        }

        let d = searchCancelCapsuleDiameter
        let overlay: NagramSearchCancelGlassOverlay
        if let existing = button.subviews.first(where: { $0 is NagramSearchCancelGlassOverlay }) as? NagramSearchCancelGlassOverlay {
            overlay = existing
        } else {
            let created = NagramSearchCancelGlassOverlay(frame: CGRect(x: 0, y: 0, width: d, height: d))
            button.addSubview(created)
            overlay = created
        }
        overlay.syncColors()

        // Align 44x44pt circular glass close capsule to Nagram SearchBarNode(.glass):
        // 16pt trailing margin, 8pt gap from search pill, strictly centered on pill midY.
        let isRTL = searchBar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let barBoundsInContainer = container.convert(searchBar.bounds, from: searchBar)
        let sideMargin: CGFloat = 16.0
        let buttonX: CGFloat = isRTL
            ? (barBoundsInContainer.minX + sideMargin)
            : (barBoundsInContainer.maxX - sideMargin - d)
        let buttonY = round((textField.frame.midY - d * 0.5) * 2.0) * 0.5
        let targetButtonFrameInContainer = CGRect(x: buttonX, y: buttonY, width: d, height: d)
        let targetButtonFrame: CGRect
        if let btnSuper = button.superview, btnSuper !== container {
            targetButtonFrame = btnSuper.convert(targetButtonFrameInContainer, from: container)
        } else {
            targetButtonFrame = targetButtonFrameInContainer
        }
        if abs(button.frame.origin.x - targetButtonFrame.origin.x) > 0.25
            || abs(button.frame.origin.y - targetButtonFrame.origin.y) > 0.25
            || abs(button.frame.width - targetButtonFrame.width) > 0.25
            || abs(button.frame.height - targetButtonFrame.height) > 0.25 {
            button.frame = targetButtonFrame
        }
        let targetOverlayFrame = CGRect(
            x: round((button.bounds.width - d) * 0.5 * 2.0) * 0.5,
            y: round((button.bounds.height - d) * 0.5 * 2.0) * 0.5,
            width: d,
            height: d
        )
        if overlay.frame != targetOverlayFrame {
            overlay.frame = targetOverlayFrame
        }
        if button.subviews.last !== overlay {
            button.bringSubviewToFront(overlay)
        }
        overlay.suppressSiblingTitleLabels()

        // Size search pill cleanly with exact 8pt gap to the 44pt close capsule.
        var fieldFrame = textField.frame
        if isRTL {
            let minFieldX = targetButtonFrameInContainer.maxX + searchCancelGap
            let maxFieldX = barBoundsInContainer.maxX - sideMargin
            let newW = max(120.0, maxFieldX - minFieldX)
            if abs(fieldFrame.origin.x - minFieldX) > 0.5 || abs(fieldFrame.width - newW) > 0.5 {
                fieldFrame.origin.x = minFieldX
                fieldFrame.size.width = newW
                textField.frame = fieldFrame
            }
        } else {
            let minFieldX = barBoundsInContainer.minX + sideMargin
            let maxFieldX = targetButtonFrameInContainer.minX - searchCancelGap
            let newW = max(120.0, maxFieldX - minFieldX)
            if abs(fieldFrame.origin.x - minFieldX) > 0.5 || abs(fieldFrame.width - newW) > 0.5 {
                fieldFrame.origin.x = minFieldX
                fieldFrame.size.width = newW
                textField.frame = fieldFrame
            }
        }
    }

    private static func restoreCancelButton(_ button: UIButton, backup: SearchBarStyleBackup) {
        for sub in button.subviews where sub is NagramSearchCancelGlassOverlay {
            sub.removeFromSuperview()
        }
        if let originalCfg = backup.originalCancelConfiguration {
            button.configuration = originalCfg
        }
        button.setTitleColor(backup.originalCancelNormalTitleColor, for: .normal)
        button.setTitleColor(backup.originalCancelHighlightedTitleColor, for: .highlighted)
        button.setTitleColor(backup.originalCancelDisabledTitleColor, for: .disabled)
        button.setTitleColor(backup.originalCancelSelectedTitleColor, for: .selected)
        button.tintColor = backup.originalCancelTintColor
        button.titleLabel?.alpha = backup.originalCancelTitleAlpha
        button.titleLabel?.isHidden = backup.originalCancelTitleHidden
        for sub in button.subviews {
            if let lbl = sub as? UILabel {
                lbl.alpha = backup.originalCancelTitleAlpha
                lbl.isHidden = backup.originalCancelTitleHidden
            }
        }
    }

    private static func setSearchContainerClipping(
        for searchBar: UISearchBar,
        container: UIView,
        navBar: UINavigationBar?,
        allowOverflow: Bool
    ) {
        if searchBar.clipsToBounds == allowOverflow {
            searchBar.clipsToBounds = !allowOverflow
        }
        if container.clipsToBounds == allowOverflow {
            container.clipsToBounds = !allowOverflow
        }
        var current = searchBar.superview
        var depth = 0
        while let parent = current, parent !== navBar, depth < 4 {
            let name = NSStringFromClass(type(of: parent))
            if name.contains("Search") {
                if parent.clipsToBounds == allowOverflow {
                    parent.clipsToBounds = !allowOverflow
                }
            }
            current = parent.superview
            depth += 1
        }
    }

    static func enclosingSearchBar(of view: UIView) -> UISearchBar? {
        var current = view.superview
        var depth = 0
        while let parent = current, depth < 6 {
            if let bar = parent as? UISearchBar {
                return bar
            }
            current = parent.superview
            depth += 1
        }
        return nil
    }

    static func searchBarPointInside(_ point: CGPoint, original: Bool, for searchBar: UISearchBar) -> Bool {
        if original { return true }
        if #available(iOS 26.0, *) { return false }
        guard LiquidGlassLegacySettings.isEnabledNow else { return false }
        guard !searchBar.isHidden, searchBar.alpha > 0.05, searchBar.bounds.height >= 40.0 else {
            return false
        }
        let fieldRect = searchBar.searchTextField.convert(searchBar.searchTextField.bounds, to: searchBar)
        if fieldRect.height > 1.0 && fieldRect.contains(point) {
            return true
        }
        if let backup = objc_getAssociatedObject(searchBar, &searchBarBackupKey) as? SearchBarStyleBackup,
           let cancelBtn = backup.styledCancelButton,
           !cancelBtn.isHidden,
           cancelBtn.alpha > 0.05 {
            let btnRect = cancelBtn.convert(cancelBtn.bounds, to: searchBar)
            if btnRect.contains(point) {
                return true
            }
        }
        return false
    }

    static func handleShowsCancelButtonChange(on searchBar: UISearchBar, animated: Bool) {
        if #available(iOS 26.0, *) { return }
        guard LiquidGlassLegacySettings.isEnabledNow else { return }
        styleSearchBarIfNeeded(searchBar)
        Task { @MainActor [weak searchBar] in
            guard let searchBar else { return }
            styleSearchBarIfNeeded(searchBar)
        }
        if animated {
            Task { @MainActor [weak searchBar] in
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard let searchBar else { return }
                styleSearchBarIfNeeded(searchBar)
            }
        }
    }

    static func adjustedSearchBarSize(_ size: CGSize, for searchBar: UISearchBar) -> CGSize {
        if #available(iOS 26.0, *) { return size }
        guard LiquidGlassLegacySettings.isEnabledNow else { return size }
        guard size.height != UIView.noIntrinsicMetric else { return size }
        // Preserve collapsed / hidden drawer states so default-collapsed `.searchable`
        // pages (e.g. Environment Variables) never flash open during push transitions.
        if searchBar.isHidden || searchBar.alpha < 0.05 || size.height < 1.0 {
            return size
        }
        let baseHeight: CGFloat = isInsideNavigationBar(searchBar)
            ? searchBarExpandedHeight
            : (searchFieldTargetHeight + 16.0)
        let minHeight = searchBar.showsScopeBar ? (baseHeight + 44.0) : baseHeight
        if size.height >= minHeight {
            return size
        }
        return CGSize(width: size.width, height: minHeight)
    }

    static func styleSearchBarIfNeeded(_ searchBar: UISearchBar) {
        if #available(iOS 26.0, *) { return }
        if !LiquidGlassLegacySettings.isEnabledNow {
            restoreSearchBarIfNeeded(searchBar)
            return
        }
        guard !isStylingSearchBar else { return }
        isStylingSearchBar = true
        defer { isStylingSearchBar = false }

        let backup: SearchBarStyleBackup
        if let existing = objc_getAssociatedObject(searchBar, &searchBarBackupKey) as? SearchBarStyleBackup {
            backup = existing
        } else {
            let created = SearchBarStyleBackup(
                originalBackgroundImage: searchBar.searchFieldBackgroundImage(for: .normal),
                originalBackgroundPositionAdjustment: searchBar.searchFieldBackgroundPositionAdjustment,
                originalSearchIconAdjustment: searchBar.positionAdjustment(for: .search),
                originalClearIconAdjustment: searchBar.positionAdjustment(for: .clear),
                originalSearchTextAdjustment: searchBar.searchTextPositionAdjustment
            )
            objc_setAssociatedObject(
                searchBar,
                &searchBarBackupKey,
                created,
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
            backup = created
        }

        let barHeight = searchBar.bounds.height
        let textField = searchBar.searchTextField

        // Supply a 44pt-tall stretchable Nagram `.glass` capsule image (22pt radius).
        let style = searchBar.traitCollection.userInterfaceStyle
        let themeRev = NagramOpticsThemeBridge.themeRevision()
        if !backup.didApplyBackgroundImage || backup.appliedInterfaceStyle != style || backup.appliedThemeRevision != themeRev {
            let pillImage = resolvedSearchCapsuleImage(isDark: style == .dark, themeRevision: themeRev)
            searchBar.setSearchFieldBackgroundImage(pillImage, for: .normal)
            let wasFirstApply = !backup.didApplyBackgroundImage
            backup.didApplyBackgroundImage = true
            backup.appliedInterfaceStyle = style
            backup.appliedThemeRevision = themeRev
            // Only request relayout if the drawer is already expanded (>= 36pt);
            // avoid forcing collapsed `.searchable` bars open during push transitions.
            if wasFirstApply && barHeight >= 36.0 {
                searchBar.invalidateIntrinsicContentSize()
                enclosingNavigationBar(of: searchBar)?.setNeedsLayout()
            }
        }
        if NagramOpticsThemeBridge.isCustomThemeActive() {
            textField.textColor = NagramOpticsThemeBridge.primaryTextColor()
            textField.tintColor = NagramOpticsThemeBridge.controlTintColor()
        } else {
            textField.textColor = .label
            textField.tintColor = nil
        }

        // Shift magnifying glass & placeholder text right (~14–16pt from left rim)
        // so content clears the 22pt semicircular capsule edge, matching Nagram.
        if !backup.didAdjustIconAndTextOffsets {
            searchBar.setPositionAdjustment(
                UIOffset(horizontal: searchIconHorizontalOffset, vertical: 0),
                for: .search
            )
            searchBar.setPositionAdjustment(
                UIOffset(horizontal: searchClearHorizontalOffset, vertical: 0),
                for: .clear
            )
            searchBar.searchTextPositionAdjustment = UIOffset(
                horizontal: searchTextHorizontalOffset,
                vertical: 0
            )
            backup.didAdjustIconAndTextOffsets = true
        }

        let navBar = enclosingNavigationBar(of: searchBar)
        let searchActive = isSearchBarActiveInNav(searchBar, navBar: navBar)

        // Smoothly fade collapsed search bars (Nagram SearchBarPlaceholderNode L377)
        // so default-collapsed `.searchable` pages never flash a partial pill on entry.
        if barHeight < 36.0 && !searchActive {
            let collapseAlpha = max(0.0, min(1.0, (barHeight - 8.0) / 16.0))
            if abs(textField.alpha - collapseAlpha) > 0.02 {
                textField.alpha = collapseAlpha
            }
        } else if textField.alpha < 0.99 {
            textField.alpha = 1.0
        }

        // Position the 44pt pill cleanly:
        // - Inactive under top 44pt nav capsules: full 14pt gap below capsule bottom.
        //   Allow up to +10pt unclipped bottom overhang ONLY when fully expanded
        //   (barHeight >= 48pt) so UIKit's 52pt `_UINavigationBarSearchContainer`
        //   never crushes the top gap down to 6pt; restore clipping while collapsing.
        // - Active search (nav title row collapsed): vertically centered in the bar.
        if let container = textField.superview {
            let fullyExpanded = (barHeight >= 48.0) || searchActive
            setSearchContainerClipping(
                for: searchBar,
                container: container,
                navBar: navBar,
                allowOverflow: fullyExpanded
            )

            if barHeight >= 40.0 || searchActive {
                let effectiveBarHeight = max(barHeight, searchFieldTargetHeight)
                let targetHeight = min(searchFieldTargetHeight, max(36.0, effectiveBarHeight))
                var desiredYInBar: CGFloat
                let maxYInBar: CGFloat
                if searchActive {
                    desiredYInBar = max(4.0, (effectiveBarHeight - targetHeight) * 0.5)
                    maxYInBar = max(desiredYInBar, effectiveBarHeight - targetHeight + 6.0)
                } else if let navBar,
                          let contentView = navigationBarContentView(in: navBar),
                          !contentView.isHidden,
                          contentView.alpha > 0.05,
                          contentView.frame.height > 1.0 {
                    let capsuleBottomInNavBar = contentView.frame.midY + LiquidGlassNavBarMetrics.toolbarCapsuleDiameter * 0.5
                    let capsuleBottomInSearchBar = searchBar.convert(
                        CGPoint(x: 0, y: capsuleBottomInNavBar),
                        from: navBar
                    ).y
                    desiredYInBar = max(searchBarTopCapsuleGap, capsuleBottomInSearchBar + searchBarTopCapsuleGap)
                    maxYInBar = fullyExpanded
                        ? max(desiredYInBar, effectiveBarHeight - targetHeight + 10.0)
                        : max(0.0, effectiveBarHeight - targetHeight)
                } else if isInsideNavigationBar(searchBar) {
                    desiredYInBar = max(searchBarTopCapsuleGap, (effectiveBarHeight - targetHeight) * 0.5)
                    maxYInBar = fullyExpanded
                        ? max(desiredYInBar, effectiveBarHeight - targetHeight + 10.0)
                        : max(0.0, effectiveBarHeight - targetHeight)
                } else {
                    desiredYInBar = max(0.0, (effectiveBarHeight - targetHeight) * 0.5)
                    maxYInBar = max(0.0, effectiveBarHeight - targetHeight)
                }
                let clampedYInBar = min(desiredYInBar, maxYInBar)
                let targetYInContainer = container.convert(
                    CGPoint(x: 0, y: clampedYInBar),
                    from: searchBar
                ).y
                let currentFrame = textField.frame
                if abs(currentFrame.origin.y - targetYInContainer) > 0.25
                    || abs(currentFrame.height - targetHeight) > 0.25 {
                    let updatedFrame = CGRect(
                        x: currentFrame.origin.x,
                        y: targetYInContainer,
                        width: currentFrame.width,
                        height: targetHeight
                    )
                    textField.frame = updatedFrame
                }

                // Style active Cancel button as Nagram 44×44pt circular Liquid Glass `×` pill.
                // Do NOT require `cancelButton.alpha > 0.01` when `showsCancelButton` is true:
                // UIKit inserts the cancel button at alpha=0 before animating it to 1 without
                // always calling `UISearchBar.layoutSubviews` again.
                if let cancelButton = findCancelButton(in: searchBar, excluding: textField, navBar: navBar),
                   (searchBar.showsCancelButton
                    || (searchActive && !cancelButton.isHidden && (cancelButton.alpha > 0.01 || cancelButton.bounds.width > 1.0))) {
                    styleCancelButtonAsGlassClose(
                        cancelButton,
                        in: container,
                        searchBar: searchBar,
                        textField: textField,
                        backup: backup
                    )
                } else if let oldCancel = backup.styledCancelButton {
                    restoreCancelButton(oldCancel, backup: backup)
                    backup.styledCancelButton = nil
                }
            }
        }

        styleSearchTextFieldIfNeeded(textField, hasCustomBarImage: true)

        // Notify Settings chrome so persistent `<` back capsule hides immediately
        // when search activates and reappears when search dismisses, and keep the
        // hosted `.searchable` list's bottom gap symmetric with `searchBarTopCapsuleGap`.
        if let navBar {
            NagramSettingsChromeBridge.syncSearchState(on: navBar)
            syncSearchTopInsetForNavBar(navBar, searchActive: searchActive)
        }
    }

    private static func resolveOwningSearchController(for collectionView: UICollectionView) -> UISearchController? {
        var responder: UIResponder? = collectionView.next
        var nearestVC: UIViewController?
        while let current = responder {
            if let vc = current as? UIViewController {
                nearestVC = vc
                break
            }
            responder = current.next
        }
        var vcCursor = nearestVC
        var depth = 0
        while let vc = vcCursor, depth < 6 {
            if vc is UINavigationController { break }
            if let sc = vc.navigationItem.searchController {
                return sc
            }
            vcCursor = vc.parent
            depth += 1
        }
        return nil
    }

    private static func syncSearchTopInsetForNavBar(_ navBar: UINavigationBar, searchActive: Bool) {
        var responder: UIResponder? = navBar.next
        var ownerNav: UINavigationController?
        while let current = responder {
            if let nav = current as? UINavigationController {
                ownerNav = nav
                break
            }
            responder = current.next
        }
        guard let topView = ownerNav?.topViewController?.viewIfLoaded else { return }
        var queue: [UIView] = topView.subviews
        var idx = 0
        while idx < queue.count {
            let current = queue[idx]
            idx += 1
            if let cv = current as? UICollectionView,
               cv.collectionViewLayout is UICollectionViewCompositionalLayout,
               cv.contentInsetAdjustmentBehavior != .never,
               cv.bounds.height >= 120.0 {
                syncSearchBarBottomSpacingIfNeeded(for: cv, overrideSearchActive: searchActive)
                continue
            }
            queue.append(contentsOf: current.subviews)
        }
    }

    static func syncSearchBarBottomSpacingIfNeeded(
        for collectionView: UICollectionView,
        overrideSearchActive: Bool? = nil
    ) {
        if #available(iOS 26.0, *) { return }
        guard LiquidGlassLegacySettings.isEnabledNow else {
            restoreSearchTopInsetIfNeeded(collectionView)
            return
        }
        guard collectionView.window != nil,
              collectionView.bounds.height >= 120.0,
              collectionView.contentInsetAdjustmentBehavior != .never else {
            return
        }
        guard let searchController = resolveOwningSearchController(for: collectionView) else {
            restoreSearchTopInsetIfNeeded(collectionView)
            return
        }
        let isActive = overrideSearchActive
            ?? (searchController.isActive
                || searchController.searchBar.showsCancelButton
                || searchController.searchBar.searchTextField.isFirstResponder)
        let desired: CGFloat = isActive
            ? searchBarActiveBottomCompensation
            : searchBarDrawerBottomCompensation

        let backup: SearchTopInsetBackup
        if let existing = objc_getAssociatedObject(collectionView, &searchTopInsetBackupKey) as? SearchTopInsetBackup {
            backup = existing
        } else {
            let created = SearchTopInsetBackup()
            objc_setAssociatedObject(
                collectionView,
                &searchTopInsetBackupKey,
                created,
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
            backup = created
        }

        let delta = desired - backup.appliedTopCompensation
        guard abs(delta) > 0.25 else { return }

        let oldAdjustedTop = collectionView.adjustedContentInset.top
        let wasAtRestTop = !collectionView.isTracking
            && !collectionView.isDragging
            && !collectionView.isDecelerating
            && abs(collectionView.contentOffset.y + oldAdjustedTop) <= 2.5

        var inset = collectionView.contentInset
        inset.top = max(0.0, inset.top + delta)
        collectionView.contentInset = inset
        backup.appliedTopCompensation = desired

        if wasAtRestTop {
            var offset = collectionView.contentOffset
            offset.y -= delta
            collectionView.contentOffset = offset
        }
    }

    private static func restoreSearchTopInsetIfNeeded(_ collectionView: UICollectionView) {
        guard let backup = objc_getAssociatedObject(collectionView, &searchTopInsetBackupKey) as? SearchTopInsetBackup else {
            return
        }
        let applied = backup.appliedTopCompensation
        if abs(applied) > 0.25 {
            var inset = collectionView.contentInset
            inset.top = max(0.0, inset.top - applied)
            collectionView.contentInset = inset
        }
        objc_setAssociatedObject(collectionView, &searchTopInsetBackupKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func restoreSearchBarIfNeeded(_ searchBar: UISearchBar) {
        if let backup = objc_getAssociatedObject(searchBar, &searchBarBackupKey) as? SearchBarStyleBackup {
            if backup.didApplyBackgroundImage {
                searchBar.setSearchFieldBackgroundImage(backup.originalBackgroundImage, for: .normal)
            }
            if backup.didAdjustPosition {
                searchBar.searchFieldBackgroundPositionAdjustment = backup.originalBackgroundPositionAdjustment
            }
            if backup.didAdjustIconAndTextOffsets {
                searchBar.setPositionAdjustment(backup.originalSearchIconAdjustment, for: .search)
                searchBar.setPositionAdjustment(backup.originalClearIconAdjustment, for: .clear)
                searchBar.searchTextPositionAdjustment = backup.originalSearchTextAdjustment
            }
            if let cancelButton = backup.styledCancelButton {
                restoreCancelButton(cancelButton, backup: backup)
            }
            searchBar.searchTextField.alpha = 1.0
            objc_setAssociatedObject(searchBar, &searchBarBackupKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            searchBar.invalidateIntrinsicContentSize()
            enclosingNavigationBar(of: searchBar)?.setNeedsLayout()
        }
        restoreSearchTextFieldIfNeeded(searchBar.searchTextField)
    }

    static func styleSearchTextFieldIfNeeded(
        _ textField: UISearchTextField,
        hasCustomBarImage: Bool? = nil
    ) {
        if #available(iOS 26.0, *) { return }
        if !LiquidGlassLegacySettings.isEnabledNow {
            restoreSearchTextFieldIfNeeded(textField)
            return
        }
        let h = textField.bounds.height
        guard h > 1.0 else { return }

        let backup: SearchTextFieldBackup
        if let existing = objc_getAssociatedObject(textField, &searchTextFieldBackupKey) as? SearchTextFieldBackup {
            backup = existing
        } else {
            let created = SearchTextFieldBackup(textField: textField)
            objc_setAssociatedObject(
                textField,
                &searchTextFieldBackupKey,
                created,
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
            backup = created
        }

        let usesBarCapsuleImage: Bool
        if let hasCustomBarImage {
            usesBarCapsuleImage = hasCustomBarImage
        } else {
            var cursor = textField.superview
            var foundImage = false
            while let parent = cursor {
                if let bar = parent as? UISearchBar {
                    foundImage = (objc_getAssociatedObject(bar, &searchBarBackupKey) as? SearchBarStyleBackup)?.didApplyBackgroundImage == true
                    break
                }
                cursor = parent.superview
            }
            usesBarCapsuleImage = foundImage
        }

        let radius = h * 0.5
        let isDark = textField.traitCollection.userInterfaceStyle == .dark
        let rimColor = isDark
            ? UIColor(white: 1.0, alpha: 0.14).cgColor
            : UIColor(white: 0.0, alpha: 0.08).cgColor

        if usesBarCapsuleImage {
            // The 52pt stretchable `searchFieldBackgroundImage` owns the fill and
            // 0.5pt hairline rim so no double-tint or double-stroke appears.
            if textField.backgroundColor != .clear {
                textField.backgroundColor = .clear
                backup.didApplyBackgroundColor = true
            }
            let layer = textField.layer
            if abs(layer.cornerRadius - radius) > 0.25 {
                layer.cornerRadius = radius
            }
            if layer.cornerCurve != .circular {
                layer.cornerCurve = .circular
            }
            if !layer.masksToBounds {
                layer.masksToBounds = true
            }
            if layer.borderWidth != 0.0 {
                layer.borderWidth = 0.0
            }
            if layer.borderColor != nil {
                layer.borderColor = nil
            }
        } else {
            if !backup.didApplyBackgroundColor {
                textField.backgroundColor = searchCapsuleBackgroundColor
                backup.didApplyBackgroundColor = true
            }
            let layer = textField.layer
            if abs(layer.cornerRadius - radius) > 0.25 {
                layer.cornerRadius = radius
            }
            if layer.cornerCurve != .circular {
                layer.cornerCurve = .circular
            }
            if !layer.masksToBounds {
                layer.masksToBounds = true
            }
            if abs(layer.borderWidth - 0.5) > 0.1 {
                layer.borderWidth = 0.5
            }
            layer.borderColor = rimColor
        }

        // Round UIKit's internal `_UISearchBarSearchFieldBackgroundView` so its
        // default 10pt corner radius never shows through the full capsule shape.
        for subview in textField.subviews {
            let className = NSStringFromClass(type(of: subview))
            guard className.contains("Background") else { continue }
            if objc_getAssociatedObject(subview, &layerBackupKey) == nil {
                objc_setAssociatedObject(
                    subview,
                    &layerBackupKey,
                    LayerCornerBackup(layer: subview.layer),
                    .OBJC_ASSOCIATION_RETAIN_NONATOMIC
                )
            }
            let subRadius = subview.bounds.height > 1.0 ? subview.bounds.height * 0.5 : radius
            let subLayer = subview.layer
            if abs(subLayer.cornerRadius - subRadius) > 0.25 {
                subLayer.cornerRadius = subRadius
            }
            if subLayer.cornerCurve != .circular {
                subLayer.cornerCurve = .circular
            }
            if !subLayer.masksToBounds {
                subLayer.masksToBounds = true
            }
        }
    }

    static func restoreSearchTextFieldIfNeeded(_ textField: UISearchTextField) {
        if let backup = objc_getAssociatedObject(textField, &searchTextFieldBackupKey) as? SearchTextFieldBackup {
            if backup.didApplyBackgroundColor {
                textField.backgroundColor = backup.backgroundColor
            }
            textField.layer.cornerRadius = backup.cornerRadius
            textField.layer.cornerCurve = backup.cornerCurve
            textField.layer.masksToBounds = backup.masksToBounds
            textField.layer.borderWidth = backup.borderWidth
            textField.layer.borderColor = backup.borderColor
            objc_setAssociatedObject(textField, &searchTextFieldBackupKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        for subview in textField.subviews {
            restoreLayerIfNeeded(on: subview, nativeSpec: nil)
        }
    }

    private static func refreshCollectionViews(in root: UIView, enabled: Bool) {
        if let searchBar = root as? UISearchBar {
            if enabled {
                styleSearchBarIfNeeded(searchBar)
            } else {
                restoreSearchBarIfNeeded(searchBar)
            }
            searchBar.setNeedsLayout()
        } else if let searchField = root as? UISearchTextField {
            if enabled {
                styleSearchTextFieldIfNeeded(searchField)
            } else {
                restoreSearchTextFieldIfNeeded(searchField)
            }
            searchField.setNeedsLayout()
        }
        if let collectionView = root as? UICollectionView,
           collectionView.collectionViewLayout is UICollectionViewCompositionalLayout {
            if enabled {
                styleCollectionViewIfNeeded(collectionView)
                for cell in collectionView.visibleCells {
                    if let listCell = cell as? UICollectionViewListCell {
                        styleListCellIfNeeded(listCell)
                    }
                }
            } else {
                restoreCollectionViewIfNeeded(collectionView)
                for cell in collectionView.visibleCells {
                    if let listCell = cell as? UICollectionViewListCell {
                        restoreCellBackgroundsIfNeeded(listCell)
                    }
                }
            }
            collectionView.collectionViewLayout.invalidateLayout()
            collectionView.setNeedsLayout()
        }
        for subview in root.subviews {
            refreshCollectionViews(in: subview, enabled: enabled)
        }
    }
}

// MARK: - Swizzled UIKit Entry Points

private extension UICollectionViewListCell {
    @objc func nagramGrouped_layoutSubviews() {
        self.nagramGrouped_layoutSubviews()
        NagramGroupedListStyler.styleListCellIfNeeded(self)
    }

    @objc func nagramGrouped_apply(_ layoutAttributes: UICollectionViewLayoutAttributes) {
        self.nagramGrouped_apply(layoutAttributes)
        guard layoutAttributes.representedElementCategory == .cell else { return }
        NagramGroupedListStyler.styleListCellIfNeeded(self, hintIndexPath: layoutAttributes.indexPath)
    }
}

private extension UICollectionView {
    @objc func nagramGrouped_collectionLayoutSubviews() {
        self.nagramGrouped_collectionLayoutSubviews()
        NagramGroupedListStyler.styleCollectionViewIfNeeded(self)
    }
}

private extension UIView {
    @objc func nagramGrouped_systemBgLayoutSubviews() {
        self.nagramGrouped_systemBgLayoutSubviews()
        NagramGroupedListStyler.styleSystemBackgroundViewIfNeeded(self)
    }

    @objc func nagramGrouped_systemBgSetConfiguration(_ configuration: AnyObject?) {
        self.nagramGrouped_systemBgSetConfiguration(configuration)
        NagramGroupedListStyler.styleSystemBackgroundViewIfNeeded(self)
    }
}

private extension UISheetPresentationController {
    @objc func nagramGrouped_presentationTransitionWillBegin() {
        NagramGroupedListStyler.styleSheetPresentationIfNeeded(self)
        self.nagramGrouped_presentationTransitionWillBegin()
        NagramGroupedListStyler.beginRearPresentation(self)
    }

    @objc func nagramGrouped_containerViewWillLayoutSubviews() {
        NagramGroupedListStyler.styleSheetPresentationIfNeeded(self)
        self.nagramGrouped_containerViewWillLayoutSubviews()
        NagramGroupedListStyler.refreshRearIfSettled(self)
    }

    @objc func nagramGrouped_containerViewDidLayoutSubviews() {
        self.nagramGrouped_containerViewDidLayoutSubviews()
        NagramGroupedListStyler.refreshRearIfSettled(self)
    }

    @objc func nagramGrouped_presentationTransitionDidEnd(_ completed: Bool) {
        self.nagramGrouped_presentationTransitionDidEnd(completed)
        NagramGroupedListStyler.settleRear(self, visible: completed)
    }

    @objc func nagramGrouped_dismissalTransitionWillBegin() {
        self.nagramGrouped_dismissalTransitionWillBegin()
        NagramGroupedListStyler.beginRearDismissal(self)
    }

    @objc func nagramGrouped_dismissalTransitionDidEnd(_ completed: Bool) {
        self.nagramGrouped_dismissalTransitionDidEnd(completed)
        NagramGroupedListStyler.finishRearDismissal(self, completed: completed)
    }
}

private extension UISearchBar {
    @objc func nagramGrouped_searchBarLayoutSubviews() {
        self.nagramGrouped_searchBarLayoutSubviews()
        NagramGroupedListStyler.styleSearchBarIfNeeded(self)
    }

    @objc func nagramGrouped_setShowsCancelButton(_ showsCancelButton: Bool, animated: Bool) {
        self.nagramGrouped_setShowsCancelButton(showsCancelButton, animated: animated)
        NagramGroupedListStyler.handleShowsCancelButtonChange(on: self, animated: animated)
    }

    @objc func nagramGrouped_setShowsCancelButton(_ showsCancelButton: Bool) {
        self.nagramGrouped_setShowsCancelButton(showsCancelButton)
        NagramGroupedListStyler.handleShowsCancelButtonChange(on: self, animated: false)
    }

    @objc func nagramGrouped_searchBarPointInside(_ point: CGPoint, with event: UIEvent?) -> Bool {
        let original = self.nagramGrouped_searchBarPointInside(point, with: event)
        return NagramGroupedListStyler.searchBarPointInside(point, original: original, for: self)
    }

    @objc func nagramGrouped_searchBarSizeThatFits(_ size: CGSize) -> CGSize {
        let original = self.nagramGrouped_searchBarSizeThatFits(size)
        return NagramGroupedListStyler.adjustedSearchBarSize(original, for: self)
    }

    @objc var nagramGrouped_searchBarIntrinsicContentSize: CGSize {
        let original = self.nagramGrouped_searchBarIntrinsicContentSize
        return NagramGroupedListStyler.adjustedSearchBarSize(original, for: self)
    }
}

private extension UISearchTextField {
    @objc func nagramGrouped_searchTextFieldLayoutSubviews() {
        self.nagramGrouped_searchTextFieldLayoutSubviews()
        NagramGroupedListStyler.styleSearchTextFieldIfNeeded(self)
        if let searchBar = NagramGroupedListStyler.enclosingSearchBar(of: self) {
            NagramGroupedListStyler.styleSearchBarIfNeeded(searchBar)
        }
    }
}

private extension UIView {
    @objc func nagramGrouped_searchContainerLayoutSubviews() {
        self.nagramGrouped_searchContainerLayoutSubviews()
        if let searchBar = NagramGroupedListStyler.enclosingSearchBar(of: self) {
            NagramGroupedListStyler.styleSearchBarIfNeeded(searchBar)
        }
    }
}

// MARK: - Global AppTheme Grouped List Surface Styler (iOS 16–26+, Glass-Independent)

/// Applies active `AppTheme` grouped-list canvas (`groupedPageBackground`) and
/// card (`groupedCardBackground`) colors across all system `.insetGrouped` /
/// `.grouped` SwiftUI `List` / `Form` and UIKit `UITableView` screens on
/// iOS 16–26+, regardless of whether iOS 16–25 Liquid Glass is enabled.
///
/// Strict non-interference guarantees:
/// 1. 100% no-op and immediate clean restoration when Default Theme is active.
/// 2. Never touches `NativeAccordionList`, `MessageListV3`, `.plain` lists,
///    `.scrollContentBackground(.hidden)` transparent lists, or cells with
///    custom `.listRowBackground` views.
/// 3. Preserves UIKit highlight/selection feedback on tapped cells.
@MainActor
enum AppThemeGroupedSurfaceStyler {
    private static var didInstall = false
    private static var themeObserver: NSObjectProtocol?

    nonisolated(unsafe) private static var bgBackupKey: UInt8 = 0
    nonisolated(unsafe) private static var separatorBackupKey: UInt8 = 0
    nonisolated(unsafe) private static var switchTintBackupKey: UInt8 = 0

    private final class BackgroundColorBackup: NSObject {
        let originalColor: UIColor?
        let wasOriginallyClear: Bool
        let wasOriginallyExplicitClear: Bool
        init(originalColor: UIColor?) {
            self.originalColor = originalColor
            if let c = originalColor {
                var alpha: CGFloat = 1.0
                if c.getWhite(nil, alpha: &alpha) || c.getRed(nil, green: nil, blue: nil, alpha: &alpha) {
                    let isClear = alpha < 0.01
                    self.wasOriginallyClear = isClear
                    self.wasOriginallyExplicitClear = isClear
                } else {
                    let isClear = (c == .clear)
                    self.wasOriginallyClear = isClear
                    self.wasOriginallyExplicitClear = isClear
                }
            } else {
                // `backgroundColor == nil` renders transparent; distinguish from
                // explicit `.clear` (used by `.scrollContentBackground(.hidden)`).
                self.wasOriginallyClear = true
                self.wasOriginallyExplicitClear = false
            }
        }
    }

    private final class SeparatorColorBackup: NSObject {
        let originalColor: UIColor?
        init(originalColor: UIColor?) {
            self.originalColor = originalColor
        }
    }

    private static var chatWallpaperSheetKey: UInt8 = 0

    static func setChatWallpaperTintedSheet(_ enabled: Bool, on rootView: UIView) {
        let current = (objc_getAssociatedObject(rootView, &chatWallpaperSheetKey) as? NSNumber)?.boolValue ?? false
        if current != enabled {
            objc_setAssociatedObject(
                rootView,
                &chatWallpaperSheetKey,
                enabled ? NSNumber(value: true) : nil,
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
        refreshTree(rootView)
    }

    private static func isInsideChatWallpaperTintedSheet(_ view: UIView) -> Bool {
        var cursor: UIView? = view
        while let current = cursor {
            if (objc_getAssociatedObject(current, &chatWallpaperSheetKey) as? NSNumber)?.boolValue == true {
                return true
            }
            cursor = current.superview
        }
        return false
    }

    private static func chatSheetWallpaperCardColor() -> UIColor? {
        guard NagramOpticsThemeBridge.hasActiveWallpaper() else { return nil }
        guard NagramOpticsThemeBridge.activeWallpaperCardColor(false) != nil
            || NagramOpticsThemeBridge.activeWallpaperCardColor(true) != nil
            || NagramOpticsThemeBridge.activeWallpaperTintColor(false) != nil
            || NagramOpticsThemeBridge.activeWallpaperTintColor(true) != nil else {
            return nil
        }
        return UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let base = (NagramOpticsThemeBridge.activeWallpaperCardColor(isDark)
                ?? NagramOpticsThemeBridge.activeWallpaperTintColor(isDark)
                ?? NagramOpticsThemeBridge.groupedCardBackground())
                .resolvedColor(with: traits)
            if isDark {
                return NagramGlassUIView.blend(base, with: .white, fraction: 0.10).withAlphaComponent(0.78)
            } else {
                return NagramGlassUIView.blend(.white, with: base, fraction: 0.45).withAlphaComponent(0.78)
            }
        }
    }

    static func installIfNeeded() {
        guard !didInstall else { return }
        didInstall = true

        NagramGroupedListStyler.swizzleInstanceMethod(
            on: UICollectionView.self,
            original: #selector(UICollectionView.layoutSubviews),
            swizzled: #selector(UICollectionView.appTheme_collectionLayoutSubviews),
            from: UICollectionView.self
        )
        NagramGroupedListStyler.swizzleInstanceMethod(
            on: UICollectionViewListCell.self,
            original: #selector(UICollectionViewListCell.layoutSubviews),
            swizzled: #selector(UICollectionViewListCell.appTheme_listCellLayoutSubviews),
            from: UICollectionViewListCell.self
        )
        let bgClassName = ("_UISystem" as NSString).appendingFormat("BackgroundView") as String
        if let systemBgClass = NSClassFromString(bgClassName) {
            NagramGroupedListStyler.swizzleInstanceMethod(
                on: systemBgClass,
                original: #selector(UIView.layoutSubviews),
                swizzled: #selector(UIView.appTheme_systemBgLayoutSubviews),
                from: UIView.self
            )
            let setConfigSel = NSSelectorFromString("setConfiguration:")
            if let method = class_getInstanceMethod(systemBgClass, setConfigSel),
               method_getNumberOfArguments(method) == 3 {
                var argType = [CChar](repeating: 0, count: 16)
                method_getArgumentType(method, 2, &argType, argType.count)
                if argType[0] == CChar(UnicodeScalar("@").value) {
                    NagramGroupedListStyler.swizzleInstanceMethod(
                        on: systemBgClass,
                        original: setConfigSel,
                        swizzled: #selector(UIView.appTheme_systemBgSetConfiguration(_:)),
                        from: UIView.self
                    )
                }
            }
        }
        NagramGroupedListStyler.swizzleInstanceMethod(
            on: UITableView.self,
            original: #selector(UITableView.layoutSubviews),
            swizzled: #selector(UITableView.appTheme_tableViewLayoutSubviews),
            from: UITableView.self
        )
        NagramGroupedListStyler.swizzleInstanceMethod(
            on: UITableViewCell.self,
            original: #selector(UITableViewCell.layoutSubviews),
            swizzled: #selector(UITableViewCell.appTheme_tableCellLayoutSubviews),
            from: UITableViewCell.self
        )

        themeObserver = NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.themeDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                refreshAllActiveSurfaces()
            }
        }
    }

    // MARK: UICollectionView (SwiftUI List / Form)

    private static func isThemeableGroupedDataCell(
        _ cell: UICollectionViewListCell,
        in collectionView: UICollectionView
    ) -> Bool {
        // Strictly exclude supplementary section headers / footers (`ListCollectionViewHeaderFooter`,
        // where `indexPath(for:)` is `nil` and class name carries Header/Footer).
        guard NagramGroupedListStyler.isDataRowListCell(cell, in: collectionView, allowHintIndexPath: false) else {
            return false
        }
        guard cell.backgroundConfiguration?.customView == nil else {
            return false
        }
        if let bgConfig = cell.backgroundConfiguration {
            let resolved: UIColor = bgConfig.resolvedBackgroundColor(for: cell.tintColor ?? .tintColor)
            var alpha: CGFloat = 1.0
            if resolved.getWhite(nil, alpha: &alpha) || resolved.getRed(nil, green: nil, blue: nil, alpha: &alpha) {
                if alpha < 0.01 { return false }
            } else if resolved == .clear {
                return false
            }
        }
        return true
    }

    private static func isSectionBackgroundDecorationView(_ view: UIView) -> Bool {
        if view is UICollectionViewCell { return false }
        let className = NSStringFromClass(type(of: view))
        if className.contains("Hosting") { return false }
        return className.contains("SectionBackground")
    }

    static func styleCollectionViewThemeIfNeeded(_ collectionView: UICollectionView) {
        guard collectionView.collectionViewLayout is UICollectionViewCompositionalLayout else {
            return
        }
        if isInsideChatWallpaperTintedSheet(collectionView) {
            restoreBackground(of: collectionView)
            if let bgView = collectionView.backgroundView {
                restoreBackground(of: bgView)
            }
            for subview in collectionView.subviews where isSectionBackgroundDecorationView(subview) {
                restoreBackground(of: subview)
            }
            return
        }
        guard NagramOpticsThemeBridge.isCustomThemeActive() else {
            restoreBackground(of: collectionView)
            if let bgView = collectionView.backgroundView {
                restoreBackground(of: bgView)
            }
            for subview in collectionView.subviews where isSectionBackgroundDecorationView(subview) {
                restoreBackground(of: subview)
            }
            return
        }
        guard NagramGroupedListStyler.isInsetGroupedCollectionView(collectionView) else {
            return
        }
        let targetBg = NagramOpticsThemeBridge.groupedPageBackground()
        applyBackground(targetBg, to: collectionView, skipIfExplicitClear: true, skipIfNil: false)
        if let bgView = collectionView.backgroundView,
           !NSStringFromClass(type(of: bgView)).contains("Hosting") {
            applyBackground(targetBg, to: bgView, skipIfExplicitClear: true, skipIfNil: false)
        }
        for subview in collectionView.subviews where isSectionBackgroundDecorationView(subview) {
            applyBackground(targetBg, to: subview, skipIfExplicitClear: true, skipIfNil: false)
        }
    }

    static func styleListCellThemeIfNeeded(_ cell: UICollectionViewListCell) {
        let wpCardColor = isInsideChatWallpaperTintedSheet(cell) ? chatSheetWallpaperCardColor() : nil
        guard let cardColor = wpCardColor ?? (NagramOpticsThemeBridge.isCustomThemeActive() ? NagramOpticsThemeBridge.groupedCardBackground() : nil) else {
            restoreCellBackgroundColors(of: cell)
            return
        }
        guard let collectionView = NagramGroupedListStyler.enclosingCollectionView(of: cell),
              collectionView.collectionViewLayout is UICollectionViewCompositionalLayout,
              isThemeableGroupedDataCell(cell, in: collectionView),
              NagramGroupedListStyler.isInsetGroupedCell(cell, in: collectionView) else {
            restoreCellBackgroundColors(of: cell)
            return
        }
        NagramGroupedListStyler.markInsetGrouped(collectionView)
        styleCollectionViewThemeIfNeeded(collectionView)

        if cell.isHighlighted || cell.isSelected {
            restoreCellBackgroundColors(of: cell)
            return
        }
        for bg in NagramGroupedListStyler.resolveCellBackgroundViews(of: cell) {
            applyCardColor(cardColor, toSystemBackgroundView: bg)
        }
    }

    static func styleSystemBackgroundViewThemeIfNeeded(_ backgroundView: UIView) {
        guard let cell = backgroundView.superview as? UICollectionViewListCell,
              backgroundView !== cell.contentView else {
            return
        }
        let wpCardColor = isInsideChatWallpaperTintedSheet(cell) ? chatSheetWallpaperCardColor() : nil
        guard let cardColor = wpCardColor ?? (NagramOpticsThemeBridge.isCustomThemeActive() ? NagramOpticsThemeBridge.groupedCardBackground() : nil) else {
            restoreSystemBackgroundColorTree(backgroundView)
            return
        }
        guard let collectionView = NagramGroupedListStyler.enclosingCollectionView(of: cell),
              collectionView.collectionViewLayout is UICollectionViewCompositionalLayout,
              isThemeableGroupedDataCell(cell, in: collectionView),
              NagramGroupedListStyler.isInsetGroupedCell(cell, in: collectionView) else {
            restoreSystemBackgroundColorTree(backgroundView)
            return
        }
        NagramGroupedListStyler.markInsetGrouped(collectionView)
        styleCollectionViewThemeIfNeeded(collectionView)

        if cell.isHighlighted || cell.isSelected {
            restoreSystemBackgroundColorTree(backgroundView)
            return
        }
        applyCardColor(cardColor, toSystemBackgroundView: backgroundView)
    }

    // MARK: UITableView (Grouped / InsetGrouped UIKit Lists)

    static func styleTableViewThemeIfNeeded(_ tableView: UITableView) {
        guard tableView.style == .insetGrouped || tableView.style == .grouped else {
            return
        }
        if isInsideChatWallpaperTintedSheet(tableView) {
            restoreBackground(of: tableView)
            return
        }
        guard NagramOpticsThemeBridge.isCustomThemeActive() else {
            restoreBackground(of: tableView)
            if let sepBackup = objc_getAssociatedObject(tableView, &separatorBackupKey) as? SeparatorColorBackup {
                tableView.separatorColor = sepBackup.originalColor
                objc_setAssociatedObject(tableView, &separatorBackupKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            }
            return
        }
        applyBackground(NagramOpticsThemeBridge.groupedPageBackground(), to: tableView, skipIfExplicitClear: true, skipIfNil: false)
        if objc_getAssociatedObject(tableView, &separatorBackupKey) == nil {
            objc_setAssociatedObject(
                tableView,
                &separatorBackupKey,
                SeparatorColorBackup(originalColor: tableView.separatorColor),
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
        tableView.separatorColor = NagramOpticsThemeBridge.borderColor()
    }

    static func styleTableCellThemeIfNeeded(_ cell: UITableViewCell) {
        var cursor = cell.superview
        var tableView: UITableView?
        while let current = cursor {
            if let tv = current as? UITableView {
                tableView = tv
                break
            }
            cursor = current.superview
        }
        guard let tableView, tableView.style == .insetGrouped || tableView.style == .grouped else {
            return
        }
        let wpCardColor = isInsideChatWallpaperTintedSheet(cell) ? chatSheetWallpaperCardColor() : nil
        guard let cardColor = wpCardColor ?? (NagramOpticsThemeBridge.isCustomThemeActive() ? NagramOpticsThemeBridge.groupedCardBackground() : nil) else {
            restoreBackground(of: cell)
            return
        }
        guard cell.backgroundView == nil, cell.backgroundConfiguration?.customView == nil else {
            return
        }
        if cell.isHighlighted || cell.isSelected {
            restoreBackground(of: cell)
            return
        }
        applyBackground(cardColor, to: cell, skipIfExplicitClear: true, skipIfNil: false)
    }

    // MARK: Background Color Apply / Restore Helpers

    private static func applyBackground(
        _ color: UIColor,
        to view: UIView,
        skipIfExplicitClear: Bool,
        skipIfNil: Bool
    ) {
        let backup: BackgroundColorBackup
        if let existing = objc_getAssociatedObject(view, &bgBackupKey) as? BackgroundColorBackup {
            backup = existing
        } else {
            let created = BackgroundColorBackup(originalColor: view.backgroundColor)
            objc_setAssociatedObject(view, &bgBackupKey, created, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            backup = created
        }
        if skipIfExplicitClear && backup.wasOriginallyExplicitClear {
            return
        }
        if skipIfNil && backup.originalColor == nil {
            return
        }
        if view.backgroundColor != color {
            view.backgroundColor = color
        }
    }

    private static func restoreBackground(of view: UIView) {
        guard let backup = objc_getAssociatedObject(view, &bgBackupKey) as? BackgroundColorBackup else {
            return
        }
        view.backgroundColor = backup.originalColor
        objc_setAssociatedObject(view, &bgBackupKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    private static func applyCardColor(_ color: UIColor, toSystemBackgroundView bgView: UIView) {
        var styledInnerFill = false
        for subview in bgView.subviews {
            let className = NSStringFromClass(type(of: subview))
            if className.contains("Hosting") || subview is UIVisualEffectView { continue }
            if subview.backgroundColor != nil || className.contains("ColorView") || className.contains("Background") {
                applyBackground(color, to: subview, skipIfExplicitClear: true, skipIfNil: true)
                if let b = objc_getAssociatedObject(subview, &bgBackupKey) as? BackgroundColorBackup,
                   !b.wasOriginallyClear {
                    styledInnerFill = true
                }
            }
        }
        if styledInnerFill {
            applyBackground(color, to: bgView, skipIfExplicitClear: true, skipIfNil: true)
        } else {
            // Only reached for verified opaque data-row cells (`isThemeableGroupedDataCell`).
            applyBackground(color, to: bgView, skipIfExplicitClear: true, skipIfNil: false)
        }
    }

    private static func restoreCellBackgroundColors(of cell: UICollectionViewListCell) {
        for bg in NagramGroupedListStyler.resolveCellBackgroundViews(of: cell) {
            restoreSystemBackgroundColorTree(bg)
        }
    }

    private static func restoreSystemBackgroundColorTree(_ bgView: UIView) {
        restoreBackground(of: bgView)
        for subview in bgView.subviews {
            restoreBackground(of: subview)
        }
    }

    // MARK: Live Window Refresh

    private static func syncSwitchTint(_ toggle: UISwitch) {
        if NagramOpticsThemeBridge.isCustomThemeActive() {
            if objc_getAssociatedObject(toggle, &switchTintBackupKey) == nil {
                objc_setAssociatedObject(
                    toggle,
                    &switchTintBackupKey,
                    SeparatorColorBackup(originalColor: toggle.onTintColor),
                    .OBJC_ASSOCIATION_RETAIN_NONATOMIC
                )
            }
            let target = NagramOpticsThemeBridge.controlTintColor()
            if toggle.onTintColor != target {
                toggle.onTintColor = target
            }
        } else if let backup = objc_getAssociatedObject(toggle, &switchTintBackupKey) as? SeparatorColorBackup {
            if toggle.onTintColor != backup.originalColor {
                toggle.onTintColor = backup.originalColor
            }
            objc_setAssociatedObject(toggle, &switchTintBackupKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    private static func restoreNeedsConfigUpdate(in cell: UICollectionViewListCell) -> Bool {
        for bg in NagramGroupedListStyler.resolveCellBackgroundViews(of: cell) {
            if let backup = objc_getAssociatedObject(bg, &bgBackupKey) as? BackgroundColorBackup,
               backup.originalColor == nil {
                return true
            }
            for sub in bg.subviews {
                if let backup = objc_getAssociatedObject(sub, &bgBackupKey) as? BackgroundColorBackup,
                   backup.originalColor == nil {
                    return true
                }
            }
        }
        return false
    }

    static func refreshAllActiveSurfaces() {
        let work = {
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                for window in windowScene.windows {
                    refreshTree(window)
                }
            }
        }
        if UIAccessibility.isReduceMotionEnabled {
            work()
        } else {
            UIView.animate(
                withDuration: 0.20,
                delay: 0,
                options: [.curveEaseInOut, .allowUserInteraction, .beginFromCurrentState],
                animations: work
            )
        }
    }

    private static func refreshTree(_ view: UIView) {
        if let collectionView = view as? UICollectionView,
           collectionView.collectionViewLayout is UICollectionViewCompositionalLayout {
            styleCollectionViewThemeIfNeeded(collectionView)
            let isCustom = NagramOpticsThemeBridge.isCustomThemeActive()
            let isWallpaperSheet = isInsideChatWallpaperTintedSheet(collectionView) && NagramOpticsThemeBridge.hasActiveWallpaper()
            for cell in collectionView.visibleCells {
                if let listCell = cell as? UICollectionViewListCell {
                    let needsConfigFallback = !isCustom && !isWallpaperSheet && restoreNeedsConfigUpdate(in: listCell)
                    styleListCellThemeIfNeeded(listCell)
                    if needsConfigFallback {
                        // Run fallback configuration refresh atomically with
                        // actions disabled and immediately re-assert Nagram
                        // 26pt corners so Default Theme switch never flashes
                        // 26pt -> 10pt -> 26pt.
                        CATransaction.begin()
                        CATransaction.setDisableActions(true)
                        UIView.performWithoutAnimation {
                            listCell.setNeedsUpdateConfiguration()
                            listCell.layoutIfNeeded()
                            NagramGroupedListStyler.styleListCellIfNeeded(listCell)
                        }
                        CATransaction.commit()
                    }
                }
            }
        } else if let tableView = view as? UITableView,
                  tableView.style == .insetGrouped || tableView.style == .grouped {
            styleTableViewThemeIfNeeded(tableView)
            for cell in tableView.visibleCells {
                styleTableCellThemeIfNeeded(cell)
            }
        } else if let toggle = view as? UISwitch {
            syncSwitchTint(toggle)
        }
        for subview in view.subviews {
            refreshTree(subview)
        }
    }
}

private extension UICollectionView {
    @objc func appTheme_collectionLayoutSubviews() {
        self.appTheme_collectionLayoutSubviews()
        AppThemeGroupedSurfaceStyler.styleCollectionViewThemeIfNeeded(self)
    }
}

private extension UICollectionViewListCell {
    @objc func appTheme_listCellLayoutSubviews() {
        self.appTheme_listCellLayoutSubviews()
        AppThemeGroupedSurfaceStyler.styleListCellThemeIfNeeded(self)
    }
}

private extension UIView {
    @objc func appTheme_systemBgLayoutSubviews() {
        self.appTheme_systemBgLayoutSubviews()
        AppThemeGroupedSurfaceStyler.styleSystemBackgroundViewThemeIfNeeded(self)
    }

    @objc func appTheme_systemBgSetConfiguration(_ configuration: AnyObject?) {
        self.appTheme_systemBgSetConfiguration(configuration)
        AppThemeGroupedSurfaceStyler.styleSystemBackgroundViewThemeIfNeeded(self)
    }
}

private extension UITableView {
    @objc func appTheme_tableViewLayoutSubviews() {
        self.appTheme_tableViewLayoutSubviews()
        AppThemeGroupedSurfaceStyler.styleTableViewThemeIfNeeded(self)
    }
}

private extension UITableViewCell {
    @objc func appTheme_tableCellLayoutSubviews() {
        self.appTheme_tableCellLayoutSubviews()
        AppThemeGroupedSurfaceStyler.styleTableCellThemeIfNeeded(self)
    }
}
