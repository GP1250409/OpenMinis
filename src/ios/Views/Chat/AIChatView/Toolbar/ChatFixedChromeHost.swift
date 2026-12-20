//
//  ChatFixedChromeHost.swift
//  Minis - chat page (AIChatView)
//
//  [T-fixed-chat-chrome] STRUCTURAL single top-capsule layer for the legacy
//  Liquid-Glass chat bar (iOS 16–25, compact width).
//
//  Before this file the chat's real capsules lived inside `AIChatView`'s
//  `.safeAreaInset(edge: .top)` and therefore slid with the page during a
//  system interactive pop, while `NagramMainNavPlatterCoordinator` drew a
//  transient copy of the same capsules on the navigation container. That is
//  two surfaces by construction: the page's real row (hidden by probe/alpha
//  scans) plus the platter's snapshot slices.
//
//  This file gives the chat row ONE owner: a dedicated host view mounted on
//  the navigation controller's view, above the sliding page and the
//  navigation bar. It hosts the REAL interactive capsules (back button, title
//  content, "..." menu) through an independent `UIHostingController` whose
//  environment is injected explicitly (a hosting controller outside the page
//  cannot inherit it), and whose back action is an explicit callback supplied
//  by `AIChatView` — never `\.dismiss` read inside the host.
//
//  Ownership rules:
//    * The page keeps only a layout placeholder (`.safeAreaInset` height) and
//      its banners, so the scroll/input geometry does not change.
//    * `NagramChatFixedChromeRegistry` records the host on the chat view
//      controller. `NagramMainNavPlatterCoordinator` consults it and, when a
//      host is (or becomes) available, hands the whole row over in ONE
//      CATransaction — no simultaneous originals + copies.
//    * If the host cannot be installed (no navigation controller in the
//      responder chain) the bridge reports failure ONCE and is abandoned; the
//      page then falls back to its own legacy row. A failed host never
//      co-exists with the fallback row.
//
//  Map of the AIChatView files: AIChatView/AIChatView.swift.
//

import OSLog
import SwiftUI
import UIKit

// MARK: - Metrics & activation

enum NagramChatFixedChromeMetrics {
    /// Same 44pt/40pt capsule row + 2pt vertical breathing room the in-page
    /// `ChatLegacyGlassNavBar` used, so the `.safeAreaInset` placeholder keeps
    /// every downstream inset (messages list, composer) stable.
    static var capsuleDiameter: CGFloat { LiquidGlassNavBarMetrics.chatCapsuleHeight }
    static let verticalPadding: CGFloat = 2.0
    static var rowHeight: CGFloat { capsuleDiameter + verticalPadding * 2.0 }
    static let horizontalPadding: CGFloat = 16.0
    /// Vertical band, measured from the safe-area top, that the fixed host
    /// owns. Points outside it pass straight through to the page.
    static var hitBandHeight: CGFloat { rowHeight + 8.0 }
}

enum NagramChatFixedChromeSettings {
    /// iOS 26+ keeps the native Liquid Glass toolbar; the fixed host is only
    /// for the legacy glass row.
    static var isSupported: Bool {
        if #available(iOS 26.0, *) { return false }
        return true
    }

    /// Exactly the activation condition `ChatLegacyGlassNavBar.isActive` used:
    /// legacy glass switch on, compact width. iPad/split keeps the system bar.
    static func isActive(liquidGlassEnabled: Bool, isCompact: Bool) -> Bool {
        guard isSupported, liquidGlassEnabled, isCompact else { return false }
        return true
    }

    /// Coordinator-side gate: the row exists whenever legacy glass is on and
    /// the OS predates the native glass toolbar. Width class is the page's
    /// business (iPad never mounts the legacy row, so there is nothing to
    /// duplicate there either).
    static var isEnabledNow: Bool {
        guard isSupported else { return false }
        return LiquidGlassLegacySettings.isEnabledNow
    }
}

// MARK: - The row (real, interactive capsules)

/// The one visible chat top row. Deliberately contains no probe, no hold state
/// and no snapshot hook: those existed to coordinate a second (sliding) copy,
/// which no longer exists.
struct NagramChatFixedChromeRow<Title: View, Trailing: View>: View {
    let showsTrailing: Bool
    /// Explicit back action from `AIChatView`'s own navigation environment.
    let onBack: () -> Void
    @ViewBuilder let title: () -> Title
    @ViewBuilder let trailing: () -> Trailing
    @AppStorage(LiquidGlassChromeSizeSettings.defaultsKey) private var compact40ptEnabled: Bool = false

