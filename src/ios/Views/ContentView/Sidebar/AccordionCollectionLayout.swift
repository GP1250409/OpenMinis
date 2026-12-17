import UIKit

/// Geometry-only, virtualized accordion. Membership never changes on a toggle.
/// A member's text keeps its full height; only its cell's clipping window grows.
/// No self-sizing, SwiftUI animation transaction, or per-frame parent state writes.
struct AccordionSectionGeometry: Equatable {
    var id: String
    var folderID: String?
    var count: Int
    var rowHeight: CGFloat
    var labelHeight: CGFloat
    var headerHeight: CGFloat
    var footerHeight: CGFloat
    var rowSpacing: CGFloat = 0
    var cardSideInset: CGFloat = 6
    var cardTopInset: CGFloat = 4
    var lastMemberBottomInset: CGFloat = 4
    var prefixCount: Int { (labelHeight > 0 ? 1 : 0) + (headerHeight > 0 ? 1 : 0) }
    var itemCount: Int { prefixCount + count }
    var rowStride: CGFloat { rowHeight + rowSpacing }
    var fullHeight: CGFloat { CGFloat(count) * rowHeight + CGFloat(max(0, count - 1)) * rowSpacing }

    // Pinned and Recent share folder-style top-anchored reveal clipping (no
    // welded card) so expanding/collapsing never slides or crossfades rows.
    // All other date buckets keep their own slide/alpha treatment.
    var clipsMembersFromTop: Bool {
        folderID != nil || id == "b:Pinned" || id == "u:unread" || id == "b:Recent"
    }

    func memberSlotHeight(row: Int) -> CGFloat {
        // Folder cells paint the inter-row strip; loose cells leave it empty.
        rowHeight + (folderID != nil && row < count - 1 ? rowSpacing : 0)
    }

    func visibleMemberHeight(row: Int, reveal: CGFloat) -> CGFloat {
        min(memberSlotHeight(row: row), max(0, fullHeight * reveal - CGFloat(row) * rowStride))
    }

    func liveCardRect(width: CGFloat, headerY: CGFloat, reveal: CGFloat) -> CGRect {
        let cardTop = headerY + cardTopInset
        let cardBottom = headerY + headerHeight
            + max(0, min(fullHeight * reveal, fullHeight - lastMemberBottomInset))
        return CGRect(x: cardSideInset, y: cardTop,
                      width: max(0, width - 2 * cardSideInset), height: max(32, cardBottom - cardTop))
    }
}

final class AccordionCollectionLayout: UICollectionViewLayout {
    var sections: [AccordionSectionGeometry] = []
    var reveal: [CGFloat] = []
    // During a transition translate the CONTENT coordinate system, not the
    // UIScrollView. Remove this translation with ONE atomic offset adjustment
    // at completion. This avoids fighting UIKit's pan/deceleration each frame.
    var translation: CGFloat = 0
    var minimumContentHeight: CGFloat = 0
    /// Minimum content height required so the pull-down top search bar can rest
    /// hidden at `-navTop` even when the session list is shorter than one screen.
    var searchClearanceMinHeight: CGFloat = 0
    /// Height reclaimed by a collapsing top search bar (`0...slotHeight`) so
    /// sticky section labels rise smoothly to sit flush below the nav bar.
    var stickyTopOffset: CGFloat = 0
    /// During a date-bucket (e.g. Pinned) fold/unfold motion, pins the active
    /// section's Header cell directly to its fixed pre-toggle Y so the Header
    /// never inherits sticky-clamp drift, scale, or opacity animation while
    /// the Content below expands/collapses from its top anchor.
    var anchoredFoldingLabelSection: Int? = nil
    var anchoredFoldingLabelY: CGFloat = 0
    /// Top content clearance above section 0 so the first section header aligns
    /// to the same `~14pt` visual gap below the navigation bar / search pill as
    /// inter-section boundaries, without changing `adjustedContentInset.top`.
    var topContentPadding: CGFloat = 0
    private(set) var starts: [CGFloat] = []
    private(set) var ends: [CGFloat] = []
    private(set) var naturalHeight: CGFloat = 0

    override func prepare() {
        super.prepare()
        starts.removeAll(keepingCapacity: true)
        ends.removeAll(keepingCapacity: true)
        var y: CGFloat = max(0, topContentPadding)
        for (i, s) in sections.enumerated() {
            starts.append(y)
            let p = i < reveal.count ? min(1, max(0, reveal[i])) : 1
            y += s.labelHeight + s.headerHeight + s.fullHeight * p + s.footerHeight
            ends.append(y)
        }
        naturalHeight = y
    }

    override var collectionViewContentSize: CGSize {
        CGSize(width: collectionView?.bounds.width ?? 0,
               height: max(0, minimumContentHeight, searchClearanceMinHeight, naturalHeight + translation))
    }

    func headerY(section: Int) -> CGFloat {
        guard sections.indices.contains(section), starts.indices.contains(section) else { return 0 }
        let s = sections[section]
        return s.headerHeight > 0 ? starts[section] + s.labelHeight : starts[section]
    }

