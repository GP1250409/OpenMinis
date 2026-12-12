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

/// Settings is presented from the physical left; only its root dismissal
/// projects leftward motion onto the shared policy's positive axis.
enum NagramSettingsDismissDirection {
    static func offset(_ x: CGFloat) -> CGFloat { -x }

    static func normalized(_ translation: CGPoint) -> CGPoint {
        CGPoint(x: offset(translation.x), y: translation.y)
    }

    static func usesEdgePan(startX: CGFloat, width: CGFloat) -> Bool {
        ChatSwipeBackPolicy.beginsInSystemEdgeZone(x: width - startX, width: width)
    }
}

/// Release curve for opt-in, app-owned page gestures. Reference: Nagram-iOS 4680227,
/// NavigationTransitionSpring.interactive (ζ=0.85, response=0.30s).
/// Input velocity is signed progress/second, not an animation speed multiplier.
struct NagramPageReleaseSpring {
    static let dampingRatio: CGFloat = 0.85
    static let response: CGFloat = 0.30
    let start: CGFloat
    let target: CGFloat
    let initialVelocity: CGFloat

    init(progress: CGFloat, velocityX: CGFloat, width: CGFloat, commit: Bool) {
        start = progress.isFinite ? min(max(progress, 0), 1) : 0
        target = commit ? 1 : 0
        let velocity = velocityX / (width.isFinite ? max(1, width) : 1)
        // Keep direction, with a ceiling for pathological single-frame samples.
        initialVelocity = velocity.isFinite ? min(max(velocity, -12), 12) : 0
    }

    func sample(elapsed: CGFloat) -> (progress: CGFloat, finished: Bool) {
        if start == target { return (target, true) }
        guard elapsed.isFinite else { return (target, true) }
        if elapsed <= 0 { return (start, false) }
        let omega = 2 * CGFloat.pi / Self.response
        let decay = omega * Self.dampingRatio
        let cycle = (omega * omega - decay * decay).squareRoot()
        let distance = start - target
        let phase = cycle * elapsed
        let value = target + exp(-decay * elapsed) * (distance * cos(phase)
            + ((initialVelocity + decay * distance) / cycle) * sin(phase))
        // Stop at the destination rather than overshoot UIKit's legal range.
        let reached = target == 1 ? value >= 0.999 : value <= 0.001
        return reached || elapsed >= 0.55 ? (target, true) : (min(max(value, 0), 1), false)
    }
}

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
    /// Earlier than the first candidate, but clear diagonals still go to content.
    var horizontalBeginDistance: CGFloat = 4
    var horizontalBeginRatio: CGFloat = 2
    var verticalFailDistance: CGFloat = 3
    var verticalFailRatio: CGFloat = 1.5
    var maxAmbiguousTravel: CGFloat = 9
    var leftwardTolerance: CGFloat = 2
    var systemEdgeZoneWidth: CGFloat = 24
    var commitProgress: CGFloat = 0.36
    var projectionTime: CGFloat = 0.18
    var minimumCommitTravel: CGFloat = 12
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
    var reservesSystemEdge: Bool = true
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
        // Do not promote a long diagonal to navigation merely because x wins.
        if hypot(dx, dy) > metrics.maxAmbiguousTravel { return .fail }
        return .undecided
    }

    static func commitsShortcut(translation: CGPoint, velocity: CGFloat) -> Bool {
        translation.x > abs(translation.y) * 1.25
            && (translation.x >= 48 || (translation.x >= 18 && velocity >= 420))
    }

    // MARK: - Progress and release

    /// Pop progress for a rightward translation. Clamped so a rubber-band
    /// overshoot can never push `UIPercentDrivenInteractiveTransition` past 1.
    static func progress(translationX: CGFloat, width: CGFloat) -> CGFloat {
        let usableWidth = max(1, width)
        return min(max(0, translationX / usableWidth), 1)
    }

    static func release(
        progress: CGFloat, velocityX: CGFloat, width: CGFloat,
        metrics: ChatSwipeBackMetrics = .standard
    ) -> ChatSwipeBackRelease {
        let width = max(1, width)
        guard progress * width >= metrics.minimumCommitTravel else { return .cancel }
        let projected = progress + velocityX / width * metrics.projectionTime
        return projected >= metrics.commitProgress ? .commit : .cancel
    }

    /// UIKit retains ownership of settle. Scale its remaining-time animation
    /// from the measured velocity toward the chosen end, not from a fixed speed.
    /// This is a bounded approximation, not Telegram's velocity-seeded spring.
    static func continuationSpeed(commit: Bool, progress: CGFloat, velocityX: CGFloat,
                                  width: CGFloat, duration: TimeInterval) -> CGFloat {
        let remaining = max(24, (commit ? 1 - progress : progress) * max(1, width))
        let toward = max(0, commit ? velocityX : -velocityX)
        let speed = 0.85 + toward * CGFloat(duration) / remaining
        return min(2.15, max(0.85, speed))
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
        if context.reservesSystemEdge && beginsInSystemEdgeZone(x: startX, width: width, metrics: metrics) {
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

}

/// Short, timestamped velocity window in points/sec. Includes touch-up so a
/// paused finger cannot inherit a stale fling. Storage is fixed size, with no
/// array allocation/copy on the hot path.
struct ChatSwipeBackMotion {
    private struct Sample {
        var x: CGFloat = 0
        var time: TimeInterval = -.infinity
    }
    private var oldest = Sample()
    private var previous = Sample()
    private var newest = Sample()

    mutating func add(x: CGFloat, time: TimeInterval) {
        guard time.isFinite, x.isFinite, time > newest.time else { return }
        oldest = previous
        previous = newest
        newest = Sample(x: x, time: time)
    }

    var velocity: CGFloat {
        let lastInterval = newest.time - previous.time
        guard lastInterval.isFinite, lastInterval <= 0.10 else { return 0 }
        let interval = newest.time - oldest.time
        let sample = interval <= 0.09 && (newest.x - previous.x) * (previous.x - oldest.x) >= 0 ? oldest : previous
        let dt = newest.time - sample.time
        guard dt >= 0.004 else { return 0 }
        return min(2400, max(-2400, (newest.x - sample.x) / CGFloat(dt)))
    }
}
