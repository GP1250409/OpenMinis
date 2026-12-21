//
//  BridgedAssistantFooterV3.swift
//  Minis - V3 chat message list (Agent/MessageList/CollectionViewMessageListV3)
//
//  Cell content for the assistant footer row: typing indicator (with the
//  retry marker), error, resume banner, token usage, and its long-press menu.
//  Its height shape is tracked by +BridgeUpdates / +FooterHeight. Hosted by
//  AssistantFooterCellV3.
//
//  File map and split rules: CollectionViewMessageListV3.swift (this folder).
//

import SwiftUI
import UIKit
import Combine
import UniformTypeIdentifiers

private struct FooterErrorContextMenuModifier: ViewModifier {
    let usesLegacyGlassMenu: Bool
    let errorText: String

    func body(content: Content) -> some View {
        if usesLegacyGlassMenu {
            content.modifier(LiquidGlassLongPressMenuModifier(previewCornerRadius: 10) {
                [LiquidGlassMenuSection(items: [
                    LiquidGlassMenuItem(
                        title: AppLocalized("Copy Error"),
                        systemImage: "doc.on.doc"
                    ) {
                        UIPasteboard.general.string = errorText
                    }
                ])]
            })
        } else {
            content.contextMenu {
                Button {
                    UIPasteboard.general.string = errorText
                } label: {
                    Label(AppLocalized("Copy Error"), minisSymbol: "doc.on.doc")
                }
            }
        }
    }
}

/// Footer: typing indicator, error, resume banner, token usage.
/// V3: No GeometryReader. Sheet moved to zero-size overlay to prevent
/// inflated self-sizing from sheet-capable view modifiers.
struct BridgedAssistantFooterV3: View {
    @ObservedObject var message: ChatMessage
    @ObservedObject var bridge: CellStateBridgeV2
    var maxWidth: CGFloat
    /// [T-retry-log-sheet] Which conversation's retry log the marker reads.
    var retryLogKey: String
    @ObservedObject private var retryLog = RetryLogStore.shared
    @State private var showRetryLog = false
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true
    /// [T-in-chat-search] Highlights for the error line; "Search in Chat".
    @Environment(\.chatSearchHighlights) private var searchHighlights

