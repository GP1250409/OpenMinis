import SwiftUI
import UIKit
import WebKit

/// UIViewRepresentable wrapper that displays a `BrowserUseManager`'s WKWebView.
///
/// [FEAT-261108-05] The view is a slot: WebViewPlacement moves the tab's web
/// view in while this slot is the newest one in a window, and back to the
/// hidden composer anchor when it leaves - so the tab never drops out of the
/// window and is never reloaded.
struct BrowserWebView: UIViewRepresentable {
    let manager: BrowserUseManager
    var usesReaderPadding = false
    var readerBottomOverflow: CGFloat = 0
    var readerScrollEpoch = 0
    var raisedPanelLayout: BrowserReaderPanelLayout? = nil
    var topViewportOffset: CGFloat = 0
    var onReaderScroll: ((BrowserReaderScrollUpdate) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WebViewSlotView {
        let slot = WebViewSlotView(kind: .sheet, webView: manager.webView)
        configure(slot, coordinator: context.coordinator)
        WebViewPlacement.shared.claim(slot)
        return slot
    }

    func updateUIView(_ slot: WebViewSlotView, context: Context) {
        configure(slot, coordinator: context.coordinator)
        WebViewPlacement.shared.claim(slot)
        if slot.webView.superview === slot { apply(slot.webView, coordinator: context.coordinator) }
    }

    private func configure(_ slot: WebViewSlotView, coordinator: Coordinator) {
        let allowsTopBleed = usesReaderPadding && topViewportOffset > 0
        slot.topViewportOffset = allowsTopBleed ? topViewportOffset : 0
        slot.syncBackdropColor(enabled: allowsTopBleed)
        slot.onAdopt = { [weak coordinator] view in
            if let coordinator { apply(view, coordinator: coordinator) }
        }
        slot.onRelinquish = { [weak coordinator] view in
            if let coordinator { Self.reset(view, coordinator: coordinator) }
        }
    }

    private func apply(_ webView: WKWebView, coordinator: Coordinator) {
        let scrollView = webView.scrollView
        if onReaderScroll == nil { coordinator.scrollProbe.stop() }
        // Keep WKWebView's layout viewport below the floating top capsules so
        // webpage `position: sticky/fixed; top: 0` headers (e.g. GitHub's issue
        // Backlog sticky bar) dock cleanly underneath, while unclipping the web
        // view and its scroll view inside the full-height `WebViewSlotView` so
        // normal page content flows smoothly behind the floating capsules up to
        // `y = 0` with no horizontal cut line.
        let allowsTopBleed = usesReaderPadding && topViewportOffset > 0
        if webView.clipsToBounds == allowsTopBleed { webView.clipsToBounds = !allowsTopBleed }
        if scrollView.clipsToBounds == allowsTopBleed { scrollView.clipsToBounds = !allowsTopBleed }
        // Folding, fullscreen and address editing only change overlays, not
        // the scroll range, content offset, or WebKit's viewport.
        coordinator.updatePadding(on: scrollView, enabled: usesReaderPadding, bottomOverflow: readerBottomOverflow,
                                  raisedPanelLayout: raisedPanelLayout, topViewportOffset: topViewportOffset)
        if let onReaderScroll {
            coordinator.scrollProbe.attach(to: scrollView, epoch: readerScrollEpoch, report: onReaderScroll)
        }
    }

    static func dismantleUIView(_ slot: WebViewSlotView, coordinator: Coordinator) {
        slot.syncBackdropColor(enabled: false)
        slot.topViewportOffset = 0
        if slot.webView.superview === slot { reset(slot.webView, coordinator: coordinator) }
        slot.onAdopt = nil
        slot.onRelinquish = nil
        WebViewPlacement.shared.release(slot)
    }

    private static func reset(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.scrollProbe.stop()
        webView.clipsToBounds = true
        webView.scrollView.clipsToBounds = true
        coordinator.updatePadding(on: webView.scrollView, enabled: false)
    }

    @MainActor
    final class Coordinator {
        fileprivate let scrollProbe = BrowserReaderScrollProbe()
        private var original: (content: UIEdgeInsets, indicators: UIEdgeInsets)?

        func updatePadding(on scrollView: UIScrollView, enabled: Bool, bottomOverflow: CGFloat = 0,
                           raisedPanelLayout: BrowserReaderPanelLayout? = nil,
                           topViewportOffset: CGFloat = 0) {
            if enabled {
                if original == nil { original = (scrollView.contentInset, scrollView.verticalScrollIndicatorInsets) }
                guard let original else { return }
                // Some hosts already let UIKit add the part below the safe
                // viewport. Make room for it only once, so the final web row
                // can scroll clear of the toolbar without extra blank space.
                let automaticBottom = scrollView.adjustedContentInset.bottom - scrollView.contentInset.bottom
                let extraBottom = max(0, bottomOverflow - max(0, automaticBottom))
                if let raisedPanelLayout {
                    let automaticTop = scrollView.adjustedContentInset.top - scrollView.contentInset.top
                    apply(on: scrollView, content: raisedPanelLayout.padded(original.content,
                          automaticTop: automaticTop, automaticBottom: automaticBottom,
                          topViewportOffset: topViewportOffset),
                          indicators: raisedPanelLayout.padded(original.indicators,
                          topViewportOffset: topViewportOffset))
                } else {
                    apply(on: scrollView, content: BrowserReaderChrome.padded(original.content, extraBottom: extraBottom,
                          topViewportOffset: topViewportOffset),
                          indicators: BrowserReaderChrome.padded(original.indicators, extraBottom: extraBottom,
                          topViewportOffset: topViewportOffset))
                }
            } else if let original {
                self.original = nil
                apply(on: scrollView, content: original.content, indicators: original.indicators)
            }
        }

        private func apply(on scrollView: UIScrollView, content: UIEdgeInsets, indicators: UIEdgeInsets) {
            guard scrollView.contentInset != content || scrollView.verticalScrollIndicatorInsets != indicators else { return }
            let top = -scrollView.adjustedContentInset.top
            let offset = scrollView.contentOffset
            let wasAtTop = abs(offset.y - top) < 1
            scrollView.contentInset = content
            scrollView.verticalScrollIndicatorInsets = indicators
            if wasAtTop {
                scrollView.setContentOffset(CGPoint(x: offset.x, y: -scrollView.adjustedContentInset.top), animated: false)
            } else {
                // Retain the existing scroll position of a tab when attaching
                // or detaching its chrome, subject to the new legal range.
                let inset = scrollView.adjustedContentInset
                let upper = max(-inset.top, scrollView.contentSize.height - scrollView.bounds.height + inset.bottom)
                let y = min(max(offset.y, -inset.top), upper)
                let target = CGPoint(x: offset.x, y: y)
                if scrollView.contentOffset != target {
                    scrollView.setContentOffset(target, animated: false)
                }
            }
        }
    }
}

/// Observation is additive: WebKit keeps its scroll delegate and gestures.
/// Coalesce KVO changes for offset, size and viewport into one display tick.
/// After inertia ends the link is removed; no timer runs on a page at rest.
@MainActor
private final class BrowserReaderScrollProbe {
    private weak var scrollView: UIScrollView?
    private var observations: [NSKeyValueObservation] = []
    private var displayLink: CADisplayLink?
    private var report: ((BrowserReaderScrollUpdate) -> Void)?
    private var epoch: Int?
    private var fold = BrowserReaderScrollFold()

