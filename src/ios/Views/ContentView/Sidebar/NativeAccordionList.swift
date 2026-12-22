import SwiftUI
import UIKit

struct AccordionRenderSection {
    var group: SidebarGroup
    var members: [String]
    var geometry: AccordionSectionGeometry
    var expanded: Bool {
        // [T-pinned-section-collapse] The pinned bucket is one of the two date
        // buckets that fold (the other is Recent, below). Its flag lives in
        // PinnedSectionState (not in the group, whose grouping is shared with
        // the plain-List paths), so read it here: `reveal` 0 then animates the
        // rows away exactly like a folder.
        if group.folderId == nil, group.label == "Pinned" {
            return !PinnedSectionState.isCollapsedNow
        }
        // [T-sidebar-recent-section] The Recent bucket folds the same way, from
        // its own store — the intent of the original rule, generalized: a
        // LABELLED date bucket owns a fold flag, a folder owns `isCollapsed`.
        if group.folderId == nil, group.label == "Recent" {
            return !RecentSectionState.isCollapsedNow
        }
        if group.isUnreadSection {
            return !RecentSectionState.isCollapsedNow
        }
        return group.folderId == nil || !group.isCollapsed
    }
}
enum AccordionCellRole { case label, folder, member(Int) }
final class AccordionViewportState {
    var offset: CGFloat?
}

/// Only the compact, non-search, non-selection path uses this renderer.
/// Existing SwiftUI row actions/menus/drag/drop remain the source of truth.
struct NativeAccordionList: UIViewControllerRepresentable {
    var sections: [AccordionRenderSection]
    var viewport: AccordionViewportState
    var bottomInset: CGFloat = 76
    var topSearchBarEnabled: Bool = false
    var topSearchActive: Bool = false
    var topSearchBridge: SidebarTopSearchScrollBridge? = nil
    var topAccessoryInset: CGFloat = 0
    var topContentPadding: CGFloat = 0
    var ownsLegacyTopFeather: Bool = false
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var legacyGlassEnabled = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var toggle: (String) -> Void

    private var showsNativeTopFeather: Bool {
        if #available(iOS 26.0, *) { return false }
        return ownsLegacyTopFeather && legacyGlassEnabled
    }
    var render: (SidebarGroup, Int, AccordionCellRole) -> AnyView
    var onDelete: ((String) -> Void)? = nil
    var dismissDeleteSwipe = false
    func makeUIViewController(context: Context) -> NativeAccordionController {
        let controller = NativeAccordionController(viewport: viewport, bottomInset: bottomInset)
        controller.topSearchBarEnabled = topSearchBarEnabled
        controller.topSearchActive = topSearchActive
        controller.topSearchBridge = topSearchBridge
        controller.topAccessoryInset = max(0, topAccessoryInset)
        controller.topContentPadding = max(0, topContentPadding)
        controller.setNativeTopFeatherEnabled(showsNativeTopFeather, reduceTransparency: reduceTransparency)
        controller.onDelete = onDelete
        return controller
    }
    func updateUIViewController(_ controller: NativeAccordionController, context: Context) {
        if dismissDeleteSwipe { controller.closeDeleteSwipes() }
        controller.bottomInset = bottomInset
        controller.updateTopSearchConfig(
            enabled: topSearchBarEnabled,
            active: topSearchActive,
            bridge: topSearchBridge,
            topAccessoryInset: topAccessoryInset,
            topContentPadding: topContentPadding
        )
        controller.setNativeTopFeatherEnabled(showsNativeTopFeather, reduceTransparency: reduceTransparency)
        controller.onToggle = toggle
        controller.onDelete = onDelete
        controller.receive(sections, render: render)
    }
    static func dismantleUIViewController(_ controller: NativeAccordionController, coordinator: ()) {
        controller.stop()
    }
}

/// Row renderer. A plain UIHostingController added as a child inherits the
/// enclosing navigation controller and, on iOS 16-18, bridges ITS OWN (empty)
/// toolbar / bar-visibility preferences to it when it (re)enters a window.
/// Upstream documents the same failure for a nested host: an empty state
/// bridged to the navigation controller removes the whole bar until relaunch.
/// Rows never own navigation chrome, so cut them off from it entirely.
final class AccordionRowHostingController: UIHostingController<AnyView> {
    override var navigationController: UINavigationController? { nil }
}

final class AccordionHostingCell: UICollectionViewCell, UIGestureRecognizerDelegate {
    private static let swipeActionWidth: CGFloat = 74
    private var swipeInset: CGFloat = 0
    private var swipeLastMember = false
    private let swipeClip = CAShapeLayer()
    private var host: AccordionRowHostingController?
    private var fullHeight: CGFloat = 0
    private var slidesDuringReveal = false
    private var cardClipMask: CAShapeLayer?
    private var contentIdentity: String?

