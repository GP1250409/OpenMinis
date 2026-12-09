# MinisMod 阶段交接文档：会话页面主题配色同步与硬编码配色治理（2026-12-06）

## 1. 当前基线与环境速查

- **仓库与远端**：`GP1250409/OpenMinis`
- **当前维护分支**：`mod-nagram-clean-20261205`
- **当前 HEAD 提交**：`c12f593`（代码提交 `0c790fa` + `1768331`，文档提交 `f0e4027` + `c12f593`）
  - 已完成：Nagram 光学引擎（方案 A）、首页透明顶栏与无背景吸顶分组标签、标准满屏设置页 + `29×29pt` 系统级图标、全局 `26pt`/`52pt` `.insetGrouped` 分组卡片圆角（`41edcf5` 模拟器像素通过）、全应用 `44pt` 顶栏/圆形 `<` 返回胶囊、`38pt` 弹窗连续顶角、`50pt` 底部主 CTA、`48pt` 独立悬浮圆钮，以及会话右上角 `...` 全部二级/三级弹窗改造。
  - **CI 状态**：`#47586153892`（`Build iOS (unsigned)` @ `c12f593`）正在 `macos-latest` 执行（此前 `#47582216774` 已验证全部 12 项模拟器 UIKit 回归通过，仅补齐 1 行 `@ViewBuilder` 后重跑）。新会话开始时可先查一下 `#47586153892` 是否已绿。
- **跨会话持久化路径**：

| 资源 | 路径 | 说明 |
| --- | --- | --- |
| 主 Git 仓库 | `/var/minis/shared/OpenMinis` | 位于分支 `mod-nagram-clean-20261205`，包含完整源码与回归脚本。 |
| 总改造变更日志 | `/var/minis/shared/OpenMinis/docs/minismod/MOD-CHANGELOG.md`（副本 `/var/minis/shared/MOD-CHANGELOG.md`） | **硬性约定**：每次代码提交需同步更新并覆盖 `/var/minis/shared/MOD-CHANGELOG.md`。 |
| 本交接文档 | `/var/minis/shared/OpenMinis/docs/minismod/HANDOFF-20261206-CHAT-THEME-COLORS.md`（副本 `/var/minis/shared/HANDOFF-20261206-CHAT-THEME-COLORS.md`） | 本次会话主题配色专项交接地图。 |
| Nagram 参考源码 | `/var/minis/shared/nagram-ref/` | 16 个 Nagram-iOS Swift 参考文件。 |

---

## 2. 本阶段核心目标

**问题背景**：在「设置 → 外观 → 聊天主题（`chatThemeId`）」切换不同主题（目前内置 **Default / ChatGPT / Claude / DeepSeek**，未来也可能扩展更多主题或自定义配色）后，会话页面仍有大量元素写死了系统色或固定 RGB/灰度值，导致主题配色无法全局同步、部分控件风格割裂或对比度失衡。

**改造目标**：
1. 全面梳理会话页面（及由会话页唤起的卡片/弹窗/菜单/玻璃控件）的每个视觉元素与主题 Token 的对应关系。
2. 消除写死的系统色（`Color.blue`/`orange`/`red`/`gray`/`primary`/`secondary`、`UIColor.systemGray6`/`label`/`secondaryLabel`/`separator`/`systemBackground`）和硬编码 RGB/灰度字面量，统一收敛到 `ChatColors` / `ChatMarkdownColors` / `NagramOpticsThemeBridge`。
3. 保证**实时无闪烁同步**：切换主题（或切换深浅色、液态玻璃开关、聊天壁纸）时，SwiftUI 与 UIKit 视图（含 `CollectionViewMessageListV3`、`NagramGlassUIView`、`NagramEdgeEffectUIView`、弹出菜单、输入栏、工具卡片等）均立即刷新，不残留旧主题缓存色。
4. **保持 Default Theme（`chatThemeId == ""`）像素与行为严格兼容**，且不破坏 iOS 26+ 原生分支和既有主题矩阵回归测试。