    var body: some View {
        let _ = compact40ptEnabled
        ZStack(alignment: .center) {
            HStack(spacing: 0) {
                NagramChatBackCapsuleButton(
                    diameter: NagramChatFixedChromeMetrics.capsuleDiameter,
                    accessibilityLabel: AppLocalized("Back"),
                    onTap: onBack
                )
                .frame(
                    width: NagramChatFixedChromeMetrics.capsuleDiameter,
                    height: NagramChatFixedChromeMetrics.capsuleDiameter
                )

                Spacer(minLength: 8)

                if showsTrailing {
                    trailing()
                } else {
                    Color.clear.frame(
                        width: NagramChatFixedChromeMetrics.capsuleDiameter,
                        height: NagramChatFixedChromeMetrics.capsuleDiameter
                    )
                }
            }
            title()
        }
        .frame(height: NagramChatFixedChromeMetrics.capsuleDiameter)
        .padding(.horizontal, NagramChatFixedChromeMetrics.horizontalPadding)
        .padding(.vertical, NagramChatFixedChromeMetrics.verticalPadding)
        .environment(\.nagramSuppressGlassSurface, false)
        .environment(\.chatWallpaperTintEnabled, true)
    }
}

/// Streaming gate for the fixed host. The page body re-evaluates on every
/// streaming tick; re-assigning `rootView` is harmless, but re-evaluating the
/// title subtree is not (it is the same "open menu / live pill reload"
/// problem `ChatToolbarHost` documents). Comparing the displayed inputs keeps
/// the host's SwiftUI body untouched while a reply streams.
struct NagramChatFixedChromeGate: View, Equatable {
    let key: ChatToolbarKey
    let showsTrailing: Bool
    let content: AnyView

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.key == rhs.key && lhs.showsTrailing == rhs.showsTrailing
    }

    var body: some View { content }
}

/// Pure, UIKit-free ownership decisions. Extracted so the regression harness
/// can EXECUTE the exclusivity rules instead of regex-matching prose: at every
/// point exactly one of {Home's bar chrome, the fixed Chat row} is visible.
enum NagramChatFixedChromeDecision {
    /// Does the fixed chat row stay visible once UIKit finishes a Home<->Chat
    /// transition? Push (Chat arrives): yes. Pop commit: no. Pop cancel: yes.
    static func chatRowRemainsVisible(isPush: Bool, committed: Bool) -> Bool {
        isPush ? true : !committed
    }

    /// The page may show its own legacy row ONLY when it never installed a
    /// host (terminal fallback). A live host and the page row are mutually
    /// exclusive by construction.
    static func pageRowIsVisible(fixedHostInstalled: Bool, abandoned: Bool) -> Bool {
        abandoned && !fixedHostInstalled
    }

    /// Which surface owns the top row while the transition is in flight.
    enum Owner: Equatable {
        case homeBar
        case fixedChatRow
    }

    static func owner(isPush: Bool, fixedHostInstalled: Bool) -> Owner {
        // A push starts on Home's real row and swaps to the fixed row the
        // instant the host mounts. A pop always starts with the fixed row
        // already on screen, because the chat page at rest owns it.
        (fixedHostInstalled || !isPush) ? .fixedChatRow : .homeBar
    }
}

// MARK: - Home plain-title reveal (Chat -> Home pop only)

/// Pure, UIKit-free geometry for the plain Home title revealed while a
/// Chat -> Home pop runs. Nagram's `NavigationBarTransitionLayer.liftedLayout`
/// (L136-159) lifts each bar's content onto its own sliding screen: the
/// arriving (bottom) bar is clipped to the part of its screen the departing
/// (top) screen does not cover, and its content is drawn at
/// `content.offsetBy(dx: screen.minX - clip.minX, dy: screen.minY)` — the
/// content rides the screen it belongs to. These functions are that rule on
/// plain `CGRect`s, so the harness can execute it without UIKit.
enum NagramHomePlainTitleRevealGeometry {
    /// The revealed part of the arriving Home screen, in navigation-view
    /// coordinates: `home` clipped to `container` and cut where `chat` covers
    /// it. The cut follows Nagram `liftedLayout` L146-152: the departing
    /// screen's range decides which end of the arriving screen is masked.
    /// A zero-size result means "nothing revealed, draw nothing".
    static func revealedRect(home: CGRect, chat: CGRect?, container: CGRect) -> CGRect {
        guard home.width > 0.0, home.height > 0.0,
              container.width > 0.0, container.height > 0.0 else { return .zero }
        let visible = home.intersection(container)
        guard !visible.isNull, visible.width > 0.0, visible.height > 0.0 else { return .zero }
        guard let chat, chat.width > 0.0, !chat.isNull else { return visible }
        var minX = visible.minX
        var maxX = visible.maxX
        if chat.minX >= visible.minX {
            // The departing screen covers the arriving one from the right: the
            // arriving screen is cut at the departing screen's leading edge.
            maxX = min(maxX, chat.minX)
        } else {
            minX = max(minX, chat.maxX)
        }
        let width = maxX - minX
        guard width > 0.0 else { return .zero }
        return CGRect(x: minX, y: visible.minY, width: width, height: visible.height)
    }