    // MARK: Swipe-to-delete (session rows; also folder members)
    private let swipeDeleteButton = UIButton(type: .custom)
    private lazy var swipePan = UIPanGestureRecognizer(target: self, action: #selector(handleSwipePan(_:)))
    private lazy var swipeTap = UITapGestureRecognizer(target: self, action: #selector(handleSwipeTap(_:)))
    private let swipeRevealHaptic = UISelectionFeedbackGenerator()
    private let swipeCommitHaptic = UIImpactFeedbackGenerator(style: .medium)
    private var swipeSessionId: String?
    private var swipeDeleteHandler: (() -> Void)?
    private var swipeHasAction = false
    private var swipeOffset: CGFloat = 0
    private var swipePanStartOffset: CGFloat = 0
    private var swipeWasOpenAtPanBegan = false
    private var swipeIsOpen = false
    private var swipeDidCrossOpenThreshold = false
    var onSwipeBegan: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentView.clipsToBounds = true
        clipsToBounds = true
        swipeDeleteButton.backgroundColor = .systemRed
        swipeDeleteButton.tintColor = .white
        let iconConfig = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        swipeDeleteButton.setImage(UIImage(systemName: "trash", withConfiguration: iconConfig), for: .normal)
        swipeDeleteButton.isHidden = true
        swipeDeleteButton.isUserInteractionEnabled = false
        swipeDeleteButton.addTarget(self, action: #selector(handleSwipeDeleteButton), for: .touchUpInside)
        swipeDeleteButton.accessibilityLabel = AppLocalized("Delete")
        contentView.addSubview(swipeDeleteButton)

        swipePan.delegate = self
        swipePan.maximumNumberOfTouches = 1
        swipePan.cancelsTouchesInView = true
        swipePan.isEnabled = false
        contentView.addGestureRecognizer(swipePan)

        swipeTap.delegate = self
        swipeTap.cancelsTouchesInView = true
        swipeTap.isEnabled = false
        contentView.addGestureRecognizer(swipeTap)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func prepareForReuse() {
        super.prepareForReuse()
        slidesDuringReveal = false
        contentIdentity = nil
        applyCardClip(nil)
        resetSwipe(animated: false)
        swipeSessionId = nil
        swipeDeleteHandler = nil
        swipeHasAction = false
        swipePan.isEnabled = false
        swipeTap.isEnabled = false
        onSwipeBegan = nil
    }

    // The native action travels with the row, rather than sitting behind it.
    private func swipeDeleteFrame() -> CGRect {
        CGRect(x: bounds.width - swipeInset + swipeOffset, y: 0,
               width: max(Self.swipeActionWidth, -swipeOffset), height: bounds.height)
    }

    private func updateSwipeClip() {
        guard swipeInset > 0, !swipeDeleteButton.isHidden else {
            if contentView.layer.mask === swipeClip { contentView.layer.mask = nil }
            return
        }
        guard contentView.layer.mask == nil || contentView.layer.mask === swipeClip else { return }
        let rect = contentView.bounds.insetBy(dx: swipeInset, dy: 0)
        let radius = swipeLastMember ? CompactSidebarRowMetrics.folderCardCornerRadius : 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        swipeClip.frame = contentView.bounds
        swipeClip.path = UIBezierPath(roundedRect: rect, byRoundingCorners: [.bottomLeft, .bottomRight],
            cornerRadii: CGSize(width: radius, height: radius)).cgPath
        contentView.layer.mask = swipeClip
        CATransaction.commit()
    }

    // Never deliver an open-row tap to the underlying SwiftUI session Button.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        guard swipeIsOpen && swipeHasAction else { return hit }
        let p = convert(point, to: contentView)
        if p.x < bounds.width - swipeInset && swipeDeleteButton.frame.contains(p) && !trackingSwipe {
            return swipeDeleteButton
        }
        return contentView
    }

    func configureSwipeDelete(sessionId: String?, onDelete: (() -> Void)?, inset: CGFloat = 0, lastMember: Bool = false) {
        let enabled = sessionId != nil && onDelete != nil
        if swipeSessionId != sessionId || !enabled {
            resetSwipe(animated: false)
        }
        swipeInset = inset
        swipeLastMember = lastMember
        swipeSessionId = sessionId
        swipeDeleteHandler = onDelete
        swipeHasAction = enabled
        swipePan.isEnabled = enabled
        if enabled {
            swipeDeleteButton.frame = swipeDeleteFrame()
            swipeDeleteButton.isUserInteractionEnabled = swipeIsOpen
            swipeTap.isEnabled = swipeIsOpen
        } else {
            swipeTap.isEnabled = false
            swipeDeleteButton.isUserInteractionEnabled = false
            swipeDeleteButton.isHidden = true
        }
    }

    private var swipeRevision = 0
    private var trackingSwipe = false

    func closeSwipe(animated: Bool) {
        guard trackingSwipe || swipeIsOpen || swipeOffset != 0 || !swipeDeleteButton.isHidden else { return }
        if animated {
            animateSwipe(to: 0, open: false)
        } else {
            resetSwipe(animated: false)
        }
    }

    private func resetSwipe(animated: Bool) {
        swipeRevision &+= 1
        if trackingSwipe {
            trackingSwipe = false
            swipePan.isEnabled = false
            swipePan.isEnabled = swipeHasAction
        }
        swipeWasOpenAtPanBegan = false
        swipePanStartOffset = 0
        if animated {
            animateSwipe(to: 0, open: false)
            return
        }
        swipeIsOpen = false
        swipeDidCrossOpenThreshold = false
        swipeTap.isEnabled = false
        swipeDeleteButton.isUserInteractionEnabled = false
        host?.view.layer.removeAnimation(forKey: "transform")
        swipeDeleteButton.layer.removeAllAnimations()
        swipeOffset = 0
        host?.view.transform = .identity
        swipeDeleteButton.isHidden = true
        updateSwipeClip()
    }

    private func animateSwipe(to target: CGFloat, open: Bool, velocity: CGFloat = 0) {
        swipeRevision &+= 1
        let revision = swipeRevision
        swipeIsOpen = open
        swipeDidCrossOpenThreshold = open
        swipeTap.isEnabled = open && swipeHasAction
        swipeDeleteButton.isUserInteractionEnabled = open
        swipeDeleteButton.frame = swipeDeleteFrame()
        swipeDeleteButton.isHidden = false
        updateSwipeClip()
        let distance = target - swipeOffset
        let speed = abs(distance) > 1 ? min(20, max(0, velocity / distance)) : 0
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0.16 : 0.59,
                       delay: 0, usingSpringWithDamping: open ? 0.84 : 1.0, initialSpringVelocity: speed,
                       options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.swipeOffset = target
            self.swipeDeleteButton.frame = self.swipeDeleteFrame()
            self.host?.view.transform = target == 0 ? .identity : CGAffineTransform(translationX: target, y: 0)
        } completion: { _ in
            guard self.swipeRevision == revision else { return }
            if !open {
                self.swipeOffset = 0
                self.host?.view.transform = .identity
                self.swipeDeleteButton.isHidden = true
                self.updateSwipeClip()
            }
        }
    }

    private func updateSwipeOffset(_ raw: CGFloat) {
        let offset = min(0, max(raw, -(bounds.width - 2 * swipeInset)))
        swipeOffset = offset
        swipeDeleteButton.isUserInteractionEnabled = false
        swipeDeleteButton.frame = swipeDeleteFrame()
        swipeDeleteButton.isHidden = false
        host?.view.transform = offset == 0 ? .identity : CGAffineTransform(translationX: offset, y: 0)
        let crossed = offset <= -Self.swipeActionWidth * 0.5
        if crossed != swipeDidCrossOpenThreshold {
            swipeDidCrossOpenThreshold = crossed
            swipeRevealHaptic.selectionChanged()
        }
    }

    @objc private func handleSwipePan(_ pan: UIPanGestureRecognizer) {
        guard swipeHasAction, bounds.width > 0 else { return }
        let translation = pan.translation(in: contentView).x
        let velocity = pan.velocity(in: contentView).x
        switch pan.state {
        case .began:
            onSwipeBegan?()
            swipeWasOpenAtPanBegan = swipeIsOpen
            trackingSwipe = true
            swipeRevision &+= 1
            swipePanStartOffset = host?.view.layer.presentation()?.transform.m41 ?? swipeOffset
            swipeDidCrossOpenThreshold = swipeIsOpen
            swipeTap.isEnabled = false
            swipeRevealHaptic.prepare()
            swipeCommitHaptic.prepare()
            host?.view.layer.removeAnimation(forKey: "transform")
            swipeDeleteButton.layer.removeAllAnimations()
            swipeDeleteButton.isHidden = false
            updateSwipeClip()
            updateSwipeOffset(swipePanStartOffset + translation)
        case .changed:
            guard trackingSwipe else { return }
            updateSwipeOffset(swipePanStartOffset + translation)
        case .ended, .cancelled, .failed:
            guard trackingSwipe else { return }
            trackingSwipe = false
            let raw = swipePanStartOffset + translation
            let reversing = velocity > 300 && translation < 0
            if pan.state == .ended {
                // A flick reveals only. Count travel in this gesture, not the already open button.
                let commitDistance = max(Self.swipeActionWidth * 1.75, bounds.width * 0.50)
                if !reversing && translation <= -commitDistance {
                    swipeCommitHaptic.impactOccurred()
                    let handler = swipeDeleteHandler
                    resetSwipe(animated: true)
                    handler?()
                    return
                }
            }
            if pan.state == .cancelled || pan.state == .failed {
                animateSwipe(to: swipeWasOpenAtPanBegan ? -Self.swipeActionWidth : 0,
                             open: swipeWasOpenAtPanBegan)
            } else {
                let closing = velocity > 300 && (translation >= 12 || reversing)
                let shouldOpen = !closing && (raw <= -Self.swipeActionWidth * 0.5
                    || (velocity <= -550 && translation <= -24))
                if shouldOpen && !swipeDidCrossOpenThreshold {
                    swipeRevealHaptic.selectionChanged()
                }
                animateSwipe(to: shouldOpen ? -Self.swipeActionWidth : 0, open: shouldOpen, velocity: velocity)
            }
        default:
            break
        }
    }

    @objc private func handleSwipeTap(_ tap: UITapGestureRecognizer) {
        guard swipeIsOpen else { return }
        animateSwipe(to: 0, open: false)
    }

    @objc private func handleSwipeDeleteButton() {
        guard swipeHasAction else { return }
        swipeCommitHaptic.impactOccurred()
        let handler = swipeDeleteHandler
        resetSwipe(animated: true)
        handler?()
    }

    private func enclosingScrollView() -> UIScrollView? {
        var view = superview
        while let current = view {
            if let scroll = current as? UIScrollView { return scroll }
            view = current.superview
        }
        return nil
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === swipePan {
            guard swipeHasAction, bounds.width > 0 else { return false }
            if LiquidGlassSessionDragBridge.shared.isDragging { return false }
            if let cv = enclosingScrollView() as? UICollectionView,
               cv.hasActiveDrag || cv.hasActiveDrop {
                return false
            }
            let pan = gestureRecognizer as? UIPanGestureRecognizer
            let t = pan?.translation(in: contentView) ?? .zero
            let v = pan?.velocity(in: contentView) ?? .zero
            // Never compare displacement on one axis to points/sec on the other.
            let direction = max(abs(t.x), abs(t.y)) >= 4 ? t : v
            guard abs(direction.x) > abs(direction.y) * 1.4 else { return false }
            return swipeIsOpen || direction.x < 0
        }
        if gestureRecognizer === swipeTap {
            return swipeHasAction && swipeIsOpen
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === swipePan || gestureRecognizer === swipeTap {
            if let view = touch.view, view === swipeDeleteButton || view.isDescendant(of: swipeDeleteButton) {
                return false
            }
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // The row gets first refusal. Vertical intent fails shouldBegin immediately.
        guard gestureRecognizer === swipePan, let scroll = enclosingScrollView() else { return false }
        return otherGestureRecognizer === scroll.panGestureRecognizer
    }
    static func liveCardClipPath(for card: CGRect, radius r: CGFloat = CompactSidebarRowMetrics.folderCardCornerRadius, bleed: CGFloat = 1.0) -> CGPath {
        let cr = min(r, card.width / 2, card.height / 2)
        let tr = cr + bleed
        // Top + upper side walls bleed outward by `bleed` with concentric top
        // arcs (cr + bleed) so the outer half of the top/side border
        // stroke survives unclipped while any rectangular spandrel outside the
        // top corners is still masked off; the bottom corners follow `card` at
        // exact `cr` so .top/.middle fills never leave residue while folding.
        let topArcEndY = card.minY + cr
        let bottomArcStartY = max(topArcEndY, card.maxY - cr)
        let p = UIBezierPath()
        p.move(to: CGPoint(x: card.minX - bleed, y: topArcEndY))
        p.addArc(withCenter: CGPoint(x: card.minX + cr, y: topArcEndY),
                 radius: tr, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: true)
        p.addLine(to: CGPoint(x: card.maxX - cr, y: card.minY - bleed))
        p.addArc(withCenter: CGPoint(x: card.maxX - cr, y: topArcEndY),
                 radius: tr, startAngle: 1.5 * .pi, endAngle: 2 * .pi, clockwise: true)
        p.addLine(to: CGPoint(x: card.maxX + bleed, y: bottomArcStartY))
        p.addLine(to: CGPoint(x: card.maxX, y: bottomArcStartY))
        p.addArc(withCenter: CGPoint(x: card.maxX - cr, y: bottomArcStartY),
                 radius: cr, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        p.addLine(to: CGPoint(x: card.minX + cr, y: card.maxY))
        p.addArc(withCenter: CGPoint(x: card.minX + cr, y: bottomArcStartY),
                 radius: cr, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        p.addLine(to: CGPoint(x: card.minX - bleed, y: bottomArcStartY))
        p.close()
        return p.cgPath
    }
    func applyCardClip(_ localCardRect: CGRect?) {
        guard let localCardRect, localCardRect.width > 0, localCardRect.height > 0 else {
            if contentView.layer.mask === cardClipMask { contentView.layer.mask = nil }
            if swipeHasAction && !swipeDeleteButton.isHidden { updateSwipeClip() }
            return
        }
        let mask = cardClipMask ?? {
            let m = CAShapeLayer()
            cardClipMask = m
            return m
        }()
        mask.path = Self.liveCardClipPath(for: localCardRect)
        if contentView.layer.mask !== mask {
            contentView.layer.mask = mask
        }
    }
    func set(_ content: AnyView, height: CGFloat, overflow: CGFloat = 0, slidesDuringReveal: Bool = false, reuseIdentity: String? = nil, owner: UIViewController) {
        // `overflow` lets a collapsed folder card own its 4pt bottom gap (the
        // empty footer slot below it) so the context-menu preview can have
        // equal margins on all four sides. Nothing else lives in that slot.
        let height = height + overflow
        let identityChanged = reuseIdentity == nil || contentIdentity != reuseIdentity
        fullHeight = height
        self.slidesDuringReveal = slidesDuringReveal
        contentIdentity = reuseIdentity
        contentView.clipsToBounds = overflow == 0
        clipsToBounds = overflow == 0
        // The collection owns screen safe areas. A row host is only a local
        // drawing surface: inheriting the window's safe area can inset its
        // SwiftUI content as the cell scrolls/re-enters the viewport, while
        // the outer cell still clips to the invariant row height (iOS 16).
        // Ignore container safe areas at the host root, not at the collection;
        // keep the full-height frame and cell clipping for accordion reveal.
        //
        // Scope recycled cells by `reuseIdentity` and strip inherited outer
        // SwiftUI transactions so a dequeued cell that previously rendered a
        // collapsed Pinned row can never flash or crossfade its stale content
        // into a newly revealed Recent row.
        let baseRoot = content.frame(maxWidth: .infinity)
            .frame(height: height, alignment: .top)
            .ignoresSafeArea(.container, edges: .all)
        let root: AnyView
        if let reuseIdentity {
            root = AnyView(
                baseRoot
                    .id(reuseIdentity)
                    .transition(.identity)
                    .transaction { $0.animation = nil }
            )
        } else {
            root = AnyView(
                baseRoot
                    .transaction { $0.animation = nil }
            )
        }
        let slideY: CGFloat = (slidesDuringReveal && bounds.height < fullHeight - 0.5)
            ? -min(14, (fullHeight - bounds.height) * 0.25)
            : 0
        UIView.performWithoutAnimation {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            if let host {
                host.rootView = root
                if identityChanged {
                    host.view.frame = CGRect(x: 0, y: slideY, width: bounds.width, height: fullHeight)
                    host.view.setNeedsLayout()
                    host.view.layoutIfNeeded()
                }
            } else {
                let next = AccordionRowHostingController(rootView: root)
                // Collection layout owns the viewport safe area. Forwarding it
                // again into a fixed-height row can shift its SwiftUI body upward.
                if #available(iOS 16.4, *) { next.safeAreaRegions = [] }
                next.view.backgroundColor = .clear
                owner.addChild(next)
                contentView.addSubview(next.view)
                next.didMove(toParent: owner)
                host = next
                next.view.frame = CGRect(x: 0, y: slideY, width: bounds.width, height: fullHeight)
                next.view.layoutIfNeeded()
            }
        }
        setNeedsLayout()
    }
    func clear() {
        applyCardClip(nil)
        contentIdentity = nil
        UIView.performWithoutAnimation {
            host?.rootView = AnyView(EmptyView())
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        // The host never sees the partially-revealed cell height. Text is NOT
        // scaled, squeezed, or measured again during the animation. Non-folder
        // rows glide down slightly as their reveal window opens for QX-like flow.
        let slideY: CGFloat = (slidesDuringReveal && bounds.height < fullHeight - 0.5)
            ? -min(14, (fullHeight - bounds.height) * 0.25)
            : 0
        if let hostView = host?.view {
            if hostView.transform != .identity { hostView.transform = .identity }
            hostView.frame = CGRect(x: 0, y: slideY, width: bounds.width, height: fullHeight)
            if swipeOffset != 0 {
                hostView.transform = CGAffineTransform(translationX: swipeOffset, y: 0)
            }
        }
        if swipeHasAction {
            swipeDeleteButton.frame = swipeDeleteFrame()
            updateSwipeClip()
        }
    }
}

final class NativeAccordionController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    typealias Renderer = (SidebarGroup, Int, AccordionCellRole) -> AnyView
    let accordionLayout = AccordionCollectionLayout()
    private(set) lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: accordionLayout)
    private var sections: [AccordionRenderSection] = []
    private var renderer: Renderer?
    private var pending: ([AccordionRenderSection], Renderer)?
    private let viewport: AccordionViewportState
    var bottomInset: CGFloat
    var topSearchBarEnabled: Bool = false
    var topSearchActive: Bool = false
    weak var topSearchBridge: SidebarTopSearchScrollBridge?
    var topAccessoryInset: CGFloat = 0
    var topContentPadding: CGFloat = 0
    var onToggle: ((String) -> Void)?
    var onDelete: ((String) -> Void)?
    private(set) var nativeTopFeather: NagramEdgeEffectUIView?
    private var nativeTopFeatherEnabled = false
    private var nativeTopFeatherReducedTransparency = false
    private var nativeTopFeatherBaseFrame: CGRect = .zero
    private var restored = false
    private var userHasInteractedWithScroll = false
    private var link: CADisplayLink?
    private var animationStart: CFTimeInterval = 0
    private let duration: CFTimeInterval = 0.36
    private var from: [CGFloat] = []
    private var to: [CGFloat] = []
    private var anchorSection = 0
    private var anchorStartY: CGFloat = 0
    private var anchorEndY: CGFloat = 0
    private var startOffset: CGFloat = 0
    private var endOffset: CGFloat = 0
    private var reservedHeight: CGFloat = 0
    private var motionWidth: CGFloat = 0
    private var miniFolderID: String?
    private var miniBarHost: UIHostingController<AccordionMiniBarView>?
    private var miniBarCache: (id: String, title: String, glyphs: [FolderGlyph])?
    private let liveBottomCapView = UIView()
    private let liveBottomCapLayer = CAShapeLayer()
    private var tickTarget: AccordionDisplayTarget?
    /// [T-pinned-section-collapse] Date-bucket fold (Pinned / Recent, see
    /// [T-sidebar-recent-section]) requested while another section's motion was
    /// running; applied by finishMotion.
    private var pendingFoldTarget: [CGFloat]?
    private var observers: [NSObjectProtocol] = []
    /// Cached window-space bottom of the visible home navigation bar so push /
    /// interactive swipe-back transitions (where the pushed chat hides the nav
    /// bar) do not shrink `collection.contentInset.top` mid-transition.
    private var lastKnownNavBarBottom: CGFloat = 0
    private(set) var configuredCellCount = 0 // simulator performance assertions

    init(viewport: AccordionViewportState, bottomInset: CGFloat) { self.viewport = viewport; self.bottomInset = bottomInset; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        applyThemeBackground()
        accordionLayout.topContentPadding = max(0, topContentPadding)
        collection.dataSource = self
        collection.delegate = self
        collection.alwaysBounceVertical = true
        collection.keyboardDismissMode = .onDrag
        collection.contentInsetAdjustmentBehavior = .never
        // The full-bleed list already measures its chrome in viewport points.
        collection.automaticallyAdjustsScrollIndicatorInsets = false
        collection.register(AccordionHostingCell.self, forCellWithReuseIdentifier: "row")
        liveBottomCapView.isUserInteractionEnabled = false
        liveBottomCapView.backgroundColor = .clear
        liveBottomCapView.isHidden = true
        liveBottomCapLayer.fillColor = nil
        liveBottomCapLayer.lineWidth = CompactSidebarRowMetrics.folderEdgeWidth
        liveBottomCapView.layer.addSublayer(liveBottomCapLayer)
        collection.addSubview(liveBottomCapView)
        view.addSubview(collection)
        syncNativeTopFeather()
        let barHost = UIHostingController(rootView: AccordionMiniBarView(title: "", glyphs: [], onReveal: {}, onCollapse: {}))
        if #available(iOS 16.4, *) { barHost.safeAreaRegions = [] }
        barHost.view.backgroundColor = .clear
        barHost.view.clipsToBounds = false
        barHost.view.isHidden = true
        addChild(barHost)
        view.addSubview(barHost.view)
        barHost.didMove(toParent: self)
        miniBarHost = barHost
        observers = [UIApplication.willResignActiveNotification, UIAccessibility.reduceMotionStatusDidChangeNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.finishMotion() }
            }
        }
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.probeNavigationBar("active")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.probeNavigationBar("active+0.6") }
            }
        })
        // [T-pinned-section-collapse] The pinned bucket folds through the SAME
        // reveal motion a folder card gets. Its flag lives outside SwiftUI's
        // grouping (PinnedSectionState), so the controller watches it directly
        // and runs one motion here instead of waiting for a data rebuild that
        // would only reload the list.
        observers.append(NotificationCenter.default.addObserver(
            forName: PinnedSectionState.didChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dateBucketFoldChanged("Pinned",
                                                collapsed: PinnedSectionState.isCollapsedNow)
                }
            })
        // [T-sidebar-recent-section] Same motion, same path — the Recent
        // bucket only differs in which store it reads.
        observers.append(NotificationCenter.default.addObserver(
            forName: RecentSectionState.didChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dateBucketFoldChanged("Recent",
                                                collapsed: RecentSectionState.isCollapsedNow)
                }
            })
        observers.append(NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.themeDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.applyThemeBackground()
                }
            })
        observers.append(NotificationCenter.default.addObserver(
            forName: NagramOpticsThemeBridge.wallpaperDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.applyThemeBackground()
                    self?.nativeTopFeather?.refresh()
                }
            })
    }

    private func applyThemeBackground() {
        let usesHomeWallpaper = NagramOpticsThemeBridge.hasActiveHomeWallpaper()
        let bg: UIColor = usesHomeWallpaper ? .clear : NagramOpticsThemeBridge.fallbackPageBackground()
        if view.backgroundColor != bg {
            view.backgroundColor = bg
        }
        if collection.backgroundColor != bg {
            collection.backgroundColor = bg
        }
        let edge: UIColor = {
            if usesHomeWallpaper {
                let isDark = collection.traitCollection.userInterfaceStyle == .dark
                return isDark ? UIColor(white: 1, alpha: 0.24) : UIColor(white: 0, alpha: 0.14)
            }
            return NagramOpticsThemeBridge.sidebarCardEdgeColor()
                .resolvedColor(with: collection.traitCollection)
        }()
        liveBottomCapLayer.strokeColor = edge.cgColor
        miniBarCache = nil
        updateMiniBar()
        refreshVisible()
    }

    /// One reveal motion for a foldable DATE bucket (Pinned / Recent),
    /// mirroring what `receive(_:)` does when a folder's collapse flag flips:
    /// same duration, same easing, same scroll anchor, same reduce-motion /
    /// tracking guards.
    private func dateBucketFoldChanged(_ label: String, collapsed: Bool) {
        guard let index = sections.firstIndex(where: {
            $0.group.folderId == nil && ($0.group.label == label || (label == "Recent" && $0.group.isUnreadSection))
        }),
              accordionLayout.reveal.indices.contains(index) else { return }
        // Change just this bucket's destination. Another section may already
        // be mid-reveal; its current fraction is not its destination.
        var target = link == nil ? accordionLayout.reveal : to
        guard target.indices.contains(index), target[index] != (collapsed ? 0 : 1) else { return }
        target[index] = collapsed ? 0 : 1
        if link != nil {
            retargetMotion(to: target)
            return
        }
        guard canStartReveal(from: accordionLayout.reveal, to: target),
              collection.bounds.height > 0 else {
            UIView.performWithoutAnimation {
                accordionLayout.reveal = target
                accordionLayout.invalidateLayout()
                collection.layoutIfNeeded()
                refreshVisible(skippingLabels: true)
                updateMiniBar()
            }
            return
        }
        beginMotion(from: accordionLayout.reveal, to: target)
    }
    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    private func resolvedNavigationController() -> UINavigationController? {
        if let nav = navigationController { return nav }
        var cur: UIViewController? = parent
        while let vc = cur {
            if let nav = vc as? UINavigationController { return nav }
            if let nav = vc.navigationController { return nav }
            cur = vc.parent
        }
        return nil
    }

    func updateTopSearchConfig(enabled: Bool, active: Bool, bridge: SidebarTopSearchScrollBridge?, topAccessoryInset: CGFloat = 0, topContentPadding: CGFloat = 0) {
        let wasEnabled = topSearchBarEnabled
        let wasActive = topSearchActive
        let clampedAccessory = max(0, topAccessoryInset)
        let clampedTopContent = max(0, topContentPadding)
        let enabledChanged = (wasEnabled != enabled)
        let activeChanged = (wasActive != active)
        let accessoryChanged = abs(self.topAccessoryInset - clampedAccessory) > 0.5
        let topContentChanged = abs(self.topContentPadding - clampedTopContent) > 0.25
        topSearchBarEnabled = enabled
        topSearchActive = active
        topSearchBridge = bridge
        self.topAccessoryInset = clampedAccessory
        self.topContentPadding = clampedTopContent
        guard isViewLoaded else { return }
        if topContentChanged {
            accordionLayout.topContentPadding = clampedTopContent
            accordionLayout.invalidateLayout()
        }
        if enabledChanged || accessoryChanged {
            let oldTop = collection.contentInset.top
            let oldRestTop = oldTop - (wasEnabled ? SidebarTopSearchMetrics.slotHeight : 0)
            let wasAtRestTop = abs(collection.contentOffset.y + oldRestTop) <= 1.5
            let wasAtExpandedTop = abs(collection.contentOffset.y + oldTop) <= 1.5
            let navTop = resolvedNavBarInset()
            let restTop = resolvedRestTopInset()
            let newTop = resolvedTopInset()
            let bottom = max(0, view.safeAreaInsets.bottom) + max(0, bottomInset)
            collection.contentInset.top = newTop
            collection.contentInset.bottom = bottom
            updateSearchClearanceMinHeight(navTop: restTop, bottom: bottom)
            if wasAtRestTop || wasAtExpandedTop {
                // Nagram-style default-hidden top search bar: rest at `-restTop`
                // so the bar starts hidden above the list (and capsule) and reveals on pull-down.
                collection.setContentOffset(CGPoint(x: 0, y: -restTop), animated: false)
            }
            if enabledChanged {
                if !enabled {
                    accordionLayout.stickyTopOffset = 0
                    accordionLayout.invalidateLayout()
                    bridge?.resetCollapsed()
                } else {
                    accordionLayout.stickyTopOffset = SidebarTopSearchMetrics.slotHeight
                    accordionLayout.invalidateLayout()
                    bridge?.resetCollapsed()
                }
            }
            updateNativeTopFeatherBaseFrame(navTop: navTop)
            view.setNeedsLayout()
        }
        if activeChanged, !active, enabled {
            let restTop = resolvedRestTopInset()
            if collection.contentOffset.y < -restTop - 0.5,
               !collection.isTracking, !collection.isDragging {
                collection.setContentOffset(CGPoint(x: 0, y: -restTop), animated: true)
            }
        }
        if enabledChanged || activeChanged || accessoryChanged {
            updateTopSearchBarProgress()
            updateMiniBar()
        }
    }

    func setNativeTopFeatherEnabled(_ enabled: Bool, reduceTransparency: Bool) {
        guard nativeTopFeatherEnabled != enabled
            || nativeTopFeatherReducedTransparency != reduceTransparency else { return }
        nativeTopFeatherEnabled = enabled
        nativeTopFeatherReducedTransparency = reduceTransparency
        guard isViewLoaded else { return }
        syncNativeTopFeather()
        updateNativeTopFeatherBaseFrame(navTop: resolvedNavBarInset())
    }

    private func syncNativeTopFeather() {
        guard nativeTopFeatherEnabled else {
            nativeTopFeather?.removeFromSuperview()
            nativeTopFeather = nil
            return
        }
        if let nativeTopFeather {
            nativeTopFeather.refresh()
        } else {
            // Keep the tint and its live blur inside the moving Home page,
            // immediately above the list and below the search/UI chrome. There
            // is no transfer into the shared capsule morph or at pop completion.
            let feather = makeSidebarTopEdgeEffect()
            view.insertSubview(feather, aboveSubview: collection)
            nativeTopFeather = feather
        }
    }

    private func updateNativeTopFeatherBaseFrame(navTop: CGFloat) {
        guard nativeTopFeather != nil else { return }
        // The controller already retains the visible Home nav-bar bottom while
        // UIKit hides the shared bar for the chat. Do not remeasure the SwiftUI
        // wrapper's transient safe area (or a chat toolbar) during the pop.
        let pageTop = view.window.map { view.convert(view.bounds.origin, to: $0).y } ?? 0
        let startY = view.bounds.minY - max(0, pageTop)
        nativeTopFeatherBaseFrame = CGRect(
            x: view.bounds.minX, y: startY, width: view.bounds.width,
            height: view.bounds.minY + navTop + topAccessoryInset - startY + 24
        )
        layoutNativeTopFeather()
    }

    private func layoutNativeTopFeather() {
        guard let feather = nativeTopFeather, nativeTopFeatherBaseFrame.width > 1 else { return }
        var frame = nativeTopFeatherBaseFrame
        if topSearchBarEnabled {
            frame.size.height += SidebarTopSearchMetrics.slotHeight * (topSearchBridge?.expansionProgress ?? 0)
        }
        guard feather.frame != frame else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        feather.frame = frame
        feather.layoutIfNeeded()
        CATransaction.commit()
    }

    private func restoreInitialOffsetIfNeeded() {
        guard !restored, !sections.isEmpty, collection.bounds.height > 0 else { return }
        let navTop = resolvedNavBarInset()
        guard navTop > 1.0 || view.window != nil else { return }
        let restTop = resolvedRestTopInset()
        restored = true
        let bottom = max(0, view.safeAreaInsets.bottom) + max(0, bottomInset)
        updateSearchClearanceMinHeight(navTop: restTop, bottom: bottom)
        collection.layoutIfNeeded()
        let effectiveContentHeight = max(accordionLayout.naturalHeight, accordionLayout.searchClearanceMinHeight)
        var initialTarget = viewport.offset ?? defaultRestOffsetY()
        if topSearchBarEnabled, !topSearchActive, initialTarget < -restTop - 0.5 {
            initialTarget = -restTop
        }
        let y = AccordionMotion.clampedOffset(
            initialTarget,
            contentHeight: effectiveContentHeight,
            viewportHeight: collection.bounds.height,
            inset: collection.adjustedContentInset
        )
        collection.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        updateTopSearchBarProgress()
    }

    /// Computes the exact top scroll inset when `FloatingSidebarSurface` extends
    /// this controller behind the transparent navigation bar. SwiftUI's
    /// `.ignoresSafeArea(.container, edges: .top)` can zero out `safeAreaInsets.top`
    /// on iOS 16–18 representables, so cross-check against the navigation bar's
    /// actual window-space bottom edge.
    private func resolvedNavBarInset() -> CGFloat {
        var top = max(0, view.safeAreaInsets.top)
        guard let window = view.window else { return top }
        let viewTopInWindow = view.convert(CGPoint.zero, to: window).y
        var expectedTopEdgeInWindow = window.safeAreaInsets.top
        if let nav = resolvedNavigationController() {
            if nav.viewControllers.count <= 1,
               nav.transitionCoordinator == nil,
               !nav.isNavigationBarHidden,
               !nav.navigationBar.isHidden,
               nav.navigationBar.alpha > 0.99,
               nav.navigationBar.window === window {
                let barMaxY = nav.navigationBar.convert(nav.navigationBar.bounds, to: window).maxY
                if barMaxY > window.safeAreaInsets.top + 1 {
                    lastKnownNavBarBottom = barMaxY
                }
            }
            if lastKnownNavBarBottom > expectedTopEdgeInWindow {
                expectedTopEdgeInWindow = lastKnownNavBarBottom
            }
        }
        let geometricTop = max(0, expectedTopEdgeInWindow - viewTopInWindow)
        top = max(top, geometricTop)
        return top
    }

    private func resolvedRestTopInset() -> CGFloat {
        resolvedNavBarInset() + topAccessoryInset
    }

    private func resolvedTopInset() -> CGFloat {
        resolvedRestTopInset() + (topSearchBarEnabled ? SidebarTopSearchMetrics.slotHeight : 0)
    }

    private func defaultRestOffsetY() -> CGFloat {
        -resolvedRestTopInset()
    }

    private func updateSearchClearanceMinHeight(navTop: CGFloat, bottom: CGFloat) {
        let desired = topSearchBarEnabled ? max(0, collection.bounds.height - navTop - bottom) : 0
        if abs(accordionLayout.searchClearanceMinHeight - desired) > 0.5 {
            accordionLayout.searchClearanceMinHeight = desired
            accordionLayout.invalidateLayout()
        }
    }

    /// The indicator track starts at the first visible list area, not at a
    /// second application of the scroll content's safe-area/search inset.
    private func updateScrollIndicatorTrack() {
        let searchSlot = topSearchBarEnabled ? SidebarTopSearchMetrics.slotHeight : 0
        let scrolled = max(0, collection.contentOffset.y + collection.adjustedContentInset.top)
        let visibleSearch = topSearchActive ? searchSlot : max(0, searchSlot - scrolled)
        let insets = UIEdgeInsets(top: max(0, collection.contentInset.top - searchSlot) + visibleSearch,
                                  left: 0, bottom: collection.contentInset.bottom, right: 0)
        if collection.verticalScrollIndicatorInsets != insets {
            collection.verticalScrollIndicatorInsets = insets
        }
    }

    private func updateTopSearchBarProgress() {
        updateScrollIndicatorTrack()
        guard isViewLoaded else { return }
        defer { layoutNativeTopFeather() }
        guard topSearchBarEnabled else {
            if accordionLayout.stickyTopOffset != 0 {
                accordionLayout.stickyTopOffset = 0
                accordionLayout.invalidateLayout()
            }
            topSearchBridge?.resetCollapsed()
            return
        }
        if topSearchActive {
            if accordionLayout.stickyTopOffset != 0 {
                accordionLayout.stickyTopOffset = 0
                accordionLayout.invalidateLayout()
            }
            topSearchBridge?.updateExpansionProgress(1.0)
            return
        }
        let scrolled = collection.contentOffset.y + collection.adjustedContentInset.top
        let progress = SidebarTopSearchMetrics.expansionProgress(forScrolledDistance: scrolled)
        let targetSticky = SidebarTopSearchMetrics.slotHeight * (1.0 - progress)
        if abs(accordionLayout.stickyTopOffset - targetSticky) > 0.25 {
            accordionLayout.stickyTopOffset = targetSticky
            accordionLayout.invalidateLayout()
        }
        topSearchBridge?.updateExpansionProgress(progress)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if link != nil, abs(motionWidth - view.bounds.width) > 0.5 { finishMotion() }
        collection.frame = view.bounds
        // FloatingSidebarSurface gives the collection a full-height viewport
        // extending behind both the top navigation bar and bottom controls.
        // Insets provide end-of-scroll clearance, NOT a permanently empty panel:
        // rows still draw through this region at intermediate scroll positions.
        let oldTop = collection.contentInset.top
        let hasOldInset = oldTop > 1.0
        let oldRestTop = hasOldInset ? (oldTop - (topSearchBarEnabled ? SidebarTopSearchMetrics.slotHeight : 0)) : 0
        let wasAtRestTop = hasOldInset && abs(collection.contentOffset.y + oldRestTop) <= 1.5
        let wasAtExpandedTop = hasOldInset && topSearchBarEnabled && abs(collection.contentOffset.y + oldTop) <= 1.5
        let navTop = resolvedNavBarInset()
        let restTop = resolvedRestTopInset()
        updateNativeTopFeatherBaseFrame(navTop: navTop)
        if (topSearchBarEnabled || topAccessoryInset > 0), !topSearchActive, lastKnownNavBarBottom > 0 {
            topSearchBridge?.barModel.rememberHomeBarBottom(lastKnownNavBarBottom)
        }
        let top = resolvedTopInset()
        let bottom = max(0, view.safeAreaInsets.bottom) + max(0, bottomInset)
        updateSearchClearanceMinHeight(navTop: restTop, bottom: bottom)
        if abs(collection.contentInset.top - top) > 0.5 || abs(collection.contentInset.bottom - bottom) > 0.5 {
            collection.contentInset.top = top
            collection.contentInset.bottom = bottom
            // Keep the initial top-rest position flush below the nav bar (and
            // floating top accessory capsule, if visible) when geometry settles.
            if restored, (wasAtRestTop || wasAtExpandedTop || !userHasInteractedWithScroll),
               viewport.offset == nil, abs(oldTop - top) > 0.5,
               !collection.isTracking, !collection.isDragging, !collection.isDecelerating {
                let targetY = (wasAtExpandedTop && userHasInteractedWithScroll) ? -top : -restTop
                collection.setContentOffset(CGPoint(x: 0, y: targetY), animated: false)
            }
        }
        if !restored {
            if !sections.isEmpty, collection.bounds.height > 0 {
                restoreInitialOffsetIfNeeded()
            } else if (topSearchBarEnabled || topAccessoryInset > 0), !topSearchActive, restTop > 1.0, collection.bounds.height > 0 {
                // Park at `-restTop` before sections finish loading so the pull-down
                // search bar never flashes visible on initial launch frames.
                collection.setContentOffset(CGPoint(x: 0, y: -restTop), animated: false)
                topSearchBridge?.resetCollapsed()
            }
        }
        updateTopSearchBarProgress()
        updateMiniBar()
    }
    func closeDeleteSwipes() {
        guard isViewLoaded else { return }
        for cell in collection.visibleCells {
            (cell as? AccordionHostingCell)?.closeSwipe(animated: false)
        }
    }
    override func viewWillDisappear(_ animated: Bool) {
        closeDeleteSwipes()
        finishMotion()
        if restored {
            let restTop = resolvedRestTopInset()
            let savedY = (topSearchBarEnabled && !topSearchActive && restTop > 1.0)
                ? max(collection.contentOffset.y, -restTop)
                : collection.contentOffset.y
            viewport.offset = savedY
        }
        super.viewWillDisappear(animated)
    }
    /// MOD diagnostics: record the home navigation bar state into crash
    /// breadcrumbs (Library/Application Support/Crumbs) whenever the sidebar
    /// reappears or the app returns to foreground, and only on CHANGE.
    /// The bar going missing leaves no other trace; this lets the next
    /// occurrence be matched to the exact preceding page/sheet transition.
    private var lastNavProbe = ""
    private var needsReloadOnAppear = false
    func probeNavigationBar(_ why: String) {
        guard let nav = parent?.navigationController ?? navigationController else {
            if lastNavProbe != "nonav" { lastNavProbe = "nonav"; CrashBreadcrumbs.record("navbar", detail: "\(why) no-nav") }
            return
        }
        let bar = nav.navigationBar
        let item = bar.topItem ?? nav.topViewController?.navigationItem
        var left = (item?.leftBarButtonItems?.count ?? 0)
        var right = (item?.rightBarButtonItems?.count ?? 0)
        if #available(iOS 16.0, *) {
            left += item?.leadingItemGroups.reduce(0) { $0 + $1.barButtonItems.count } ?? 0
            right += item?.trailingItemGroups.reduce(0) { $0 + $1.barButtonItems.count } ?? 0
        }
        let state = "hidden=\(nav.isNavigationBarHidden ? 1 : 0) barHidden=\(bar.isHidden ? 1 : 0) inWin=\(bar.window != nil ? 1 : 0) alpha=\(String(format: "%.2f", bar.alpha)) h=\(Int(bar.bounds.height)) L=\(left) R=\(right) title=\(item?.titleView != nil ? 1 : 0) depth=\(nav.viewControllers.count)"
        guard state != lastNavProbe else { return }
        lastNavProbe = state
        CrashBreadcrumbs.record("navbar", detail: "\(why) \(state)")
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        closeDeleteSwipes()
        flushPendingOffWindowReloadIfNeeded()
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        flushPendingOffWindowReloadIfNeeded()
        view.setNeedsLayout()
        probeNavigationBar("appear")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.probeNavigationBar("appear+0.6") }
    }
    private func flushPendingOffWindowReloadIfNeeded() {
        guard needsReloadOnAppear, isViewLoaded, view.window != nil else { return }
        needsReloadOnAppear = false
        accordionLayout.invalidateLayout()
        collection.reloadData()
        collection.layoutIfNeeded()
        let effectiveContentHeight = max(accordionLayout.naturalHeight, accordionLayout.searchClearanceMinHeight)
        let clampedY = AccordionMotion.clampedOffset(
            collection.contentOffset.y,
            contentHeight: effectiveContentHeight,
            viewportHeight: collection.bounds.height,
            inset: collection.adjustedContentInset
        )
        if abs(clampedY - collection.contentOffset.y) > 0.5 {
            collection.setContentOffset(CGPoint(x: 0, y: clampedY), animated: false)
        }
        refreshVisible()
        updateTopSearchBarProgress()
        updateMiniBar()
    }
    func stop() {
        pending = nil
        pendingFoldTarget = nil
        finishMotion()
        if restored {
            let restTop = resolvedRestTopInset()
            let savedY = (topSearchBarEnabled && !topSearchActive && restTop > 1.0)
                ? max(collection.contentOffset.y, -restTop)
                : collection.contentOffset.y
            viewport.offset = savedY
        }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        renderer = nil
        collection.visibleCells.forEach { ($0 as? AccordionHostingCell)?.clear() }
    }
    deinit { link?.invalidate(); observers.forEach(NotificationCenter.default.removeObserver) }

    func receive(_ next: [AccordionRenderSection], render: @escaping Renderer, allowAnimation: Bool = true) {
        loadViewIfNeeded()
        let sameMembers = sections.count == next.count && zip(sections, next).allSatisfy { pair in
            pair.0.group.id == pair.1.group.id && pair.0.members == pair.1.members && pair.0.geometry == pair.1.geometry
        }
        if link != nil {
            if allowAnimation, sameMembers {
                renderer = render
                sections = next.map { item in
                    var copy = item
                    if copy.group.ids != copy.members { copy.group.ids = copy.members }
                    return copy
                }
                accordionLayout.sections = next.map(\.geometry)
                let target: [CGFloat] = next.map { $0.expanded ? 1 : 0 }
                if target != to {
                    retargetMotion(to: target)
                }
            } else {
                pending = (next, render)
            }
            return
        }
        let old = accordionLayout.reveal
        renderer = render
        sections = next.map { item in
            var copy = item
            if copy.group.ids != copy.members { copy.group.ids = copy.members }
            return copy
        }
        accordionLayout.sections = next.map(\.geometry)
        let target: [CGFloat] = next.map { $0.expanded ? 1 : 0 }
        if allowAnimation, sameMembers, old != target, canStartReveal(from: old, to: target) {
            beginMotion(from: old, to: target)
        } else {
            if !sameMembers && view.window == nil {
                needsReloadOnAppear = true
            }
            accordionLayout.reveal = target
            accordionLayout.invalidateLayout()
            if !sameMembers { collection.reloadData() }
            collection.layoutIfNeeded()
            restoreInitialOffsetIfNeeded()
            refreshVisible()
            updateTopSearchBarProgress()
            updateMiniBar()
        }
    }

    private func canStartReveal(from old: [CGFloat], to target: [CGFloat]) -> Bool {
        guard view.window != nil, old.count == target.count else { return false }
        // The Pinned and Recent stores post synchronously from the tap, whereas
        // folder changes normally reach receive() after touch-up. A passive
        // tracking flag alone must not send either date-bucket tap to the
        // immediate-layout fallback.
        let dateBucketTap = target.indices.allSatisfy { i in
            old[i] == target[i]
                || (sections[i].group.folderId == nil
                    && (sections[i].group.label == "Pinned"
                        || sections[i].group.label == "Recent"
                        || sections[i].group.isUnreadSection))
        }
        return AccordionMotion.allowsReveal(pinnedTap: dateBucketTap, tracking: collection.isTracking,
            dragging: collection.isDragging, decelerating: collection.isDecelerating,
            reduceMotion: UIAccessibility.isReduceMotionEnabled)
    }

    private func computeClampedMotionEndOffset(
        desired: CGFloat,
        startOffset: CGFloat,
        effectiveContentHeight: CGFloat,
        inset: UIEdgeInsets
    ) -> CGFloat {
        var clamped = AccordionMotion.clampedOffset(
            desired,
            contentHeight: effectiveContentHeight,
            viewportHeight: collection.bounds.height,
            inset: inset
        )
        // When the pull-down top search bar is tucked away at `-navTop`,
        // never let a section fold/unfold drag contentOffset into the hidden
        // search slot (which would reveal the search bar and displace the
        // section header downward by `slotHeight`).
        if topSearchBarEnabled, !topSearchActive {
            let restTop = resolvedRestTopInset()
            if startOffset >= -restTop - 0.5, clamped < -restTop {
                clamped = -restTop
            }
        }
        return clamped
    }

    private func beginMotion(from old: [CGFloat], to target: [CGFloat]) {
        guard old.count == target.count, !target.isEmpty else { return }
        from = old; to = target
        accordionLayout.prepare()
        anchorSection = target.indices.first(where: { target[$0] > old[$0] })
            ?? target.indices.first(where: { target[$0] != old[$0] }) ?? 0
        startOffset = collection.contentOffset.y
        let inset = collection.adjustedContentInset
        let visibleTop = inset.top - accordionLayout.stickyTopOffset
        anchorStartY = accordionLayout.visualHeaderY(
            section: anchorSection,
            contentOffsetY: startOffset,
            adjustedTopInset: inset.top
        )
        motionWidth = collection.bounds.width
        let oldHeight = max(accordionLayout.naturalHeight, accordionLayout.searchClearanceMinHeight)
        accordionLayout.reveal = target
        accordionLayout.prepare()
        anchorEndY = accordionLayout.headerY(section: anchorSection)
        let effectiveContentHeight = max(accordionLayout.naturalHeight, accordionLayout.searchClearanceMinHeight)
        let screenY = anchorStartY - startOffset
        let headerVisible = screenY >= visibleTop - 0.5 && screenY < collection.bounds.height - inset.bottom
        let desired = headerVisible ? startOffset + anchorEndY - anchorStartY : anchorEndY - visibleTop - 8
        endOffset = computeClampedMotionEndOffset(
            desired: desired,
            startOffset: startOffset,
            effectiveContentHeight: effectiveContentHeight,
            inset: inset
        )
        reservedHeight = max(oldHeight, effectiveContentHeight + max(0, startOffset - endOffset),
                             startOffset + collection.bounds.height - inset.bottom)
        accordionLayout.reveal = old
        accordionLayout.minimumContentHeight = reservedHeight
        if sections.indices.contains(anchorSection),
           sections[anchorSection].group.folderId == nil,
           sections[anchorSection].geometry.labelHeight > 0 {
            accordionLayout.anchoredFoldingLabelSection = anchorSection
            accordionLayout.anchoredFoldingLabelY = anchorStartY
        } else {
            accordionLayout.anchoredFoldingLabelSection = nil
        }
        accordionLayout.prepare()
        animationStart = CACurrentMediaTime()
        let proxy = AccordionDisplayTarget(owner: self)
        tickTarget = proxy
        let displayLink = CADisplayLink(target: proxy, selector: #selector(AccordionDisplayTarget.tick(_:)))
        displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link = displayLink
        // Refresh only once per state transition; skip static header label
        // cells so their SwiftUI host (and chevron rotation) is never rebuilt.
        refreshVisible(skippingLabels: true)
        updateLiveCardClips()
        miniBarHost?.view.isHidden = true
        displayLink.add(to: .main, forMode: .common)
    }

    /// Seamlessly retargets an in-flight motion to `target` from the live
    /// reveal & translation state so rapid expand/collapse taps reverse
    /// immediately with zero pause and zero header jump.
    private func retargetMotion(to target: [CGFloat]) {
        guard link != nil, target.count == accordionLayout.reveal.count, !target.isEmpty else { return }
        let currentReveal = accordionLayout.reveal
        accordionLayout.prepare()
        let currentNatural = max(accordionLayout.naturalHeight, accordionLayout.searchClearanceMinHeight)
        anchorSection = target.indices.first(where: { target[$0] > currentReveal[$0] })
            ?? target.indices.first(where: { target[$0] != currentReveal[$0] }) ?? anchorSection
        startOffset = collection.contentOffset.y
        let inset = collection.adjustedContentInset
        let visibleTop = inset.top - accordionLayout.stickyTopOffset
        let visualHeaderY = accordionLayout.visualHeaderY(
            section: anchorSection,
            contentOffsetY: startOffset,
            adjustedTopInset: inset.top
        )
        anchorStartY = visualHeaderY
        accordionLayout.reveal = target
        accordionLayout.prepare()
        anchorEndY = accordionLayout.headerY(section: anchorSection)
        let effectiveContentHeight = max(accordionLayout.naturalHeight, accordionLayout.searchClearanceMinHeight)
        let screenY = visualHeaderY - startOffset
        let headerVisible = screenY >= visibleTop - 0.5 && screenY < collection.bounds.height - inset.bottom
        let desired = headerVisible ? startOffset + anchorEndY - anchorStartY : anchorEndY - visibleTop - 8
        endOffset = computeClampedMotionEndOffset(
            desired: desired,
            startOffset: startOffset,
            effectiveContentHeight: effectiveContentHeight,
            inset: inset
        )
        reservedHeight = max(reservedHeight, currentNatural, effectiveContentHeight + max(0, startOffset - endOffset),
                             startOffset + collection.bounds.height - inset.bottom)
        accordionLayout.reveal = currentReveal
        accordionLayout.minimumContentHeight = reservedHeight
        if sections.indices.contains(anchorSection),
           sections[anchorSection].group.folderId == nil,
           sections[anchorSection].geometry.labelHeight > 0 {
            accordionLayout.anchoredFoldingLabelSection = anchorSection
            accordionLayout.anchoredFoldingLabelY = visualHeaderY
        } else {
            accordionLayout.anchoredFoldingLabelSection = nil
        }
        accordionLayout.prepare()
        from = currentReveal
        to = target
        animationStart = CACurrentMediaTime()
        refreshVisible(skippingLabels: true)
        updateLiveCardClips()
    }

    fileprivate func advance(_ timestamp: CFTimeInterval) {
        guard link != nil else { return }
        let elapsed = timestamp - animationStart
        if elapsed >= duration { finishMotion(allowPendingAnimation: true); return }
        let t = CGFloat(elapsed / duration)
        let p = AccordionMotion.ease(t)
        accordionLayout.reveal = zip(from, to).map { pair in pair.0 + (pair.1 - pair.0) * p }
        accordionLayout.prepare()
        accordionLayout.translation = AccordionMotion.translation(startHeader: anchorStartY,
            currentHeader: accordionLayout.headerY(section: anchorSection), endHeader: anchorEndY,
            startOffset: startOffset, endOffset: endOffset, progress: p)
        if accordionLayout.anchoredFoldingLabelSection == anchorSection,
           accordionLayout.starts.indices.contains(anchorSection) {
            accordionLayout.anchoredFoldingLabelY = accordionLayout.starts[anchorSection] + accordionLayout.translation
        }
        UIView.performWithoutAnimation {
            accordionLayout.invalidateLayout()
            collection.layoutIfNeeded()
            updateLiveCardClips()
        }
    }

    private func finishMotion(allowPendingAnimation: Bool = false) {
        guard let running = link else { return }
        running.invalidate(); link = nil; tickTarget = nil
        UIView.performWithoutAnimation {
            // Geometry and offset commit in the SAME main-thread transaction;
            // no visible frame has the un-translated layout with the old offset.
            accordionLayout.reveal = to
            accordionLayout.translation = 0
            accordionLayout.minimumContentHeight = 0
            accordionLayout.anchoredFoldingLabelSection = nil
            accordionLayout.invalidateLayout()
            if abs(collection.contentOffset.y - endOffset) > 0.25 {
                collection.setContentOffset(CGPoint(x: 0, y: endOffset), animated: false)
            }
            collection.layoutIfNeeded()
            clearLiveCardClips()
        }
        refreshVisible(skippingLabels: true); updateMiniBar()
        if let queued = pendingFoldTarget {
            pendingFoldTarget = nil
            // Land the fold the user asked for while a folder was moving.
            if queued != accordionLayout.reveal, accordionLayout.reveal.count == queued.count {
                beginMotion(from: accordionLayout.reveal, to: queued)
                return
            }
        }
        if let latest = pending {
            pending = nil
            receive(latest.0, render: latest.1, allowAnimation: allowPendingAnimation)
        }
    }

    private func clearLiveCardClips() {
        liveBottomCapView.isHidden = true
        liveBottomCapLayer.path = nil
        for cell in collection.visibleCells {
            (cell as? AccordionHostingCell)?.applyCardClip(nil)
        }
    }

    private func updateLiveCardClips() {
        guard link != nil else { clearLiveCardClips(); return }
        let width = collection.bounds.width
        guard accordionLayout.starts.count == sections.count else {
            clearLiveCardClips()
            return
        }
        var activeCards: [Int: CGRect] = [:]
        let capPath = UIBezierPath()
        let r: CGFloat = CompactSidebarRowMetrics.folderCardCornerRadius
        for i in sections.indices {
            let s = sections[i]
            guard s.group.folderId != nil, !s.members.isEmpty, s.geometry.headerHeight > 0,
                  i < accordionLayout.reveal.count else { continue }
            let p = min(1, max(0, accordionLayout.reveal[i]))
            let changing = i < from.count && i < to.count && from[i] != to[i]
            guard changing || (p > 0 && p < 1) else { continue }
            let headerY = accordionLayout.starts[i] + accordionLayout.translation + s.geometry.labelHeight
            // Mask and animated bottom outline must use the same horizontal
            // insets as the rendered header and welded member segments.
            let cardRect = s.geometry.liveCardRect(width: width, headerY: headerY, reveal: p)
            guard cardRect.width > 2 * r else { continue }
            activeCards[i] = cardRect
            if p < 0.999 {
                let bottomY = cardRect.maxY - CompactSidebarRowMetrics.folderEdgeWidth * 0.5
                let yArc = bottomY - r
                capPath.move(to: CGPoint(x: cardRect.minX, y: yArc))
                capPath.addArc(withCenter: CGPoint(x: cardRect.minX + r, y: yArc),
                               radius: r, startAngle: .pi, endAngle: .pi / 2, clockwise: false)
                capPath.addLine(to: CGPoint(x: cardRect.maxX - r, y: bottomY))
                capPath.addArc(withCenter: CGPoint(x: cardRect.maxX - r, y: yArc),
                               radius: r, startAngle: .pi / 2, endAngle: 0, clockwise: false)
            }
        }
        for cell in collection.visibleCells {
            guard let hosting = cell as? AccordionHostingCell else { continue }
            guard let path = collection.indexPath(for: hosting),
                  let cardRect = activeCards[path.section] else {
                hosting.applyCardClip(nil)
                continue
            }
            let s = sections[path.section]
            let isLabel = s.geometry.labelHeight > 0 && path.item == 0
            let isHeader = s.geometry.headerHeight > 0 && path.item == s.geometry.prefixCount - 1
            if isLabel || (!isHeader && hosting.frame.maxY < cardRect.maxY - 20) {
                hosting.applyCardClip(nil)
            } else {
                hosting.applyCardClip(cardRect.offsetBy(dx: -hosting.frame.minX, dy: -hosting.frame.minY))
            }
        }
        if !capPath.isEmpty {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            liveBottomCapView.frame = CGRect(x: 0, y: 0, width: width, height: max(collection.bounds.height, accordionLayout.collectionViewContentSize.height))
            let stroke = NagramOpticsThemeBridge.sidebarCardEdgeColor()
                .resolvedColor(with: collection.traitCollection)
            liveBottomCapLayer.strokeColor = stroke.cgColor
            liveBottomCapLayer.path = capPath.cgPath
            liveBottomCapView.isHidden = false
            collection.bringSubviewToFront(liveBottomCapView)
            CATransaction.commit()
        } else {
            liveBottomCapView.isHidden = true
            liveBottomCapLayer.path = nil
        }
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].geometry.itemCount
    }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "row", for: indexPath) as! AccordionHostingCell
        configure(cell, at: indexPath)
        return cell
    }
    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        (cell as? AccordionHostingCell)?.closeSwipe(animated: false)
        if collectionView.indexPath(for: cell) == nil {
            (cell as? AccordionHostingCell)?.clear()
        }
    }
    private func configure(_ cell: AccordionHostingCell, at path: IndexPath) {
        guard sections.indices.contains(path.section), let renderer else { return }
        let s = sections[path.section]
        var group = s.group
        // Membership was normalized ONCE in receive(), not for every cell.
        // Keep the card connected throughout the closing interval.
        if link != nil && from.indices.contains(path.section) {
            group.isCollapsed = max(from[path.section], to[path.section]) <= 0
        }
        let role: AccordionCellRole
        let height: CGFloat
        let reuseIdentity: String
        if s.geometry.labelHeight > 0 && path.item == 0 {
            role = .label; height = s.geometry.labelHeight
            reuseIdentity = "label:\(s.group.id)"
        } else if s.geometry.headerHeight > 0 && path.item == s.geometry.prefixCount - 1 {
            role = .folder; height = s.geometry.headerHeight
            reuseIdentity = "folder:\(s.group.id)"
        } else {
            let index = path.item - s.geometry.prefixCount
            guard s.members.indices.contains(index) else { return }
            role = .member(index); height = s.geometry.memberSlotHeight(row: index)
            reuseIdentity = "member:\(s.group.id):\(s.members[index])"
        }
        var overflow: CGFloat = 0
        if case .folder = role, group.isCollapsed || group.ids.isEmpty {
            // Preserve the symmetric context-menu preview; the extra footer is blank.
            overflow = min(s.geometry.footerHeight, s.geometry.cardTopInset)
        }
        let slidesDuringReveal: Bool = {
            if case .member = role { return !s.geometry.clipsMembersFromTop }
            return false
        }()
        cell.set(renderer(group, path.section, role), height: height, overflow: overflow, slidesDuringReveal: slidesDuringReveal, reuseIdentity: reuseIdentity, owner: self)
        // Prevent navigation through a partially clipped row. Header taps stay
        // active so a new request can replace the pending intent.
        if case .member = role {
            cell.isUserInteractionEnabled = link == nil
            cell.accessibilityElementsHidden = link != nil
        } else {
            cell.isUserInteractionEnabled = true
            cell.accessibilityElementsHidden = false
        }
        if link == nil { cell.applyCardClip(nil) }
        // Swipe-left delete on session rows, including expanded folder members.
        if case .member(let memberIndex) = role, s.members.indices.contains(memberIndex) {
            let memberRowId = s.members[memberIndex]
            if memberRowId.hasPrefix("__mod_more__:") || link != nil {
                cell.configureSwipeDelete(sessionId: nil, onDelete: nil)
                cell.onSwipeBegan = nil
            } else {
                let sid = s.group.isUnreadSection
                    ? UnreadPartition.sessionId(ofRow: memberRowId)
                    : memberRowId
                let deleteAction: (() -> Void)? = onDelete == nil ? nil : { [weak self] in
                    self?.onDelete?(sid)
                }
                cell.configureSwipeDelete(sessionId: sid, onDelete: deleteAction,
                    inset: group.folderId == nil ? 0 : s.geometry.cardSideInset,
                    lastMember: group.folderId != nil && memberIndex == s.members.count - 1)
                cell.onSwipeBegan = { [weak self, weak cell] in
                    guard let self else { return }
                    for visible in self.collection.visibleCells {
                        guard let other = visible as? AccordionHostingCell, other !== cell else { continue }
                        other.closeSwipe(animated: true)
                    }
                }
            }
        } else {
            cell.configureSwipeDelete(sessionId: nil, onDelete: nil)
            cell.onSwipeBegan = nil
        }
        configuredCellCount += 1
    }
    private func refreshVisible(skippingLabels: Bool = false) {
        for path in collection.indexPathsForVisibleItems {
            if skippingLabels,
               sections.indices.contains(path.section),
               sections[path.section].geometry.labelHeight > 0,
               path.item == 0 {
                continue
            }
            if let cell = collection.cellForItem(at: path) as? AccordionHostingCell { configure(cell, at: path) }
        }
    }
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateTopSearchBarProgress()
        if link == nil { updateMiniBar() }
        else { updateLiveCardClips() }
    }
    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        guard topSearchBarEnabled, !topSearchActive else { return }
        let topInset = scrollView.adjustedContentInset.top
        let slot = SidebarTopSearchMetrics.slotHeight
        let targetScrolled = targetContentOffset.pointee.y + topInset
        guard targetScrolled > 0.5 && targetScrolled < slot - 0.5 else { return }
        let effectiveContentHeight = max(accordionLayout.naturalHeight, accordionLayout.searchClearanceMinHeight)
        let maxOffset = max(
            -topInset,
            effectiveContentHeight - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
        )
        let shouldExpand = velocity.y < -0.15 || (velocity.y <= 0.15 && targetScrolled < slot * 0.5)
        let snappedY = shouldExpand ? -topInset : min(maxOffset, -topInset + slot)
        targetContentOffset.pointee.y = snappedY
    }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        // A real gesture owns the scroll position. Finish once, then never
        // continue an anchor correction loop against the user's finger.
        userHasInteractedWithScroll = true
        finishMotion()
        for cell in collection.visibleCells {
            (cell as? AccordionHostingCell)?.closeSwipe(animated: false)
        }
    }
    private func updateMiniBar() {
        guard isViewLoaded, link == nil else { return }
        let top = collection.contentOffset.y + collection.adjustedContentInset.top - accordionLayout.stickyTopOffset
        let found = sections.indices.first { i in
            sections[i].group.folderId != nil && sections[i].expanded && !sections[i].members.isEmpty
                && accordionLayout.starts.indices.contains(i)
                && accordionLayout.headerY(section: i) + sections[i].geometry.headerHeight < top
        }
        guard let i = found, let fid = sections[i].group.folderId else {
            miniBarHost?.view.isHidden = true
            miniFolderID = nil
            return
        }
        let group = sections[i].group
        miniFolderID = fid
        if miniBarCache?.id != fid || miniBarCache?.title != group.label || miniBarCache?.glyphs != group.glyphs {
            miniBarCache = (fid, group.label, group.glyphs)
            miniBarHost?.rootView = AccordionMiniBarView(
                title: group.label,
                glyphs: group.glyphs,
                onReveal: { [weak self] in self?.revealHeader() },
                onCollapse: { [weak self] in self?.collapseFromBar() }
            )
        }
        let barWidth = min(320, max(0, view.bounds.width - 48))
        let barX = (view.bounds.width - barWidth) / 2
        let extraTop = topSearchBarEnabled
            ? SidebarTopSearchMetrics.slotHeight * (topSearchActive ? 1.0 : (topSearchBridge?.expansionProgress ?? 0.0))
            : 0
        miniBarHost?.view.frame = CGRect(x: barX, y: resolvedRestTopInset() + extraTop + 8, width: barWidth, height: 48)
        miniBarHost?.view.isHidden = false
    }
    @objc private func revealHeader() {
        guard let id = miniFolderID, let i = sections.firstIndex(where: { $0.group.folderId == id }) else { return }
        let y = AccordionMotion.clampedOffset(accordionLayout.headerY(section: i) - collection.adjustedContentInset.top - 8,
            contentHeight: accordionLayout.naturalHeight, viewportHeight: collection.bounds.height,
            inset: collection.adjustedContentInset)
        collection.setContentOffset(CGPoint(x: 0, y: y), animated: true)
    }
    @objc private func collapseFromBar() { if let id = miniFolderID { onToggle?(id) } }
}