---

## 3. 现有主题架构全景（先看这 4 个核心文件）

1. **主题 Token 中心**：`src/ios/Views/Chat/AIChatView/Support/ChatColors.swift`
   - `ChatTheme` 结构体（L50–L144）：目前定义了 3 套自定义主题（`chatgpt`、`claude`、`deepseek`），以及 `"system"` 默认空值（`ChatThemeStore.current == nil` 时走 iOS 原生语义色）。
   - 现有 Token 清单：
     - 背景与输入框：`background`、`secondaryBg`、`inputIconBorder`、`inputBg`、`inputBorder`、`sheetBg`、`fieldBg`
     - 文字：`primaryText`、`secondaryText`、`tertiaryText`
     - 消息与工具：`userBubble`、`toolBg`、`toolBorder`、`accent`、`sendButton`、`sendButtonDisabled`
     - Markdown：`codeBg`、`codeText`、`inlineCodeBg`、`inlineCodeText`、`tableBorder`、`codeChrome`
     - 语义与思考：`link`、`tint`、`onTint`、`thinkingBg`、`thinkingBorder`、`success`、`warning`、`danger`、`caution`
   - `ChatThemeStore`（L146–L190）：管理 `@AppStorage("chatThemeId")` 内存缓存，变更时广播 `Notification.Name.chatThemeChanged`（`"minis.chatThemeChanged"`）。
   - `ChatColors`（L192–L250）与 `ChatMarkdownColors`（L254–L269）：供 SwiftUI 和 UIKit Markdown 渲染器读取。
2. **外观设置入口**：`src/ios/Views/Settings/AppearanceSettingsView.swift`（L221–L345）
   - 通过 `ChatThemeStore.select(newId)` 切换主题并即时发送 `.chatThemeChanged`。
3. **Nagram 光学层与壁纸桥接**：
   - `src/ios/Views/Chat/AIChatView/Support/ChatWallpaper.swift`（L480–L544）：`NagramOpticsBridgeInstaller` 将 `ChatThemeStore` / `ChatColors` 注入到零依赖的 `NagramOpticsThemeBridge`。
   - `src/ios/Views/ContentView/Support/NagramOptics.swift`（L27–L65、L180–L210、L280–L350、L770–L825）：`NagramGlassUIView` 混入 28% 的 `customThemeSurfaceColor`；`NagramEdgeEffectUIView` 用 `solidColorProvider` 渲染顶底边缘羽化。
4. **消息列表主题重绘驱动**：
   - `src/ios/Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Bindings.swift`（L418）：监听 `.chatThemeChanged` 触发 V3 列表重绘。

---

## 4. 静态代码审计清单：已定位的硬编码配色与同步缺口

> 以下均为在当前 `c12f593` 代码库中实测扫描定位的问题点，建议按 **P0（主屏高频可见）→ P1（消息卡片/交互控件）→ P2（弹窗/详情/ShowUI）** 顺序推进。

### P0 · 会话主屏高频元素与实时同步缺口

