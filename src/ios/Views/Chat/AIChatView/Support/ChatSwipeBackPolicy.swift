//
//  ChatSwipeBackPolicy.swift
//  Minis - chat page (AIChatView)
//
//  [T-chat-content-swipe-back] The pure, UIKit-free decision layer of the
//  Nagram-style "swipe back from inside the chat content" gesture. Everything
//  that can be decided without a view — direction arbitration, progress,
//  commit/cancel, and the veto list — lives here so it can be compiled and
//  executed on Linux by `scripts/chat_swipe_back_regression.py` instead of
//  only being exercised on a device.
//
//  The UIKit half (`ChatSwipeBackGesture.swift`) only maps these decisions onto
//  `UIGestureRecognizer` / `UIPercentDrivenInteractiveTransition`.
//
//  Map of the AIChatView files: AIChatView/AIChatView.swift.
//

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Where a drag stands after one movement sample, checked before the recognizer
/// hands anything to `UIPanGestureRecognizer`.
enum ChatSwipeBackIntent: Equatable {
    /// Not enough travel to tell; keep observing (the touch stays available to
    /// the content underneath).
    case undecided
    /// A clear, dominant rightward (leading -> trailing) drag: begin the pop.
    case begin
    /// Someone else owns this drag (a vertical scroll, a tap that drifted, a
    /// leftward drag). Fail so the content keeps it.
    case fail
}

/// What releasing the drag does.
enum ChatSwipeBackRelease: Equatable {
    case commit
    case cancel
}

/// Why the swipe may not begin where/ when it did. `.none` means allowed.
///
/// Logged once per rejection in DEBUG so a real-device report can name the
/// reason instead of guessing.
enum ChatSwipeBackVeto: String, Equatable {
    case none
    case noWindow
    case modalPresented
    case stackTransitionActive
    /// Not "chat on top of exactly one Home page": Home, Settings, deeper
    /// stacks and remote-session pages are all out of scope.
    case notChatStack
    /// Right-to-left layouts keep the native edges only (see the handoff doc).
    case rightToLeft
    /// The touch started in the system back-gesture strip; the native edge
    /// recognizer must own it untouched.
    case systemEdgeZone
    /// A horizontal-child gesture (pager, sideways list, slider, row swipe
    /// action) or a text selection owns this touch.
    case excludedHit
    /// A descendant recognizer already claimed the touch (row swipe action,
    /// horizontal pager pan, long-press text selection).
    case competingGesture
    /// A transition (ours or anyone's) is already driving this nav controller.
    case alreadyDriving
}

/// Tunables. All distances are points, velocities points/second.
struct ChatSwipeBackMetrics: Equatable {
    /// Nagram `horizontalIntentState`: begin once the drag is clearly sideways.
    var horizontalBeginDistance: CGFloat = 8
    var horizontalBeginRatio: CGFloat = 2.5
    /// ... and fail as soon as it is clearly vertical.
    var verticalFailDistance: CGFloat = 4
    var verticalFailRatio: CGFloat = 1.5
    /// Past this total travel the dominant axis decides, whatever the ratio.
    var maxAmbiguousTravel: CGFloat = 12
    /// Leftward travel beyond this is not our gesture (we only go Home).
    var leftwardTolerance: CGFloat = 2
    /// Strip on the leading edge left to `interactivePopGestureRecognizer`.
    var systemEdgeZoneWidth: CGFloat = 24
    /// Release thresholds, in pop progress (0...1) and velocity.
    var commitProgress: CGFloat = 0.32
    var commitVelocity: CGFloat = 520
    var cancelVelocity: CGFloat = -520
    /// A fast throw still commits a little before half way.
    var minimumCommitProgressForVelocity: CGFloat = 0.06
    /// How far the Home page trails behind the chat page, as a width fraction
    /// (system pop uses ~0.3).
    var parallaxFraction: CGFloat = 0.30
    /// Pop duration; only the non-interactive tail uses the full duration.
    var popDuration: TimeInterval = 0.40

    static let standard = ChatSwipeBackMetrics()
}

/// The state of the navigation stack at the moment of the veto decision.
struct ChatSwipeBackContext: Equatable {
    /// Exactly one page above Home, and that page is a chat page.
    var isChatDirectlyAboveHome: Bool = false
    var stackTransitionActive: Bool = false
    var modalPresented: Bool = false
    var rightToLeft: Bool = false
    var hasWindow: Bool = false
    var alreadyDriving: Bool = false
}

