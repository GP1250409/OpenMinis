//
//  TokenUsageSheet.swift
//  Minis - chat page (AIChatView)
//
//  Token usage of this session (input / output / cache) and its StatRow.
//
//  Map of the AIChatView files: AIChatView/AIChatView.swift.
//

import AVFoundation
import AVKit
import Combine
import GameController
import PhotosUI
import QuickLook
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - Token Usage Sheet
// [MOD ios16-nagram-sheet] 会话 Token 用量面板已统一接入 `NagramSheetScrollView` + `NagramGlassSection`
// （与 `SettingsSheet` 共用 `LiquidGlassSurface.swift` 中的 26pt 卡片、30×30pt 图标徽章、双缩进分割线与 38pt 面板顶角）。

struct TokenUsageSheet: View {
    @ObservedObject var vm: AIChatViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            NagramSheetScrollView {
                let s = vm.sessionTokenStats

                NagramGlassSection(header: "Context") {
                    StatRow(label: "Context Used", value: formatted(s.context), icon: "text.alignleft", palette: .blue)
                    if let window = vm.currentModelContextWindow {
                        NagramSettingsDivider()
                        StatRow(label: "Context Window", value: formatted(window), icon: "arrow.left.and.right", palette: .lightBlue)
                    }
                    if let maxOut = vm.currentModelMaxOutputTokens {
                        NagramSettingsDivider()
                        StatRow(label: "Max Output", value: formatted(maxOut), icon: "arrow.up.to.line", palette: .violet)
                    }
                }

                if let thinkingInfo = vm.currentModelThinkingInfo {
                    NagramGlassSection(header: "Thinking") {
                        StatRow(label: "Thinking", value: thinkingInfo.enabled ? "On" : "Off", icon: "lightbulb", customIcon: Image("ThinkingIcon"), palette: .purple)
                        if thinkingInfo.enabled {
                            NagramSettingsDivider()
                            StatRow(label: "Level", value: thinkingInfo.level, icon: "slider.horizontal.3", palette: .violet)
                        }
                        NagramSettingsDivider()
                        StatRow(label: "Supported", value: thinkingInfo.supported ? "Yes" : "No", icon: "checkmark.circle.fill", palette: .green)
                    }
                }

                NagramGlassSection(header: "Tokens (Session Total)") {
                    let inputTotal = s.input + s.cacheRead + s.cacheWrite
                    StatRow(label: "Input (incl. cache)", value: formatted(inputTotal), icon: "arrow.down.circle.fill", palette: .blue)
                    NagramSettingsDivider()
                    StatRow(label: "Output", value: formatted(s.output), icon: "arrow.up.circle.fill", palette: .teal)
                }

                NagramGlassSection(header: "Cache (Session Total)") {
                    StatRow(label: "Cache Read", value: formatted(s.cacheRead), icon: "arrow.triangle.2.circlepath", palette: .green)
                    NagramSettingsDivider()
                    StatRow(label: "Cache Write", value: formatted(s.cacheWrite), icon: "square.and.arrow.down.fill", palette: .orange)
                    // [T-ios-token-usage-cache-hit-rate] Cache hit rate = cache read
                    // over total input (incl. cache) — the same denominator as the
                    // "Input (incl. cache)" row above (input + cacheRead + cacheWrite).
                    // Shows how much of this session's input was served from cache.
                    let totalInput = s.input + s.cacheRead + s.cacheWrite
                    if totalInput > 0 && s.cacheRead > 0 {
                        NagramSettingsDivider()
                        let hitRate = Double(s.cacheRead) / Double(totalInput) * 100
                        StatRow(label: "Cache Hit Rate", value: String(format: "%.1f%%", hitRate), icon: "percent", palette: .pink)
                    }
                }

                NagramGlassSection(header: "Speed") {
                    let speed = vm.sessionOutputTokensPerSecond
                    StatRow(label: "Output Speed", value: speed > 0 ? String(format: "%.1f tok/s", speed) : "—", icon: "speedometer", palette: .orange)
                }

                NagramGlassSection(header: "Agent Loop") {
                    StatRow(label: "Total Loops", value: "\(s.loopCount)", icon: "repeat", palette: .gray)
                }
            }
            .navigationTitle("Session Token Usage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Text("Done")
                            .modifier(LiquidGlassNavBarPillChrome(sheetEdge: .trailing))
                    }
                }
            }
        }
        .modifier(LiquidGlassSheetChrome())
    }

    private func formatted(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return String(format: "%.1fK", Double(n) / 1_000) }
        return "\(n)"
    }
}

private struct StatRow: View {
    let label: LocalizedStringKey
    let value: String
    let icon: String
    var customIcon: Image?
    var palette: NagramSettingsIconPalette = .blue

    var body: some View {
        if let customIcon {
            NagramSettingsRowLabel(label, customIcon: customIcon, palette: palette, detail: value, showsChevron: false)
        } else {
            NagramSettingsRowLabel(label, systemIcon: icon, palette: palette, detail: value, showsChevron: false)
        }
    }
}