    private var usesLegacyGlassMenu: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassEnabled
    }

    // showUsage and usageContentVisible are on bridge, toggled by double-tap on block cells.

    /// [T-ios-typing-indicator-scope] Single source of truth on `ChatMessage`
    /// — see `shouldShowTypingIndicator` for the per-round semantics.
    private var showsTypingIndicator: Bool {
        bridge.isActiveMessage && message.shouldShowTypingIndicator
    }

    /// True when any of the footer's conditional sections will actually
    /// render. When false the footer should collapse to zero height so it
    /// doesn't insert a phantom 4pt gap between the last assistant block
    /// and the next user message.
    private var hasFooterContent: Bool {
        let showTyping = showsTypingIndicator
        let showError = message.error != nil
        let showResume = bridge.canResume && message.error == nil
        let showUsageRow = bridge.showUsage
        return showTyping || showError || showResume || showUsageRow
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Typing indicator — "request out, nothing back yet", evaluated per
            // ROUND. See `ChatMessage.shouldShowTypingIndicator`.
            if showsTypingIndicator {
                // [T-retry-log-sheet] A yellow retry marker in front of the
                // indicator, only WHILE a retry is under way (see
                // RetryLogStore.isRetrying). Same line, no extra height, so
                // its appearing needs no footer re-measure.
                HStack(spacing: 6) {
                    if retryLog.isRetrying(key: retryLogKey) {
                        RetryMarkerButton { showRetryLog = true }
                    }
                    TypingIndicator()
                }
                // [FEAT-261025-03] Measurable as the last line, for the
                // tool preview tuck.
                .background(TailLineMarker())
            }

            // Inline error
            if let error = message.error {
                inlineError(error)
            }

            // Resume banner
            if bridge.canResume && message.error == nil {
                resumeBanner
            }

            // Token usage
            if bridge.showUsage {
                // [T-usage-capsule-time] The completion clock sits at the
                // far RIGHT of the row, on its own — not inside the usage
                // capsule, so it lines up down the whole conversation.
                // Gated on showUsage too, so it reveals and hides with the
                // capsule rather than lingering on its own after a tap.
                //
                // [MOD] Not-today stamps read "10/24 Fri 11:08". The row
                // stays on one line: the stamp is always shown in full and
                // the usage capsule tail-truncates instead (UsageStampRow).
                UsageStampRow(
                    stamp: message.completedAt.map { CompletionStampParts($0) },
                    contentVisible: bridge.usageContentVisible,
                    localizedStamp: message.completedAt.map { CompletedAtFormat.string(from: $0) }
                ) {
                    if let usage = message.usage {
                        usageCapsule(usage)
                            .opacity(bridge.usageContentVisible ? 1 : 0)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(maxWidth: maxWidth > 0 ? maxWidth : nil, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, hasFooterContent ? 16 : 0)
        .padding(.vertical, hasFooterContent ? 2 : 0)
        .environment(\.chatSearchDimmed, message.isCompactedHistory)
        .opacity(message.isCompactedHistory ? 0.5 : 1.0)
        .accessibilityIdentifier("assistantFooter")
        // Sheet + contextMenu on zero-size overlay so they don't inflate self-sizing.
        // Both .sheet and .contextMenu wrap the view in interaction containers that
        // report inflated heights to systemLayoutSizeFitting, causing height oscillation.
        .overlay {
            Color.clear.frame(width: 0, height: 0)
                // [T-retry-log-sheet] The retry details, on the same zero-size view.
                .sheet(isPresented: $showRetryLog) {
                    RetryLogSheet(key: retryLogKey)
                        .environment(\.chatWallpaperTintEnabled, true)
                }
                .contextMenu {
                    Button {
                        let text = message.blocks
                            .filter { if case .text = $0.kind { return true }; return false }
                            .map(\.content).joined(separator: "\n\n")
                        UIPasteboard.general.string = text
                    } label: {
                        Label(AppLocalized("Copy All"), minisSymbol: "doc.on.doc")
                    }
                    Button {
                        let text = message.blocks
                            .filter { if case .text = $0.kind { return true }; return false }
                            .map(\.content).joined(separator: "\n\n")
                        UIPasteboard.general.string = text
                    } label: {
                        Label(AppLocalized("Copy as Markdown"), minisSymbol: "text.quote")
                    }
                    if let onReadAloud = bridge.onReadAloud {
                        Button {
                            onReadAloud()
                        } label: {
                            Label(AppLocalized("Read from Start"), minisSymbol: "play.circle")
                        }
                        // Greyed out while streaming so it can't clash with the
                        // live streaming TTS of the same reply.
                        .disabled(bridge.isStreaming)
                    }
                    if let onShareMessages = bridge.onShareMessages {
                        Button {
                            onShareMessages()
                        } label: {
                            Label(AppLocalized("Share Chat…"), minisSymbol: "square.and.arrow.up")
                        }
                    }
                    // [T-in-chat-search]
                    if let open = searchHighlights?.openSearch {
                        Button {
                            open(nil)
                        } label: {
                            Label(AppLocalized("Search in Chat"), minisSymbol: "magnifyingglass")
                        }
                    }
                    if let onForceSync = bridge.onForceSync {
                        Divider()
                        Button {
                            onForceSync()
                        } label: {
                            Label(AppLocalized("Force Sync"), minisSymbol: "arrow.triangle.2.circlepath.icloud")
                        }
                    }
                    if let onCompact = bridge.onCompact {
                        Divider()
                        Button(role: .destructive) {
                            onCompact()
                        } label: {
                            Label(AppLocalized("Compact Above"), minisSymbol: "arrow.down.right.and.arrow.up.left")
                        }
                    }
                } preview: {
                    // [T-ios-longpress-menu-preview-background] Opaque preview
                    // for the footer's zero-size Color.clear contextMenu overlay.
                    MessageContextMenuPreview(text: message.blocks
                        .filter { if case .text = $0.kind { return true }; return false }
                        .map(\.content).joined(separator: "\n\n"))
                }
        }
    }

    // MARK: - Footer sub-views

    @ViewBuilder
    private func inlineError(_ error: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 6) {
                Image(minisSymbol: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(ChatColors.danger)
                SearchHighlightText(error, key: ChatSearchUnitKey(messageId: message.id, blockId: nil, field: .footerError))
                    .font(.caption).foregroundStyle(ChatColors.danger).lineLimit(2)
            }
            .contentShape(Rectangle())
            .modifier(FooterErrorContextMenuModifier(
                usesLegacyGlassMenu: usesLegacyGlassMenu,
                errorText: error
            ))
            Spacer()
            if bridge.autoRetryAttempt > 0 {
                // [FIX-261106-07] The running ladder's length, not the static 5.
                let total = bridge.autoRetryMax > 0 ? bridge.autoRetryMax : AIChatViewModel.retryDelays.count
                Text("Retry in \(bridge.autoRetryCountdown)s (\(bridge.autoRetryAttempt)/\(total))")
                    .font(.caption.weight(.semibold)).foregroundStyle(ChatColors.secondaryText)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(ChatColors.secondaryText.opacity(0.12)).clipShape(Capsule())
            } else if let onRetry = bridge.onRetry {
                Button(action: onRetry) {
                    HStack(spacing: 4) {
                        Image(minisSymbol: "arrow.clockwise").font(.caption.weight(.semibold))
                        Text(AppLocalized("Retry")).font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(ChatColors.primaryText)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(ChatColors.primaryText.opacity(0.15)).clipShape(Capsule())
                }
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(ChatColors.danger.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous))
    }

    private var resumeBanner: some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 6) {
                Image(minisSymbol: "pause.circle.fill").font(.caption).foregroundStyle(ChatColors.warning)
                Text(AppLocalized("Interrupted — tap Resume to continue")).font(.caption).foregroundStyle(ChatColors.secondaryText)
            }
            Spacer()
            if let onResume = bridge.onResume {
                Button(action: onResume) {
                    HStack(spacing: 4) {
                        Image(minisSymbol: "play.fill").font(.caption.weight(.semibold))
                        Text(AppLocalized("Resume")).font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(ChatColors.warning).clipShape(Capsule())
                }
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(ChatColors.warning.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous))
    }

    @ViewBuilder
    private func usageCapsule(_ usage: TokenUsage) -> some View {
        HStack(spacing: 4) {
            Image(minisSymbol: "speedometer").font(.system(size: 9))
            Text(usageSummary(usage)).font(.system(size: 10, design: .monospaced))
        }
        .foregroundStyle(ChatColors.tertiaryText)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(ChatColors.userBubble.opacity(0.6)).clipShape(Capsule())
        .transition(.opacity.combined(with: .scale(scale: 0.8)))
    }

    private func usageSummary(_ u: TokenUsage) -> String {
        var parts: [String] = []
        if let dur = u.responseDurationSeconds, let durText = fmtResponseDuration(dur) {
            parts.append(durText)
        }
        if u.latestContextTokens > 0 { parts.append("ctx:\(fmtTok(u.latestContextTokens))") }
        parts.append("in:\(fmtTok(u.inputTokens))")
        parts.append("out:\(fmtTok(u.outputTokens))")
        if u.cacheReadTokens > 0 { parts.append("cache:\(fmtTok(u.cacheReadTokens))") }
        if u.cacheCreationTokens > 0 { parts.append("+cache:\(fmtTok(u.cacheCreationTokens))") }
        return parts.joined(separator: " ")
    }
    private func fmtTok(_ c: Int) -> String {
        c >= 1000 ? (c >= 10000 ? "\(c/1000)k" : String(format: "%.1fk", Double(c)/1000)) : "\(c)"
    }
    private func fmtResponseDuration(_ seconds: Double) -> String? {
        guard seconds.isFinite, seconds >= 0.05 else { return nil }
        if seconds < 60.0 {
            return String(format: "%.1fs", seconds)
        }
        let totalSecs = Int(seconds.rounded())
        if totalSecs < 3600 {
            let mins = totalSecs / 60
            let secs = totalSecs % 60
            return secs > 0 ? "\(mins)m\(secs)s" : "\(mins)m"
        }
        let hrs = totalSecs / 3600
        let mins = (totalSecs % 3600) / 60
        return mins > 0 ? "\(hrs)h\(mins)m" : "\(hrs)h"
    }
}

// MARK: - Reply time [FIX-261108-08]

/// The time a reply finished, shown next to the usage capsule when the user
/// taps the blank area under the last reply: month and day, then the time,
/// e.g. "11月8日 17:15", "Nov 8, 17:15", "8. Nov., 17:15".
///
/// - Month and day follow the app's language (Settings > Appearance >
///   Language, `appLanguage`), falling back to the system locale, through
///   `setLocalizedDateFormatFromTemplate`, so each language gets its own
///   order and month form.
/// - The time stays 24-hour in every locale, as it was ([T-usage-capsule-
///   time]): the template asks for "HH", which is honoured even where the
///   region's clock is 12-hour, so "22:30" never shows as "10:30".
///
/// One formatter per locale identifier, built once (this runs per message per
/// render pass); a language change picks a new one.
enum CompletedAtFormat {
    static let template = "MMMdHHmm"

    private static var cache: (id: String, formatter: DateFormatter)?
    private static let lock = NSLock()

    static func string(from date: Date) -> String {
        formatter(for: locale()).string(from: date)
    }

    static func locale() -> Locale {
        let lang = UserDefaults.standard.string(forKey: "appLanguage") ?? ""
        return lang.isEmpty ? .current : Locale(identifier: lang)
    }

    static func formatter(for locale: Locale) -> DateFormatter {
        lock.lock(); defer { lock.unlock() }
        if let c = cache, c.id == locale.identifier { return c.formatter }
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate(template)
        f.dateFormat = compact(f.dateFormat ?? "MMM d HH:mm")
        cache = (locale.identifier, f)
        return f
    }

    /// Some locales join date and time with a word ("Nov 8 'at' 22:30",
    /// "8 nov. 'à' 22:30"); a comma is enough here. Locales without a quoted
    /// literal (zh, ja, ko, de, ...) keep their pattern as it is.
    static func compact(_ pattern: String) -> String {
        guard let re = try? NSRegularExpression(pattern: #"\s*'[^']+'\s*"#) else { return pattern }
        let range = NSRange(pattern.startIndex..., in: pattern)
        return re.stringByReplacingMatches(in: pattern, range: range, withTemplate: ", ")
            .replacingOccurrences(of: ",,", with: ",")
    }
}