| 模块 / 文件 | 定位行号 | 现状问题（写死配色 / 同步缺口） |
| --- | --- | --- |
| **顶部/底部边缘羽化** `ChatWallpaper.swift` & `NagramOptics.swift` | `NagramOptics.swift:803-805`<br>`ChatWallpaper.swift:508-535` | `NagramEdgeEffectUIView` **仅监听** `wallpaperDidChangeNotification`，**未监听** `.chatThemeChanged`；`NagramChatEdgeEffect` 也未观察 `@AppStorage("chatThemeId")`。无壁纸时切换主题，顶/底羽化纯色底容易滞留旧主题背景色。 |
| **玻璃表面刷新竞态 & 色调桥接** `NagramOptics.swift` | `NagramOptics.swift:190-200`<br>`NagramOptics.swift:288-330` | `NagramGlassUIView` 监听 `UserDefaults.didChangeNotification`（而非 `.chatThemeChanged`），存在与 `ChatThemeStore` 缓存更新先后竞态；且内发光边（`white 0.15/0.60`）和底色固定 28% 混合可能对暖色/高饱和主题（如 Claude 纸色）响应偏弱。 |
| **顶栏胶囊与玻璃按钮前景色** `LiquidGlassSurface.swift` | `LiquidGlassSurface.swift:172-179, 472, 497, 755, 1013, 1034` | `LiquidGlassNavBarIconChrome`、`LiquidGlassNavBarPillChrome`、`LiquidGlassSecondaryPillButtonStyle`、`LiquidGlassFloatingActionCircle` 均写死 `.foregroundStyle(Color(UIColor.label))`；降级背景写死 RGB `44/255` 与 `242/255` 及 `UIColor.systemBackground`，未接入 `ChatColors` / `NagramOpticsThemeBridge`（导致在 Claude 等有色文字/纸底主题下顶栏按钮不跟主题走）。 |
| **弹出菜单（`...` / `+` / 长按菜单）** `LiquidGlassPopoverMenu.swift` | `LiquidGlassPopoverMenu.swift:767, 1203, 1246, 798-882` | 菜单文字/图标写死 `.label`、`.secondaryLabel`、危险项写死 `.systemRed`，未通过 `NagramOpticsThemeBridge` 同步主题 `primaryText` / `secondaryText` / `danger` / `tint`。 |
| **顶栏思考强度小徽章** `AIChatView+NavigationTitle.swift` | `AIChatView+NavigationTitle.swift:589` | 背景写死 `Color.secondary.opacity(...)`，而文字已用 `ChatColors.secondaryText`。 |
| **底部输入栏 & 控制面板** `ComposerSurface.swift`、`ChatInputBar.swift`、`AIChatView+InputPopups.swift` | `ComposerSurface.swift:77, 81`<br>`ChatInputBar.swift:39, 259, 310...`<br>`AIChatView+InputPopups.swift:390, 455, 597` | `ComposerSurface` 写死 `Color(.systemBackground)` 与 `Color.gray` 描边；`ChatInputBar` 附件缩略图描边/状态写死 `Color.gray`（6 处）与 `UIColor.systemBackground`；`AIChatView+InputPopups`（斜杠命令 / `@文件` 浮层）写死 `Color.primary` 与 `UIColor(white:)`。 |

### P1 · 消息流内卡片、页眉/页脚与工具胶囊

| 模块 / 文件 | 定位行号 | 现状问题 |
| --- | --- | --- |
| **工具调用胶囊** `AssistantBlockView.swift` | `AssistantBlockView.swift:466, 1152, 1478-1479, 1512` | 工具胶囊背景**写死 `Color(UIColor.systemGray6)`**（L466），完全没有用 `ChatColors.toolBg`！思考折叠正文副标签写死 `.secondary`（L1152）；`ThinkingLevelSheetView` 列表行写死 `Color.white.opacity(0.08/0.55)` 和 `.primary`。 |
| **AI 回复页眉 / 页脚（错误/重试/警告条）** `BridgedAssistantHeaderV3.swift`、`BridgedAssistantFooterV3.swift` | `HeaderV3:54-55`<br>`FooterV3:210, 224, 242, 247` | 页眉装饰渐变写死 `Color(red: 0.72, 0.69, 0.59)` / `Color(red: 0.6, 0.6, 0.55)`；页脚重试/报错/警告胶囊直接写死 `Color.secondary`、`Color.red`、`Color.orange`，未用 `ChatColors.danger` / `ChatColors.warning` / `ChatColors.secondaryBg`。 |
| **消息视图** `ChatMessageViews.swift` | `ChatMessageViews.swift:219, 592-593` | 气泡/卡片分隔线写死 `Color.white/black.opacity(...)`，局部渐变仍含写死 RGB。 |
| **用户提问交互卡片（`user_ask`）** `UserAskCardView.swift` | `UserAskCardView.swift:504, 506, 538, 1082, 1406, 1446, 1878` | 卡片底色/描边/胶囊写死 `Color.gray.opacity(...)`、`UIColor.separator`，主按钮前景写死 `Color.white`（未用 `ChatColors.onTint` — 在 ChatGPT 暗色主题下 `tint = 0xECECEC` 配 `Color.white` 文字会直接发白看不清！）。 |
| **子 Agent / Helper 卡片** `HelperBlockView.swift` | `HelperBlockView.swift:1018, 1034, 1245-1270` | 卡片底色/栏底色/描边直接写死 `UIColor(white: 0.13 / 0.10 / 0.25)` 与 `0.92 / 0.94 / 0.82`，文字写死 `UIColor.label` / `secondaryLabel` / `tertiaryLabel`，完全不随聊天主题色板变化。 |
| **Markdown 渲染与表格附件** `MarkdownTheme.swift`、`TableAttachment.swift`、`SelectableMarkdownView.swift`、`MinisToast.swift` | `MarkdownTheme.swift`、`TableAttachment.swift`、`MinisToast.swift` | 需逐项核对 `ChatMarkdownColors` 是否已覆盖标题、引用块竖条、分隔线、表格表头底色、代码块复制角标与 Toast 背景；目前 `TableAttachment` 和 `MarkdownTheme` 仍有少量 `UIColor.label` / `UIColor.systemBackground` / 固定 RGB。 |
| **媒体与语音控件** `AudioPreview.swift`、`InlineVoiceInputView.swift`、`SpeechPlayerControl.swift`、`MinisMediaViews.swift` | 见各文件 | `AudioPreview.swift` 有 18 处写死 `UIColor.secondarySystemBackground` / `label` / `secondaryLabel`；语音控件写死 `Color.secondary` / `Color.gray`。 |

