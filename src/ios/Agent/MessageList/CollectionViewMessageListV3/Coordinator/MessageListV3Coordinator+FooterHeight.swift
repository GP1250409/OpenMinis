//
//  MessageListV3Coordinator+FooterHeight.swift
//  Minis - V3 chat message list (Agent/MessageList/CollectionViewMessageListV3)
//
//  Targeted invalidation of footer height caches for visible footers.
//
//  Seam: one `extension CollectionViewMessageListV3.Coordinator`. Members keep
//  the 8-space indent of the class body they came from, so text searches and
//  the source-pinning tests in MinisTests/Standalone still match. Stored state
//  is declared in MessageListV3Coordinator.swift (search "Stored state of
//  +FooterHeight" there, or the prelude at the top of the class).
//
//  File map and split rules: CollectionViewMessageListV3.swift (this folder).
//

import SwiftUI
import UIKit
import Combine
import UniformTypeIdentifiers

extension CollectionViewMessageListV3.Coordinator {

        // MARK: - Footer spacing policy

        /// [T-ios-footer-hug] Whether a footer shows prominent content (error
        /// banner, resume banner, typing indicator) and so keeps the full
        /// itemSpacing above it, instead of hugging the block above like the
        /// quiet meta/usage row. Mirrors BridgedAssistantFooterV3's sections.
        ///
        /// [T-interrupt-banner-gap] One function for both callers: the snapshot
        /// seed loop and `updateBridge` (via `refreshFooterHug`).
        func isFooterProminent(_ footerMsgId: UUID, footerMessage footerMsg: ChatMessage?,
                               messages: [ChatMessage], vm: AIChatViewModel) -> Bool {
            let isLastMsg = messages.last?.id == footerMsgId
            let hasError = footerMsg?.error != nil
            let showsResume = isLastMsg && !hasError
                && vm.canResume && !vm.isProcessing
            // [T-ios-first-block-footer-gap] `isActive` must mirror
            // the VIEW's typing-indicator condition VERBATIM, which
            // is `bridge.isActiveMessage && !hasVisibleContent`.
            // The `hasVisibleContent` half was missing here, so this
            // seed said "prominent" (48pt) for the whole turn while
            // `BridgedAssistantFooterV3` had already stopped drawing
            // the indicator the moment the first block appeared.
            //
            // That mismatch is why invalidating the footer was not
            // enough: the log shows `[footer-collapse] … invalidated`
            // immediately followed by `[footer] seeded=48
            // prominent=true` in the SAME pass — the seed re-applied
            // the stale 48pt a few lines later, so the frame never
            // actually shrank and `stale-height held=48 needs=22`
            // kept firing.
            //
            // [T-ios-typing-indicator-scope] Same single source of
            // truth the view uses, so the seeded height and the
            // rendered row can never disagree.
            //
            // [T-queued-candidate-spacing] "Active" is the live
            // tail, like the bridge: with a queued candidate
            // below, `isLastMsg` is false for the reply in
            // progress, so its "is thinking…" row was seeded as a
            // quiet footer and glued to the tool row above it.
            let isLiveTail = Self.liveTailMessage(in: messages)?.id == footerMsgId
            let isActive = isLiveTail && vm.isProcessing
                && (footerMsg?.shouldShowTypingIndicator ?? false)
            return hasError || showsResume || isActive
        }

        /// [T-interrupt-banner-gap] Re-apply the hug policy for one footer
        /// outside a snapshot apply.
        ///
        /// The policy used to be written only by the snapshot seed loop. Stop
        /// sets `canResume` AFTER the last apply of the turn (which, with the
        /// item list unchanged, is skipped anyway), so the resume banner kept
        /// the "quiet footer" policy and sat glued to the row above (~2pt gap
        /// instead of the 8pt itemSpacing) until the session was reopened and
        /// a fresh apply re-evaluated it.
        func refreshFooterHug(messageId: UUID, message: ChatMessage, in messages: [ChatMessage]) {
            guard let vm,
                  let layout = viewController?.messageListLayout,
                  let ds = dataSource,
                  let idx = ds.snapshot().itemIdentifiers.firstIndex(of: .assistantFooter(messageId))
            else { return }
            let prominent = isFooterProminent(messageId, footerMessage: message, messages: messages, vm: vm)
            guard layout.setFooterHug(!prominent, at: idx) else { return }
            layout.invalidateLayout()
            AppLogger(category: "BottomGapDiag").info(
                "[BottomGapDiag][footer-hug] msg=\(messageId.uuidString.prefix(8)) idx=\(idx) "
                + "prominent=\(prominent) — spacing policy refreshed outside a snapshot apply")
        }