    /// The title's frame while Home arrives: its resting rect rides Home's
    /// screen origin (Nagram `content`, L156). At the end of the pop
    /// `home.origin` is zero, so the title lands exactly on its native rect.
    static func titleRect(restingTitle: CGRect, home: CGRect) -> CGRect {
        CGRect(
            x: restingTitle.minX + home.minX,
            y: restingTitle.minY + home.minY,
            width: restingTitle.width,
            height: restingTitle.height
        )
    }

    /// The same rect expressed inside the clip view that holds it.
    static func titleRect(_ titleRect: CGRect, inClip clip: CGRect) -> CGRect {
        CGRect(
            x: titleRect.minX - clip.minX,
            y: titleRect.minY - clip.minY,
            width: titleRect.width,
            height: titleRect.height
        )
    }

    /// Opacity of the outgoing center and reveal of the reserved Home center.
    /// Use the remaining on-screen distance at release, not a fixed duration.
    /// The curves do not overlap: the Home title never draws under a readable
    /// Chat title, and the final part of UIKit's settle has no outgoing center.
    static func titleHandoff(visibleChatWidth: CGFloat, releaseChatWidth: CGFloat?) -> (chat: CGFloat, home: CGFloat) {
        guard let releaseChatWidth else { return (1, 0) }
        guard releaseChatWidth > 1 else { return (0, 1) }
        let progress = 1 - min(1, max(0, visibleChatWidth / releaseChatWidth))
        func ease(_ value: CGFloat) -> CGFloat {
            let v = min(1, max(0, value))
            return v * v * (3 - 2 * v)
        }
        return (1 - ease(progress / 0.55), ease((progress - 0.55) / 0.30))
    }

    /// Only reserve the overlapping region; visible title to either side can
    /// still ride its Home page. RTL reserves the opposite edge.
    static func clipTitle(_ clip: CGRect, avoiding center: CGRect, reveal: CGFloat, towardRight: Bool) -> CGRect {
        guard clip.intersects(center), reveal < 1 else { return clip }
        if towardRight {
            let edge = max(clip.minX, min(clip.maxX, center.minX))
            return CGRect(x: clip.minX, y: clip.minY,
                          width: edge - clip.minX + (clip.maxX - edge) * reveal, height: clip.height)
        } else {
            let edge = max(clip.minX, min(clip.maxX, center.maxX))
            let x = edge + (clip.minX - edge) * reveal
            return CGRect(x: x, y: clip.minY, width: clip.maxX - x, height: clip.height)
        }
    }

    /// A zero-width clip reveals nothing: the title is hidden rather than
    /// drawn at the container edge.
    static func revealsAnything(_ clip: CGRect, minimumWidth: CGFloat = 0.5) -> Bool {
        clip.width >= minimumWidth && clip.height >= 0.5
    }
}

/// The plain Home title captured at rest: the string the native item publishes
/// (or Home's display name) and the rect the native bar draws it in, in
/// navigation-view coordinates.
struct NagramHomePlainTitleSnapshot: Equatable {
    let text: String
    let rectInNav: CGRect
}

/// Metrics of the native inline title this reveal mirrors. Home's principal
/// item is `ContentView+SidebarToolbar.swift`'s `Text(soulName)` with
/// `.font(.system(size: 18.5, weight: .semibold))`, centred in the bar.
enum NagramHomePlainTitleMetrics {
    /// Home's principal title font size (see above).
    static let titleFontSize: CGFloat = 18.5
    /// The inline navigation-title band.
    static let contentBandHeight: CGFloat = 44.0
    /// Widest share of the bar the title may claim, kept clear of the capsule
    /// buttons on either side.
    static let maximumWidthRatio: CGFloat = 0.62

