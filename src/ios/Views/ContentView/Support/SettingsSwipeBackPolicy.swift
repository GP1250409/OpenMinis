//
//  SettingsSwipeBackPolicy.swift
//  Minis - Settings (Nagram full-screen settings sheet)
//
//  [T-settings-content-swipe-back] The pure, UIKit-free decision layer of the
//  Settings "right-swipe anywhere in the page, 1:1 under the finger" dismissal.
//
//  Two halves use it:
//   * the root page (a full-screen `NagramHorizontalSlideCover` presentation,
//     see `NagramSettingsChrome.swift`) — the drag drives the real
//     `dismiss(animated:)` through `UIPercentDrivenInteractiveTransition`;
//   * the pushed pages — `ChatSwipeBackInstaller(allowSettingsStack: true)`
//     pops 1:1 under the finger.
//
//  Everything decidable without a view lives here so it can be compiled and
//  executed on Linux by `scripts/settings_swipe_back_regression.py` instead of
//  only being exercised on a device.
//
//  The UIKit half (`SettingsSwipeBackChrome.swift`) only maps these decisions
//  onto `UIGestureRecognizer` / the slide cover's transition delegate.
//
//  Map of the Settings files: Settings/SettingsSheet.swift.
//

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Where a drag stands after one movement sample, checked before the
/// recognizer hands anything to `UIPanGestureRecognizer`.
enum SettingsSwipeBackIntent: Equatable {
    /// Not enough travel to tell; keep observing (the touch stays available to
    /// the content underneath: the list, a row, a control).
    case undecided
    /// A clear, dominant rightward (leading -> trailing) drag: begin the dismiss.
    case begin
    /// Someone else owns this drag (a vertical scroll, a tap that drifted, a
    /// leftward drag). Fail so the content keeps it.
    case fail
}

/// What releasing the drag does.
enum SettingsSwipeBackRelease: Equatable {
    case commit
    case cancel
}

/// Why the content swipe may not begin where/when it did. `.none` means allowed.
enum SettingsSwipeBackVeto: String, Equatable {
    case none
    case noWindow
    /// No presented Settings page to dismiss (the marker is not inside one).
    case noPresentedPage
    /// Not the settings root: a pushed page belongs to the nav stack swipe, a
    /// presented child (sheet/dialog) owns the screen.
    case notRootPage
    /// An interactive dismissal is already running.
    case alreadyDriving
    /// Right-to-left layouts keep the native edges only.
    case rightToLeft
    /// A horizontal / editable descendant (slider, switch, segmented control,
    /// text field, date picker, sideways scroller, row swipe action) owns this
    /// touch.
    case excludedHit
    /// A descendant recognizer already claimed the touch.
    case competingGesture
}

/// Tunables. Distances in points, velocities in points/second. The direction
/// thresholds deliberately match the chat content swipe (`ChatSwipeBackMetrics`)
/// so both gestures feel the same under the finger.
struct SettingsSwipeBackMetrics: Equatable {
    /// Begin once the drag is clearly sideways.
    var horizontalBeginDistance: CGFloat = 8
    var horizontalBeginRatio: CGFloat = 2.5
    /// ... and fail as soon as it is clearly vertical.
    var verticalFailDistance: CGFloat = 4
    var verticalFailRatio: CGFloat = 1.5
    /// Past this total travel the dominant axis decides, whatever the ratio.
    var maxAmbiguousTravel: CGFloat = 12
    /// Leftward travel beyond this is not our gesture.
    var leftwardTolerance: CGFloat = 2
    /// Release thresholds, in dismissal progress (0...1) and velocity. Same
    /// values the slide cover's legacy pan used, so commit/cancel feels
    /// unchanged for users who already know the gesture.
    var commitProgress: CGFloat = 0.32
    var commitVelocity: CGFloat = 520
    var cancelVelocity: CGFloat = -520
    /// A fast throw still commits a little before half way.
    var minimumCommitProgressForVelocity: CGFloat = 0.06
    /// The leading strip the native `UIScreenEdgePanGestureRecognizer` keeps.
    var edgeZoneWidth: CGFloat = 48

    static let standard = SettingsSwipeBackMetrics()
}

/// The state of the presentation at the moment of the veto decision.
struct SettingsSwipeBackContext: Equatable {
    /// The presented page is at its navigation root (no pushed settings page)
    /// and has no child sheet/dialog on top and no transition in flight.
    var isRootPage: Bool = false
    var hasWindow: Bool = false
    var alreadyDriving: Bool = false
    var rightToLeft: Bool = false
}

enum SettingsSwipeBackPolicy {
    // MARK: - Direction

    /// Early direction discrimination: a rightward drag that is clearly more
    /// horizontal than vertical begins, a vertical one fails at once so the
    /// settings list keeps scrolling exactly as before.
    static func intent(
        for translation: CGPoint,
        metrics: SettingsSwipeBackMetrics = .standard
    ) -> SettingsSwipeBackIntent {
        let dx = translation.x
        let dy = translation.y
        // Only leading -> trailing dismisses.
        if dx < -metrics.leftwardTolerance { return .fail }
        // A clearly vertical drag belongs to the list.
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

    /// Dismissal progress for a rightward translation, clamped so a rubber-band
    /// overshoot can never push `UIPercentDrivenInteractiveTransition` past 1.
    static func progress(translationX: CGFloat, width: CGFloat) -> CGFloat {
        let usableWidth = max(1, width)
        return min(max(0, translationX / usableWidth), 1)
    }

    static func release(
        progress: CGFloat,
        velocityX: CGFloat,
        metrics: SettingsSwipeBackMetrics = .standard
    ) -> SettingsSwipeBackRelease {
        if velocityX > metrics.commitVelocity,
           progress > metrics.minimumCommitProgressForVelocity {
            return .commit
        }
        if velocityX < metrics.cancelVelocity { return .cancel }
        return progress >= metrics.commitProgress ? .commit : .cancel
    }

    // MARK: - Vetoes

    static func veto(context: SettingsSwipeBackContext) -> SettingsSwipeBackVeto {
        // Order matters: the cheapest, most absolute reasons first.
        if context.rightToLeft { return .rightToLeft }
        if !context.hasWindow { return .noWindow }
        if context.alreadyDriving { return .alreadyDriving }
        // Root only. A pushed settings page is the nav stack's (the chat-style
        // content pop); the root's dismissal must never start from inside it.
        if !context.isRootPage { return .notRootPage }
        return .none
    }

    // MARK: - Child-interaction arbitration

    /// A descendant with horizontal scrolling of its own (a pager, a sideways
    /// list, a segmented control's scroll view, a code block) keeps the drag.
    static func defersToHorizontalContent(contentWidth: CGFloat, boundsWidth: CGFloat) -> Bool {
        contentWidth > boundsWidth + 1
    }

    static func defersToHorizontalContent(contentSize: CGSize, boundsSize: CGSize) -> Bool {
        defersToHorizontalContent(contentWidth: contentSize.width, boundsWidth: boundsSize.width)
    }

    /// Whether a competing recognizer that has already claimed the touch must
    /// win. Tolerated: the pan of a scroller that only scrolls vertically (the
    /// settings list) — the swipe locks that scroller when it takes over.
    static func yieldsToCompetingGesture(
        isToleratedVerticalScrollerPan: Bool,
        competingHasBegan: Bool
    ) -> Bool {
        competingHasBegan && !isToleratedVerticalScrollerPan
    }
}