### P2 · 工具详情弹窗、子 Agent 详情、分享/截图与 ShowUI

| 模块 / 文件 | 现状问题 |
| --- | --- |
| **工具实时输出弹窗** `ToolLiveSheet.swift` | 共有 **115 处** 硬编码色（57 处 `UIColor(white:)`、15 处 `UIColor.label`、9 处 `secondaryLabel`、8 处 `UIColor(red:)`、以及终端风格 `Color(red: 0.12, green: 0.12, blue: 0.14)`）。需区分哪些属于「终端/日志故意深色块」 vs 「应跟随 `ChatColors.sheetBg` / `toolBg` / `toolBorder` / `primaryText` 的卡片容器」。 |
| **子 Agent 运行详情弹窗** `SubAgentRunDetail.swift` | 13 处 `UIColor.label` / `secondaryLabel` / `tertiaryLabel` / `separator` 未同步 `ChatColors`。 |
| **分享选择 / 预览 / 导出渲染 / 截图** `ChatShareSelectionView.swift`、`ChatExportRenderer.swift`、`ChatTurnScreenshot.swift` | 部分前景/背景写死 `Color.primary`、`UIColor.systemBackground`，需确认导出图是否按当前聊天主题渲染一致。 |
| **会话 `...` 二级弹窗** `CompactSummarySheet.swift`、`MoveToSessionSheet.swift`、`TokenUsageSheet.swift`、`SessionSkillsView.swift`、`SessionMCPsView.swift`、`SessionMemoryView.swift` | 检查是否需要跟随聊天主题或保持系统/玻璃中性色（**需先与用户对齐设计范围**）。 |
| **ShowUI 卡片 / 地图 / 图表** `MinisUICore.swift`、`MinisUIView.swift`、`MinisUIMapView.swift` | **高危注意**：ShowUI / 地图 / 图表有独立的主题矩阵与暗色回归（见下方红线），修改前务必先读对应回归测试！ |

---

## 5. 现有回归红线（改造前务必核对）

仓库里已经有多套与主题/配色强相关的自动化测试，**任何改动都必须保绿**：