    static var font: UIFont {
        UIFont.systemFont(ofSize: titleFontSize, weight: .semibold)
    }
}

/// A plain, non-interactive title/capsule surface for a Chat -> Home pop.
/// `clipView` is the revealed part of Home in navigation-view coordinates;
/// `contentView` is either Home's plain title `UILabel` or a snapshot
/// `UIImageView` of Home's `.principal` capsule riding Home's screen inside it.
/// Takes no touches, overrides no `hitTest`, and is never a sibling above the
/// native bar: the fixed row and every reopened bar stay on top of it.
@MainActor
final class NagramHomePlainTitleRevealView: UIView {
    /// The native title/capsule rect captured at rest, in navigation-view coordinates.
    let restingTitleRect: CGRect
    let isPrincipalCapsule: Bool
    private let clipView = UIView()
    private let contentView: UIView

    init(snapshot: NagramHomePlainTitleSnapshot) {
        self.isPrincipalCapsule = false
        let label = UILabel()
        label.text = snapshot.text
        label.font = NagramHomePlainTitleMetrics.font
        label.textColor = NagramOpticsThemeBridge.primaryTextColor()
        label.textAlignment = .center
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        // Home's item is `.lineLimit(1).minimumScaleFactor(0.85)`: a long
        // title shrinks before it ellipsizes there too.
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.85
        label.backgroundColor = .clear
        label.isOpaque = false
        label.isUserInteractionEnabled = false
        self.restingTitleRect = snapshot.rectInNav
        self.contentView = label
        super.init(frame: .zero)
        configureChrome()
    }

    init(capsuleImage: UIImage, rectInNav: CGRect) {
        self.isPrincipalCapsule = true
        let imageView = UIImageView(image: capsuleImage)
        imageView.contentMode = .scaleToFill
        imageView.backgroundColor = .clear
        imageView.isOpaque = false
        imageView.isUserInteractionEnabled = false
        self.restingTitleRect = rectInNav
        self.contentView = imageView
        super.init(frame: .zero)
        configureChrome()
    }

    private func configureChrome() {
        backgroundColor = .clear
        isOpaque = false
        // Chrome only: the fixed Chat capsules and the pages own every touch.
        isUserInteractionEnabled = false
        clipsToBounds = false
        // The transient surface is not a second accessibility title: the native
        // bar keeps that role when it comes back.
        isAccessibilityElement = false
        accessibilityElementsHidden = true

        clipView.backgroundColor = .clear
        clipView.isOpaque = false
        clipView.clipsToBounds = true
        clipView.isUserInteractionEnabled = false
        addSubview(clipView)
        clipView.addSubview(contentView)

        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Places the clip over the revealed Home range and the title/capsule on
    /// Home's screen inside it. Called from the display-link tick; actions are
    /// disabled so the host's transaction can never animate these frames on
    /// top of the pages' own motion.
    func apply(clip: CGRect, titleRect: CGRect) {
        let shows = NagramHomePlainTitleRevealGeometry.revealsAnything(clip)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clipView.frame = clip
        contentView.frame = NagramHomePlainTitleRevealGeometry.titleRect(titleRect, inClip: clip)
        isHidden = !shows
        CATransaction.commit()
    }
}

// MARK: - Fixed host view

/// A full-width, row-tall window onto the chat capsules. It is a subview of
/// `UINavigationController.view` above both the page and `navigationBar`, so
/// an interactive pop slides the page underneath an anchored row.
@MainActor
final class NagramChatFixedChromeHost: UIView {
    let hostingController: UIHostingController<AnyView>
    weak var chatViewController: UIViewController?
    weak var installedNavigationController: UINavigationController?
    /// Last displayed key; re-assigning `rootView` only when it changes keeps
    /// streaming ticks out of the hosted SwiftUI graph.
    var displayedKey: ChatToolbarKey?
    var displaysTrailing: Bool = true
    /// Content-only title builder for the release morph: the page's real title
    /// subtree, evaluated with the glass surface suppressed, so the outgoing
    /// title pill can dematerialize in place with its own content instead of a
    /// second glass capsule drawn over the live one.
    var titleContentBuilder: (() -> AnyView)?

