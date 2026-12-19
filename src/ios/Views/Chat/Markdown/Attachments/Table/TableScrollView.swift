//
//  TableScrollView.swift
//  Minis - markdown renderer module (Views/Chat/Markdown)
//
//  Layer: Attachments / Table.
//
//  Horizontal scroller that hosts a table's grid. Re-resolves its border
//  CGColor when the trait collection changes, and reports a user's horizontal
//  scroll so a streaming rebuild of the table keeps the offset.
//
//  Module map and conventions: Bridge/SelectableMarkdownView.swift.
//

import AVFoundation
import Combine
import CoreText
import Photos
import SwiftUI
import UIKit

/// UIScrollView subclass that re-resolves its `layer.borderColor` whenever
/// the active trait collection changes. CGColor values frozen from a
/// dynamic UIColor at view-creation time would otherwise lock in whichever
/// appearance was active when the attachment was first laid out — typically
/// before the view enters the window, so light-mode `UIColor.label`
/// resolves and renders nearly invisible against a dark message background.
final class TableScrollView: UIScrollView, UIScrollViewDelegate, ChatSwipeBackExcluded {
    // Protect even short tables and the first layout before contentSize settles.
    func chatSwipeBackExcluded(at point: CGPoint) -> Bool { true }

    /// Closure called every time the trait collection changes; should
    /// return a CGColor resolved for the supplied trait collection.
    var borderColorProvider: ((UITraitCollection) -> CGColor)?

    /// [T-ios-table-hscroll-stream-interrupt] One-shot callback fired when a
    /// user scroll interaction fully ends (finger lifted with no momentum, or
    /// deceleration settled). Armed by updateAttachmentViews when a streaming
    /// rebuild of this table was deferred because the view was mid-gesture;
    /// the callback replays the deferred rebuild. Cleared before invocation
    /// so a later interaction with no pending rebuild fires nothing.
    var onInteractionEnded: (() -> Void)?

    /// [T-ios-table-hscroll-offset-lost] Reports every USER-driven offset
    /// change (finger down or momentum) so the owning TableAttachment can
    /// persist the position across streaming rebuilds. Programmatic
    /// setContentOffset calls (e.g. the makeView restore) don't fire this —
    /// they run with isTracking/isDragging/isDecelerating all false — so a
    /// clamped restore can never overwrite the user's real position.
    var onUserScroll: ((CGPoint) -> Void)?

    /// [T-in-chat-search] Cell views in row-major `(row, col)` display order
    /// matching `ChatSearchMarkdownText.tableText`. Populated by
    /// `TableAttachment.makeView(width:)` so search can highlight keywords
    /// inside individual cells and scroll wide tables horizontally to them.
    var searchCellViews: [UIView] = []

    /// Applies in-cell search highlights across this table and optionally
    /// scrolls horizontally so `currentOccurrenceInTable` is visible.
    /// Returns whether any cell matched and, if the current match landed in a
    /// cell, that match's rect in this scroll view's coordinate space.
    @discardableResult
    func applySearchHighlight(query: String?,
                              currentOccurrenceInTable: Int?,
                              dimmed: Bool,
                              scrollToCurrent: Bool) -> (matchedAny: Bool, currentRect: CGRect?) {
        guard let query, !query.isEmpty else {
            for cell in searchCellViews {
                if let label = cell as? TableCellLabel {
                    label.setSearchHighlight(ranges: [], current: nil, dimmed: false)
                } else if let tv = cell as? TableCellTextView {
                    tv.setSearchHighlight(ranges: [], current: nil, dimmed: false)
                }
            }
            return (false, nil)
        }
        var occurrence = 0
        var matchedAny = false
        var currentRect: CGRect?
        for cell in searchCellViews {
            let attr: NSAttributedString?
            if let label = cell as? TableCellLabel {
                attr = label.attributedText
            } else if let tv = cell as? TableCellTextView {
                attr = tv.attributedText
            } else {
                continue
            }
            guard let attr, attr.length > 0 else {
                if let label = cell as? TableCellLabel {
                    label.setSearchHighlight(ranges: [], current: nil, dimmed: dimmed)
                } else if let tv = cell as? TableCellTextView {
                    tv.setSearchHighlight(ranges: [], current: nil, dimmed: dimmed)
                }
                continue
            }
            let composite = ChatSearchComposite.build(attr)
            let rawRanges = ChatSearchMatcher.nsRanges(of: query, in: composite.text)
            var cellRanges: [NSRange] = []
            var cellCurrent: NSRange?
            cellRanges.reserveCapacity(rawRanges.count)
            for rawRange in rawRanges {
                guard let storageRange = composite.locate(rawRange).textRange else { continue }
                cellRanges.append(storageRange)
                if occurrence == currentOccurrenceInTable {
                    cellCurrent = storageRange
                }
                occurrence += 1
            }
            if !cellRanges.isEmpty { matchedAny = true }
            if let label = cell as? TableCellLabel {
                label.setSearchHighlight(ranges: cellRanges, current: cellCurrent, dimmed: dimmed)
                if let cellCurrent {
                    let localRect = label.searchHighlightRect(for: cellCurrent) ?? label.bounds
                    currentRect = label.convert(localRect, to: self)
                }
            } else if let tv = cell as? TableCellTextView {
                tv.setSearchHighlight(ranges: cellRanges, current: cellCurrent, dimmed: dimmed)
                if let cellCurrent {
                    let localRect = tv.searchHighlightRect(for: cellCurrent) ?? tv.bounds
                    currentRect = tv.convert(localRect, to: self)
                }
            }
        }
        if scrollToCurrent, let rect = currentRect {
            let maxX = max(0, contentSize.width - bounds.width)
            if maxX > 0.5 {
                let targetX = min(max(0, rect.midX - bounds.width / 2), maxX)
                if abs(targetX - contentOffset.x) > 1 {
                    setContentOffset(CGPoint(x: targetX, y: 0), animated: false)
                    onUserScroll?(contentOffset)
                }
            }
        }
        return (matchedAny, currentRect)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if isTracking || isDragging || isDecelerating {
            onUserScroll?(contentOffset)
        }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { fireInteractionEnded() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        fireInteractionEnded()
    }

    private func fireInteractionEnded() {
        guard let callback = onInteractionEnded else { return }
        onInteractionEnded = nil
        callback()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyBorderColorForCurrentTraits()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // The trait collection becomes meaningful only after the view is
        // attached to a window; resolve once at that moment so the border
        // is correct on the very first frame the user sees.
        applyBorderColorForCurrentTraits()
    }

    func applyBorderColorForCurrentTraits() {
        guard let provider = borderColorProvider else { return }
        layer.borderColor = provider(traitCollection)
    }
}

/// Minimal UITextView subclass for table cells with tappable links.
/// Intercepts link taps and routes them through the same openURL handler
/// used by the main markdown text view.