        // MARK: - Footer height invalidation

        /// [T-ios-plaf-cache-footer-staleness] Drop the cached height of every
        /// VISIBLE assistant-footer cell, both cell-side and layout-side.
        ///
        /// Needed because the footer's height is driven by `@Published` state on
        /// `CellStateBridgeV2` (`showUsage`, `isActiveMessage`, `canResume`,
        /// the auto-retry fields) rather than by the message content that forms
        /// the diffable item identity. Those flips re-render the SwiftUI body
        /// in place without changing the snapshot, so nothing on the normal
        /// invalidation path (applyContentConfiguration / prepareForReuse) ever
        /// runs and `SelfSizingCell`'s now-unbounded height cache goes stale.
        ///
        /// Deliberately scoped to `visibleCells`: an off-screen footer will be
        /// configured from scratch when it scrolls back in (cell provider →
        /// applyContentConfiguration), so it needs nothing here.
        ///
        /// `messageId == nil` invalidates every visible footer; passing an id
        /// narrows it to that message's footer.
        /// [PERF-261103-01] The same for a set of messages, in one pass over
        /// the snapshot. Empty set: nothing.
        func invalidateFooterHeightCaches(messageIds: Set<UUID>) {
            guard !messageIds.isEmpty,
                  let cv = viewController?.collectionView,
                  let layout = viewController?.messageListLayout,
                  let ds = dataSource else { return }
            for (i, item) in ds.snapshot().itemIdentifiers.enumerated() {
                guard case .assistantFooter(let mid) = item, messageIds.contains(mid) else { continue }
                (cv.cellForItem(at: IndexPath(item: i, section: 0)) as? SelfSizingCell)?.clearCachedHeight()
                layout.invalidateHeight(at: i)
            }
        }

        func invalidateFooterHeightCaches(messageId: UUID? = nil) {
            guard let cv = viewController?.collectionView,
                  let layout = viewController?.messageListLayout,
                  let ds = dataSource else { return }
            let items = ds.snapshot().itemIdentifiers
            for (i, item) in items.enumerated() {
                switch item {
                case .assistantFooter(let mid):
                    if let messageId, mid != messageId { continue }
                case .wholeMessage(let mid):
                    guard let messageId, mid == messageId else { continue }
                default:
                    continue
                }
                let ip = IndexPath(item: i, section: 0)
                let cellForFooter = cv.cellForItem(at: ip) as? SelfSizingCell

                // [T-ios-footer-extra-gap] DEFENSIVE, not a root-cause fix.
                //
                // `invalidateHeight` needs no cell, so it should not sit behind
                // the cell lookup — the old `guard let cell … else { continue }`
                // skipped the layout-side invalidate whenever the footer was not
                // currently realised. Field logs (2026-08-10 09:30:06, idx=179)
                // confirm that branch does fire, though in that instance nothing
                // was cached and the skip was harmless.
                //
                // Kept separate deliberately: the cell clear still requires a
                // cell, the layout invalidate no longer does. This closes the
                // asymmetry without claiming it explains the reported gap.
                cellForFooter?.clearCachedHeight()
                layout.invalidateHeight(at: i)
            }
        }

        // MARK: - In-place timestamp / usage toggle re-measure (zero viewport jump)

        /// Single-pass synchronous user-bubble timestamp toggle. Flips
        /// `bridge.showUsage`, re-measures the cell's exact fitted height,
        /// pre-clamps `contentOffset`, installs the measured height, and pins
        /// the tapped bubble's screen top (`anchorY`) all in ONE RunLoop turn —
        /// eliminating the 1-frame vertical bounce caused by the async
        /// `NotificationCenter.receive(on: .main)` hop.
        func toggleUserTimestampInPlace(messageId: UUID) {
            guard let bridge = cellBridges[messageId] else { return }
            if bridge.showUsage {
                withAnimation(.easeInOut(duration: 0.14)) {
                    bridge.usageContentVisible = false
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                    guard let self,
                          let current = self.cellBridges[messageId],
                          current.showUsage,
                          !current.usageContentVisible else { return }
                    self.applyUserTimestampResize(messageId: messageId, show: false)
                }
            } else {
                applyUserTimestampResize(messageId: messageId, show: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                    guard let self,
                          let current = self.cellBridges[messageId],
                          current.showUsage else { return }
                    withAnimation(.easeOut(duration: 0.18)) {
                        current.usageContentVisible = true
                    }
                }
            }
        }