    /// Protect the outgoing title from overlap with a clipped Home title
    /// while the gesture is still interactive.
    var titleExitBand: CGRect {
        let inset = NagramChatFixedChromeMetrics.horizontalPadding
            + NagramChatFixedChromeMetrics.capsuleDiameter + 4.0
        return bounds.insetBy(dx: min(inset, bounds.width * 0.5), dy: 0)
    }

    private(set) var isAttachedToNavigation: Bool = false

    init(rootView: AnyView, chatVC: UIViewController, nav: UINavigationController) {
        let hc = UIHostingController(rootView: rootView)
        hc.view.backgroundColor = .clear
        hc.view.isOpaque = false
        hc.view.clipsToBounds = false
        if #available(iOS 16.4, *) {
            // The row sits at a fixed safe-area top computed by us; letting the
            // hosting controller add another inset would move it.
            hc.safeAreaRegions = []
        }
        self.hostingController = hc
        self.chatViewController = chatVC
        self.installedNavigationController = nav
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = true
        // Unparented on purpose: `nav.view` is not a legal parent for a child
        // hosting controller (UIViewControllerHierarchyInconsistency), and
        // `nav.addChild` would mutate `nav.viewControllers`. The environment
        // the row needs is injected explicitly by the bridge.
        addSubview(hc.view)
        hc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Places the row at the navigation container's safe-area top. No scan of
    /// the page hierarchy: the geometry is the container's own safe area.
    func layoutChrome(in nav: UINavigationController) {
        guard let navView = nav.viewIfLoaded else { return }
        // The page's own top safe area is exactly where the old in-page
        // `.safeAreaInset` row sat, so the fixed row lands on the same pixel
        // and every downstream inset stays put. It does not move while the
        // page slides, which is the point.
        let pageTop = chatViewController?.viewIfLoaded?.safeAreaInsets.top ?? 0.0
        let safeTop: CGFloat = {
            if pageTop > 1.0 { return pageTop }
            if navView.safeAreaInsets.top > 1.0 { return navView.safeAreaInsets.top }
            if let windowTop = navView.window?.safeAreaInsets.top, windowTop > 1.0 { return windowTop }
            return 47.0
        }()
        let target = CGRect(
            x: 0,
            y: safeTop,
            width: navView.bounds.width,
            height: NagramChatFixedChromeMetrics.rowHeight
        )
        if frame != target {
            frame = target
        }
        if hostingController.view.frame != bounds {
            hostingController.view.frame = bounds
        }
    }

    func updateRootView(_ rootView: AnyView, key: ChatToolbarKey, showsTrailing: Bool, force: Bool) {
        guard force || displayedKey != key || displaysTrailing != showsTrailing else { return }
        displayedKey = key
        displaysTrailing = showsTrailing
        hostingController.rootView = rootView
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // Non-interactive passthrough outside the row: the host exists only for
        // the capsule band, so status bar / page taps must never be swallowed.
        guard !isHidden, alpha > 0.01, isAttachedToNavigation, bounds.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }

    func attach(to nav: UINavigationController) {
        installedNavigationController = nav
        if superview !== nav.view {
            nav.view.addSubview(self)
        }
        isAttachedToNavigation = true
        layoutChrome(in: nav)
    }

    func detachFromNavigation() {
        isAttachedToNavigation = false
        removeFromSuperview()
    }
}

// MARK: - Registry (ownership record)

/// Scoped, O(1) record of "which view controller currently owns a fixed chat
/// row". Only chat pages that mount the bridge are ever recorded, so Home,
/// Settings and the system toolbar pay a single associated-object lookup.
@MainActor
enum NagramChatFixedChromeRegistry {
    private final class WeakHostBox: NSObject {
        weak var host: NagramChatFixedChromeHost?
        init(_ host: NagramChatFixedChromeHost) { self.host = host }
    }

    nonisolated(unsafe) private static var hostKey: UInt8 = 0