enum ChatSwipeBackPolicy {
    // MARK: - Direction

    /// Early direction discrimination, a port of Nagram's
    /// `InteractiveTransitionGestureRecognizer.horizontalIntentState` for a
    /// centre swipe that only pops (no row-action sharing, no edge zone).
    static func intent(
        for translation: CGPoint,
        metrics: ChatSwipeBackMetrics = .standard
    ) -> ChatSwipeBackIntent {
        let dx = translation.x
        let dy = translation.y
        // Only the leading -> trailing direction goes Home.
        if dx < -metrics.leftwardTolerance { return .fail }
        // A clearly vertical drag belongs to the scroll view.
        if abs(dy) > metrics.verticalFailDistance,
           abs(dy) * metrics.verticalFailRatio > abs(dx) {
            return .fail
        }
        if dx > metrics.horizontalBeginDistance,
           dx > abs(dy) * metrics.horizontalBeginRatio {
            return .begin
        }
        // Ambiguity has a deadline: after this much travel the dominant axis
        // decides, so a long diagonal drag never stays stolen.
        let travel = (dx * dx + dy * dy).squareRoot()
        if travel > metrics.maxAmbiguousTravel {
            return dx > abs(dy) ? .begin : .fail
        }
        return .undecided
    }

    // MARK: - Progress and release

    /// Pop progress for a rightward translation. Clamped so a rubber-band
    /// overshoot can never push `UIPercentDrivenInteractiveTransition` past 1.
    static func progress(translationX: CGFloat, width: CGFloat) -> CGFloat {
        let usableWidth = max(1, width)
        return min(max(0, translationX / usableWidth), 1)
    }

    static func release(
        progress: CGFloat,
        velocityX: CGFloat,
        metrics: ChatSwipeBackMetrics = .standard
    ) -> ChatSwipeBackRelease {
        if velocityX > metrics.commitVelocity,
           progress > metrics.minimumCommitProgressForVelocity {
            return .commit
        }
        if velocityX < metrics.cancelVelocity { return .cancel }
        return progress >= metrics.commitProgress ? .commit : .cancel
    }

    // MARK: - Vetoes

    static func veto(
        context: ChatSwipeBackContext,
        startX: CGFloat,
        width: CGFloat,
        metrics: ChatSwipeBackMetrics = .standard
    ) -> ChatSwipeBackVeto {
        if context.rightToLeft { return .rightToLeft }
        if !context.hasWindow { return .noWindow }
        if context.alreadyDriving { return .alreadyDriving }
        if context.modalPresented { return .modalPresented }
        if context.stackTransitionActive { return .stackTransitionActive }
        if !context.isChatDirectlyAboveHome { return .notChatStack }
        if beginsInSystemEdgeZone(x: startX, width: width, metrics: metrics) {
            return .systemEdgeZone
        }
        return .none
    }

    /// The native `interactivePopGestureRecognizer` keeps the leading strip.
    static func beginsInSystemEdgeZone(
        x: CGFloat,
        width: CGFloat,
        metrics: ChatSwipeBackMetrics = .standard
    ) -> Bool {
        x < metrics.systemEdgeZoneWidth
    }

    // MARK: - Child-interaction arbitration

    /// A child with horizontal scrolling of its own (a pager, an image gallery,
    /// a sideways table, a code block) keeps the drag: pop never starts there.
    static func defersToHorizontalContent(contentWidth: CGFloat, boundsWidth: CGFloat) -> Bool {
        contentWidth > boundsWidth + 1
    }

    /// Horizontal overflow is independent of the height of the content. The
    /// one-point tolerance filters tiny layout rounding differences.
    static func defersToHorizontalContent(contentSize: CGSize, boundsSize: CGSize) -> Bool {
        defersToHorizontalContent(contentWidth: contentSize.width, boundsWidth: boundsSize.width)
    }

    /// Whether a competing recognizer that has already claimed the touch must
    /// win. Tolerated: the pan of a scroller that only scrolls vertically (the
    /// message list) — the swipe locks that scroller when it takes over.
    static func yieldsToCompetingGesture(
        isToleratedVerticalScrollerPan: Bool,
        competingHasBegan: Bool
    ) -> Bool {
        competingHasBegan && !isToleratedVerticalScrollerPan
    }
}