1. **主题矩阵真机模拟器测试**：`scripts/theme_matrix_regression.py` + `scripts/theme-matrix-tests/ThemeMatrixFixture.swift`（覆盖 Default / ChatGPT / Claude / DeepSeek × Light / Dark × 卡片主题组合）。
2. **暗色卡片基线测试**：`scripts/card_dark_regression.py` + `scripts/card-dark-tests/CardDarkFixture.swift`。
3. **ShowUI 交互主题对比度测试**：`scripts/showui_interaction_regression.py` + `scripts/showui-interaction-tests/ShowUIInteractionFixture.swift`（强制校验主按钮/文字对比度，尤其是 `ChatColors.tint` vs `ChatColors.onTint`）。
4. **Nagram 光学 & 菜单 & 胶囊回归**：`scripts/nagram_optics_menu_regression.py`（当前 `48` 项源码接线合约 + `1163` 项逻辑断言）。
   - **重要解耦约束**：`NagramOptics.swift` 必须保持零业务依赖（`NagramOpticsThemeBridge` 桥接，**禁止**在 `NagramOptics.swift` 中直接引用 `ChatColors` 或 `ChatThemeStore`，回归脚本有显式断言！）。
5. **其他本地回归脚本**：
   - `python3 scripts/glass_home_popup_chrome_regression.py`
   - `python3 scripts/browser_reader_chrome_regression.py`
   - `python3 scripts/sidebar_recent_regression.py`
   - `python3 scripts/bundle_identity_check.py`
   - `python3 scripts/launch_session_regression.py`

---

## 6. 建议的新会话推进步骤

1. **先确认边界与验收预期（1 个短问题即可，不要过度追问）**：
   - 确认用户本次想优先解决哪几个主题/范围：例如 ① 现有 3 套主题（ChatGPT / Claude / DeepSeek）在会话页各元素的完整同步；② 是否顺带扩展 `NagramOpticsThemeBridge` 让顶栏/底栏玻璃胶囊、边缘羽化和弹出菜单也同步主题色；③ 工具详情弹窗（`ToolLiveSheet`）与会话二级弹窗是否纳入本次配色同步范围。
2. **先补齐基础设施与刷新链路**：
   - 补全 `ChatTheme` / `ChatColors` 缺失的语义 Token（如 `pillBg`、`cardSurface`、`divider`、`badgeFill` 等，确保 Default Theme 回退值与原系统色完全一致）。
   - 扩展 `NagramOpticsThemeBridge`（保持 `NagramOptics.swift` 零依赖），并在 `NagramGlassUIView` 与 `NagramEdgeEffectUIView` 中统一监听 `.chatThemeChanged`（消除 `UserDefaults.didChangeNotification` 竞态与羽化层不刷新的问题）。
3. **按视觉层级逐块替换硬编码色**：
   - 第一批（主屏一眼可见）：`AssistantBlockView`（尤其是 L466 `systemGray6` 工具胶囊）、`BridgedAssistantHeaderV3`/`FooterV3`、`AIChatView+NavigationTitle`、`ComposerSurface`、`ChatInputBar`、`AIChatView+InputPopups`、`LiquidGlassSurface` / `LiquidGlassPopoverMenu`。
   - 第二批（消息内互动卡片与 Markdown）：`UserAskCardView`（重点修复 `onTint` 在 ChatGPT 暗色下的对比度）、`HelperBlockView`、`ChatMessageViews`、`MarkdownTheme` / `TableAttachment`、`AudioPreview` / 语音控件。
   - 第三批（弹窗与详情）：`ToolLiveSheet`、`SubAgentRunDetail`、`ChatShareSelectionView` 等。
4. **验证与交付纪律**：
   - 新增或扩展主题配色源码防回归检查（例如防止新增 `UIColor.systemGray6` / `Color.orange` / `Color.blue` 硬编码回流到会话核心文件）。
   - 跑通 `swiftc -parse -swift-version 5` & `6` 以及全部本地回归脚本。
   - 提交代码后，同步更新 `docs/minismod/MOD-CHANGELOG.md` 并复制覆盖 `/var/minis/shared/MOD-CHANGELOG.md`，再推送并按需触发 `build-ios.yml` 验证 macOS 模拟器主题矩阵测试。