    static func register(_ host: NagramChatFixedChromeHost, for vc: UIViewController) {
        objc_setAssociatedObject(vc, &hostKey, WeakHostBox(host), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func unregister(_ host: NagramChatFixedChromeHost, for vc: UIViewController) {
        if let box = objc_getAssociatedObject(vc, &hostKey) as? WeakHostBox, box.host === host {
            objc_setAssociatedObject(vc, &hostKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    static func host(for vc: UIViewController?) -> NagramChatFixedChromeHost? {
        guard let vc else { return nil }
        return (objc_getAssociatedObject(vc, &hostKey) as? WeakHostBox)?.host
    }
}

// MARK: - Bridge (page ⇄ host)

/// Lives inside `AIChatView`'s top placeholder. It installs exactly one host
/// on the enclosing navigation controller and keeps it fed with the page's
/// real title/menu content and its explicit back callback. It contributes no
/// layout: the placeholder above it owns the height.
struct NagramChatFixedChromeBridge: UIViewRepresentable {
    /// False (glass off / iOS 26 / non-compact) means no host at all.
    let isEnabled: Bool
    let key: ChatToolbarKey
    let showsTrailing: Bool
    let onBack: () -> Void
    let title: AnyView
    let trailing: AnyView
    /// Called at most once, after installation has definitively failed.
    let onUnavailable: () -> Void

    @Environment(\.appTheme) private var appTheme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    final class ProbeView: UIView {
        weak var host: NagramChatFixedChromeHost?
        weak var coordinator: NagramMainNavPlatterCoordinator?
        weak var ownerVC: UIViewController?
        private weak var attachedNav: UINavigationController?
        private var retryToken: Int = 0
        private var isAbandoned: Bool = false
        var displaysTrailing: Bool = true
        private var rootBuilder: (() -> AnyView)?
        private var titleContentBuilder: (() -> AnyView)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { attachIfNeeded() } else { scheduleRetire() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard window != nil, !isAbandoned else { return }
            if host == nil {
                attachIfNeeded()
            } else {
                revealIfTop()
            }
        }

        /// Self-heal for the case where the page's view entered the window
        /// before its view controller was top of the stack (preloaded
        /// destination). Idempotent and only runs while the row is hidden.
        func revealIfTop() {
            guard let host, host.isHidden, let nav = attachedNav, let owner = ownerVC else { return }
            guard nav.topViewController === owner,
                  nav.viewControllers.contains(where: { $0 === owner }) else { return }
            coordinator?.fixedChromeDidMount(host, in: nav)
        }

        /// Terminal fallback contract: at most one report per page lifetime,
        /// and only after the host was never installed.
        var onUnavailable: (() -> Void)?
        // Kept outside the equality-gated document tree: a control in an
        // unchanged row must still call the latest destination action.
        var onBack: (() -> Void)?
        private var backToken: UInt = 0
        private var pendingBack: UInt?
        private let backLog = Logger(subsystem: "com.minismod", category: "ChatBack")

        func requestBack() {
            guard pendingBack == nil else { return }
            guard let nav = attachedNav, let owner = ownerVC, let host,
                  ownsBackRow(host, owner: owner, in: nav) else {
                backLog.info("tap dropped: departed fixed row")
                return
            }
            guard let transition = nav.transitionCoordinator else {
                deliverBack(host, owner: owner, in: nav)
                return
            }
            backToken &+= 1
            let token = backToken
            pendingBack = token
            let afterTransition: () -> Void = { [weak self, weak host, weak nav, weak owner] in
                // UIKit can still report the finished coordinator inside its
                // completion. Run after the transition's callbacks unwind.
                DispatchQueue.main.async {
                    guard let self, self.pendingBack == token else { return }
                    self.pendingBack = nil
                    guard let host, let owner, let nav else { return }
                    self.deliverBack(host, owner: owner, in: nav)
                }
            }
            if transition.animate(alongsideTransition: nil, completion: { _ in afterTransition() }) {
                backLog.info("tap queued until transition completes")
            } else {
                // A coordinator that is already unwinding can refuse the
                // registration. Both paths use the same one-shot token.
                afterTransition()
            }
        }

        private func ownsBackRow(_ host: NagramChatFixedChromeHost, owner: UIViewController, in nav: UINavigationController) -> Bool {
            window != nil && attachedNav === nav && ownerVC === owner && self.host === host
                && NagramChatFixedChromeRegistry.host(for: owner) === host
        }

        private func deliverBack(_ host: NagramChatFixedChromeHost, owner: UIViewController, in nav: UINavigationController) {
            guard ownsBackRow(host, owner: owner, in: nav), nav.topViewController === owner,
                  nav.viewControllers.count > 1, nav.transitionCoordinator == nil,
                  nav.presentedViewController == nil, owner.presentedViewController == nil,
                  let onBack else {
                backLog.info("tap dropped: not current, presenting, or still transitioning")
                return
            }
            backLog.info("tap dispatched")
            Haptics.impact(.light)
            onBack()
        }

        func configure(rootBuilder: @escaping () -> AnyView, titleContentBuilder: (() -> AnyView)?, showsTrailing: Bool, force: Bool) {
            self.rootBuilder = rootBuilder
            self.titleContentBuilder = titleContentBuilder
            self.displaysTrailing = showsTrailing
            applyRoot(force: force)
        }

        /// Rebuilds the hosted root only when the displayed inputs changed;
        /// streaming ticks are a no-op.
        func refreshKey() {
            applyRoot(force: false)
        }

        private func applyRoot(force: Bool) {
            host?.titleContentBuilder = titleContentBuilder
            guard let host, let rootBuilder else { return }
            host.updateRootView(
                rootBuilder(),
                key: currentKey ?? placeholderKey,
                showsTrailing: displaysTrailing,
                force: force
            )
        }

        var currentKey: ChatToolbarKey?
        private let placeholderKey = ChatToolbarKey(
            navTitle: NavTitleKey(
                sessionTitle: nil,
                canEditTitle: false,
                soulName: "",
                modelName: "",
                isGroupBound: false,
                speedBadge: .standard,
                resolvedText: nil,
                hasBinding: false,
                hasProviders: false,
                showThinkingBadge: false,
                thinkingLevelName: "",
                fallbackTrigger: 0,
                fallbackPulse: 0,
                titleLocked: false,
                usesCompactGlassTitle: false
            ),
            messagesEmpty: true,
            hasSession: false,
            isForcePulling: false,
            iCloudSyncEnabled: false,
            memoryEnabled: false,
            speakEnabled: false,
            showEnhancedCacheToggle: false,
            enhancedCacheEnabled: false,
            showFastModeToggle: false,
            speedTier: .standard,
            showUltrafast: false,
            overlayCloseEpoch: 0,
            keepAwakeEnabled: false,
            screenSaverNowEnabled: false
        )

        private func attachIfNeeded() {
            guard !isAbandoned, window != nil else { return }
            guard let nav = findNavigationController() else {
                scheduleRetries()
                return
            }
            guard let ownerVC = nearestViewController() else {
                scheduleRetries()
                return
            }
            retryToken &+= 1
            if attachedNav !== nav || host == nil {
                detachHost()
                attachedNav = nav
                // A re-created page (session `.id` swap) can be hosted in the
                // same UIViewController. Retire the previous row before the new
                // one appears so two fixed rows can never stack.
                if let existing = NagramChatFixedChromeRegistry.host(for: ownerVC) {
                    existing.isHidden = true
                    NagramChatFixedChromeRegistry.unregister(existing, for: ownerVC)
                    DispatchQueue.main.async { [weak existing] in
                        MainActor.assumeIsolated { existing?.detachFromNavigation() }
                    }
                }
                guard let rootBuilder else { return }
                let host = NagramChatFixedChromeHost(rootView: rootBuilder(), chatVC: ownerVC, nav: nav)
                host.titleContentBuilder = titleContentBuilder
                self.ownerVC = ownerVC
                self.host = host
                host.attach(to: nav)
                host.updateRootView(
                    rootBuilder(),
                    key: currentKey ?? placeholderKey,
                    showsTrailing: displaysTrailing,
                    force: true
                )
                NagramChatFixedChromeRegistry.register(host, for: ownerVC)
                let coordinator = NagramMainNavPlatterCoordinator.ensureInstalled(on: nav)
                self.coordinator = coordinator
                coordinator.fixedChromeDidMount(host, in: nav)
            } else {
                host?.layoutChrome(in: nav)
            }
        }

        private func scheduleRetries() {
            retryToken &+= 1
            let token = retryToken
            for delay in [0.0, 0.05, 0.2, 0.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.retryToken == token, self.window != nil, !self.isAbandoned else { return }
                        if self.host == nil { self.attachIfNeeded() }
                    }
                }
            }
            // Terminal fallback: after the last retry the page shows its own
            // legacy row instead. The host is removed first so the two can
            // never be visible together.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.retryToken == token, self.window != nil, self.host == nil, !self.isAbandoned else { return }
                    self.isAbandoned = true
                    self.onUnavailable?()
                }
            }
        }

        /// Never removes the hosted SwiftUI content inside `dismantleUIView`:
        /// the page can be dismantled during a UIKit transition. The host is
        /// only released once no transition owns it AND no replacement host has
        /// taken its registry slot (session `.id` swap / glass toggle off).
        func scheduleRetire() {
            retryToken &+= 1
            let token = retryToken
            guard let host else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak host] in
                guard let self, let host, self.retryToken == token else { return }
                if let coordinator = self.coordinator,
                   coordinator.isFixedChromeTransitionActive(for: host) {
                    self.scheduleRetire()
                    return
                }
                if NagramChatFixedChromeRegistry.host(for: self.ownerVC) === host {
                    self.unregisterAndDetach(host: host, owner: self.ownerVC)
                }
            }
        }