    func attach(to view: UIScrollView, epoch: Int, report: @escaping (BrowserReaderScrollUpdate) -> Void) {
        let differentView = scrollView !== view
        if differentView { stop() }
        self.report = report
        if differentView || self.epoch != epoch {
            self.epoch = epoch
            fold.reset(at: geometry(of: view), whileInteracting: isInteracting(view))
            requestTick()
        }
        if differentView {
            scrollView = view
            observations = [observe(view, \.contentOffset), observe(view, \.contentSize), observe(view, \.bounds)]
        }
    }

    func stop() {
        observations.removeAll()
        scrollView = nil
        report = nil
        epoch = nil
        stopLink()
    }

    private func observe<Value>(_ view: UIScrollView, _ keyPath: KeyPath<UIScrollView, Value>) -> NSKeyValueObservation {
        view.observe(keyPath, options: [.new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.requestTick() }
        }
    }

    private func requestTick() {
        guard displayLink == nil else { return }
        let target = TickTarget(owner: self)
        let link = CADisplayLink(target: target, selector: #selector(TickTarget.tick(_:)))
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    private func tick() {
        guard let view = scrollView else { stop(); return }
        let interacting = isInteracting(view)
        let update = fold.sample(geometry(of: view), interacting: interacting)
        report?(update)
        if !interacting { stopLink() }
    }

    private func stopLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    private func isInteracting(_ view: UIScrollView) -> Bool { view.isDragging || view.isDecelerating }

    private func geometry(of view: UIScrollView) -> BrowserReaderScrollGeometry {
        let inset = view.adjustedContentInset
        return BrowserReaderScrollGeometry(offset: view.contentOffset.y, contentHeight: view.contentSize.height,
                                           viewportHeight: view.bounds.height, topInset: inset.top, bottomInset: inset.bottom)
    }

    @MainActor
    private final class TickTarget: NSObject {
        weak var owner: BrowserReaderScrollProbe?
        init(owner: BrowserReaderScrollProbe) { self.owner = owner; super.init() }
        @objc func tick(_ link: CADisplayLink) {
            if let owner { owner.tick() } else { link.invalidate() }
        }
    }
}

struct BrowserReaderScrollGeometry {
    let offset: CGFloat
    let contentHeight: CGFloat
    let viewportHeight: CGFloat
    let topInset: CGFloat
    let bottomInset: CGFloat

    var hasReadableRange: Bool {
        [offset, contentHeight, viewportHeight, topInset, bottomInset].allSatisfy(\.isFinite)
            && viewportHeight > 0 && contentHeight - viewportHeight > 1
    }
    var range: CGFloat { max(0, contentHeight - viewportHeight + topInset + bottomInset) }
    var toTop: CGFloat { min(range, max(0, offset + topInset)) }
    var toBottom: CGFloat { range - toTop }
    var progress: CGFloat { hasReadableRange && range > 0 ? toTop / range : 0 }

    func matchesLayout(_ other: Self) -> Bool {
        contentHeight == other.contentHeight && viewportHeight == other.viewportHeight
            && topInset == other.topInset && bottomInset == other.bottomInset
    }
}

struct BrowserReaderScrollUpdate {
    let fold: CGFloat
    let progress: CGFloat
    let snap: Bool
}

/// Fold only on native user scrolling/inertia; programmatic offsets still
/// update reading progress. Ignore rubber banding and viewport changes.
struct BrowserReaderScrollFold {
    private var last: BrowserReaderScrollGeometry?
    private var fraction: CGFloat = 0
    private var wasInteracting = false
    private var ignoreUntilRest = false
    private static let travel: CGFloat = 52

    mutating func reset(at geometry: BrowserReaderScrollGeometry, whileInteracting: Bool) {
        last = geometry
        fraction = 0
        wasInteracting = false
        ignoreUntilRest = whileInteracting
    }

    mutating func sample(_ geometry: BrowserReaderScrollGeometry, interacting: Bool) -> BrowserReaderScrollUpdate {
        let settled = wasInteracting && !interacting
        let nearEdge = min(geometry.toTop, geometry.toBottom)
        if !geometry.hasReadableRange || nearEdge <= 1 {
            fraction = 0
        } else if interacting, !ignoreUntilRest, let last, geometry.matchesLayout(last) {
            let delta = geometry.toTop - last.toTop
            fraction = min(1, max(0, fraction + delta / Self.travel), nearEdge / Self.travel)
        } else if settled {
            fraction = fraction >= 0.5 ? 1 : 0
        }
        last = geometry
        wasInteracting = interacting
        if !interacting { ignoreUntilRest = false }
        return BrowserReaderScrollUpdate(fold: fraction, progress: geometry.progress, snap: settled)
    }
}

/// Shared reader dimensions and pure address routing. The overlays do not set
/// `.safeAreaInset` or change the layout of the managed WKWebView.
enum BrowserReaderChrome {
    /// Reads the shared `compact40ptChromeEnabled` toggle directly so standalone
    /// regression slices compile without `LiquidGlassSurface.swift`.
    static var controlSize: CGFloat {
        UserDefaults.standard.bool(forKey: "compact40ptChromeEnabled") ? 40 : 44
    }
    static let compactControlHeight: CGFloat = 30
    static let horizontalPadding: CGFloat = 16
    /// Matches `horizontalPadding` so the 44pt top circles (`r = 22pt`) sit at
    /// `(38, 38)`, concentric with the native iOS 26/27 modal sheet's 38pt top
    /// corners. `compactTopClearance` derives from this value, so the webpage
    /// viewport shifts down in lockstep without occlusion.
    static let topPadding: CGFloat = 16
    static let bottomPadding: CGFloat = 10
    static let toolbarHeight: CGFloat = 44
    /// Upward tuck applied to the folded domain capsule so it sits neatly near
    /// the top edge while scrolling (`16 - 7 = 9pt`), matching the raised panel.
    static let compactTopTuck: CGFloat = 7
    /// Inner top viewport clearance in native-sheet reader mode so webpage
    /// `position: sticky/fixed; top: 0` bars dock cleanly below both the
    /// expanded top controls and the folded domain pill.
    static var compactTopClearance: CGFloat { topPadding + controlSize + 8 }

    static func domainWidth(available: CGFloat, fold: CGFloat, measuredLabel: CGFloat) -> CGFloat {
        let expanded = max(1, available - 2 * (controlSize + 10))
        let compact = min(expanded, 220, max(68, measuredLabel + 28))
        return expanded + (compact - expanded) * min(1, max(0, fold))
    }

    static func webURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    static func domain(for value: String?) -> String? {
        guard let host = webURL(value)?.host else { return nil }
        return host.lowercased().hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    static func destination(for value: String) -> URL? {
        let input = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return nil }
        if input.lowercased().hasPrefix("https://") || input.lowercased().hasPrefix("http://") {
            return webURL(input)
        }
        if !input.contains(where: { $0.isWhitespace }), !input.contains("://"),
           let direct = webURL("https://" + input), let host = direct.host,
           direct.user == nil, direct.password == nil,
           host.contains(".") || host.contains(":") || host.lowercased() == "localhost" {
            return direct
        }
        // The address bar navigates only to HTTP(S); don't hand it arbitrary
        // URL schemes (or turn an explicit URL scheme into a search query).
        // Search operators (e.g. site:) are queries, never URL schemes.
        let lower = input.lowercased()
        let searchOperator = ["site:", "intitle:", "inurl:", "filetype:"].contains { lower.hasPrefix($0) }
        if !searchOperator, input.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) != nil { return nil }
        var search = URLComponents()
        search.scheme = "https"
        search.host = "www.google.com"
        search.path = "/search"
        search.queryItems = [URLQueryItem(name: "q", value: input)]
        // A literal plus is not a space in queries such as C++.
        search.percentEncodedQuery = search.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return search.url
    }

    static func padded(_ original: UIEdgeInsets, extraBottom: CGFloat = 0,
                       topViewportOffset: CGFloat = 0) -> UIEdgeInsets {
        UIEdgeInsets(top: original.top + max(0, topPadding + controlSize + 8 - max(0, topViewportOffset)),
                     left: original.left,
                     bottom: original.bottom + bottomPadding + toolbarHeight + 8 + max(0, extraBottom),
                     right: original.right)
    }
}

/// One source of truth for panel corners and their matching floating controls.
struct BrowserReaderPanelLayout {
    let topOffset: CGFloat
    let sideOffset: CGFloat
    let bottomGap: CGFloat
    let bottomRadius: CGFloat
    let topGap = BrowserReaderChrome.horizontalPadding
    /// Upward tuck applied to the folded domain capsule on the raised panel so
    /// it sits compactly near the top bezel (matching Telegram/Nagram).
    let compactTopTuck: CGFloat = 7
    var topRadius: CGFloat { topGap + BrowserReaderChrome.controlSize / 2 }
    /// Inner top viewport clearance on the raised panel so webpage
    /// `position: sticky/fixed; top: 0` headers clear both the expanded top
    /// controls (`topGap + controlSize`) and the folded pill while scrolled
    /// content bleeds smoothly up behind the floating capsules inside the
    /// full-height `WebViewSlotView`.
    var stickyTopClearance: CGFloat {
        topGap + BrowserReaderChrome.controlSize + 8
    }