        private func applyUserTimestampResize(messageId: UUID, show: Bool) {
            guard let bridge = cellBridges[messageId],
                  let cv = viewController?.collectionView,
                  let layout = viewController?.messageListLayout,
                  let ds = dataSource else { return }
            let wholeItem = MessageListItem.wholeMessage(messageId)
            guard let idx = ds.snapshot().indexOfItem(wholeItem) else { return }
            let ip = IndexPath(item: idx, section: 0)

            guard let cell = cv.cellForItem(at: ip) as? SelfSizingCell,
                  let oldAttrs = layout.layoutAttributesForItem(at: ip)?.copy() as? UICollectionViewLayoutAttributes else {
                bridge.showUsage = show
                if !show { bridge.usageContentVisible = false }
                invalidateFooterHeightCaches(messageId: messageId)
                _ = reconfigureUserTimestampCell(messageId: messageId)
                return
            }

            let oldHeight = oldAttrs.frame.height
            let anchorY = oldAttrs.frame.minY - cv.contentOffset.y
            let userHoldsOffset = cv.isTracking || cv.isDecelerating
            let minOff = -cv.adjustedContentInset.top
            let oldMaxOff = cv.contentSize.height - cv.bounds.height + cv.adjustedContentInset.bottom

            let currentItems = ds.snapshot().itemIdentifiers
            let motionSnapshot = NagramCardFoldMotion.captureVisibleRowPositions(in: cv, items: currentItems)

            let anchorToken = layout.beginTopAnchor(index: idx)
            let wasSuppressed = layout.suppressContentOffsetAdjustment
            layout.suppressContentOffsetAdjustment = true

            // Keep model layout mutation, offset anchoring, and presentation-layer
            // spring attachment inside one single atomic CATransaction so the
            // render server never presents the new cell frames before the springs.
            CATransaction.begin()
            CATransaction.setDisableActions(true)

            var fittedHeight: CGFloat = 0
            UIView.performWithoutAnimation {
                var noAnim = Transaction(animation: nil)
                noAnim.disablesAnimations = true
                withTransaction(noAnim) {
                    bridge.showUsage = show
                    if !show { bridge.usageContentVisible = false }
                    layout.invalidateHeight(at: idx)
                    self.configureCell(cell, item: wholeItem, indexPath: ip)
                }
                cell.contentView.setNeedsLayout()
                cell.contentView.layoutIfNeeded()
                cell.clearCachedHeight()
                fittedHeight = cell.preferredLayoutAttributesFitting(oldAttrs).size.height
            }

            if !userHoldsOffset, fittedHeight.isFinite, fittedHeight > 1 {
                let predictedMax = ToggleAnchorMath.predictedMaxOffset(
                    currentMaxOffset: oldMaxOff,
                    heightDelta: fittedHeight - oldHeight
                )
                let pre = ToggleAnchorMath.preResizeOffset(
                    idealOffset: cv.contentOffset.y,
                    predictedMaxOffset: predictedMax,
                    minOffset: minOff
                )
                if abs(pre - cv.contentOffset.y) > 0.5 {
                    cv.contentOffset = CGPoint(x: cv.contentOffset.x, y: pre)
                }
            }

            UIView.performWithoutAnimation {
                if fittedHeight.isFinite, fittedHeight > 1 {
                    layout.setMeasuredHeight(fittedHeight, at: idx)
                }
                layout.invalidateLayout()
                (cv as? NoAnimationCollectionView)?.animatesNextLayoutPass = false
                cv.layoutIfNeeded()

                if !userHoldsOffset, let newFrame = cv.layoutAttributesForItem(at: ip)?.frame {
                    let newMaxOff = cv.contentSize.height - cv.bounds.height + cv.adjustedContentInset.bottom
                    let plan = ToggleAnchorMath.cardAnchorPlan(
                        newMinY: newFrame.minY,
                        anchorY: anchorY,
                        minOffset: minOff,
                        maxOffset: newMaxOff
                    )
                    if abs(plan.offset - cv.contentOffset.y) > 0.5 {
                        cv.contentOffset = CGPoint(x: cv.contentOffset.x, y: plan.offset)
                    }
                }
            }

            layout.suppressContentOffsetAdjustment = wasSuppressed
            NagramCardFoldMotion.animateRowShift(
                in: cv,
                items: currentItems,
                snapshot: motionSnapshot
            )
            CATransaction.commit()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak layout] in
                layout?.endTopAnchor(token: anchorToken)
            }
        }

        /// Re-measures a user message's `.wholeMessage` cell in place when its
        /// tap-to-reveal timestamp capsule toggles. Parks a token-owned top
        /// anchor and suppresses visible-cell `contentOffsetAdjustment` during
        /// the synchronous layout pass so the tapped bubble never jumps up and
        /// snaps back (in either short or scrollable conversations).
        func reconfigureUserTimestampCell(messageId: UUID) -> Bool {
            guard let cv = viewController?.collectionView,
                  let layout = viewController?.messageListLayout,
                  let ds = dataSource else { return false }
            var snap = ds.snapshot()
            let wholeItem = MessageListItem.wholeMessage(messageId)
            guard let idx = snap.indexOfItem(wholeItem) else { return false }

            let currentItems = snap.itemIdentifiers
            let motionSnapshot = NagramCardFoldMotion.captureVisibleRowPositions(in: cv, items: currentItems)
            let anchorToken = layout.beginTopAnchor(index: idx)
            let wasSuppressed = layout.suppressContentOffsetAdjustment
            layout.suppressContentOffsetAdjustment = true
            snap.reconfigureItems([wholeItem])
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            UIView.performWithoutAnimation {
                (cv as? NoAnimationCollectionView)?.isApplyingSnapshot = true
                ds.apply(snap, animatingDifferences: false)
                (cv as? NoAnimationCollectionView)?.isApplyingSnapshot = false
            }
            cv.setNeedsLayout()
            cv.layoutIfNeeded()
            layout.suppressContentOffsetAdjustment = wasSuppressed
            NagramCardFoldMotion.animateRowShift(
                in: cv,
                items: currentItems,
                snapshot: motionSnapshot
            )
            CATransaction.commit()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak layout] in
                layout?.endTopAnchor(token: anchorToken)
            }
            return true
        }

        /// Re-measures an `.assistantFooter` cell that ALREADY existed in the
        /// snapshot (e.g. the last assistant message) when `usageToggle` flips
        /// `showUsage`. Because `applySnapshot` short-circuits when the item
        /// list is unchanged, without this the footer self-sizes lazily on a
        /// later tick with `topAnchoredIndex == nil`, triggering
        /// `contentOffsetAdjustment = ±delta` (visible jump & snap-back).
        func reconfigureInPlaceUsageFooters() {
            guard let cv = viewController?.collectionView,
                  let layout = viewController?.messageListLayout,
                  let ds = dataSource,
                  let vm else { return }
            var snap = ds.snapshot()
            let items = snap.itemIdentifiers
            let viewportTop = cv.contentOffset.y
            let viewportBottom = viewportTop + cv.bounds.height

            var toggledIndices: [Int] = []
            var visibleFooterIndices: [Int] = []
            for (idx, item) in items.enumerated() {
                guard case .assistantFooter(let mid) = item else { continue }
                let ip = IndexPath(item: idx, section: 0)
                let frame = cv.layoutAttributesForItem(at: ip)?.frame
                let nearViewport = frame.map { $0.maxY >= viewportTop - 40 && $0.minY <= viewportBottom + 40 } ?? false
                let msg = vm.messages.first(where: { $0.id == mid })
                let prominent = isFooterProminent(mid, footerMessage: msg, messages: vm.messages, vm: vm)
                let wantsVisible = (cellBridges[mid]?.showUsage == true) || prominent
                if !wantsVisible {
                    // Counteract the quietSeed (21pt) written by applySnapshot's
                    // seed loop when hiding an in-place last-assistant footer.
                    layout.setEstimatedHeight(0, at: idx)
                } else if !prominent {
                    layout.setEstimatedHeight(layout.quietFooterEstimate(width: cv.bounds.width), at: idx)
                }
                let oldH = frame?.height ?? 0
                if (wantsVisible && oldH < 8) || (!wantsVisible && oldH >= 8) {
                    toggledIndices.append(idx)
                } else if nearViewport {
                    visibleFooterIndices.append(idx)
                }
            }

            let targetIndices = toggledIndices.isEmpty ? visibleFooterIndices : toggledIndices
            guard let primaryIdx = targetIndices.last else { return }

            let motionSnapshot = NagramCardFoldMotion.captureVisibleRowPositions(in: cv, items: items)
            let anchorToken = layout.beginTopAnchor(index: primaryIdx)
            let wasSuppressed = layout.suppressContentOffsetAdjustment
            layout.suppressContentOffsetAdjustment = true
            let toReconfigure = targetIndices.map { items[$0] }
            snap.reconfigureItems(toReconfigure)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            UIView.performWithoutAnimation {
                (cv as? NoAnimationCollectionView)?.isApplyingSnapshot = true
                ds.apply(snap, animatingDifferences: false)
                (cv as? NoAnimationCollectionView)?.isApplyingSnapshot = false
            }
            cv.setNeedsLayout()
            cv.layoutIfNeeded()
            for idx in targetIndices {
                guard case .assistantFooter(let mid) = items[idx] else { continue }
                let msg = vm.messages.first(where: { $0.id == mid })
                let prominent = isFooterProminent(mid, footerMessage: msg, messages: vm.messages, vm: vm)
                if (cellBridges[mid]?.showUsage == true) || prominent {
                    measureMountedUsageFooterIfUnmeasured(at: idx, in: cv, layout: layout)
                }
            }
            layout.suppressContentOffsetAdjustment = wasSuppressed
            let revealedFooters: [MessageListItem] = toggledIndices.compactMap { idx in
                guard case .assistantFooter(let mid) = items[idx],
                      cellBridges[mid]?.showUsage == true else { return nil }
                return items[idx]
            }
            NagramCardFoldMotion.animateRowShift(
                in: cv,
                items: items,
                snapshot: motionSnapshot,
                insertedItems: revealedFooters
            )
            CATransaction.commit()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak layout] in
                layout?.endTopAnchor(token: anchorToken)
            }
        }

        /// Parks a brief top anchor on a newly-inserted `.assistantFooter` row
        /// from `usageToggle` so any next-runloop self-sizing delta (difference
        /// between `quietSeed` and measured hosting height) does not fire
        /// visible-cell `contentOffsetAdjustment` and jitter the viewport.
        /// Also synchronously measures the mounted cell if UIKit skipped real
        /// self-sizing while the cell was detached during `dataSource.apply`.
        func anchorInsertedUsageFooterIfNeeded(inserted: [MessageListItem], newItems: [MessageListItem]) {
            guard let layout = viewController?.messageListLayout else { return }
            for item in inserted.reversed() {
                if case .assistantFooter = item, let idx = newItems.firstIndex(of: item) {
                    let anchorToken = layout.beginTopAnchor(index: idx)
                    if let cv = viewController?.collectionView {
                        let wasSuppressed = layout.suppressContentOffsetAdjustment
                        layout.suppressContentOffsetAdjustment = true
                        measureMountedUsageFooterIfUnmeasured(at: idx, in: cv, layout: layout)
                        layout.suppressContentOffsetAdjustment = wasSuppressed
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak layout] in
                        layout?.endTopAnchor(token: anchorToken)
                    }
                    return
                }
            }
        }

        /// If UIKit checked `preferredLayoutAttributesFitting` while a newly
        /// inserted/reconfigured footer cell was still detached (`superview == nil`),
        /// the off-collection guard returned the estimated height without measuring.
        /// Once mounted in `cv`, measure the cell synchronously so it lands at its
        /// exact height immediately instead of waiting for a later snapshot.
        private func measureMountedUsageFooterIfUnmeasured(
            at idx: Int,
            in cv: UICollectionView,
            layout: MessageListLayout
        ) {
            guard layout.cachedHeight(at: idx) == nil else { return }
            let ip = IndexPath(item: idx, section: 0)
            guard let cell = cv.cellForItem(at: ip) as? SelfSizingCell,
                  let attrs = layout.layoutAttributesForItem(at: ip)?.copy() as? UICollectionViewLayoutAttributes else {
                return
            }
            var fittedHeight: CGFloat = 0
            UIView.performWithoutAnimation {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                cell.contentView.setNeedsLayout()
                cell.contentView.layoutIfNeeded()
                cell.clearCachedHeight()
                fittedHeight = cell.preferredLayoutAttributesFitting(attrs).size.height
                if fittedHeight.isFinite, fittedHeight >= 4 {
                    layout.setMeasuredHeight(fittedHeight, at: idx)
                    if abs(fittedHeight - attrs.size.height) > 0.5 {
                        layout.invalidateLayout()
                        (cv as? NoAnimationCollectionView)?.animatesNextLayoutPass = false
                        cv.layoutIfNeeded()
                    }
                }
                CATransaction.commit()
            }
        }
}