        func detachNow() {
            retryToken &+= 1
            unregisterAndDetach(host: host, owner: ownerVC)
        }

        private func unregisterAndDetach(host: NagramChatFixedChromeHost?, owner: UIViewController?) {
            guard let host else { return }
            if let owner { NagramChatFixedChromeRegistry.unregister(host, for: owner) }
            host.detachFromNavigation()
            if self.host === host {
                pendingBack = nil
                self.host = nil
            }
            attachedNav = nil
        }

        private func detachHost() {
            if let host { unregisterAndDetach(host: host, owner: ownerVC) }
        }

        private func nearestViewController() -> UIViewController? {
            var responder: UIResponder? = next
            while let current = responder {
                if let vc = current as? UIViewController { return vc }
                responder = current.next
            }
            return nil
        }

        private func findNavigationController() -> UINavigationController? {
            var firstHostVC: UIViewController?
            var responder: UIResponder? = next
            while let current = responder {
                if let nav = current as? UINavigationController { return nav }
                if let vc = current as? UIViewController {
                    if let nav = vc.navigationController { return nav }
                    if firstHostVC == nil { firstHostVC = vc }
                    if vc.presentingViewController != nil { break }
                }
                responder = current.next
            }
            if let host = firstHostVC {
                return nagramFindFirstNavigationController(in: host)
            }
            return nil
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.currentKey = key
        view.onUnavailable = onUnavailable
        view.onBack = onBack
        view.configure(rootBuilder: { [weak view] in makeRoot(onBack: { [weak view] in view?.requestBack() }) }, titleContentBuilder: { makeTitleContent() }, showsTrailing: showsTrailing, force: true)
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        guard isEnabled else {
            uiView.detachNow()
            return
        }
        uiView.currentKey = key
        uiView.onBack = onBack
        uiView.configure(rootBuilder: { [weak uiView] in makeRoot(onBack: { [weak uiView] in uiView?.requestBack() }) }, titleContentBuilder: { makeTitleContent() }, showsTrailing: showsTrailing, force: false)
        if uiView.window != nil, uiView.host == nil { uiView.setNeedsLayout() }
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.scheduleRetire()
    }

