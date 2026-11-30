import SwiftUI
import UIKit
import WebKit

/// UIViewRepresentable wrapper that displays a `BrowserUseManager`'s WKWebView.
struct BrowserWebView: UIViewRepresentable {
    let manager: BrowserUseManager
    var usesReaderPadding = false

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView { manager.webView }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // These insets are fixed for the whole reader session. Fullscreen and
        // address editing only change the SwiftUI overlays, not the viewport.
        context.coordinator.updatePadding(on: webView.scrollView, enabled: usesReaderPadding)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.updatePadding(on: webView.scrollView, enabled: false)
    }

    final class Coordinator {
        private var original: (content: UIEdgeInsets, indicators: UIEdgeInsets)?

        func updatePadding(on scrollView: UIScrollView, enabled: Bool) {
            if enabled && original == nil {
                let content = scrollView.contentInset
                let indicators = scrollView.verticalScrollIndicatorInsets
                original = (content, indicators)
                apply(on: scrollView, content: BrowserReaderChrome.padded(content),
                      indicators: BrowserReaderChrome.padded(indicators))
            } else if !enabled, let original {
                self.original = nil
                apply(on: scrollView, content: original.content, indicators: original.indicators)
            }
        }

        private func apply(on scrollView: UIScrollView, content: UIEdgeInsets, indicators: UIEdgeInsets) {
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

/// Shared reader dimensions and pure address routing. The overlays do not set
/// `.safeAreaInset` or change the layout of the managed WKWebView.
enum BrowserReaderChrome {
    static let controlSize: CGFloat = 44
    static let topPadding: CGFloat = 8
    static let bottomPadding: CGFloat = 10
    static let toolbarHeight = controlSize + 4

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

    static func padded(_ original: UIEdgeInsets) -> UIEdgeInsets {
        UIEdgeInsets(top: original.top + topPadding + controlSize + 8,
                     left: original.left,
                     bottom: original.bottom + bottomPadding + toolbarHeight + 8,
                     right: original.right)
    }
}