    init(safeTop: CGFloat, safeBottom: CGFloat, safeLeft: CGFloat, safeRight: CGFloat,
         displayCornerRadius: CGFloat = 0) {
        // Align the panel's top edge flush with the status-bar safe area so
        // NavigationStack's inner top safe area is 0pt (no 4pt top crop and
        // no upward overshoot when positioning floating controls).
        topOffset = max(0, safeTop)
        sideOffset = max(0, safeLeft, safeRight)
        let barRadius = BrowserReaderChrome.toolbarHeight / 2
        if sideOffset == 0 {
            // Portrait: place the floating bottom capsule concentric with the
            // physical iPhone screen corners (bottomGap + barRadius == R_screen)
            // so left/right/bottom margins match the display bezel with no gray
            // wedges and no double safe-area gap.
            let targetGap: CGFloat
            if displayCornerRadius >= 30 {
                targetGap = displayCornerRadius - barRadius
            } else if safeBottom > 0 {
                targetGap = safeBottom - 12
            } else {
                targetGap = BrowserReaderChrome.horizontalPadding
            }
            bottomGap = max(BrowserReaderChrome.horizontalPadding, targetGap)
            bottomRadius = max(0, displayCornerRadius)
        } else {
            // Landscape: panel is horizontally inset from the display edges,
            // so lower corners stay concentric with the floating bottom capsule.
            bottomGap = max(BrowserReaderChrome.horizontalPadding, safeBottom - 3)
            bottomRadius = bottomGap + barRadius
        }
    }

    func padded(_ original: UIEdgeInsets, automaticTop: CGFloat = 0, automaticBottom: CGFloat = 0,
                topViewportOffset: CGFloat = 0) -> UIEdgeInsets {
        UIEdgeInsets(top: original.top + max(0, topGap + BrowserReaderChrome.controlSize + 8 - max(0, topViewportOffset) - max(0, automaticTop)),
                     left: original.left,
                     bottom: original.bottom + max(0, bottomGap + BrowserReaderChrome.toolbarHeight + 8 - max(0, automaticBottom)),
                     right: original.right)
    }
}