    /// The page's real title content, with the glass surface suppressed: the
    /// release morph draws the shape itself and only carries the content, so
    /// no second glass capsule is layered over the live one. Same explicit
    /// environment as the row for the same reason.
    private func makeTitleContent() -> AnyView {
        AnyView(
            title
                .environment(\.appTheme, appTheme)
                .environment(\.colorScheme, colorScheme)
                .environment(\.locale, locale)
                .environment(\.layoutDirection, layoutDirection)
                .environment(\.dynamicTypeSize, dynamicTypeSize)
                .environment(\.horizontalSizeClass, horizontalSizeClass)
                .environment(\.nagramSuppressGlassSurface, true)
                .environment(\.chatWallpaperTintEnabled, true)
        )
    }

    /// The page's real row, evaluated inside the host. Environment is injected
    /// explicitly because a hosting controller outside the page's SwiftUI tree
    /// does not inherit any of it.
    private func makeRoot(onBack: @escaping () -> Void) -> AnyView {
        let row = NagramChatFixedChromeGate(
            key: key,
            showsTrailing: showsTrailing,
            content: AnyView(
                NagramChatFixedChromeRow(
                    showsTrailing: showsTrailing,
                    onBack: onBack,
                    title: { title },
                    trailing: { trailing }
                )
            )
        )
        return AnyView(
            row
                .environment(\.appTheme, appTheme)
                .environment(\.colorScheme, colorScheme)
                .environment(\.locale, locale)
                .environment(\.layoutDirection, layoutDirection)
                .environment(\.dynamicTypeSize, dynamicTypeSize)
                .environment(\.horizontalSizeClass, horizontalSizeClass)
                .environment(\.chatWallpaperTintEnabled, true)
        )
    }
}