    /// Actual on-screen content-space Y of `section`'s header/label, taking
    /// sticky pinning into account for label-only date buckets (e.g. Pinned).
    func visualHeaderY(section: Int, contentOffsetY: CGFloat, adjustedTopInset: CGFloat) -> CGFloat {
        guard sections.indices.contains(section), starts.indices.contains(section), ends.indices.contains(section) else {
            return 0
        }
        let s = sections[section]
        if s.headerHeight == 0, s.labelHeight > 0 {
            if anchoredFoldingLabelSection == section {
                return anchoredFoldingLabelY
            }
            let top = contentOffsetY + adjustedTopInset - stickyTopOffset
            let natural = starts[section] + translation
            return min(max(natural, top), ends[section] + translation - s.labelHeight)
        }
        return headerY(section: section) + translation
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool { true }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard sections.indices.contains(indexPath.section), starts.indices.contains(indexPath.section) else { return nil }
        let s = sections[indexPath.section]
        guard (0..<s.itemCount).contains(indexPath.item) else { return nil }
        let a = UICollectionViewLayoutAttributes(forCellWith: indexPath)
        let width = collectionView?.bounds.width ?? 0
        var y = starts[indexPath.section] + translation
        if s.labelHeight > 0 && indexPath.item == 0 {
            // While this date-bucket section is actively expanding/collapsing,
            // keep its Header pinned directly at its anchored Y with alpha 1
            // so sticky clamping cannot push or jitter the title as `ends`
            // changes beneath it.
            if anchoredFoldingLabelSection == indexPath.section {
                a.frame = CGRect(x: 0, y: anchoredFoldingLabelY, width: width, height: s.labelHeight)
                a.alpha = 1
                a.zIndex = 1000
                return a
            }
            // The label is the SAME cell throughout toggles. Pinning is pure
            // layout math, no asynchronously observed title probes / overlay.
            let top = (collectionView?.contentOffset.y ?? 0) + (collectionView?.adjustedContentInset.top ?? 0) - stickyTopOffset
            y = min(max(y, top), ends[indexPath.section] + translation - s.labelHeight)
            a.frame = CGRect(x: 0, y: y, width: width, height: s.labelHeight)
            a.zIndex = 1000
            return a
        }
        y += s.labelHeight
        if s.headerHeight > 0 && indexPath.item == s.prefixCount - 1 {
            a.frame = CGRect(x: 0, y: y, width: width, height: s.headerHeight)
            a.zIndex = 1
            return a
        }
        let row = indexPath.item - s.prefixCount
        let p = indexPath.section < reveal.count ? min(1, max(0, reveal[indexPath.section])) : 1
        let rowOffset = CGFloat(row) * s.rowStride
        let height = s.visibleMemberHeight(row: row, reveal: p)
        a.frame = CGRect(x: 0, y: y + s.headerHeight + rowOffset,
                         width: width, height: height)
        let frac = s.rowHeight > 0 ? min(1, max(0, height / s.rowHeight)) : 1
        a.alpha = s.clipsMembersFromTop ? 1 : AccordionMotion.rowRevealAlpha(frac)
        a.isHidden = height <= 0
        return a
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        var result: [UICollectionViewLayoutAttributes] = []
        guard starts.count == sections.count else { return result }
        // O(number of groups + visible rows), NOT O(all sessions).
        for (i, s) in sections.enumerated() {
            guard ends[i] + translation >= rect.minY, starts[i] + translation <= rect.maxY else { continue }
            for item in 0..<s.prefixCount {
                if let a = layoutAttributesForItem(at: IndexPath(item: item, section: i)), a.frame.intersects(rect) {
                    result.append(a)
                }
            }
            guard s.count > 0, s.rowStride > 0 else { continue }
            let y = starts[i] + translation + s.labelHeight + s.headerHeight
            let first = max(0, min(s.count - 1, Int(floor((rect.minY - y) / s.rowStride))))
            let last = max(0, min(s.count - 1, Int(floor((rect.maxY - y) / s.rowStride))))
            if first <= last {
                for row in first...last {
                    if let a = layoutAttributesForItem(at: IndexPath(item: s.prefixCount + row, section: i)),
                       !a.isHidden, a.frame.intersects(rect) { result.append(a) }
                }
            }
        }
        return result
    }
}

/// Shared by production and simulator regression tests.
enum AccordionMotion {
    /// Critically-damped spring response (`ζ = 1.0`, `ω = 6.5`) normalized to
    /// exact `[0, 1]` endpoints: immediate responsive launch on tap and a long,
    /// velvety zero-overshoot settling tail matching native UIKit / QX accordions.
    static func ease(_ t: CGFloat) -> CGFloat {
        let x = min(1, max(0, t))
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        let w: CGFloat = 6.5
        let num = 1 - (1 + w * x) * exp(-w * x)
        let den = 1 - (1 + w) * exp(-w)
        return num / den
    }
    /// A synchronous tap notification can arrive while UIScrollView is
    /// still tracking touch-up. That is not a pan. Keep the normal folder
    /// policy and the real drag/deceleration and accessibility vetoes.
    static func allowsReveal(pinnedTap: Bool, tracking: Bool, dragging: Bool,
                             decelerating: Bool, reduceMotion: Bool) -> Bool {
        !reduceMotion && !dragging && !decelerating && (!tracking || pinnedTap)
    }
    /// Smooth opacity ramp for an emerging/retracting non-folder row so it
    /// glides softly into view instead of popping at full opacity while clipped.
    static func rowRevealAlpha(_ frac: CGFloat) -> CGFloat {
        let x = min(1, max(0, frac / 0.72))
        return x * x * (3 - 2 * x)
    }
    static func clampedOffset(_ desired: CGFloat, contentHeight: CGFloat,
                              viewportHeight: CGFloat, inset: UIEdgeInsets) -> CGFloat {
        min(max(-inset.top, desired), max(-inset.top, contentHeight - viewportHeight + inset.bottom))
    }
    static func translation(startHeader: CGFloat, currentHeader: CGFloat, endHeader: CGFloat,
                            startOffset: CGFloat, endOffset: CGFloat, progress: CGFloat) -> CGFloat {
        // Interpolate only the UNAVOIDABLE boundary-clamp displacement.
        // Otherwise the tapped header is perfectly stationary on screen.
        let endPresentation = endHeader + startOffset - endOffset
        return startHeader + (endPresentation - startHeader) * progress - currentHeader
    }
}