private struct AccordionMiniBarView: View {
    let title: String
    let glyphs: [FolderGlyph]
    let onReveal: () -> Void
    let onCollapse: () -> Void
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    @Environment(\.appTheme) private var appTheme

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onReveal) {
                HStack(spacing: 8) {
                    FolderComposedIcon(glyphs: glyphs, diameter: 30, usesHomeWallpaperSurface: true)
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(appTheme.textPrimary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onCollapse) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(appTheme.textSecondary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(appTheme.controlFill))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppLocalized("Collapse"))
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: 48)
        .modifier(AccordionMiniBarSurface(liquidGlassEnabled: liquidGlassEnabled, separatorColor: appTheme.separator))
    }
}

private struct AccordionMiniBarSurface: ViewModifier {
    let liquidGlassEnabled: Bool
    var separatorColor: Color = Color(UIColor.separator)
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(NagramOpticsThemeBridge.wallpaperStorageKey) private var wallpaperId: String = "none"
    @AppStorage(NagramOpticsThemeBridge.homeWallpaperStorageKey) private var homeWallpaperEnabled: Bool = false
    @AppStorage(NagramOpticsThemeBridge.wallpaperDimStorageKey) private var wallpaperDimPercent: Int = 0

    func body(content: Content) -> some View {
        let _ = wallpaperId
        let _ = homeWallpaperEnabled
        let _ = wallpaperDimPercent
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: .capsule)
        } else if liquidGlassEnabled {
            content
                .modifier(LiquidGlassSurface(shape: Capsule(), style: .pill))
                .nagramTouchEffect()
        } else if NagramOpticsThemeBridge.hasActiveHomeWallpaper(),
                  let wpTint = NagramOpticsThemeBridge.activeWallpaperTintColor(colorScheme == .dark) {
            let isDark = (colorScheme == .dark)
            let fillAlpha: CGFloat = reduceTransparency ? 1.0 : (isDark ? 0.90 : 0.88)
            let edgeAnchor: UIColor = isDark ? .white : .black
            let edgeColor = Color(NagramGlassUIView.blend(edgeAnchor, with: wpTint, fraction: 0.55))
                .opacity(isDark ? 0.28 : 0.22)
            content
                .background(Capsule().fill(Color(wpTint.withAlphaComponent(fillAlpha))))
                .overlay(Capsule().stroke(edgeColor, lineWidth: 0.5))
                .shadow(color: Color.black.opacity(0.15), radius: 8, y: 2)
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(separatorColor.opacity(0.5), lineWidth: 0.5))
                .shadow(color: Color.black.opacity(0.15), radius: 8, y: 2)
        }
    }
}

private final class AccordionDisplayTarget: NSObject {
    weak var owner: NativeAccordionController?
    init(owner: NativeAccordionController) { self.owner = owner }
    @objc func tick(_ link: CADisplayLink) {
        // CADisplayLink fires on the main run loop; use the same explicit
        // isolation the StablePinnedTitle KVO observer already uses, instead of
        // annotating the class @MainActor (whose deinit was implicated in a
        // flaky test teardown after gesture interruption).
        MainActor.assumeIsolated {
            owner?.advance(link.timestamp)
        }
    }
}
