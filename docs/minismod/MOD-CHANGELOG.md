# MinisMod 项目改造文档与提交变更记录

> **维护约定**：每次向 MinisMod 分支提交代码变更时，同步在本文档「四、逐次提交变更日志」最上方追加一条记录（含提交哈希、日期、改动目的、涉及文件、关键参数及验证/CI 状态）。
> 当上游 OpenMinis 更新（如 Tailscale、定时任务优化、底层引擎升级等）需要 `merge` / `rebase` 时，按「一、改造模块与上游接入点映射」逐项核对即可快速解决冲突。

- **总览与续改入口文档**：[MINISMOD-MASTER-GUIDE.md](./MINISMOD-MASTER-GUIDE.md)（全量改造模块全景、防回归红线、冲突热区与上游合入 SOP）
- **当前维护分支**：`mod`（2026-12-20 合入 `mod-share-handoff-20261220`，源码 `7edc0b2`，OpenMinis 1.16）。
- **历史与阶段交接文档**：
  - [HANDOFF-20261206-CHAT-THEME-COLORS.md](./HANDOFF-20261206-CHAT-THEME-COLORS.md)（2026-12-06 全局主题配色与壁纸卡片协调基线）
  - [HANDOFF-20261205-HOME-SETTINGS.md](./HANDOFF-20261205-HOME-SETTINGS.md)（2026-12-05 验收基线 & 首页会话列表 / 设置页面改造交接）
  - [CHANGELOG-20261112.md](./CHANGELOG-20261112.md)（`show_ui` 卡片与工具过程折叠基线）
  - [HANDOFF-20261126-CHAT-SCROLL-PERF.md](./HANDOFF-20261126-CHAT-SCROLL-PERF.md)（地图 / Markdown 表格 / 图片滚动性能优化）
  - [CHARTS.md](./CHARTS.md) · [MAPS.md](./MAPS.md) · [../bundleid-com-minismod-migration.md](../bundleid-com-minismod-migration.md)

---

## 一、改造模块与上游接入点映射（上游合并速查）

### 1.1 纯新增独立模块（合并上游通常零冲突）

| 类别 | 文件路径 | 职责说明 |
| --- | --- | --- |
| Nagram 光学引擎 | `src/ios/Views/ContentView/Support/NagramOptics.swift` | 零依赖实现：`CABackdropLayer` + `gaussianBlur` + `colorMatrix`(饱和度 2.67) + `variableBlur`（90-stop 80pt LUT）、`NagramGlassUIView`、`NagramEdgeEffectUIView`、非阻塞弹性按压 `NagramHighlightGestureRecognizer`、`NagramOpticsThemeBridge`。 |
| 液态玻璃公共层 | `src/ios/Views/ContentView/Support/LiquidGlassSurface.swift` | iOS 16–25 液态玻璃统一表面、胶囊/按钮/Sheet/弹窗尺寸度量（`LiquidGlassNavBarMetrics`）与降级策略。 |
| 玻璃主题圆角分组列表 | `src/ios/Views/ContentView/Support/NagramGroupedListStyle.swift` | iOS 16–25 液态玻璃开启时，统一全局 `.insetGrouped` 分组页面几何参数为 Nagram 规范（26pt 连续圆角、52pt 单行最小行高、16pt 紧凑侧边距、24pt 分组间距），严格豁免已自定义圆角、`.plain` 列表及 iOS 26+。 |
| 满屏设置顶栏与图标体系 | `src/ios/Views/ContentView/Support/NagramSettingsChrome.swift` | 为标准满屏 `SettingsSheet` 及其全部二级/三级设置页面提供透明羽化导航栏（`NagramEdgeEffectUIView`，方案 A 参数）与系统设置尺寸对齐的 `29×29pt` 连续圆角图标徽章（`NagramSettingsIconBadge` / `NagramSettingsAssetIconBadge`）。 |
| 纯 UIKit 弹出菜单 | `src/ios/Views/ContentView/Support/LiquidGlassPopoverMenu.swift` | 直接挂载 `UIWindow` 的液态玻璃弹出菜单（不弹 Modal VC、不顶掉键盘）、全局键盘追踪 `NagramKeyboardTracker`、行内子菜单展开、锚点 `CADisplayLink` 实时跟随、溢出自动滚动。 |
| 聊天壁纸系统 | `src/ios/Views/Chat/AIChatView/Support/ChatWallpaper.swift` + `Assets.xcassets/TGPattern*.imageset`（8 套） | 内置 8 套 Telegram 矢量底纹壁纸、自定义图库照片导入、渐变叠加与顶底边缘无缝克隆渲染。 |
| 发送飞行动画 | `src/ios/Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift` | Telegram/Nagram 风格消息发送上浮入列动画。 |
| 聊天顶栏进度与热区 | `src/ios/Views/Chat/AIChatView/Support/ChatCapsuleReadingProgressFill.swift`、`CompactChatCapsuleHitTargets.swift` | 聊天页标题胶囊阅读进度填充与全区域点击热区扩展。 |
| 冷启动直达会话 | `src/ios/Views/ContentView/ContentView+Launch.swift` | 启动优先路由到目标会话后再加载侧边栏，减少首屏阻塞。 |
| 自动化回归脚本 | `scripts/nagram_optics_menu_regression.py`、`scripts/browser_reader_chrome_regression.py`、`scripts/browser_tab_ui_regression.py`、`scripts/chat_capsule_reading_progress_regression.py`、`scripts/glass_home_popup_chrome_regression.py`、`scripts/launch_session_regression.py` | Linux/macOS 可执行的 Swift 逻辑与源码接线回归测试。 |

### 1.2 上游文件最小接入点（合并冲突重点核对表）

| 功能域 | 上游修改文件 | MinisMod 接入内容 |
| --- | --- | --- |
| App 启动与配置 | `src/ios/MinisApp.swift`、`ConfigRegistry+Builtins.swift`、`AppStorageFields.swift`、`Localizable.xcstrings` | 启动调用 `NagramOpticsBridgeInstaller.installIfNeeded()` 与 `NagramGroupedListStyler.installIfNeeded()`；根视图挂载 `NagramGroupedListEnvironmentModifier()`；新增壁纸/液态玻璃/最近分组的 `@AppStorage` 键及中英文本地化词条。 |
| 聊天页顶栏与背景 | `AIChatView.swift`、`NavBarModifiers.swift`、`ChatToolbarHost.swift` | 挂载 `ChatWallpaperBackdropView()`；自定义 44pt 悬浮顶栏 + `ChatLegacyTopEdgeBlurVeil`（`NagramChatEdgeEffect(.top)`）；暴露 `composerAnchorProbe`。 |
| 聊天页输入栏与发送 | `AIChatView+InputBar.swift`、`AIChatView+ComposerControls.swift`、`AIChatView+InputPopups.swift`、`AIChatView+Send.swift`、`ComposerSurface.swift`、`MessageListInfrastructure.swift` | Dock 同心圆角输入栏；底部 `NagramChatEdgeEffect(.bottom)`；`+` 菜单绑定 `composerAnchorProbe`；输入弹窗去 `.compositingGroup()` 保持实时玻璃；`SelfSizingCell.prepareForReuse` 清理 `nagramSendTransform`/`nagramSendOpacity`。 |
| 聊天链接与内置浏览器 | `AIChatView+LinkAndDrop.swift`、`BrowserSheetView.swift`、`BrowserWebView.swift`、`BrowserUseManager.swift`、`BrowserTabPool.swift`、`BrowserHistory.swift` | 聊天链接走主 `BrowserSheetView`；悬浮折叠阅读顶/底栏、同心 iPhone 屏幕圆角、`WKWebView` KVO 监听 `canGoBack`/`canGoForward`、静态顶部吸顶留白 `topViewportOffset`。 |
| 首页侧边栏与顶栏 | `ContentView+SessionList.swift`、`ContentView+NativeAccordion.swift`、`ContentView+FAB.swift`、`FloatingSidebarSurface.swift`、`SidebarNavigationChrome.swift`、`NativeAccordionList.swift`、`SessionListRows.swift` | 「最近」/「置顶」手风琴分组折叠；`FloatingSidebarSurface` 延伸列表至顶栏背后（`[.top, .bottom]`）；`NativeAccordionList` 精确解析顶栏底边内边距并防 push/pop 跳动；`SidebarNavigationChrome` 接入 `NagramEdgeEffectUIView`；`StickySectionLabelBackdrop` 液态玻璃下无背景纯透明（保留吸顶）；搜索 FAB 与新建对话 FAB 同步渲染。 |
| 外观设置与全站玻璃 | `AppearanceSettingsView.swift`、`ChatMessageViews.swift`、`ChatExportRenderer.swift` 及各弹窗/Sheet/Provider/Media 视图 | 外观页新增壁纸选择与 iOS 16 液态玻璃开关；菜单/Sheet 统一接入 `LiquidGlassSurface` / `LiquidGlassPopoverMenu`。 |
| 工具过程折叠 | `ToolFoldPlanner.swift`、`MessageListV3Coordinator+Snapshot.swift`、`+ToolFolding.swift` | 工具/思考过程折叠规则与展示计数优化。 |
| CI 与通知 | `.github/workflows/build-ios.yml` | 支持 `macos-latest` runner 选择、增量测试范围与 Bark 构建通知。 |

---

## 二、核心视觉与交互参数基线（防回归备忘）

1. **聊天页顶栏渐隐光学（方案 A，完全对齐 Nagram 视觉比例）**
   - `veilHeight = topSafeArea + 84`（`LiquidGlassNavBarMetrics.chatCapsuleHeight(44) + 40`；非紧凑导航栏 `topSafeArea + 74`）
   - `blurHeight = min(height, max(80, height - 24))`
   - `maxBlurRadius = 1.0`（90-stop 80pt `NagramEdgeGradientLUT`）
   - 顶栏遮罩透明度：**壁纸 `0.75` / 纯色主题 `0.85`**（底部纯色 `0.94`，减少透明度开启时 `0.96`）
2. **首页会话列表顶栏与吸顶分组标签（`置顶` / `最近` / `分组` / `本周`）**
   - `FloatingSidebarSurface` 在开启液态玻璃（iOS 26+ 或 iOS 16–25 `liquidGlassLegacyEnabled`）时对列表内容启用 `.ignoresSafeArea(.container, edges: [.top, .bottom])`，使滚动会话行真正穿透到顶部透明导航栏和状态栏背后。
   - `NativeAccordionController` 通过 `resolvedTopInset()` + `lastKnownNavBarBottom` 同步 `collection.contentInset.top`（及 `AccordionMiniBarView` 纵坐标），防止早帧偏移及 push/pop 隐藏顶栏时列表跳动。
   - `SidebarNavigationChrome.topChromeFade` 高度 `band + 24`，使 `blurHeight = band` 正好收尾于导航栏底边，顶栏呈现与会话页同款的 Nagram 方案 A 羽化通透感，同时不模糊正下方吸顶标签文字。
   - `StickySectionLabelBackdrop` 禁止使用 `.ultraThinMaterial`；液态玻璃模式下采用无背景纯透明（`Color.clear`）并保留 `AccordionCollectionLayout` 吸顶行为，仅在关闭液态玻璃或开启「降低透明度」时退回 `NagramOpticsThemeBridge.fallbackPageBackground()`。
3. **内置浏览器吸顶净空（折叠态 & 展开态均不遮挡）**
   - 抬升面板：`BrowserReaderPanelLayout.stickyTopClearance = topGap(16) + controlSize(44) + 8 = 68pt`；原生 Sheet：`BrowserReaderChrome.compactTopClearance = topPadding(8) + controlSize(44) + 8 = 60pt`。
   - 保持 `topViewportOffset` 滚动期静态不变，同时设置 `webView.clipsToBounds = false` 与 `scrollView.clipsToBounds = false` 让普通页面内容自然透出顶栏背后。
   - 折叠态顶部轻柔渐隐高度独立为 `foldedVeilHeight`（面板 `49pt` / 原生 Sheet `48pt`）。
4. **弹出菜单定位与交互规范**
   - 聊天 `+` 附件菜单：左边对齐工具调用条（`FloatingToolBar`），底边对齐工具预览小窗，通过 `CADisplayLink` 实时追踪键盘收放动画。
   - 顶栏 `...` 等长菜单：根据 `NagramKeyboardTracker` 在键盘上方自动限高并开启垂直滚动（`showsVerticalScrollIndicator` + `alwaysBounceVertical`）。
   - 子菜单：采用行内原地展开（`expandedItemID`），左留白槽统一放置 `>` / `v` / `✓`，所有菜单项标题左对齐。
5. **玻璃主题全局 `.insetGrouped` 圆角分组页面参数（完全对齐 Nagram-iOS 实测与源码基线）**
   - 仅在 iOS 16–25 且开启 `liquidGlassLegacyEnabled` 时生效；iOS 26+ 严格 no-op，关闭开关立即免重启还原为系统 10pt/44pt 样式。
   - 分组卡片圆角：`26.0 pt`（`.continuous` 连续曲率）——单行自动钳位 `min(26, height/2)` 成完美全胶囊，多行首行仅上两角、中间行严格 `0pt` 直角、末行仅下两角。
   - 单行最小行高：`52.0 pt`（`= 2 × 26 pt`）；紧凑宽度左右外边距：`16.0 pt`；分组间距：`24.0 pt`（iOS 17–25 走 SwiftUI `.listSectionSpacing(.custom(24))`，iOS 16 通过 `UICollectionViewCompositionalLayoutConfiguration.interSectionSpacing` 补足）。
   - 非侵入豁免：已自定义的非系统圆角、`cell.contentView` 内子视图、`NativeAccordionList`、`MessageList` 及全部 `.listStyle(.plain)` 列表（`FileBrowserView`、`BrowserSheetView`、`ContentView+SessionList` 显式保留 `44pt` 最小行高）均保持原样不动。
6. **设置页面满屏呈现、羽化顶栏与 29×29pt 系统级图标**
   - `ContentView.swift` 通过 `browserAwareSheet(..., isFullScreen: { $0 == .settings })` 经由单一 `.fullScreenCover` 路由全屏展示 `SettingsSheet`（彻底消除 `.sheet` 顶部缩小露出的首页叠层），并移除原 `LiquidGlassSheetChrome()`。
   - `NagramSettingsChrome` 在 `SettingsSheet` 所属 `UINavigationController` 上安装透明 `UINavigationBarAppearance` + `NagramEdgeEffectUIView`（`band + 24`、`.systemGroupedBackground`），自动覆盖设置主页及全部 push 进入的二级/三级设置菜单，关闭液态玻璃时即时还原。
   - 图标体系：`NagramSettingsIconBadge` / `NagramSettingsAssetIconBadge` 采用 `29×29pt` 连续圆角矩形（`cornerRadius = 7.5pt`、符号 `15pt` semibold、柔和渐变底），统一替换设置主页全部 21 项及二级设置菜单的旧 `21×21pt` 小圆圈图标。
   - 性能基线：`NagramSettingsChrome` push 阶段不执行整页同步 `layoutIfNeeded()`（3× → 1×）；`ProviderConfigStore.visibleEntryCountsByInstance()` 单次 O(M) 计数；`ModelGroupsView` 预建 `entryById` 映射；`TelegramWallpaperPreviewTile` 后台 `Task.detached` 渲染并在 `SettingsSheet.task` 预热前 6 张壁纸。
7. **首页顶部搜索栏、标题对齐与全局胶囊按压动效（2026-12-09 合入 `mod`）**
   - 顶部搜索栏（`SidebarTopSearchBar`，外观设置开关 `sidebarTopSearchBarEnabled` 默认关闭）：冷启动及异步载入后默认隐藏于导航栏上方，下滑展开、上滑按 Nagram 曲线折叠；激活态隐藏顶栏、全中文「搜索」占位、空白遮罩；外层 `sessionList` 使用具象 `ZStack` 锚定搜索栏，输入首字符切换搜索列表时保持 `TextField` 身份与键盘/拼音聚焦不中断。
   - 首页章节标签（`置顶` / `最近` / `分组` / `本周`）：统一 `.padding(.leading, 22)`，四组左缘垂直对齐，双字文字中心落在 `37.0pt`，精准居中于左上角 `44pt` `⚙️` 胶囊正下方（不受右侧 `>` / `⌄` 影响）。
   - 全局胶囊弹性按压与转场：首页 `⚙️`、`>_`、`alarm` 使用纯 UIKit `NagramNavBarIconCapsuleButton` 驱动原生 `NagramHighlightGestureRecognizer` 弹性放大；`Home <-> Chat` 主 `NavigationStack` 接入 `NagramMainNavPlatterCoordinator`（`Home -> Chat` 标题零延迟直入）。
8. **消息点击显示时间与回复耗时胶囊（2026-12-09 合入 `mod`）**
   - 用户气泡点击切换发送时间（从 `RawMessage.createdAt` 恢复），经由 `withoutAnimation` + 锚点保持消除页面跳动。
   - 助手用量胶囊前置端到端响应耗时并与 Token 统计单空格紧凑衔接（如 `3.4s ctx:56k in:56k out:29 cache:256`、`1m12s`）。
9. **全局外观同步、代码块/表格圆角与预览顶栏羽化（2026-12-09 合入 `mod`）**
   - `AppAppearanceSync` 通过 `UIWindow.overrideUserInterfaceStyle` 驱动浅色/深色/跟随系统即时切换；代码块采用 `20pt` 连续圆角 + 动态 `0.5pt` 边框，Markdown 表格采用 `14pt` 连续圆角；Markdown/文本/HTML/链接/文件预览 Sheet 统一挂载页面底色羽化顶栏，且关闭 Sheet 后保持自定义聊天顶栏不恢复透明系统导航栏。

---

## 三、上游合入后的校验清单

每次合入上游 OpenMinis 更新（如 Tailscale、定时任务、核心 Agent 更新）并解决冲突后，建议按顺序执行：

```bash
# 1. 核心 Mod 文件 Swift 5 / 6 语法校验
swiftc -parse -swift-version 5 \
  src/ios/Views/ContentView/Support/NagramOptics.swift \
  src/ios/Views/ContentView/Support/LiquidGlassPopoverMenu.swift \
  src/ios/Views/ContentView/Support/LiquidGlassSurface.swift \
  src/ios/Views/Chat/AIChatView/Toolbar/NavBarModifiers.swift \
  src/ios/Views/ContentView/Sidebar/SidebarNavigationChrome.swift \
  src/ios/Views/ContentView/ContentView+NativeAccordion.swift \
  src/ios/Agent/BrowserUse/BrowserWebView.swift \
  src/ios/Agent/BrowserUse/BrowserSheetView.swift

# 2. 本地 Linux/macOS 回归脚本
python3 scripts/nagram_optics_menu_regression.py
python3 scripts/browser_reader_chrome_regression.py
python3 scripts/glass_home_popup_chrome_regression.py
python3 scripts/sidebar_recent_regression.py
python3 scripts/bundle_identity_check.py

# 3. 触发 GitHub Actions 完整 iOS 编译与 UIKit 回归
gh workflow run build-ios.yml --repo GP1250409/OpenMinis --ref <branch> -f runner=macos-latest
```

---

## 四、逐次提交变更日志（倒序，最新在最前）

### 2026-12-20 · 浏览器正在阅读的网页被回收后白屏（`b5bbd0f`，父 `6a29765`）

- **证据**：13 Pro / iOS 16.6，打开链接约 13 秒后内存告警，依次出现 `evicted 1 idle`、同一会话 `from=sheet#1`、`reason=tabGone`。`inUse` 仅表示 Agent 占用或宽限期，不表示有人阅读。
- **修正**：`BrowserTabPool.swift` 内存警告、15 分钟超时、跨池回收和抢占排除阅读中的选中页与可见槽位。全局 8 页均受保护时拒绝新分配。`BrowserSheetView.swift` 窗口独立登记，`AIChatView+LinkAndDrop.swift` 为新开链接保留至多 2 秒的入场保护。保留后台空闲回收、显式关闭和原有 Agent 占用语义。
- **兜底**：回收时记住可恢复的选中页 ID；界面空池时按票据补回，不因用户关闭而重开。`BrowserUseManager.swift` 仅对已完成、主框架地址匹配的 HTTP(S) GET 在可见且无 Agent 占用时尝试一次进程终止恢复；不重放表单，失败保留错误界面。
- **验证**：`scripts/browser_visible_regression.py` 用实际回收方法 + 模拟槽位先红后绿，标签交互 27、阅读布局 438、`WebViewWindowAnchorTests.swift` 通过（校正测试旧参数名并检查预览释放）。iOS 源码语法通过；分支 `mod-browser-visible-20261220` 提交构建，真机仍需覆盖内存压力、全屏切换、长时间停留及手动关闭。

### 2026-12-20 · 分享扩展收尾、进程隔离及 12 月 16–20 日变更合入 `mod`

- **范围**：`mod` 原头 `cf7d10e`，合入 `mod-share-handoff-20261220` @ `7edc0b2`。保留正式分支的日志内存修复和 12 月 15 日合并记录；下列 53 个提交补齐 `9493c37` 之后的记录。历史条目中的“待合入”仅指当时状态。
- **分享扩展 `7edc0b2`**：13 Pro / iOS 16.6 分享后，发起方的前台触摸探针由 0/2 被挡变为三次 2/2 命中 `_UIRemoteView`，接收端已收到附件。怀疑透明分享界面在入场时过早请求关闭；未直接证明系统层归属。`ShareExtension/ShareViewController.swift` 改为 `viewDidAppear` 单次启动，保留 8 秒加载上限；无内容取消，保存后只完成一次，`completeRequest` 未过期回调才尝试打开 `minismod://share`。不再等待跳转才结束请求。`Shared/PendingShare.swift` 同步规则；`MinisApp.swift` 在 `.active` 补查待收记录，复用 300 秒有效期及原有合并、去重。更新 `ShareOneLinkTests.swift`、`PendingShareRecoveryTests.swift`，新增 `scripts/share_handoff_regression.py`。
- **验收边界**：[Run #50549832385](https://github.com/GP1250409/OpenMinis/actions/runs/50549832385) 在 `7edc0b2` 上成功（macos-26，未请求跳过回归）。用户反馈分享已正常，未逐项确认方向、跳转和补收。只改 MinisMod 接收端，未修改 Minis Bot。复测从文件、Safari 的首排及“更多”分享，查返回源 App 可点、冷/热启动仅收一次、未跳转时 5 分钟内手动打开可收。自动唤起非系统保证，见 [Apple DTS](https://developer.apple.com/forums/thread/779644) 和 [同类转场案例](https://github.com/achorein/expo-share-intent/issues/231)。
- **进程隔离 `3bfb7a0`**：为避免按可执行文件名管理进程时与 Bot 互相影响，主程序改为 `Payload/MinisMod.app/MinisMod`；Swift 模块仍为 `Minis`，主 ID `com.minismod`、App Group、三个扩展不改。工程、CI、身份检查和诊断统一；这不是分享失灵的根因修复。
- **首页及聊天**：胶囊单击进入，上下循环选会话、左右切分类，右钮打开对应列表；圆形头像与运行流光。底部搜索输入框保持挂载；首页结果定位首个匹配并支持 Markdown 表格高亮。修正左滑删除与纵向滚动冲突、导航触感、草稿模型思考等级、首次进入白屏、工具摘要截断、文本预览留白及壁纸模糊设置。
- **运行与构建**：流式日志脱敏、串行可取消分享、分段控件触摸；后台快照与静音保活调整；玻璃菜单首击、卡片弹簧和主题适配；Tailscale 升至 1.106.7，关于页显示构建提交。下表列出中间方案和后续修正，以最终代码为准。

<details><summary>逐提交索引（日期、提交、原始标题、涉及文件数）</summary>

| 日期 | 提交 | 原始标题 | 文件数 |
| --- | --- | --- | ---: |
| 2026-12-20 | [`7edc0b2`](https://github.com/GP1250409/OpenMinis/commit/7edc0b2) | fix(ios): wait for share presentation, complete once before redirect and recover on activation | 6 |
| 2026-12-20 | [`3bfb7a0`](https://github.com/GP1250409/OpenMinis/commit/3bfb7a0) | Isolate MinisMod iOS product and process from Minis Bot while preserving Swift module and app identity | 11 |
| 2026-12-20 | [`50510ed`](https://github.com/GP1250409/OpenMinis/commit/50510ed) | feat(ios): use circular avatar and flowing running border in pinned capsule | 3 |
| 2026-12-20 | [`a391956`](https://github.com/GP1250409/OpenMinis/commit/a391956) | fix(ios): fix cold-load/push-preview home search jump and highlight keywords inside Markdown tables | 14 |
| 2026-12-19 | [`1d85dfe`](https://github.com/GP1250409/OpenMinis/commit/1d85dfe) | feat(ios): jump to first search match with non-intrusive search bar from Home search | 9 |
| 2026-12-19 | [`6c94dfb`](https://github.com/GP1250409/OpenMinis/commit/6c94dfb) | fix(ios): keep ImageAttachmentGeometry corner radius self-contained for theme matrix fixture | 2 |
| 2026-12-19 | [`d9a3186`](https://github.com/GP1250409/OpenMinis/commit/d9a3186) | feat(ios): adapt concentric Liquid Glass card corners and show build commit in About | 27 |
| 2026-12-19 | [`69e81f1`](https://github.com/GP1250409/OpenMinis/commit/69e81f1) | Fix accordion simulator fixture after adding swipe to delete | 1 |
| 2026-12-19 | [`0ea5c66`](https://github.com/GP1250409/OpenMinis/commit/0ea5c66) | Keep the Home search field mounted across list renderer swaps | 4 |
| 2026-12-19 | [`b31f247`](https://github.com/GP1250409/OpenMinis/commit/b31f247) | Match swipe reveal motion, clip folder actions to card, and align navigation tap and swipe feedback | 10 |
| 2026-12-19 | [`b4c8603`](https://github.com/GP1250409/OpenMinis/commit/b4c8603) | Use presented capsule route, add committed page swipe feedback and give folded summaries full width | 7 |
| 2026-12-19 | [`28098a7`](https://github.com/GP1250409/OpenMinis/commit/28098a7) | Reset sidebar delete swipes on navigation and separate horizontal intent from scrolling | 3 |
| 2026-12-19 | [`a93dd37`](https://github.com/GP1250409/OpenMinis/commit/a93dd37) | fix(ios): keep explicit bottom clearance with manual preview insets | 1 |
| 2026-12-19 | [`b6f970c`](https://github.com/GP1250409/OpenMinis/commit/b6f970c) | fix(ios): keep original bottom inset math in text preview | 1 |
| 2026-12-19 | [`2029222`](https://github.com/GP1250409/OpenMinis/commit/2029222) | fix(ios): scale tool summary instead of truncating and inset text preview below glass bar | 2 |
| 2026-12-19 | [`ba329af`](https://github.com/GP1250409/OpenMinis/commit/ba329af) | fix(ios): mark accordion swipe gesture delegate override | 1 |
| 2026-12-19 | [`389501f`](https://github.com/GP1250409/OpenMinis/commit/389501f) | feat(ios): swipe haptics and swipe-left session delete across lists | 4 |
| 2026-12-19 | [`cf1e120`](https://github.com/GP1250409/OpenMinis/commit/cf1e120) | feat(ios): capsule vertical swipe steps items, tap opens, drop long-press | 2 |
| 2026-12-18 | [`7f128c8`](https://github.com/GP1250409/OpenMinis/commit/7f128c8) | fix(ios): honor draft model picks for thinking levels before first send | 4 |
| 2026-12-18 | [`ef1b484`](https://github.com/GP1250409/OpenMinis/commit/ef1b484) | feat(ios): add adjustable blur intensity slider for chat and home wallpapers | 2 |
| 2026-12-18 | [`346cfe9`](https://github.com/GP1250409/OpenMinis/commit/346cfe9) | fix(ios): refresh pinned capsule wallpaper live and restore circular session icons and rings | 5 |
| 2026-12-18 | [`52bcf86`](https://github.com/GP1250409/OpenMinis/commit/52bcf86) | fix(ios): use FontSettings.scaledApp(1.0) in SessionRow for UIKit regression compatibility | 1 |
| 2026-12-18 | [`37ad8a7`](https://github.com/GP1250409/OpenMinis/commit/37ad8a7) | fix(ios): reload and reclamp NativeAccordionList on return from off-window section changes | 1 |
| 2026-12-18 | [`7ac24c3`](https://github.com/GP1250409/OpenMinis/commit/7ac24c3) | fix(ios): cap scaled session and folder icons at default control diameter | 1 |
| 2026-12-18 | [`857c467`](https://github.com/GP1250409/OpenMinis/commit/857c467) | feat(ios): enable long-press menu in Recent/Pinned sheet and scale session icons with app font size | 4 |
| 2026-12-18 | [`50d33ca`](https://github.com/GP1250409/OpenMinis/commit/50d33ca) | fix(ios): keep List mounted in RecentPinnedFullListView when switching to empty Recent tab | 2 |
| 2026-12-18 | [`c721ee5`](https://github.com/GP1250409/OpenMinis/commit/c721ee5) | fix(ios): harmonize chat sheet list cards and ToolLiveSheet bottom bar with active wallpaper | 3 |
| 2026-12-18 | [`4f1ba5b`](https://github.com/GP1250409/OpenMinis/commit/4f1ba5b) | feat(ios): use rounded-square member tiles in FolderComposedIcon | 1 |
| 2026-12-18 | [`2dd54b5`](https://github.com/GP1250409/OpenMinis/commit/2dd54b5) | feat(ios): border-flowing session ring, translucent category icon bg, and themed productivity glyph | 3 |
| 2026-12-18 | [`8b3569d`](https://github.com/GP1250409/OpenMinis/commit/8b3569d) | fix(ios): eliminate first-entry session white screen flash from kernelBootOverlay | 2 |
| 2026-12-18 | [`5ef8de7`](https://github.com/GP1250409/OpenMinis/commit/5ef8de7) | fix(ios): defer Home capsule to release morph and tint chat sheets with wallpaper | 10 |
| 2026-12-18 | [`1991032`](https://github.com/GP1250409/OpenMinis/commit/1991032) | feat(ios): refresh Home session icons with SF Symbols | 2 |
| 2026-12-18 | [`ea8a2c0`](https://github.com/GP1250409/OpenMinis/commit/ea8a2c0) | fix(ios): adjust Home session, folder and section spacing | 11 |
| 2026-12-18 | [`b2c326a`](https://github.com/GP1250409/OpenMinis/commit/b2c326a) | build(ios): upgrade embedded Tailscale to v1.106.7 | 3 |
| 2026-12-18 | [`7773703`](https://github.com/GP1250409/OpenMinis/commit/7773703) | fix(ios): match non-glass Settings gear to terminal icon diameter | 2 |
| 2026-12-18 | [`7b83793`](https://github.com/GP1250409/OpenMinis/commit/7b83793) | fix(ios): route ten more preview, file, MCP, memory and playback menus directly to legacy glass | 11 |
| 2026-12-17 | [`e3ab26d`](https://github.com/GP1250409/OpenMinis/commit/e3ab26d) | fix(ios): present anchored glass menus directly on first tap in mounts, file browser and environment settings | 5 |
| 2026-12-17 | [`8fc92a7`](https://github.com/GP1250409/OpenMinis/commit/8fc92a7) | diag(ios): correlate floating jump touches, actions, list delivery and settled offsets | 3 |
| 2026-12-17 | [`bca9b15`](https://github.com/GP1250409/OpenMinis/commit/bca9b15) | fix(ios): keep Home nav bar, toolbar capsules, touch effect, and FABs identity-stable across off-window Liquid Glass toggles | 11 |
| 2026-12-17 | [`1af1490`](https://github.com/GP1250409/OpenMinis/commit/1af1490) | fix(ios): remove ToolLiveSheet bottom pills, match non-glass Home gear icon, and use transform-only NagramHorizontalSlideAnimator | 4 |
| 2026-12-17 | [`3622c89`](https://github.com/GP1250409/OpenMinis/commit/3622c89) | fix(ios): prevent 1-frame flash on usage/timestamp spring row shifts via backwards fillMode and atomic CATransaction | 4 |
| 2026-12-17 | [`34a448d`](https://github.com/GP1250409/OpenMinis/commit/34a448d) | feat(ios): unify usage/timestamp row shifts and remaining fold animations with Nagram critically-damped springs | 15 |
| 2026-12-17 | [`dbf626f`](https://github.com/GP1250409/OpenMinis/commit/dbf626f) | fix(ci): wire homePlainTitleProvider in MinisApp so ChatWallpaper stays standalone-compilable | 3 |
| 2026-12-17 | [`14d9eeb`](https://github.com/GP1250409/OpenMinis/commit/14d9eeb) | feat(ios): adapt ToolLiveSheet to Liquid Glass 44/40pt chrome and fix Home capsule pop morph & Soul title reveal | 10 |
| 2026-12-17 | [`7b5d9f7`](https://github.com/GP1250409/OpenMinis/commit/7b5d9f7) | fix(ios): prevent background diffable-snapshot SIGSEGV and replace AVAudioEngine silent keep-alive with AVAudioPlayer | 8 |
| 2026-12-17 | [`780ef26`](https://github.com/GP1250409/OpenMinis/commit/780ef26) | fix(ios): move home network badges below capsule with clearance and prevent 4pt usage footer clipping | 10 |
| 2026-12-17 | [`bc7f080`](https://github.com/GP1250409/OpenMinis/commit/bc7f080) | fix(ios): polish network glass chrome, direct settings deep links, capsule status badges, transition wallpaper, and thumbnail hit-testing | 11 |
| 2026-12-17 | [`affcab7`](https://github.com/GP1250409/OpenMinis/commit/affcab7) | fix(ios): use pure-UIKit UIControl hit-testing in LiquidGlassSegmentedControl and eliminate Logs tab-switch trailing bar churn | 5 |
| 2026-12-16 | [`f397ad1`](https://github.com/GP1250409/OpenMinis/commit/f397ad1) | fix(ci): import CoreGraphics in nagram_optics fixed-chrome harness and run fast log redaction gate early | 2 |
| 2026-12-16 | [`b50d60c`](https://github.com/GP1250409/OpenMinis/commit/b50d60c) | fix(ios): catch streaming body headers across segments, fix standalone test catch blocks, and isolate share worker counter | 4 |
| 2026-12-16 | [`ebd0bcf`](https://github.com/GP1250409/OpenMinis/commit/ebd0bcf) | ci(ios): push Bark alert from ubuntu-latest when macOS runner is unacquired or cancelled | 1 |
| 2026-12-16 | [`10458bd`](https://github.com/GP1250409/OpenMinis/commit/10458bd) | fix(ios): avoid splitting http(s) URL prefix before query in ultra-long log lines | 2 |
| 2026-12-16 | [`3327078`](https://github.com/GP1250409/OpenMinis/commit/3327078) | fix(ios): stream bounded-memory log redaction and serialize cancellable log shares | 7 |

</details>

### 2026-12-16 · 首页胶囊交接、壁纸融合与提示卡外观（父 `272dbd97`）

- 最近／置顶图标标准 `24pt`、紧凑 `21.5pt`；胶囊按压、切换、玻璃菜单及分段滑块减小缩放或回弹幅度。胶囊启用时，返回首页由 UIKit 同时接管完整原生顶栏，不再让只绘制边缘按钮的过场盖住居中胶囊，也不保存会话预览快照。
- 完整列表顶部羽化复用首页壁纸，分段控件与按钮使用同源色调。壁纸下的展开文件夹标题与下方行共享同一底色，不再与预览底叠加。
- 效率图标改用高对比度勾选圆形；备用模型切换信息卡接入主题卡片材质，仅修改呈现，不改模型切换逻辑与文案。
- UIKit / SwiftUI 和动效手感须在 iOS 真机验收，源码门禁不等同于全局动效验收。

### 2026-12-16 · 置顶胶囊移入首页顶栏 + 壁纸文件夹底色融合 + Nagram 非对称对角高光玻璃描边（父 `b68a7566`）

- **改动**：
  1. **置顶/最近胶囊移入首页顶部导航栏 `.principal`**：
     - `ContentView+SidebarToolbar.swift`：当开启最近/置顶胶囊且列表已完成初次加载、胶囊数据非空时，使用 `NavBarCenteredTitle` 将 `RecentPinnedFloatingCapsule` 挂载到原 `"Minis"` 标题居中槽位，并移除 `ContentView+SessionList.swift` 中导航栏下方的旧 `.overlay(alignment: .top)` 覆盖层；`RecentPinnedCapsuleMetrics.slotHeight` 置为 `0.0`，不额外占用列表顶部高度。
     - **行高与 40pt 尺寸同步**：`barHeight` 绑定 `LiquidGlassNavBarMetrics.toolbarCapsuleDiameter`（标准 `44pt` / 紧凑 `40pt`），与左右圆形导航胶囊完全等高并垂直居中于 `44pt` 槽位；采用固定宽度（标准 `228pt` / 紧凑 `216pt`，窄屏或显示闹钟按钮时随 `NavBarCenteredTitle` 自动让位不遮挡左右按钮），内部头像（`28/24pt`）、圆角（`8/7pt`）、字号、行高、右侧列表图标（`19/17pt`）与横滑回弹（`±10pt`）全套同步缩放；玻璃背景改与左右导航胶囊保持一致（`usesWallpaperTint: NagramOpticsThemeBridge.hasActiveHomeWallpaper()`、`showsShadow: colorScheme != .light`）。
     - **导航栏转场协调器保护**：在 `NagramMainNavPlatterCoordinator`（`NagramSettingsChrome.swift`）新增 `isHomeNavPrincipalCapsule` 与 `cachedHomeHasPrincipalCapsule`，使 `captureHomeSlots` 与 `isHomeBarCapsuleChrome` 排除居中胶囊（`home.nav.recentPinnedCapsule`），不将其误采集为左右圆形槽位、不单独剥离其玻璃底壳，且在从聊天返回首页的交互式拖拽过程中不闪现虚假的 `"Minis"` 文字。
  2. **首页壁纸模式下 2×2 文件夹组合图标与角标圆环背景融合**：
     - `SessionRow.swift`：`FolderComposedIcon` 新增 `usesHomeWallpaperSurface` 与壁纸 `@AppStorage` 响应，在开启首页壁纸的卡片上以当前 `activeWallpaperCardColor` 与黑/白柔和混合的半透明同色系圆角方块底替代非默认主题不透明的 `appTheme.controlFill`（消除壁纸卡片上的突兀灰白方块）；`ContentView+SectionHeaders.swift`、`NativeAccordionList.swift`、`ContentView+SidebarGrouping.swift` 传入 `usesHomeWallpaperSurface: true`。
     - `SidebarSurfaces.swift`：`FolderCardRing` 在首页壁纸开启时同步改用 `activeWallpaperCardColor`，避免非默认主题 `secondaryBg` 在角标外圈形成灰白光环。
  3. **共享玻璃描边升级为 Nagram 非对称对角高光圆弧**：
     - `NagramOptics.swift`：对照上游 `NextAlone/Nagram-iOS` `GlassBackgroundComponent.swift` `generateLegacyGlassImage`（L1657–1682），在 `NagramGlassUIView` 中新增带量化缓存的 `generateAsymmetricRimImage` 与 `updateAsymmetricRimContents`：裁剪到直径 `2 * radius` 的外轮廓圆，内缩路径左上与右下角采用完整 `arcRadius`（全宽镜面高光弧），右上与左下角采用 `smallerRadius = max(0, arcRadius - lineWidth * 1.33)`（向外推出并被外圆自然裁薄至约 45% 宽度形成对角高光渐变），并通过 `innerRimLayer.contents` + 1px 九宫格 `contentsCenter` 同步拉伸，完整覆盖圆形导航按钮、居中置顶胶囊、聊天/设置栏胶囊与弹层卡片，且兼容 120Hz `animateShape` 渲染服务端动画与「降低透明度」`0.8pt` 纯色描边降级。
     - `scripts/nagram_glass_rim_regression.py`：新增非对称几何对比度、9-slice `contentsCenter`、`reduceTransparency` 降级与 `animateShape` 同步回归断言。
- **涉及文件**：`src/ios/Views/ContentView/Support/NagramOptics.swift`、`scripts/nagram_glass_rim_regression.py`、`src/ios/Views/ContentView/Sidebar/RecentPinnedFloatingCapsule.swift`、`src/ios/Views/ContentView/ContentView+RecentPinnedCapsule.swift`、`src/ios/Views/ContentView/ContentView+SidebarToolbar.swift`、`src/ios/Views/ContentView/ContentView+SessionList.swift`、`src/ios/Views/ContentView/Support/NagramSettingsChrome.swift`、`src/ios/Views/ContentView/Sidebar/SessionRow.swift`、`src/ios/Views/ContentView/ContentView+SectionHeaders.swift`、`src/ios/Views/ContentView/Sidebar/NativeAccordionList.swift`、`src/ios/Views/ContentView/ContentView+SidebarGrouping.swift`、`src/ios/Views/ContentView/Sidebar/SidebarSurfaces.swift`、`scripts/recent_pinned_capsule_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。
- **验证**：见本地静态回归与语法检查结果（Linux 环境未执行 Swift/Xcode 编译，通过 GitHub Actions CI `skip_regressions=true` 快速编译出包及真机实测验证）。

### 2026-12-16 · 首页最近/置顶胶囊长按手感与触感 1:1 对齐 Nagram 源码（父 `0f9ce42e`）

- **改动**：严格对照上游 `NextAlone/Nagram-iOS`（`ContextGesture.swift`、`ContextControllerSourceNode.swift`、`ContextControllerImpl.swift`、`ChatPinnedMessageTitlePanelNode.swift`、`HapticFeedback.swift`）升级 `RecentCapsuleGestureOverlay`：
  1. **两段式按压缩放 + 按住即刻触发（无需松手）**：按下即刻预热 Taptic Engine 并触发 `0.4` 高亮压暗；按住满 `beginDelay = 0.12s` 后在 `0.20s` 内平滑压缩整枚胶囊至 `max(0.7, (width - 15.0) / width)`（约 `0.958x`）；满 `0.32s` 瞬间在**手指未松开**时直接触发激活、回弹至 `1.0`（`0.20s easeOut`）、取消 tap/pan 防二次触发并立即进入对应会话。
  2. **Nagram 同款触感反馈**：长按激活改用预热后的 `UIImpactFeedbackGenerator(style: .medium)`（对齐 `ContextControllerImpl.swift` L525 `hapticFeedback.impact()` 默认 `.medium`）；轻点切换/列表按钮与横滑过阈值切换接入预热后的 `UISelectionFeedbackGenerator().selectionChanged()`（对齐 `HapticFeedback.tap()`）。
  3. **消除双层手势冲突与位移误判**：移除 `RecentCapsuleGestureOverlay` 下方冗余的 SwiftUI `.onTapGesture`/`.onLongPressGesture`（保留无障碍动作），按压位移容差 `10pt` 在窗口坐标系测量以避免胶囊自身缩放引起误取消，并在 `dismantleUIView` 清理待执行计时器。
- **涉及文件**：`src/ios/Views/ContentView/Sidebar/RecentPinnedFloatingCapsule.swift`、`scripts/recent_pinned_capsule_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。
- **验证**：`recent_pinned_capsule_regression.py`、`nagram_glass_rim_regression.py`、`sidebar_recent_regression.py --source-only`、`bundle_identity_check.py`、Swift 括号/#if 平衡与 `git diff --check` 通过；待 GitHub Actions CI `Build app` 编译出包及真机实测验证。

### 2026-12-16 · 首页最近/置顶胶囊实机精修 7 项 + 夜间壁纸搜索栏对比度修复（父 `c8047e3f`）

- **改动**：
  1. **暗色模式左侧指示条可见性**：`NagramNavigationStripeUIView` 接入 `isDark` 与显式 `UITraitCollection(userInterfaceStyle:)` 颜色解析并覆写 `traitCollectionDidChange`，深色下激活段亮白（`UIColor.white`）、非激活段 `0.38` 浅灰，对齐 Nagram 实机对比度。
  2. **去右侧蓝色圆底 + 定制同源矢量线稿图标**：移除 `currentCategoryButton` 蓝色圆形底壳；新增 `NagramPinnedListIconShape`（直接提取自上游 `NextAlone/Nagram-iOS` `ic_menu_pinnedlist.pdf` 原始矢量路径）与用户选定的方案 A `NagramRecentListIconShape`（24×24 网格、1.33pt 统一线宽、9 点位逆时针回转箭头时钟 + 左下三条错落横线），并在完整列表空状态统一复用 `RecentPinnedCategoryGlyph`。
  3. **胶囊横滑解耦 + 双向循环 + 滑动即刻生效**：新增 `RecentCapsuleGestureOverlay` / `RecentCapsuleGestureUIView: UIView, ChatSwipeBackExcluded`，触摸落在胶囊即刻向 `ChatSwipeBackPanRecognizer` 声明排除，彻底消除与「首页 ↔ 设置」右滑冲突；改为 `UIPanGestureRecognizer` 拖动中越过阈值（`24pt` 或快速轻扫 `>=340pt/s & >=10pt`）即刻触发单次切换，且左滑/右滑均可双向循环切换「最近 ↔ 置顶」。
  4. **胶囊玻璃材质对齐 Nagram `.panel`**：`RecentCapsuleGlassSurface` 改用 `NagramGlassSwiftUIBackdrop(..., usesWallpaperTint: false)`，取消壁纸底色染色，与 Nagram `HeaderPanelContainerComponent` 及顶部导航胶囊的透明中性玻璃保持一致。
  5. **完整列表页顶部分段胶囊**：`RecentPinnedFullListView` 在 iOS 16–25 液态玻璃开启时将系统圆角矩形 `Picker(.segmented)` 替换为与日志页一致的 `LiquidGlassSegmentedControl(..., size: .pageHeader)`（`40pt` 胶囊高度、`224pt` 宽度），保留 iOS 26+ 与降级回退。
  6. **夜间模式首页壁纸下搜索栏可读性**：`SidebarTopSearchBar` 存在首页壁纸时不再回填与壁纸同暗度的 `activeWallpaperTintColor`，改用深色半透白抬升（`Color.white.opacity(0.14)` + `0.5pt` 细边 + `0.76` 占位字）与浅色半透白胶囊（`0.54` + `0.08` 细边）。
- **涉及文件**：`src/ios/Views/ContentView/Sidebar/RecentPinnedFloatingCapsule.swift`、`src/ios/Views/ContentView/Sidebar/SidebarNavigationChrome.swift`、`scripts/recent_pinned_capsule_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。
- **验证**：`recent_pinned_capsule_regression.py`（59 项）、`nagram_glass_rim_regression.py`、`sidebar_recent_regression.py --source-only`（62 项）、`bundle_identity_check.py`、Swift 词法括号与 `#if` 平衡检查及 `git diff --check` 全部通过（未在本地执行 Swift 编译，需通过 GitHub Actions CI 编译验证）。

### 2026-12-16 · 修复 RecentPinnedFloatingCapsule CoreAnimation 缓动函数名编译错误（父 `123ed816`）

- **根因**：CI `49575395042` attempt 9 的 `Build app` 步骤经注释钩子定位唯一编译错误：`src/ios/Views/ContentView/Sidebar/RecentPinnedFloatingCapsule.swift:227` 使用了不存在的 `CAMediaTimingFunctionName.easeInOut`。
- **改动**：
  - `src/ios/Views/ContentView/Sidebar/RecentPinnedFloatingCapsule.swift`：`CAMediaTimingFunction(name: .easeInOut)` 修正为 `CAMediaTimingFunction(name: .easeInEaseOut)`。
  - `scripts/recent_pinned_capsule_regression.py`：新增 `CAMediaTimingFunction(name: .easeInEaseOut)` 守卫并禁止 `.easeInOut`。
- **验证**：本地静态回归检查与 `git diff --check` 通过；以 `skip_regressions=true` 触发快速构建验证出包（前序 20 项回归已在 `0dc7b24b` 全量通过）。

### 2026-12-15 · 修复跨文件编译可见性 + 五项页面液态玻璃与布局适配（父 `21f4865f`）

- **修复 Build app 编译错误**：`HomeWallpaperBackdrop` 与 `HomeWallpaperTintEnvironmentModifier` 在 `ContentView+SessionList.swift` 中曾声明为 `private`，但被 `RecentPinnedFloatingCapsule.swift` 跨文件引用；已改为模块内可见并在 `scripts/recent_pinned_capsule_regression.py` 补齐守卫。
- **1. 模型分组弹出菜单偶发失去玻璃效果**：
  - 根因：① 动态 `List` 内 SwiftUI `Menu` 依赖全局 swizzle 拦截易偶发回退系统原生灰底菜单；② `NagramContextMenuOverlayView` 动画淡入淡出期间默认 `allowsGroupOpacity = true` 导致离屏隔离阻断 `CABackdropLayer` 采样，且缺少 `didMoveToWindow()` / `traitCollectionDidChange` / 降低透明度通知同步刷新。
  - 改动：`LiquidGlassPopoverMenu.swift` 关闭玻璃容器与阴影宿主 `allowsGroupOpacity`、对齐宿主窗口外观与动态刷新并补齐无障碍容器/逃逸关闭/行激活；`AgentLoopModelsView.swift`、`GroupSlotPicker.swift`、`ModelGroupsView.swift`、`ModelGroupDetailView.swift`、`ProviderInstancesView.swift`、`OnboardingModelSelectionView.swift` 在 iOS 16–25 开启液态玻璃时直连锚点 `LiquidGlassAnchorMenuButton`，保留 iOS 26+ 与降级路径。
- **2. 环境变量及多按钮顶栏居中标题避让**：
  - 根因：`.nagramSettingsTrailingBar` 在 `nav.view` 上悬浮，未向 `UINavigationItem.rightBarButtonItems` 声明右侧占位宽度，导致 UIKit 居中标题撞上右侧胶囊/圆钮；环境变量页并排 3 圆钮（148pt）触发轻微重叠。
  - 改动：`NagramSettingsChrome.swift` 新增透明无交互的 `NagramSettingsTrailingSpacerView`、实测同步与 `rightBarButtonItems` 拦截/KVO 保护（支持 RTL、动态字体、搜索态隔离、点击穿透、转场过滤与关闭清理），完全保留返回胶囊透出设置效果；`EnvironmentVariablesView.swift` 将 3 圆钮收拢为 `⋯`（导入/导出）+ `+` 2 圆钮。
- **3. MCP 表单及同类底栏页面的顶底羽化玻璃与胶囊保存按钮**：
  - `MCPFormSheet.swift`（新增/编辑共用）：接入 `LiquidGlassSheetChrome(installsTopFeather: true)`；底部移除 `.background(.bar)` 硬切灰底，改为 `NagramEdgeEffectUIView` 底部羽化玻璃；保存按钮改为全胶囊玻璃 `MCPFormSavePillButtonStyle`（兼容深浅色、主题、键盘、iOS 26、降低透明度与增强对比度），复制 Toast 改玻璃胶囊并抬高避让；同步为 `MCPJSONImportSheet.swift`、`MCPIntegrationsView.swift`（`MCPToolsSheet`）及 `EnvVarImportPreview.swift`（顶底羽化 + 胶囊主按钮）补齐适配。
- **4. 新建子代理任务、Rootfs 管理及同类设置/工具弹窗顶栏羽化**：
  - 为 `HelperSettingsView.swift`（`SubAgentEditorView`）、`ContentView.swift`（Rootfs / 浏览器设置 / 同步详情）、`ISHTerminalView.swift`（Rootfs / 文件浏览器）、`RootfsManagementView.swift`（文件浏览器）、`ContentView+RecentPinnedCapsule.swift`、`EnvironmentVariablesView.swift`（新增/编辑与导出弹窗）、`BackupDestinationDetailView.swift`、`BackupDestinationPicker.swift`、`BackupRestoreView.swift`、`RcloneAddServerView.swift`、`MountDetailView.swift`、`MountedFoldersSettingsView.swift`、`SoulSettingsView.swift`、`SkillsManagementView.swift`、`ProviderInstancesView.swift`、`ModelGroupsView.swift`、`ModelGroupDetailView.swift`、`GroupSlotPicker.swift`、`ThinkingRuleEditorView.swift` 及 `AIChatView.swift`（会话技能/MCP/记忆弹窗）按分组/纯色背景对应接入 `LiquidGlassSheetChrome(installsTopFeather: true)`。
- **验证**：全部本地静态回归门禁（Nagram 光学接线 121 + 固定顶栏 7、胶囊 54、最近分区 56、玻璃描边、包标识、思考事务、词法括号/#if 平衡与 `git diff --check`）通过；Swift 编译与真机视觉/交互验收待 full CI 与真机确认。


### 2026-12-15 · 修复外观独立编译（父 `216f7e5e`）

- 49503961475 attempt 6：AppearanceSettingsView.swift:432 引用了独立 fixture 未包含的首页类型。改用同名字面量 `nagramRecentPinnedCapsuleEnabled`，默认仍关闭。recent_pinned_capsule_regression.py 同时检查两端存储键、默认值及隔离；源码验证后重新 full CI，不跳过回归。

### 2026-12-15 · 共享玻璃描边对齐 Nagram 当前上游（与单分类胶囊同批，父 `f17fb84b`）

- 对照 `NextAlone/Nagram-iOS` 的 `GlassBackgroundComponent.swift` 实际 `generateLegacyGlassImage`：panel 描边 0.8pt、clear 1.6pt，baseAlpha 深色 0.3 / 浅色 0.6，按最终填色 HSV/A 选择 normal/overlay 与透明度。移除自创壁纸/主题 rim 加亮、clearBoost 加粗及额外 outer hairline，保留底色、无障碍、阴影和形变动画。
- overlay 使用与透明 foreground 合成代数等价的边框源色；保留本地 CALayer 连续/圆弧角路径，不宣称上游非对称角弧的像素级复刻。上游 size 分支缺少 setLineWidth，采用 rounded variant 显式的 0.8×factor 参数。
- `scripts/nagram_glass_rim_regression.py` PASS（含 10,000 组混合对照），Nagram wiring 121 + fixed chrome 7、bundle identity、thinking source-only、diff check PASS；Swift/UIKit 编译与真机渲染待 full CI。Sheet 按钮与页面外角视觉同心问题本批未改，需单独验收，不能视作已修复。

### 2026-12-15 · 首页最近 / 置顶单分类悬浮胶囊（当前工作树候选，待统一提交与 full CI）

- **开关与挂载**：外观设置新增「最近与置顶悬浮胶囊」，`nagramRecentPinnedCapsuleEnabled` 默认 `false`。`ContentView+RecentPinnedCapsule.swift` 汇总真实数据；`ContentView+SessionList.swift` 的稳定根 overlay 使用 `SidebarTopSearchPageAnchor` 对齐导航栏。搜索、搜索栏激活与选择模式保持旧列表；关闭开关恢复原分区。
- **最终交互**：右侧只有一个主题色圆钮；`clock.arrow.circlepath` / 直立 `pin.fill` 左侧组合三条错落短横线（8/6/4pt，1.5pt 线高，3pt 间距），表示打开当前分类完整列表，不恢复双钮。已核实 Nagram `ChatPinnedMessageTitlePanelNode` 的 `Chat/Input/Accessory Panels/PinnedList` 资源引用；本实现是短线矢量适配，不宣称原图资源逐点复刻。左滑最近 → 置顶，右滑置顶 → 最近；拖动跟手、44pt 提交阈值，短拖或退回原点取消，边界阻尼。点击主体循环下一条，只有一条时直接进入；长按 0.35s 进入当前会话。分类切换横向 48pt 淡入淡出，会话预览纵向 ±10pt / 0.2s，保留左侧 2pt 分段指标条；空分类自动跳过，全空隐藏并释放高度。
- **数据红线**：最近使用 `partitionUnread` + `unreadSection.snapshot` + `sessions` + `folders`，不受旧折叠/分页/above-fold 数量门槛裁断，仍尊重最近分区启用设置；含文件夹内镜像。置顶取全部非 child 置顶会话并按 `pinnedAt` 排序（含文件夹成员）。仅替换首页独立最近镜像分区与独立置顶分区，不删除日期原行、不移除文件夹成员、不改变原会话归属。完整列表复用 `SessionRow`，sheet 关闭后的 `onDismiss` 才 `openSession`，并处理 split drawer 关闭；胶囊不明文展示锁定会话标题。
- **布局与玻璃**：52/48pt 行高随 44/40pt 开关联动，左右 16pt、顶部 8pt、底部 6pt。原生列表 `topAccessoryInset` / `resolvedRestTopInset` 覆盖停靠、恢复、短列表、指示器、羽化和 mini bar；fallback / split 同步留白并去重。iOS 16–25 直接复用 `NagramGlassSwiftUIBackdrop`，不叠额外玻璃描边；iOS 26 原生 glass；减弱动态效果 / 降低透明度有降级。
- **验证**：`python3 scripts/recent_pinned_capsule_regression.py`：51 项源码契约 PASS；`python3 scripts/sidebar_recent_regression.py --source-only`：56 项 PASS；`git diff --check` PASS。本地没有 `swiftc`，原最近逻辑与 `minismod_accordion_regression.py` 的 Swift/UIKit 路径未执行，不能据此宣称已编译或真机验收。后续统一 full CI 与真机核对：空/单/多条、文件夹镜像、sheet 返回、导航 push/pop、搜索/选择、44/40pt、深浅色/壁纸、短列表、横拖取消和辅助功能。


### 2026-12-15 · 全屏媒体预览深色按钮对比度修复 + 「壁纸同时应用于首页」开关 + 定时任务卡片与详情页液态玻璃适配（`mod-card-fold-motion-20261215`，父 `f8bcdeb9`，未合入正式 `mod`）

- **改动目标**：集中解决实机反馈的 3 项体验问题：① 浅色模式下点开上传图片/图库/视频全屏预览时，黑色画布上的顶部玻璃按钮和底部标题胶囊沿用黑色前景色导致看不清；② 壁纸目前仅作用于聊天页，外观设置缺少同步应用于首页的开关；③ 聊天内定时任务回调卡片及其展开详情页尚未适配液态玻璃。
- **核心改动**：
  1. **全屏媒体预览深色画布对比度修复**（`ImagePreview.swift`、`MessageImageGallery.swift`、`VideoPlayer.swift`、`MinisMediaViews.swift`、`AudioPreview.swift`）：
     - 为黑底预览页（单图、异步图、本地文件图、多图图库、全屏视频）的悬浮操作栏与底部标题胶囊强制注入 `.environment(\.colorScheme, .dark)` + 白色图标/文字（保留复制成功绿勾、保存成功语义绿），并将 `pip.enter` 按钮统一升级为 `LiquidGlassFloatingSurface(shape: Circle())`；
     - `AudioPreview` 在有深色封面背景时同步切换顶栏为深色玻璃 + 白色图标，无封面时保持随系统/主题色。
  2. **外观新增「壁纸同时应用于首页」开关（默认关闭）**（`NagramOptics.swift`、`ChatWallpaper.swift`、`AppearanceSettingsView.swift`、`ContentView+SessionList.swift`、`SidebarNavigationChrome.swift`、`NativeAccordionList.swift`、`SessionListRows.swift`、`SidebarSurfaces.swift`、`ContentView+SidebarToolbar.swift`、`LiquidGlassSurface.swift`、`NagramSettingsChrome.swift`）：
     - `ChatWallpaperStore` 新增持久化键 `nagramHomeWallpaperEnabled`（`applyToHome`，默认 `false`）与计算属性 `hasActiveHomeWallpaper`，通过 `NagramOpticsThemeBridge.hasActiveHomeWallpaper` 零耦合桥接至侧边栏组件；
     - 外观设置「聊天壁纸」分节内（选中壁纸后）新增 `壁纸同时应用于首页` / `Apply Wallpaper to Home` 开关；
     - 开启后：首页底层挂载同源 `ChatWallpaperBackdropView` 并启用 `\.chatWallpaperTintEnabled`，`NativeAccordionList`、`ThemedSidebarPageBackground`、`SplitColumnSurface`、`StablePinnedTitle` 自动透出壁纸；`NagramEdgeEffectUIView` 新增 `usesChatWallpaperProvider` 动态切换首页顶栏为窗口坐标对齐壁纸羽化；分组卡片（`FolderSurface` / `FolderCardFill`）与顶部搜索栏自动采用零离屏模糊的壁纸协调半透明表面，首页顶栏胶囊与主页↔聊天转场胶囊同步开启壁纸着色；关闭时 100% 保持原纯色行为不变。
  3. **定时任务卡片与展开详情页液态玻璃全适配**（`AgentCallbackCellView.swift`、`ScheduledTaskDetailView.swift`）：
     - `AgentCallbackCellView` 改用 `LiquidGlassChatCardSurface`（`20pt` 连续圆角、同色系强调描边，保留 `cardHeight = 56pt` / `horizontalInset = 16pt`），并在 iOS 16–25 液态玻璃模式下接入 `LiquidGlassLongPressMenuModifier`；
     - `ScheduledTaskDetailView` 在 iOS 上改用 `NavigationStack` + 标准 `ToolbarItem` 玻璃关闭圆钮（`LiquidGlassNavBarIconChrome()`）+ `LiquidGlassSheetChrome(installsTopFeather: true)`（38pt/36pt 同心弹窗圆角 + 顶栏羽化模糊 + 透明磨砂弹窗底），5 组信息卡升级为 `20pt` 连续圆角半透明玻璃卡片，底部「取消定时任务 / 复制提示词」升级为液态玻璃胶囊按钮（含 `LiquidGlassProminentPillButtonStyle`），复制提示 Toast 升级为 `LiquidGlassFloatingSurface` 胶囊；macOS 路径保持原生兼容。
  4. **回归门禁补充**（`scripts/nagram_optics_menu_regression.py`）：新增第 55 项接线合约断言。
- **验证状态**：本地静态门禁（`bundle_identity_check.py`、`nagram_optics_menu_regression.py` 121 项 + 7 项、`thinking_transaction_regression.py --source-only`、`ask_card_anchor_regression.py`、`git diff --check`）全绿；已推送至 `mod-card-fold-motion-20261215` 并触发最新一版 `build-ios.yml` 构建。

### 2026-12-15 · 深度思考块与提问卡片 120Hz 纯展示层折叠动效（`mod-card-fold-motion-20261215`，父 `1fcdd5de`，未合入正式 `mod`）

- **改动目标**：为聊天消息列表内此前故意保持无动画的**独立深度思考块**（`ThinkingBlockView`）、**已回答提问卡片**（`ResolvedUserAskCardView`）及**待回答提问卡片长问题/翻页重测**（`UserAskPendingCardView`）补齐与工具调用分组一致的 120Hz Nagram 临界阻尼弹簧展开/折叠手感，同时 100% 保持原有原子布局事务、高度缓存与锚定回归门禁零破坏。
- **核心改动**：
  1. **新增纯展示层卡片折叠驱动 `NagramCardFoldMotion`**（`src/ios/Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift`）：
     - 复用与 `NagramToolGroupMotion` 完全一致的 120Hz 临界阻尼弹簧参数（`mass: 1.0, stiffness: 256.0, damping: 32.0`，`CAFrameRateRange(60, 120, 120)`，零过冲、~0.36s 柔滑落稳）；
     - **展开**：在目标卡片 `cell.layer` 上挂载临时连续圆角 `CALayer` 遮罩（`nagramCardFoldMask`，`cornerRadius: 20pt`，顶部居中锚定），以同参数 120Hz 弹簧将 `bounds.size.height` 从旧高度舒展至新高度，与下方相邻消息 cell 的 `transform.translation.y` 滑移逐帧数学同步，零重叠、零跳变，落稳后自动卸载遮罩；
     - **收起**：利用切换前抓取的旧卡片快照构造 `zPosition = -1` 底部连续圆角裁切容器，紧贴收起后卡片底部下方同步按 120Hz 弹簧回缩、轻微上收（`tuckY`）并柔滑淡出，并与下方相邻消息及底边 clamp 时卡片自身位移完全联动；
     - 与 `NagramToolGroupMotion` 双向互清临时浮层，严格遵守 Reduce Motion，快速连点时通过单调 token 自动取消旧清理任务并立即回收旧遮罩/快照。
  2. **零侵入外层包裹与复用清理**（`MessageListV3Coordinator+Snapshot.swift`、`MessageListInfrastructure.swift`）：
     - 完全不改动 `thinkingToggleAnchored`、`remeasureKeepingTop`、`remeasureInPlace` 内部实现，仅在 `thinkingToggleSub` 的 3 处分发入口外侧包裹 `capture` / `animate`，并在切换会话时清理临时图层；
     - `SelfSizingCell.prepareForReuse()` 同步清理 `nagramCardFoldTranslateY` / `nagramCardFoldOpacity` 与 `nagramCardFoldMask` 遮罩。
  3. **回归门禁补充**（`scripts/nagram_optics_menu_regression.py`）：新增第 54 项接线合约校验。
- **验证状态**：本地 Linux 静态门禁（`bundle_identity_check.py`、`thinking_transaction_regression.py --source-only`、`nagram_optics_menu_regression.py` 120 项合约 + 固定顶栏 7 项、`ask_card_anchor_uikit.py` 闭包审计与 `git diff --check`）全绿；已推远端分支并触发 macOS CI `build-ios.yml` 全量编译与 UIKit 回归。

### 2026-12-15 · 正式合入 `mod`：OpenMinis 1.16 集成、Nagram 液态玻璃全栈精修、运行时 JIT 与聊天页顶部羽化对齐（`mod-chat-top-feather-nagram-20261215` → `mod`，合并提交 `efaae902`）

- **合并详情**：以 `--no-ff` 将 `origin/mod-chat-top-feather-nagram-20261215`（`1fcdd5de`，共 57 个提交）合入正式 `mod`（原 1.15 基线 `4acb1601` → 合并提交 `efaae902`），合入后本提交仅更新双文档，不改任何构建源码与 CI 脚本。
- **核心合入内容**：
  - **OpenMinis 1.16 上游基线与原生依赖**（`e9597c01` → `b4b52b6d` → `06106d8d` → `db92e216`）：完成 1.16 三方合并、`aot-bd14aa62`（25 项 AOT 镜像）、ARM64 运行时动态 JIT 与 Rootfs 管理「运行时 JIT」开关及实时状态区。
  - **交互与光学全栈升级**（`f2d326bb` → `51ca9882` → `0cd6564d`）：微信键盘一次收起焦点仲裁与严格底边锚定输入形变；「最近」手风琴防复用闪现；iOS 16 CoreAnimation 流动分组边框；「胶囊与图标尺寸」（44pt/40pt）与「Liquid Glass 色调强度（0%–100%）」切换；120Hz ProMotion 与 Nagram 柔和展开/折叠动效；全站 Section Header 玻璃按钮、分组/预览底边框修复与浏览器 Tab Overview 玻璃适配；iOS 16–25 聊天页顶部羽化参数对齐 Nagram 频道效果（不动胶囊位置，无横幅维持 `36pt`，完整 `80pt` 模糊羽化与自定义图片壁纸 `0.70` 透明度）。
  - **CI 构建规则同步**（`1fcdd5de`）：`skip_regressions` 开关、`Minis-mod-unsigned-<8位SHA>.ipa` 命名与上传 15s 重试。
- **验证基线**：源码提交 `0cd6564d` 已通过全量 macOS CI [Run #49411514425](https://github.com/GP1250409/OpenMinis/actions/runs/49411514425)（33/33 步全部成功，产包 `Minis-mod-unsigned`）；`1fcdd5de` 已通过 CI 配置与全部回归门禁；合并后 `mod` 已通过 Linux 侧校验（`bundle_identity_check.py`、`nagram_optics_menu_regression.py`、`ci_validation_scope.py`、`git diff --check`）。

### 2026-12-15 · 同步 `build-ios.yml` 产物 SHA 命名、跳过回归开关与上传重试（`mod-chat-top-feather-nagram-20261215`，父 `0cd6564d`，同步自 `aaa2dee1`，未合入正式 `mod`）

- **同步原因**：将 `mod-glass-tint-120hz-20261214` 中 `aaa2dee1` 的 CI 规则同步至当前分支，使打包 IPA 与上传工件统一带上 8 位短提交号，并提供快速重出包与上传重试能力。
- **核心改动**：
  - `scripts/ci_validation_scope.py`：新增 `--mode skip`，输出 `mode=skip`、`skip_regressions=true`、`run_regressions=false` 及 8 项 `run_*=false`（不影响既有 `full` / `incremental` 逻辑）。
  - `.github/workflows/build-ios.yml`：新增 `skip_regressions`（`boolean`，默认 `false`）；4 组无条件回归补齐 `if: steps.scope.outputs.run_regressions == 'true'`；`Package` 与 `Bundle identity IPA gate` 改为 `out/Minis-mod-unsigned-<8位SHA>.ipa`，工件名为 `Minis-mod-unsigned-<8位SHA>`；`Upload unsigned IPA` 增加 15 秒延迟重试（`overwrite: true`）。
- **验证状态**：`build-ios.yml` YAML 解析、`ci_validation_scope.py` 三模式（`full` / `incremental` / `skip`）与 `--self-test-pbxproj`、`scope_contract.py`、`bundle_identity_check.py` 及 `git diff --check` 全通过。

### 2026-12-15 · iOS 16–25 聊天页顶部羽化参数对齐 Nagram 频道效果（不动胶囊位置，`mod-chat-top-feather-nagram-20261215`，父 `db92e216`，未合入正式 `mod`）

- **目标与约束**：仅修改 `NavBarStyleModifier` 挂载的顶部羽化遮罩及其底层 `NagramEdgeEffectUIView` 参数，完全不动 `NagramChatFixedChromeHost`、`ChatLegacyGlassNavBar` 与 `.safeAreaInset(edge: .top)` 占位槽，保持胶囊位置与尺寸不变，无顶部横幅时保留胶囊行下缘下方 `36pt` 延伸。
- **核心改动**：
  - `src/ios/Views/ContentView/Support/NagramOptics.swift`：`NagramOpticsThemeBridge` 新增 `isCustomImageWallpaper`；`NagramEdgeEffectUIView` 新增 `trimsBlurFeather: Bool = true`（设为 `false` 时 `NagramVariableBlurUIView.featherHeight` 传完整 `80.0pt`，对齐 Nagram `WallpaperEdgeEffectNodeImpl` 而非 `EdgeEffectView` 的 `featherHeight - 4.0`），并将自定义图片壁纸的顶部 `maskedContainer.alpha` 细分为 `0.70`（预设渐变/图案壁纸仍为 `0.75`，纯色仍为 `0.85`，减弱透明度仍为 `0.96`）。
  - `src/ios/Views/Chat/AIChatView/Support/ChatWallpaper.swift`：`NagramOpticsBridgeInstaller` 桥接 `isCustomImageWallpaper` 至 `ChatWallpaperStore.shared.isCustomActive`；`NagramChatEdgeEffect` 新增 `trimsBlurFeather: Bool = false` 并透传至 `NagramEdgeEffectUIView`。
  - `src/ios/Views/Chat/AIChatView/Toolbar/NavBarModifiers.swift` & `AIChatView.swift`：`NavBarStyleModifier` 新增 `topChromeHeight: CGFloat = 0`（默认 `0`，兼容 `HelperSheet` 与单测），`AIChatView` 传入 `topBannersHeight`；`ChatLegacyTopEdgeBlurVeil` 监听 `LiquidGlassChromeSizeSettings.defaultsKey`，在保持无横幅时 `topSafeArea + (chatCapsuleHeight + 40)`（胶囊行下 `36pt`）基础上自动叠加 `max(0, topChromeHeight - rowHeight)` 横幅高度并加 `max(100.0, ...)` 保底，同时显式传 `trimsBlurFeather: false` 启用完整 `80pt` 模糊羽化。
  - `scripts/nagram_optics_menu_regression.py`：同步更新第 2 组羽化接线与透明度断言。
- **验证状态**：4 份改动 Swift 文件通过 Swift 5 & 6 `-frontend -parse`；`nagram_optics_menu_regression.py`（8/119/7/1163/838）、`bundle_identity_check.py`（4/14）、`chat_keyboard_viewport_regression.py`（8/10）、`composer_focus_handoff_regression.py`（5,6/9）、`pinned_motion_regression.py`（32/722/2166）、`chat_swipe_back_regression.py --source-only`（79/86）、实编几何/参数验算（12 项）及 `git diff --check` 全通过；已推送独立分支并触发 `build-ios.yml`（`scope=full`、`macos-latest`），真机效果待实测。

### 2026-12-14 · Section Header 液态玻璃按钮全适配 + 分组卡片/长按预览底边框修复 + 120Hz Nagram 柔和展开折叠动效（`mod-nagram-composer-focus-20261213`，父 `93714cdf`，未合入正式 `mod`）

- **改动目标**：解决实机反馈的 3 项细节问题：① 模型选择器、模型分组详情及全站列表 Section Header 中「编辑 / 刷新 / 新建文件夹」等按钮未适配液态玻璃；② 展开分组卡片底部边框被裁半偏细，及深色模式下展开分组头长按抬起预览卡底边框缺失；③ 聊天工具调用分组展开/折叠偏生硬，以及全站其余展开/折叠动画统一柔化为 Nagram 丝滑手风琴质感。
- **核心改动**：
  1. **Section Header 液态玻璃按钮全站覆盖**（`LiquidGlassSurface.swift`、`UnifiedModelPicker.swift`、`ModelGroupDetailView.swift`、`ThinkingRulesSection.swift`、`ProviderInstanceDetailView.swift`、`BackupDestinationDetailView.swift`、`RcloneAddServerView.swift`）：
     - 新增 `LiquidGlassSectionHeaderPillChrome`（`26pt` 高胶囊、`.navBarButton`、`.nagramTouchEffect`）与 `LiquidGlassSectionHeaderIconChrome`（`28×28pt` 圆钮，支持关闭玻璃/iOS 26+ 降级）；
     - 全站 7 处 Section Header 按钮 + 2 处模型选择器折叠圆钮全部接入，并消除全局最后 1 处系统 `EditButton()`（`ThinkingRulesSection` 改用 `@Environment(\.editMode)`）。
  2. **分组卡片与长按预览底边框精确修复**（`SidebarSurfaces.swift`、`NativeAccordionList.swift`、`LiquidGlassPopoverMenu.swift`）：
     - `FolderSegmentBorder.bottom` 与动画期 `liveBottomCapLayer` 底边内缩 `folderEdgeWidth * 0.5`（`0.5pt`），保证 `1pt` 描边完整落在 `clipsToBounds` 裁剪框内，不再被裁掉一半；
     - `NagramContextMenuOverlayView.init` 改从 `hostWindow.traitCollection` 解析深浅色模式（修正挂载前读到 `.light` 而在深色模式画黑色边框的缺陷），预览卡外框升至 `1.0pt`（深色白 28%、浅色黑 10%）。
  3. **120Hz Nagram 丝滑展开/折叠动效**（`NagramSendFlightAnimator.swift`、`MessageListV3Coordinator+ToolFolding.swift`、`MessageListInfrastructure.swift`、`LiquidGlassSurface.swift` + 11 个视图）：
     - 新增纯展示层 120Hz 临界阻尼弹簧驱动 `NagramToolGroupMotion`（`stiffness: 256, damping: 32`），包裹在 `ToolGroupOriginalToggle.run` 原子布局外侧，展开时成员行柔滑舒展、下方消息顺滑让位，收起时离场行轻柔上收淡出、下方消息顺滑合拢，同时保持布局缓存、锚定偏移与 `ToolGroupOriginalToggle` 全套门禁零破坏；`SelfSizingCell.prepareForReuse()` 同步清理动画键；
     - 定义 `NagramMotion.smoothFold`（`.spring(response: 0.36, dampingFraction: 0.94)`）统一升级全站 11 处展开/折叠过渡（含模型选择器 180° 平滑旋转箭头）。
- **验证状态**：22 份改动 Swift 文件全过 Swift 5 & 6 解析；`nagram_optics_menu_regression.py`（119 项契约 + 838）、`toolgroup_accordion_regression.py`、`toolfold_linux_check.py`、`ask_card_anchor_regression.py`、`browser_reader_chrome_regression.py`、`browser_tab_ui_regression.py`、`bundle_identity_check.py`、`composer_focus_handoff_regression.py`、`pinned_motion_regression.py`、`home_settings_swipe_regression.py`、`chat_keyboard_viewport_regression.py`、`statusbar_scroll_regression.py`、`streaming_resume_regression.py`、`sidebar_recent_regression.py --source-only`、`chat_swipe_back_regression.py --source-only`、`settings_menu_regression.py --source-only`、`ModelPickerProviderEditTests.swift`、`AppearanceSecondarySettingsTests.swift`、`FolderPagesTests.swift`、`ToggleAnchorMathTests.swift`、`SearchFolderPagesTests.swift` 及 `git diff --check` 全绿；待推远端跑全量 macOS CI 及真机验收。

### 2026-12-14 · 浏览器 Tab Overview 液态玻璃适配 + 合入 `44694147`（120Hz ProMotion / 自定义 Liquid Glass 色调强度 / 移除虹彩微光）（`mod-nagram-composer-focus-20261213`，父 `e99a7f65`，未合入正式 `mod`）

- **改动目标**：修复浏览器新页面 `BrowserTabOverview`（标签页总览）在 iOS 16–25 液态玻璃模式下仍显示原生蓝色 `+` / `完成` 且缺同心玻璃弹窗顶栏的问题；同时将 `44694147`（`mod-glass-tint-120hz-20261214` 的 `b1ce43fc` + `44694147`）全部新增能力合入当前含「胶囊与图标尺寸」与各项精修的版本。
- **核心改动**：
  1. **浏览器 Tab Overview 液态玻璃与主题适配**（`src/ios/Agent/BrowserUse/BrowserSheetView.swift`、`src/ios/Localizable.xcstrings`）：
     - `BrowserTabOverview` 顶栏左上 `+` 接入 `LiquidGlassNavBarIconChrome()`，右上 `Done` 接入 `LiquidGlassNavBarPillChrome()`，外层挂载 `.modifier(LiquidGlassSheetChrome(installsTopFeather: true))` 自动跟随 `38pt`/`36pt` 同心圆角与顶部羽化；
     - 同步读取 `@Environment(\.appTheme)` 适配自定义主题背景、`BrowserTabCard` 占位底色与选中高亮描边；补齐 `"Tab Overview"` 的简/繁体中文本地化（「标签页总览」/「標籤頁總覽」）。
  2. **合入 `44694147` 全部能力**：
     - **120Hz ProMotion**：`src/ios/Info.plist` 启用 `CADisableMinimumFrameDurationOnPhone = true`；6 处自定义 `CADisplayLink` / `CAAnimation` 驱动补齐 `preferredFrameRateRange = (60...120, preferred: 120)`；`scripts/home_settings_swipe_regression.py` 同步补齐 `CAFrameRateRange` 替身；
     - **自定义 Liquid Glass 色调强度（0%–100%）**：`NagramOptics.swift`、`LiquidGlassSurface.swift` 与 `AppearanceSettingsView.swift` 接入 `Liquid Glass`（`跟随系统` / `自定义`）及 `色调强度` 实时滑块，与「胶囊与图标尺寸」（默认 44pt / 紧凑 40pt）在「液态玻璃」分组内共存无冲突；
     - **彻底移除虹彩微光胶囊**：清理 `NagramOptics.swift`、`LiquidGlassSurface.swift`、`ComposerSurface.swift`、`AppearanceSettingsView.swift` 全部 `iridescentCapsuleGlow` / `allowsIridescentGlow` 代码并同步 `scripts/nagram_optics_menu_regression.py`。
- **验证状态**：`Info.plist` `plistlib` 校验、全部改动 Swift 文件 Swift 5 & 6 解析、`src/ios` 零 `iridescent` 残留、`nagram_optics_menu_regression.py`（838）、`browser_reader_chrome_regression.py`、`browser_tab_ui_regression.py`、`bundle_identity_check.py`（4/14）、`composer_focus_handoff_regression.py`、`sidebar_recent_regression.py --source-only`、`pinned_motion_regression.py`、`chat_swipe_back_regression.py --source-only`（86）、`settings_menu_regression.py --source-only`、`home_settings_swipe_regression.py`（17）、`chat_keyboard_viewport_regression.py`、`statusbar_scroll_regression.py`、`streaming_resume_regression.py`（70）、`AppearanceSecondarySettingsTests.swift`、`Localizable.xcstrings` JSON 校验及 `git diff --check` 全绿；推至 `mod-nagram-composer-focus-20261213` 触发全量 macOS CI。

### 2026-12-14 · 外观「胶囊与图标尺寸」44pt/40pt 全站联动切换 + 首页/聊天/列表折叠/朗读胶囊多项实机精修（`mod-nagram-composer-focus-20261213`，父 `23526022`，未合入正式 `mod`）

- **改动目标**：基于 `23526022` 真机实测反馈，将全站 `44pt` / `40pt` 改造升级为默认 `标准 (44pt)` 的外观联动切换（方案 B，五类界面同步缩放不错位），并一并修复首页分节居中、长按预览卡片尺寸统一、聊天顶栏 `16pt` 屏距、输入框浅色按钮背景、分组列表动态展开/折叠圆角闪变与文字重叠、6 处遗漏导航栏胶囊按钮及朗读悬浮胶囊暂停/继续热区。
- **核心改动**：
  1. **外观设置「胶囊与图标尺寸」（方案 B，默认 44pt）**：
     - `LiquidGlassSurface.swift` 新增 `LiquidGlassChromeSizeSettings`（`compact40ptChromeEnabled`，默认 `false` = `44pt / 38pt`，开启 = `40pt / 36pt`）；`LiquidGlassNavBarMetrics`、`LiquidGlassSheetMetrics`、`LiquidGlassNavBarIconChrome`、`LiquidGlassNavBarPillChrome`、`NagramSettingsChrome.swift`（`backCapsuleDiameter`、返回按钮与占位约束监听通知）、`ChatFixedChromeHost.swift`、`ChatToolbarHost.swift`、`ContentView.swift`、`ContentView+SidebarToolbar.swift`、`ContentView+NativeAccordion.swift`、`SidebarNavigationChrome.swift`、`SidebarSurfaces.swift`、`SessionRow.swift`、`NagramGroupedListStyle.swift`（搜索栏高度/圆角/缓存与通知刷新）、`BrowserWebView.swift`、`BrowserSheetView.swift`、`FloatingDocumentContent.swift` 及媒体/表单共 11 个视图全部动态响应；
     - `AppearanceSettingsView.swift` 在「液态玻璃」区新增「胶囊与图标尺寸」下拉菜单（`标准 (44pt)` / `紧凑 (40pt)`）。
  2. **首页视觉对齐与长按预览统一**：
     - `ContentView+NativeAccordion.swift` 恢复 `.padding(.leading, 22)`，`ContentView+SessionList.swift` 恢复 Section header 默认内边距；
     - `SidebarSurfaces.swift` 新增 `memberContextPreviewVerticalInset = 4`（保留 `FolderMemberRowBackground` 的 `memberPreviewInset(compact: true) = 0` 不动）；`SessionListRows.swift` 与 `ContentView+SectionHeaders.swift` 统一独立会话行、分组成员行、折叠分组卡长按抬起预览为 `12pt` 侧距、`icon + 8pt` 同高与动态 `folderCardCornerRadius`。
  3. **聊天顶栏 `16pt` 边距与输入框浅色按钮调淡**：
     - `ChatFixedChromeHost.swift`、`ChatToolbarHost.swift` 与 `NagramSettingsChrome.swift` 统一聊天顶栏水平边距为 `16pt`；
     - `ChatColors.swift` 调淡默认浅色主题 `inputIconBg` 至 `RGB(246,246,249)`（深色与自定义主题不变）。
  4. **`.insetGrouped` 展开/折叠圆角与裁剪修复 + 补齐 6 处次级导航栏胶囊**：
     - `NagramGroupedListStyle.swift` 拦截离场/越界/极矮单元格免刷直角、保持 `UICollectionViewListCell` `masksToBounds = true` 防文字重叠，并在 section 行数变化当帧即时重刷存活单元格圆角；
     - 为 `ThinkingFullSheet.swift`、`FolderAlertsModifier.swift`、`EnvVarImportPreview.swift`、`EnvironmentVariablesView.swift`、`MountedFoldersSettingsView.swift`、`NetworkMountEditorView.swift` 补齐 `LiquidGlassNavBarPillChrome` / `LiquidGlassNavBarIconChrome`。
  5. **朗读悬浮胶囊暂停/继续与点击热区修复（系统语音保持原生）**：
     - `SpeechPlayerControl.swift` 将 `dragGesture` `minimumDistance` 由 `3` 调为 `10`，首钮扩至 `36×40pt` `.contentShape(Rectangle())` 并改为朗读中点击执行 `state.togglePause()`（切换 `pause.fill` / `play.fill`），模型与倍速芯片补齐 `40pt` 点击高度；系统语音保持原生 `AVSpeechSynthesizer`。
- **验证状态**：36 份库文件 + 2 份独立测试脚本通过 Swift 5 & 6 解析；`nagram_optics_menu_regression.py`（838）、`browser_reader_chrome_regression.py`（44pt 默认 + 40pt 紧凑双模式）、`bundle_identity_check.py`（4/14）、`composer_focus_handoff_regression.py`（Swift 5/6 + 9）、`sidebar_recent_regression.py --source-only`、`pinned_motion_regression.py`（32/722/2166）、`chat_swipe_back_regression.py --source-only`（86）、`settings_menu_regression.py --source-only`、`home_settings_swipe_regression.py`（17）、`chat_keyboard_viewport_regression.py`（8/10）、`statusbar_scroll_regression.py`、`streaming_resume_regression.py`（70）、`AppearanceSecondarySettingsTests.swift`（7 个灰色菜单 Picker 全过）、双模式几何实编（`44/38/10/16` 与 `40/36/8/14`）及 `git diff --check` 全绿；待推远端跑全量 macOS CI 及真机验收。

### 2026-12-14 · 全站 44pt 胶囊/圆形/分组方块统一收紧至 40pt 并保持外缘屏距与齿轮等径（`mod-nagram-composer-focus-20261213`，父 `136f9904`，未合入正式 `mod`）

- **改动目标**：在 `136f9904` 基线上将全站 `44pt` 顶部胶囊/圆形按钮、搜索栏胶囊与关闭圆、媒体/浏览器顶部圆形菜单、首页会话头像圆及分组圆角正方形统一改为 `40pt`，同时严格保持左右外缘控件距屏幕边缘的当前距离不变，并将首页左上角设置齿轮放大至与右上角 `>_` 圆圈外径一致（`22pt`）。
- **核心改动**：
  - **导航栏胶囊与屏缘锁定**（`LiquidGlassSurface.swift`、`ContentView+SidebarToolbar.swift`、`NagramSettingsChrome.swift`、`ChatFixedChromeHost.swift`、`ChatToolbarHost.swift`）：
    - `LiquidGlassNavBarMetrics` 保留 `navSlotDiameter = 44`，将 `toolbarCapsuleDiameter` 与 `chatCapsuleHeight` 改为 `40`；
    - `NagramNavBarIconCapsuleButton` 新增 `leading` 靠边对齐（`44pt` 槽内将 `40pt` 圆贴齐左缘或右缘，`16pt` 屏距不变，点击热区维持 `44pt`）；`LiquidGlassNavBarIconChrome` 新增 `alignsToNavSlotEdge` + `NagramNavEdgeSlotProbe`，在 `UINavigationBar` 内保持 `40pt` 视觉圆贴齐 `44pt` 槽外缘（`16pt` 屏距不变）；
    - `NagramSettingsBackCapsuleButton`、`NagramSettingsTrailingHostView`（`16pt` 侧边距）、`ChatLegacyGlassNavBar` / `NagramChatFixedChromeRow`（`12pt` 侧边距）同步为 `40pt` 且外缘屏距不变，并同步更新 `NagramMainNavPlatterCoordinator` 过渡快照与 `installHomeSettingsTapTarget`；
    - 首页左上角 `gear` 在 `ContentView+SidebarToolbar.swift` 与 `NagramSettingsChrome.makeHomeGlyphContentView` 中统一从 `16pt` 调至 `19.5pt`（可视直径 `22pt`，与 `TerminalCircle` 24pt×92% = `22.08pt` 一致）。
  - **搜索栏与媒体/浏览器顶部圆形菜单**（`SidebarNavigationChrome.swift`、`NagramGroupedListStyle.swift`、`ImagePreview.swift`、`MessageImageGallery.swift`、`VideoPlayer.swift`、`AudioPreview.swift`、`MinisMediaViews.swift`、`BrowserWebView.swift`、`BrowserSheetView.swift`、`WebPreviewSheet.swift`、`FloatingDocumentContent.swift`、`SessionEditSheet.swift`、`ScheduledTaskDetailView.swift`）：
    - `SidebarTopSearchMetrics.barHeight = 40.0`（取消圆显式设 `alignsToNavSlotEdge: false`，保持 `16pt` 侧边距）、`NagramGroupedListStyle` 搜索栏高 `40.0` / 圆角 `20.0` / 关闭圆 `40.0`（联动 `capsuleBottomInNavBar` 与 `16pt` 侧边距不变）；
    - 图片预览（`ImagePreview` / `MessageImageGallery` / `MinisMediaViews`）、视频/音频播放器顶栏圆按钮、浏览器 `BrowserReaderChrome.controlSize`（`40pt`）与全屏退出圆、`WebPreviewSheet` 更多圆、QuickLook 浮窗按钮、会话分类圆及定时任务头圆统一为 `40×40pt`，保留原有 `.padding(.horizontal)` 外边距不变。
  - **首页会话圆与分组圆角正方形**（`SidebarSurfaces.swift`、`SessionRow.swift`）：
    - `CompactSidebarRowMetrics.icon = 40`、`folderCardCornerRadius = 15`（`48pt` 卡高 / `52pt` header / `56pt` 步距，保留 `folderSideInset = 12 + folderContentInset = 4 = 16pt` 图标左缘网格与 `10pt` 右内边距）；
    - `FolderComposedIcon` 默认 `diameter = 40`（等比缩放内圆角至 `10.91pt` 与内部四宫格及 `FolderLoadingBorder`）；`SessionRow` 与 `RemoteSessionRow` 头像圆改为 `40×40pt`，运行/挂起环内收为 `38×38pt`（外框 `40×40pt`）。
  - **首页左侧列统一 16pt 左缘对齐**（`ContentView+NativeAccordion.swift`、`ContentView+SessionList.swift`、`nagram_optics_menu_regression.py`）：
    - 手风琴 `.label` 槽位将 `.padding(.leading, 22)` 改为 `.padding(.leading, 16)`，并在搜索/多选回退 `stackList` 的 `Section` `header` 补齐 `.listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))`；
    - 顶部左上 `⚙️` 胶囊（`leading: true` 贴槽左缘 `16pt`）、`"置顶"`/`"最近"`/`"分组"` 标签（`16pt`）、`SessionRow` 圆形头像（`16..56pt`）及分组卡内 `FolderComposedIcon`（`12 + 4 = 16..56pt`）全部严格沿 `16pt` 左缘垂直对齐。
  - **Modal Sheet 外框圆角同心收至 36pt**（`LiquidGlassSurface.swift`、`NagramGroupedListStyle.swift`、`nagram_optics_menu_regression.py`）：
    - `LiquidGlassSheetMetrics.cornerRadius` 由 `38.0` 调至 `36.0`，配合 `40pt`（`R = 20pt`）顶栏胶囊使 `concentricTopInset(forNavBarHeight:)` 顶部边距回到 `36 - 20 = 16pt`（`56pt` 导航栏增 `8pt`、`44pt` 导航栏增 `14pt`），与左右 `16pt` 侧边距严格等宽同心。
  - **文档与回归测试同步**：同步更新 `FolderAppearanceTests.swift`、`GroupedListCornerTests.swift`、`browser_reader_chrome_regression.py`、`nagram_optics_menu_regression.py`、`minismod_accordion_regression.py` 及三份文档。
- **验证状态**：全部 18 份改动 Swift 文件与 2 份测试 Swift 文件通过 Swift 5 & 6 解析；`bundle_identity_check`（4/14）、`nagram_optics_menu_regression`（118/1163/838）、`browser_reader_chrome_regression`（436）、`sidebar_recent_regression --source-only`（56）、`composer_focus_handoff_regression`、`pinned_motion_regression`、`chat_keyboard_viewport_regression`、`chat_swipe_back_regression`、`home_settings_swipe_regression`、`statusbar_scroll_regression`、`streaming_resume_regression`（70/30）、`IOS16PropertyListMitigationTests`（9/9）、`40pt` 实编几何验算、`fixed_pop`、`home_settings_tap`、`chat_back_reliability`、`git diff --check` 全通过；推至 `mod-nagram-composer-focus-20261213` 并触发 `build-ios.yml`（`scope=full`、`macos-latest`）。

### 2026-12-14 · 恢复分组卡片原 52pt 行高与 16pt 同心圆角（保留全部近期修复，`mod-nagram-composer-focus-20261213`，父 `988053fd`，未合入正式 `mod`）

- **改动原因**：`988053fd`（56pt / 18pt 方案 A，Run `49169879766` 全量绿包）构建完成后，用户要求再出一版**行高保持 52pt 不变**的对照/回归版本，保留 `56a26c23`（最近分组防闪现 + 用量页 40pt 玻璃分段与非默认主题对比度）、`75b45a6b`（iOS 16 CoreAnimation 流动边框）以及 `AccordionTestApp.swift` 替身修复与 `folderCardCornerRadius` 统一常量架构。
- **核心改动**：
  - `src/ios/Views/ContentView/Sidebar/SidebarSurfaces.swift`：`CompactSidebarRowMetrics` 恢复 `folderSideInset = 12pt`、`folderContentInset = 4pt`、`folderCardCornerRadius = 16pt`（`folderCardHeight = 52pt`、`folderHeaderHeight = 56pt`、卡片外缝 `8pt`、步距 `60pt`，与 `12pt` 图标圆角 + `4pt` 内边距严格同心；全部卡片表面/遮罩/裁剪/预览继续统一引用 `folderCardCornerRadius`）。
  - `src/ios/Views/ContentView/ContentView+SectionHeaders.swift`：分组卡片右侧内边距恢复为 `10pt`（保持 `12 + 10 = 22pt` 距屏缘不变）。
  - `scripts/accordion-tests/FolderAppearanceTests.swift`：`compactSidebarGeometryTest()` 同步恢复至 `52pt` 卡片、`60pt` 分组步距、`12/4` 边距与 `16pt` 圆角断言。
- **验证状态**：3 份改动 Swift 文件全过 Swift 5 & 6 解析；`CompactSidebarRowMetrics` 52pt/16pt 实编算术验算 PASS；`pinned_motion_regression.py`、`composer_focus_handoff_regression.py`、`sidebar_recent_regression.py --source-only`(56)、`nagram_optics_menu_regression.py`(118)、`bundle_identity_check.py`(4/14)、`fixed_pop`、`home_settings_tap`、`chat_back_reliability`、`git diff --check` 全通过；推至 `mod-nagram-composer-focus-20261213` 并触发 `build-ios.yml`（`scope=full`、`macos-latest`）。

### 2026-12-14 · 分组卡片升级 56pt / 18pt 同心圆角（方案 A）并修复 `MOD UIKit regression tests` 替身编译（`mod-nagram-composer-focus-20261213`，父 `75b45a6b`，未合入正式 `mod`）

- **问题与背景**：
  1. **CI 编译修复（Run `49148113435` / `49149498847`）**：`56a26c23` 在 `NativeAccordionList.swift` 引入 `group.isUnreadSection`，而 `scripts/accordion-tests/AccordionTestApp.swift` 中的测试替身 `struct SidebarGroup` 缺少 `var isUnreadSection = false`，导致 `MOD UIKit regression tests` 编译失败（`SessionRow.swift` 的 iOS 16 CoreAnimation 流动边框已 0 报错通过 macOS Xcode 编译）。
  2. **分组卡片方案 A 呼吸感升级**：恢复 iOS 16 `2pt` 流动方框后，原 `52pt` 分组卡片内边距仅 `4pt`（扣 `1pt` 外卡描边仅余 `3~3.5pt` 净空），视觉偏紧。按用户选定的方案 A，只将分组卡片本体升至 `56pt`（对齐设置页 `56pt` 行高），独立会话与展开组内成员保持 `16pt` 图标净距不变。
- **核心改动**：
  - `scripts/accordion-tests/AccordionTestApp.swift`：`SidebarGroup` 测试替身补齐 `var isUnreadSection = false`。
  - `src/ios/Views/ContentView/Sidebar/SidebarSurfaces.swift`：
    - `CompactSidebarRowMetrics`：`folderSideInset: 12 → 10pt`、`folderContentInset: 4 → 6pt`（保持 `10 + 6 = 16pt` 图标左缘网格不变）、新增 `folderCardCornerRadius = 18pt`（与 `12pt` 流动方框 + `6pt` 内边距严格同心）、`folderCardHeight = 56pt`、`folderHeaderHeight = 60pt`、`folderOuterGap = 4pt`（卡片间外缝保持 `8pt`，折叠分组步距 `64pt`）；独立会话（`52pt` + `8pt` 行距 = 步距 `60pt`）与展开组内成员（`60pt`）保持 `16pt` 图标净距不变。
    - `FolderSegmentBorder`、`FolderSurface`、`FolderCardBackground`、`FolderCardFill`、`FolderWeldStrip`、`FolderMemberRowDropTint` 全部改用 `CompactSidebarRowMetrics.folderCardCornerRadius`（`18pt`）。
  - `src/ios/Views/ContentView/ContentView+SectionHeaders.swift`：分组卡片右侧内边距同步调为 `12pt`（`10 + 12 = 22pt`，右侧时间/图标距屏缘不动）；`FolderDropZone` 侧边距、展开焊接遮罩、`FolderCardPreviewShape` 及 `FolderHeaderContextMenuModifier` 预览圆角同步为 `18pt`。
  - `src/ios/Views/ContentView/Sidebar/SessionListRows.swift` & `NativeAccordionList.swift`：`SessionRowContextMenu`、`FolderLiftPreviewShape`、`liveCardClipPath` 与 `updateLiveCardClips` 全部同步 `CompactSidebarRowMetrics.folderCardCornerRadius`（`18pt`）。
  - `scripts/accordion-tests/FolderAppearanceTests.swift`：`compactSidebarGeometryTest()` 同步更新至 `56pt` 卡片、`64pt` 分组步距、`10/6` 边距与 `18pt` 圆角断言。
- **验证状态**：6 份改动 Swift 文件全过 Swift 5 & 6 解析；模拟 `minismod_accordion_regression.py` 全部 4 份生产切片生成并过 Swift 5 解析；`CompactSidebarRowMetrics` 方案 A 实编算术验算 PASS；`pinned_motion_regression.py`、`sidebar_recent_regression.py --source-only`(56)、`composer_focus_handoff_regression.py`、`nagram_optics_menu_regression.py`(118)、`bundle_identity_check.py`(4/14)、`fixed_pop`、`home_settings_tap`、`chat_back_reliability`、`git diff --check` 全部通过；推送并触发 `build-ios.yml`（`scope=full`、`macos-latest`）。

### 2026-12-14 · iOS 16 安全恢复分组方形流动边框（纯 CoreAnimation GPU 渲染，`mod-nagram-composer-focus-20261213`，父 `56a26c23`，未合入正式 `mod`）

- **问题与背景**：官方 OpenMinis 1.16 在 `[FIX-261107-07]` 中为规避 iOS 16 侧边栏常驻 SwiftUI `TimelineView(.animation)` 引发的 `PropertyList` 栈溢出崩溃（`INV-261104-04`），将 `FolderLoadingBorder` 在 iOS 16 强制设为静态常亮边框（`stillOnThisOS = true`），导致 iOS 16 折叠分组卡片有运行中会话时方形边框不再流动（而头像圆环 `SpinningRing` 仍在转）。
- **核心改动**：
  - `src/ios/Views/ContentView/Sidebar/SessionRow.swift`：
    - 保留 `if #available(iOS 17, *)` 门禁，确保 SwiftUI `TimelineView(.animation)` 严格仅在 iOS 17+ 运行，iOS 16 保持零 `TimelineView`、零 SwiftUI 逐帧失效（完全守住 `[FIX-261107-07]` 崩溃防线）；
    - 为 iOS 16 新增 `FolderLoadingBorderCoreAnimationArc` + `FolderLoadingBorderCAView`：使用纯 UIKit/CoreAnimation `CAGradientLayer(type: .conic)`（起止点 `(0.5, 0.5) → (1.0, 0.5)`，透明/高亮色标 `[0.0, 0.55, 0.97, 1.0]`，尺寸取 `ceil(hypot(w, h)) + 4` 居中防旋转裁角）+ `CAShapeLayer` 连续圆角 `strokeBorder` 遮罩 + `CABasicAnimation(keyPath: "transform.rotation.z")`（1.4s 顺时针匀速循环，60–120Hz `preferredFrameRateRange`，零主线程/AttributeGraph 消耗）；
    - 完整遵守 `accessibilityReduceMotion`（静置 `0.9` 常亮环）、`scenePhase != .active` 暂停、`didMoveToWindow` 离屏停动画、`dismantleUIView` 清理，并同步支持浅/深色外观切换与自定义 `AppTheme.accentUIColor` / `tintColorDidChange()`。
  - 回归门禁同步更新：`src/ios/MinisTests/Standalone/IOS16PropertyListMitigationTests.swift`、`scripts/nagram_optics_menu_regression.py`（118 项接线契约）。
- **验证状态**：`SessionRow.swift` 通过 Swift 5 & 6 `-frontend -parse`；`IOS16PropertyListMitigationTests.swift`（`swiftc` 实编 9/9）全通过；`FolderLoadingBorderTests.swift` 瓦片与边框 9/9 项全通过；`sidebar_recent_regression.py --source-only`（56 项）、`nagram_optics_menu_regression.py`（118 项）、`bundle_identity_check.py`（4/14）、`git diff --check` 全通过；推至 `mod-nagram-composer-focus-20261213` 并触发全量构建，真机待验。

### 2026-12-14 · 修复「最近」分组展开闪现置顶首条 + 用量页玻璃分段与非默认主题胶囊对比度（`mod-nagram-composer-focus-20261213`，父 `4e81ef0d`，未合入正式 `mod`）

- **问题与根因**：
  1. **「最近」展开瞬间闪现「置顶」首条再淡变**（60fps 录屏 `video_1AB84EA3.mp4` + 13P 真机数据实证）：1.16 合并时 `RecentSectionHeaderRow` 改接官方 `UnreadSectionModel.shared.toggleCollapsed()`（带 `withAnimation(.easeInOut(duration: 0.25))`）；同时 `NativeAccordionList.canStartReveal` 仅豁免了 `"Pinned"` 漏了 `"Recent"` 导致点击落入无动画瞬切兜底，`AccordionHostingCell.set` 未隔离复用身份与外部动画事务，使复用池中刚收起的置顶第 1 行 cell 继承了 0.25s crossfade 事务，展开瞬间先画置顶首条再花 0.250s 交叉淡变成真正的最近会话。
  2. **用量页分段控件未适配玻璃 + 顶部分割线闪现 + 胶囊过大与非默认主题偏暗**（截图 `photo_D8F0A340.jpeg`/`photo_EC58B5C7.jpg` + 录屏 `video_17BA721A.mp4` 实证）：`UsageStatsView` 两处 `.pickerStyle(.segmented)`（时间范围、按服务商/按模型）未接入 `LiquidGlassSegmentedControl`；`vm.load()` 本地 SQLite 仅需 ~20ms 却立即把 `vm.isLoading` 置 `true`，导致顶栏下方 `.overlay(alignment: .top)` 的线性 `ProgressView().padding(.horizontal)` 每点一次就闪现 1 帧横线；`LiquidGlassSegmentedControl.Size.pageHeader` 为 52pt 过大，且非默认深色主题（如 Night Tinted）把滑块填成 `appTheme.groupedCardBgUIColor`、轨道填成 `controlFill`，导致在卡片内滑块与底卡同色几乎看不清。
- **核心改动**：
  - `src/ios/Views/ContentView/Sidebar/NativeAccordionList.swift`：`canStartReveal` 与 `dateBucketFoldChanged`、`AccordionRenderSection.expanded` 同步覆盖 `"Recent"` / `isUnreadSection`；`AccordionHostingCell` 新增 `reuseIdentity` 追踪，`.id(reuseIdentity)` + `.transition(.identity)` + `.transaction { $0.animation = nil }` + `UIView.performWithoutAnimation` + `CATransaction.setDisableActions(true)` 同步刷布局，彻底杜绝复用 cell 跨行残影/淡变。
  - `src/ios/Views/ContentView/Sidebar/AccordionCollectionLayout.swift`：`clipsMembersFromTop` 扩展覆盖 `"u:unread"` 与 `"b:Recent"`，使「最近」与「置顶」共享顶部锚定平滑裁剪展开。
  - `src/ios/Views/ContentView/Sidebar/UnreadSectionModel.swift` & `SidebarSurfaces.swift`：`toggleCollapsed()` 仅在挂载了 `UnreadListProbe` 的普通 SwiftUI `List` 路径包 `withAnimation(.easeInOut(duration: 0.25))`，手风琴路径直接改态交由 0.36s UIKit 手风琴驱动；移除 `RecentSectionHeaderRow` 外层多余 `.animation(.easeInOut(duration: 0.25))`。
  - `src/ios/Views/ContentView/Support/LiquidGlassSurface.swift`：`LiquidGlassSegmentedControl.Size.pageHeader` 统一对齐 `.inline` 推理强度胶囊参数（`40pt` 高、`3pt` 内边距、`13.5pt` 字号）；深色模式统一采用高对比度半透明磨砂玻璃（轨道 `white 0.10` + 描边 `0.15`，滑块 `white 0.24` + 描边 `0.22` + 阴影 `black 0.34`），非默认浅色主题采用 `black 0.08` 凹槽 + `white 0.94` 滑块，在 `groupedPageBg` 与 `groupedCardBg` 上均清晰可辨。
  - `src/ios/Views/Chat/UsageStatsView.swift`：时间范围与按服务商/按模型两处接入 `LiquidGlassSegmentedControl(..., size: .inline)`（保留 iOS 26+ / 关闭旧玻璃时的原生 `.pickerStyle(.segmented)` 降级）；`UsageStatsViewModel` 增加带 `loadGeneration` 的 200ms 防抖 `showLoadingBar`，消除快速切换时顶部 1 帧进度条闪现。
  - 回归门禁同步扩展：`scripts/pinned_motion_regression.py`、`scripts/nagram_optics_menu_regression.py`。
- **验证状态**：6 份改动 Swift 文件全过 Swift 5 & 6 解析；`pinned_motion_regression.py`（32/722/2166）、`sidebar_recent_regression.py`（56 源码 + 42 逻辑）、`composer_focus_handoff_regression.py`（Swift 5/6 + 9 接线）、`UsageStatsPageWiringTests.swift`、`nagram_optics_menu_regression.py`（118 项）、`bundle_identity_check.py`（4/14）、`git diff --check` 全部通过；推送至 `mod-nagram-composer-focus-20261213` 并触发 `build-ios.yml`（`scope=full`、`macos-latest`），真机待复测。

### 2026-12-14 · 修复紧凑输入框收起后半段外壳回正（严格底边锚定 + 160ms 有限收拢，`mod-nagram-composer-focus-20261213`，父 `a678832a`，未合入正式 `mod`）

- **真机实证（13P `a678832a` 日志 `00:29:55` & `00:29:58`）**：
  - `[FocusGate]` 两次精准拦截了微信键盘 `dismissKeyboard()` 外部 resign 后 `~10ms` 到达的陈旧 `updateUIView(wants=true)`，确认微信键盘收起键已一次彻底收回。
  - 同时日志揭露了外壳后半段“回正”的三重实证根因：
    1. `.animation(spring, value: isEditingLayout)` 挂在 `inputBar` 内层，外层 `VStack` 在第 0 帧（`00:29:55.629`，`+380ms = 00:29:56.024` 恰好打印 `settled=74.0`）已瞬切到 `54pt` 槽位、`+` 按钮直接随键盘安全区动画（`~250ms`）落底停住；而内层 `ComposerSurface` 围绕中心点 `(0.5, 0.5)` 按弹簧慢缩，导致外壳底边先向下偏移 `+19·(p_kb - p_morph)` 越底，后半段 `+` 已停住而外壳还在往回缩。
    2. 临界阻尼弹簧（`response: 0.30, dampingFraction: 1.0`）物理长尾远超键盘下落时长（真机实测 `+0.48s` 仍有残余，`+1.06s` 仍在回调）。
    3. `.animation` 同时包住 `PastableTextView` 水平 padding，每帧改宽触发 12+ 次 `TextContainerGuard` 告警与 TextKit 重排。
- **核心改动**：
  - `src/ios/Views/Chat/AIChatView/Composer/ComposerCompactLayout.swift`：移除长尾弹簧参数，新增纯 Foundation 的 `ComposerCompactMorphGeometry`（`collapseDuration = 0.16s` 严格先于/同步键盘落底、`expandDuration = 0.24s`、严格底边锚定 `shellOriginY = boundsMaxY - shellHeight`、`floatingPreviewOffsetY`、中间控件渐隐与单行垂直纯 GPU 滑移，所有量在任意进度打断均数学 C0 连续）。
  - `src/ios/Views/Chat/AIChatView/AIChatView+ComposerControls.swift`：新增 `ComposerBottomAnchoredShellLayout: Layout`（3 层：`surface`、`content`、`glow`）、`ComposerBottomAnchoredMorphContainer: View, Animatable`（内部 `.transaction { txn.animation = nil }` 消除子 UIKit/CALayer 中心缩放残留动画与 `PastableUITextView` 逐帧宽重排）、`ComposerFloatingPreviewLiftModifier`、以及由 `Environment` 进度驱动的中间控件淡入淡出与单行纯 GPU 位移修饰器（带附件/多行时自动归零）。
  - `src/ios/Views/Chat/AIChatView/AIChatView+InputBar.swift`：iPhone 紧凑模式切入 `ComposerBottomAnchoredMorphContainer`（iPad/Mac 零改动）。
  - `src/ios/Views/Chat/AIChatView/AIChatView.swift`：仅在 `floatingToolPreview` 上同步挂载 `ComposerFloatingPreviewLiftModifier`，外层 dock `VStack` 保持零 `isEditingLayout` 弹簧。
  - 同步增强 `scripts/composer_focus_handoff_regression.py`（Swift 5 & 6 真编译校验 101 步零底边漂移与双向打断连续性 + 9 项接线）、`ComposerCompactLayoutTests.swift` 及三份文档。
- **验证状态**：Swift 5/6 解析、`composer_focus_handoff_regression.py`（Swift 5/6 + 9 接线）、`chat_keyboard_viewport_regression.py`、`pinned_motion_regression.py`、`ComposerCompactLayoutTests`、`ListDrawerAutoFocusTests`、`ComposerKeyboardRulesTests`、`bundle_identity_check.py`（4/14）、Nagram 118 项接线、`git diff --check` 全部通过；推送至 `mod-nagram-composer-focus-20261213` 并触发 `build-ios.yml`（`scope=full`、`macos-latest`），真机效果待实测。

### 2026-12-13 · 微信键盘一次收起焦点仲裁 + Claude 单实例内层形变与 Nagram 外层同步（`mod-nagram-composer-focus-20261213`，父 `2c2a2023`，未合入正式 `mod`）

- **根因定位（经官方 Minis 与 MinisMod 真机日志交叉验证）**：第三方输入法 `UIInputViewController.dismissKeyboard()`（微信键盘收起键）触发外部 resign 后，`PastableTextView.Coordinator.textViewDidEndEditing` 同步将 `lastRequestedFocus` 置 `false` 而 `parent.isFocused = false` 异步送达 SwiftUI；同一安全区更新周期内落入的旧 `updateUIView(isFocused: true)` 将其误判为新 `false → true` 上升沿，派发未取消且未复核状态的 `DispatchQueue.main.async { tv.allowsFirstResponder = true; tv.becomeFirstResponder() }`，同时因 `isSyncingFocus == true` 跳过回写 `parent.isFocused = true`，导致首击键盘复活、SwiftUI 却落回 `inputFocused == false`，直到第二击才真正收起。
- **焦点同步修复（`src/ios/Views/Chat/ChatInputBar.swift`）**：
  - 新增纯值类型 `ComposerFocusSyncGate`（单调递增 `syncGeneration` + `awaitingResignEcho`）与可取消 `pendingFocusWorkItem: DispatchWorkItem?`。
  - 外部 resign 后吸收 SwiftUI 送达 `isFocused == false` 前的任何陈旧 `updateUIView(true)`，取消在途聚焦任务，并补齐与 `textViewDidBeginEditing` 对称的异步写回兜底；`isSyncingFocus` 仅在真实调用 `becomeFirstResponder()`/`resignFirstResponder()` 时短暂置位，且异步任务执行前二次校验票据与实时 `parent.isFocused` / `tv.isFirstResponder`。
- **单实例连续形变 + 外层键盘零脱节同步（`ComposerCompactLayout.swift`、`AIChatView+ComposerControls.swift`、`AIChatView+InputBar.swift`）**：
  - 外层 dock 保持零独立弹簧，由 UIKit/SwiftUI 键盘安全区唯一驱动（借鉴 Nagram 零脱节原则，避免 Claude 60fps 下弹出压字、收起拉大缝）。
  - `composerCompactBody` 重构为底边锚定单一 `ZStack(alignment: .bottom)`：利用 `hitSlotInset(5) + hitSlot(44) + hitSlotInset(5) == 54 == idleMinHeight` 几何同位，让 `+`、右侧语音/发送槽与 `PastableTextView` 全程保持唯一视图身份不销毁、不交叉闪切；编辑态预留 `editingFieldBottomInset = 51pt` 给常驻底栏，仅底栏中间独有控件（模型胶囊、朗读、退出编辑）平滑淡入淡出并按 `isEditingLayout` 控制 `allowsHitTesting` 与无障碍可见性。
  - 在 `inputBar` 卡片层挂载临界阻尼弹簧（`response: 0.30, dampingFraction: 1.0`，零过冲，尊重减弱动态效果），同步平滑过渡卡片高度（`54pt ↔ 92pt`）、背景玻璃/描边、文本域内边距与中间控件显隐。
- **回归测试与 CI**：新增 `scripts/composer_focus_handoff_regression.py`（Swift 5 & 6 真编译执行生产 `ComposerFocusSyncGate` + 8 项接线校验）并接入 `.github/workflows/build-ios.yml`；同步更新 `ComposerCompactLayoutTests.swift`、`MINISMOD-MASTER-GUIDE.md`、`MOD-CHANGELOG.md`、`upgrade-1.16/TESTS.md`。
- **验证状态**：改动 Swift 5/6 解析、`composer_focus_handoff_regression.py`（Swift 5/6 + 8 接线）、`chat_keyboard_viewport_regression.py`（8+8+9+10）、`pinned_motion_regression.py`、`ComposerCompactLayoutTests`、`ListDrawerAutoFocusTests`、`ComposerKeyboardRulesTests`、`bundle_identity_check.py`（4 目标 14 项）、Nagram 118 项接线全部通过；推送独立分支并触发 `build-ios.yml`（`scope=full`，`macos-latest`），完整编译、UIKit 模拟器测试与真机手感待 CI 及实机复测。

### 2026-12-13 · 键盘收起与置顶按分组展开（`mod-upstream-116-integration`，父 `6ec35e1`）

- `AIChatView` 去掉编辑态驱动整个工具预览 + 输入框 VStack 的 spring 以及 Hide/Show 的二次位置动画，仍在 willHide 选择紧凑布局，不动 `PastableUITextView` 的首次收键保护。
- `CollectionViewMessageListV3` 及 `Coordinator` 的 Scroll、Delegate、Setup、Snapshot、Streaming、PreviewTuck：键盘期间实时高度与临时范围独立于贴底资格；拖动和减速不强置 auto；避免预览额外 glide、延时提交重复扣减和普通更新抢位。手势先结束时等最终视口再判断。录屏无精确事件栈，真机修复效果待复测。
- `NativeAccordionList`、`AccordionCollectionLayout`、`SidebarSurfaces`：置顶同步通知曾可因轻触 tracking 落到无动画路径，且有专用曲线及半行 alpha。删除置顶专用时钟，共用分组的 0.36s 归一化临界阻尼、顶部逐行裁剪、箭头弹簧和下方分区逐帧布局。保留标题固定、真实滚动和 Reduce Motion。快速点按从当前展示进度反转，不把其他分区的中间高度当目标。未改变普通分组曲线及尺寸。
- `scripts/chat_keyboard_viewport_regression.py`、`pinned_motion_regression.py` 新增门禁并接 CI；模拟器 `AccordionTestApp` 走真实 store.toggle，双向检验分组 label/card 物理位移和半行裁剪；同步紧凑布局测试的 1.16 picker 签名。Linux 测试结果见 `upgrade-1.16/TESTS.md`，完整 iOS 编译及 UIKit 待 CI，真机待确认。

### 2026-12-13 · 修复置顶菜单展开折叠时标题位移与抖动（`mod-upstream-116-integration`，父 `f2d326bb`，未合入正式 `mod`）

- **目的**：保留置顶菜单的平滑展开/折叠与箭头旋转动画，彻底消除动画过程中「置顶」标题发生位移、被顶部搜索栏补偿拉动或粘性挤压的问题。
- **改动文件**：
  - `src/ios/Views/ContentView/Sidebar/AccordionCollectionLayout.swift`：新增 `AccordionMotion.easeInOut(_:)`（三次平滑 `3t² - 2t³`）、`visualHeaderY(section:contentOffsetY:adjustedTopInset:)` 与 `anchoredFoldingLabelSection` / `anchoredFoldingLabelY`；展开折叠期间将 Header 单元直接锚定在固定视觉位置且 `alpha = 1`、`zIndex = 1000`，彻底与下方动态高度/裁剪的 Content 分离。
  - `src/ios/Views/ContentView/Sidebar/NativeAccordionList.swift`：置顶分组折叠使用专用 `pinnedDuration = 0.25s` + `AccordionMotion.easeInOut`（分组卡片仍保留原 `0.36s` 弹簧合约）；`beginMotion` / `retargetMotion` 改用 `visibleTop = inset.top - stickyTopOffset` 与 `effectiveContentHeight = max(naturalHeight, searchClearanceMinHeight)` 并禁止隐藏态下拉搜索栏被拖出，消除首屏 52pt 补偿位移；置顶成员行关闭 `slidesDuringReveal` 以 Content 顶部为严格锚点（`y = 0`）做动态高度裁剪；`refreshVisible(skippingLabels: true)` 避免动画起止时重建 Header 宿主视图；`finishMotion` 在偏移未变化时跳过冗余 `setContentOffset`。
  - `src/ios/Views/ContentView/Sidebar/SidebarSurfaces.swift`：`PinnedSectionHeaderRow` 将 `.animation(.easeInOut(duration: 0.25), value: state.isCollapsed)` 严格收敛到 `chevron.down` 箭头图标，标题文字不再参与任何隐式动画。
  - `scripts/accordion-tests/AccordionTestApp.swift`：新增 `pinnedHeaderStationaryFoldTest()` 验证 0.25s `easeInOut`、零标题位移（`< 0.5pt`）、零滚动补偿、Header 恒定 `alpha == 1` 与下方分区平滑跟随。
  - 同步更新 `MINISMOD-MASTER-GUIDE.md`、`MOD-CHANGELOG.md`、`docs/minismod/upgrade-1.16/TESTS.md`。
- **验证状态**：3 份 Swift 源码通过 Swift 5 & Swift 6 `-frontend -parse`；`sidebar_recent_regression.py`（56+42）、`toolgroup_accordion_regression.py`（27+284+48）、`nagram_optics_menu_regression.py`（118 项）、`bundle_identity_check.py`、手风琴 14 份切片 Swift 5 解析与置顶锚点纯 Swift 数学验证全绿；推送后触发新一轮 `build-ios.yml`（`scope=full`）。

### 2026-12-13 · 真机首轮实测 8 项 UI 与输入交互修复（`mod-upstream-116-integration`，父 `5b69c365`，提交 `f2d326bb`，未合入正式 `mod`）

- **目的**：基于 Run `#49063729740`（`b4b52b6d`）真机实测截图与录屏，一次修复 8 项视觉与交互回归：
  1. **分组内会话与未分组会话间距不一致**：为紧凑侧栏新增 `CompactSidebarRowMetrics.folderMemberVerticalInset = normalRowVerticalInset + sessionRowSpacing / 2`（8pt）与 `folderMemberHeight(title:subtitle:)`（默认字号 60pt），与未分组行 `52pt + 8pt rowSpacing = 60pt` 步距完全对齐，头像间距同为 16pt 且保留分组卡片无缝焊接。
  2. **长按展开分组标题下方边框截断**：`FolderHeaderContextMenuModifier` 的 `previewInsets.bottom` 由硬编码 `4` 改为 `isExpanded ? 0 : 4`，避免展开态 `padding(.bottom, 0)` 下被多裁掉 4pt 切入图标底部。
  3. **Sheet 底层页面圆角先保持 10pt 结束后再跳变同心圆角**：重构 `NagramGroupedListStyle.swift` 的 Sheet 底层圆角接管机制——新增 `containerViewDidLayoutSubviews` swizzle 与 `beginRearPresentation` / `beginRearDismissal` / `finishRearDismissal` / `applyRearCornerRadius` / `retargetRearCornerAnimationValues` / `patchedDismissalFromValue`，在弹出首帧即同步并原地重定目标 UIKit 的非加性/加性（`UIViewPropertyAnimator` / `CASpringAnimation`）`"cornerRadius"` 动画，同时在关闭时修补 `fromValue` 避免先回跳 10pt。
  4. **移除分组图标圆角正方形边框线**：`FolderComposedIcon` 移除静态 `plateEdge` 描边（保留底板填充与动态 `FolderLoadingBorder` 加载环）。
  5. **设置与网络/Rootfs/服务商/技能子页图标统一为 29×29 圆角方形**：将残留的 21×21 / 28×28 圆形图标统一迁移为 `NagramSettingsIconBadge` / `NagramSettingsAssetIconBadge`。
  6. **聊天页顶部胶囊下移且出现原生 `< 返回`**：`AIChatView.swift` 将 `.toolbar(.visible, for: .navigationBar)` 改为 `.toolbar(usesFixedChatChrome ? .hidden : .visible, for: .navigationBar)`，紧凑 iOS 16–25 固定玻璃顶栏下彻底隐藏系统导航栏，同时保留 iPad / iOS 26+ / 玻璃关闭时的 `.visible` 保护（同步更新 `TerminalCloseToolbarTests.swift`）。
  7. **紧凑输入框收缩动画生硬卡顿**：在 `AIChatView` 增加 `composerKeyboardHiding` 与 `composerCompactState.isEditingLayout` 弹簧动画（`.spring(response: 0.28, dampingFraction: 0.94)`）及子元素 `.transition(.opacity)`，监听 `keyboardWillHideNotification` / `keyboardWillShowNotification`（并在 `onDisappear` 清理）使输入框与键盘同步平滑收缩而非延迟 300ms 瞬切。
  8. **点击第三方输入法收起键盘按钮需点两次**：`PastableUITextView` 覆写 `resignFirstResponder()` 立即关闭 `allowsFirstResponder = false`、`textViewDidEndEditing` 双重关闸、`hitTest` 仅在 `event?.type == .touches` 时开闸、`textViewDidBeginEditing` 同步刷新 `lastRequestedFocus` 并补充异步回写保护，阻断第三方键盘（微信输入法等）`dismissKeyboard()` 期间随紧凑输入框重排触发的 UIKit 响应链二次回弹。
- **改动文件**：
  - 分组间距、预览与图标：`SidebarSurfaces.swift`、`ContentView+NativeAccordion.swift`、`SessionListRows.swift`、`SessionRow.swift`、`ContentView+SectionHeaders.swift`、`scripts/accordion-tests/FolderAppearanceTests.swift`。
  - Sheet 底层圆角重定目标：`NagramGroupedListStyle.swift`、`scripts/mod_sheet_readback_regression.py`。
  - 设置子页图标统一：`LocalDiscoveryToggle.swift`、`ContainerDnsSettingsView.swift`、`RootfsManagementView.swift`、`MirrorSpeedTestView.swift`、`ModelGroupDetailView.swift`、`ShadowVoiceProviderDetailView.swift`、`SkillsManagementView.swift`、`NetworkMountEditorView.swift`。
  - 聊天顶栏与输入框：`AIChatView.swift`、`AIChatView+ComposerControls.swift`、`ChatInputBar.swift`、`TerminalCloseToolbarTests.swift`。
  - 同步更新 `MINISMOD-MASTER-GUIDE.md`、`MOD-CHANGELOG.md`、`docs/minismod/upgrade-1.16/TESTS.md`。
- **验证状态**：17 份非脚本改动 Swift 文件全部通过 Swift 5 与 Swift 6 `-frontend -parse -enable-bare-slash-regex`；`mod_sheet_readback_regression.py`（新增非加性/加性重定目标与关闭修补用例）、`nagram_optics_menu_regression.py`（118 项）、`bundle_identity_check.py`（4 目标 14 项）、`sidebar_recent_regression.py`（56+42）、`toolfold_fixture_lint.py`、`mod_stability_regression.py`、手风琴 Python 子脚本与 14 份切片解析、`TerminalCloseToolbarTests`、`AppearanceSecondarySettingsTests`、`SendButtonReturnModeMenuTests` 全部通过；待推送后触发 `build-ios.yml`（`scope=full`）做 macOS/Simulator 全量验证与出包。

### 2026-12-13 · 记录 1.16 集成全量 CI 绿包验收（`mod-upstream-116-integration`，仅文档提交，父 `b4b52b6d`，未合入正式 `mod`）

- **目的**：补记源码提交 `b4b52b6d` 的全量 macOS CI 构建结果，不改任何构建源码。
- **CI 验证结果**：[Run #49063729740](https://github.com/GP1250409/OpenMinis/actions/runs/49063729740)（`scope=full`，`macos-latest`）**`completed/success`**：
  - `BUNDLE_ID_SOURCE_PASS targets=4 legacy_entries=14`；`PREBUILT_DEPS_HIT tag=native-deps-1b6045e5468b660a`（含 25 项 `aot-bd14aa62`）。
  - 全部全量回归（Card dark、Layered theme/image/appearance、Attachment URL、Status-bar scroll、Streaming resume、ShowUI、Map、MOD UIKit & 手风琴、Chart layout/bitmap、Tool fold & ask_card_anchor）全绿。
  - `[SDK] iPhoneOS SDK 26.5 < 27.0: passing NO_IOS27_SDK guard for iOS 27 Duo APIs` → `** BUILD SUCCEEDED **`；产出 `Minis-mod-unsigned.ipa`（147,900,473 字节）；`BUNDLE_ID_IPA_PASS signed=False`（四目标 `com.minismod.*` 全通过）；上传工件 `Minis-mod-unsigned` 与 `mod-validation-logs`。
- **改动文件**：仅更新 `docs/minismod/MINISMOD-MASTER-GUIDE.md`、`docs/minismod/MOD-CHANGELOG.md`、`docs/minismod/upgrade-1.16/PROGRESS.md`、`docs/minismod/upgrade-1.16/TESTS.md`。

### 2026-12-13 · 补回 `BrowserSheetView.tabLabel` 与 Xcode 26.6 SDK 下的 `#if !NO_IOS27_SDK` 编译守卫（`mod-upstream-116-integration`，父 `2da970b7`，提交 `b4b52b6d`，未合入正式 `mod`）

- **目的**：Run `49056760361`（`2da970b7`，`scope=full`）已完整通过步骤 1–24（含全部回归测试、25 项 `aot-bd14aa62` 校验、`lame`/`ffmpeg`/`ish`+`libish_aot.a`/`alpine-rootfs`/`rclone` 全量编译并发布缓存 Release `native-deps-1b6045e5468b660a`），在步骤 25 `Build app` 暴露 27 处 Swift 编译报错：1) `BrowserSheetView.swift:614` 调用 `tabLabel(for:)`（1.16 合并时漏留）；2) GitHub 托管 `macos-latest` 最高为 Xcode 26.6 / iPhoneOS 26.5 SDK，不含上游 1.16 新增的 iOS 27.0/27.1 iPhone Duo API（`GeometryProxy.reservedRegions(kind: .division)`、`ToolbarItemVisibilityPriority`、`UIBarButtonItem.visibilityPriority`、`UIBarButtonItemVisibilityPriority`、`UITraitCollection.verticalBarEdge`、`UITraitCollection.systemTraitsAffectingVerticalBarEdge`）。
- **改动文件**：
  - `src/ios/Agent/BrowserUse/BrowserSheetView.swift`：恢复 `private func tabLabel(for tab: BrowserTabPool.Tab) -> String`（与合并前逻辑一致）。
  - `src/ios/Views/ContentView/Support/FoldAvoidance.swift`、`ToolbarVisibilityPriority.swift`、`VerticalBarProbe.swift`、`src/ios/Views/Chat/AIChatView/Floating/FloatingWindowChrome.swift`、`src/ios/Views/Chat/AIChatView/Toolbar/ChatToolbarHost.swift`：以 `#if !NO_IOS27_SDK` 包裹全部 14 处 iOS 27.0/27.1 API 调用，在 iOS < 27 上等价保持原运行期 no-op 返回值，且完整保留上游源码供 Xcode 27+ 无损编译。
  - `.github/workflows/build-ios.yml`：`Build app` 自动检测 `xcrun --sdk iphoneos --show-sdk-version`，SDK 主版本 < 27 时附加 `SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) NO_IOS27_SDK'`，且在构建失败时直接打印 `build.log` 前 80 行 `: error:` 便于排障。
  - 同步更新 `MINISMOD-MASTER-GUIDE.md`、`MOD-CHANGELOG.md`、`docs/minismod/upgrade-1.16/TESTS.md`。
- **验证状态**：全工程 iOS 27 API 守卫扫描 `matches=14 unguarded=0`；6 份 Swift 文件在默认与 `-D NO_IOS27_SDK` 双模式下均通过 Swift 5/6 `-frontend -parse -enable-bare-slash-regex`；`build-ios.yml` YAML 合法；`bundle_identity_check.py`、Nagram 118 项接线、`browser_reader_chrome_regression.py`（436 项）、`browser_tab_ui_regression.py`（27 项）、`TerminalCloseToolbarTests.swift` 与 `ci_validation_scope.py --self-test-pbxproj` 全绿；即将推送并重触发 `build-ios.yml`（`scope=full`，预计命中 `PREBUILT_DEPS_HIT`）。

### 2026-12-13 · 修复 `ChatFixedChromeHost.placeholderKey` 缺少 1.16 `overlayCloseEpoch` 参数（`mod-upstream-116-integration`，父 `886f7ad1`，提交 `2da970b7`，未合入正式 `mod`）

- **目的**：Run `49054947322`（`886f7ad1`）已通过步骤 1–15 与 `MINISMOD_REGRESSION_PASS 10`，并在步骤 16 `minismod_accordion_regression.py` 全量编译 26 份真实 UIKit 生产/测试源码时暴露出唯一 1 处真实生产编译缺口：Mod 独有文件 `ChatFixedChromeHost.swift` 中的 `placeholderKey = ChatToolbarKey(...)` 未传入 1.16 `[FIX-261107-16]` 新增的 `overlayCloseEpoch: Int`。
- **改动文件**：
  - `src/ios/Views/Chat/AIChatView/Toolbar/ChatFixedChromeHost.swift`：`placeholderKey` 补齐 `overlayCloseEpoch: 0`。
  - 同步更新 `MINISMOD-MASTER-GUIDE.md`、`MOD-CHANGELOG.md`、`docs/minismod/upgrade-1.16/TESTS.md`。
- **验证状态**：已排查全部 43 份 Mod 独有 Swift 文件的 1.16 构造器引用无其他遗漏；`ChatFixedChromeHost.swift` 通过 Swift 5/6 `-frontend -parse -enable-bare-slash-regex`，`TerminalCloseToolbarTests.swift`、`chat_swipe_back_regression.py`（86 项）与 `bundle_identity_check.py` 全通过；即将推送并重触发 `build-ios.yml`（`scope=full`）。

### 2026-12-13 · 补齐 `minismod_regression` 侧栏桩与 `MessageListLayout` `AppLogger.fault` 桩（`mod-upstream-116-integration`，父 `abb47315`，提交 `886f7ad1`，未合入正式 `mod`）

- **目的**：Run `49051994884`（`abb47315`）已通过步骤 1–15（含 `Card dark`、`Layered theme` + `appearance_secondary`、`Attachment URL`、`Status-bar scroll`、`Streaming resume`、`ShowUI interaction`、`Map` 模拟器渲染），但在步骤 16 `minismod_regression.py` 报 `cannot find 'UnreadSectionModel' in scope`（1.16 融合后 `SidebarSurfaces.swift` 末尾新增的 `RecentSectionHeaderRow` / `RecentBucketRows` 引用 `UnreadSectionModel.shared`）。同步全量静态闭包审计步骤 16–20，提前发现 `MessageListLayout.deinit`（1.16 `[INV-261109-03]`）调用的 `AppLogger.fault(_:)` 在 `genui-height-tests` 与 `thinking-transaction-tests`（被 `thinking_transaction_regression` 和 `ask_card_anchor_uikit` 共用）的 `ProductionStubs.swift` 中缺失，一并补齐，零改动生产代码。
- **改动文件**：
  - `scripts/minismod_regression.py`：`Pinned.swift` 切片加入最小 `UnreadSectionModel` 测试替身。
  - `scripts/genui-height-tests/ProductionStubs.swift`、`scripts/thinking-transaction-tests/ProductionStubs.swift`：`AppLogger` 补齐 `func fault(_ m: String)`。
  - 同步更新 `MINISMOD-MASTER-GUIDE.md`、`MOD-CHANGELOG.md`、`docs/minismod/upgrade-1.16/TESTS.md`。
- **验证状态**：`minismod_regression --generate-only`、生成切片与两份 `ProductionStubs.swift` 的 Swift 5/6 `-parse`、`ask_card_anchor_uikit --selftest`（26 项）、`toolfold_uikit_regression --source-only`、`chat_swipe_back_regression`（86 项）、`home_settings_swipe_regression`（17 项）与 `bundle_identity_check.py` 全通过；即将推送并重触发 `build-ios.yml`（`scope=full`）。

### 2026-12-13 · 补齐 `appearance_secondary_regression.py` 的 `SettingsList.swift` 依赖（`mod-upstream-116-integration`，父 `fe60e7fb`，提交 `abb47315`，未合入正式 `mod`）

- **目的**：修复 Run `49049892778` 中 `appearance_secondary_regression.py` 唯一剩余编译报错 `value of type 'some View' has no member 'settingsRowButton'`（1.16 `LanguageSettingsView` 调用了 `src/ios/Shared/Platform/SettingsList.swift` 中的跨平台扩展）。
- **改动文件**：`scripts/appearance_secondary_regression.py`（加入 `SettingsList.swift`）；同步更新 `MINISMOD-MASTER-GUIDE.md`、`MOD-CHANGELOG.md`、`docs/minismod/upgrade-1.16/TESTS.md`。
- **验证状态**：已核查 `Shared/Platform/` 全部扩展在侧栏/MinisUI/外观页无其他遗漏引用，`py_compile` 通过；即将推送并重触发 `build-ios.yml`（`scope=full`）。

### 2026-12-13 · 适配 `appearance_secondary_regression.py` 到 1.16 `BundleLanguageOverride.swift`（`mod-upstream-116-integration`，父 `bf842878`，提交 `fe60e7fb`，未合入正式 `mod`）

- **目的**：修复 Run `49049002161` 中 `appearance_secondary_regression.py` 仍从 `MinisApp.swift` 切片 `extension Bundle {` 的问题（1.16 已将其独立移至 `src/ios/Shared/BundleLanguageOverride.swift`）。Run `49049002161` 中 `Card dark`、`image_geometry`、`theme_matrix`（720 项 + 99 张 PNG + `IMAGE_REFLOW_UIKIT_PASS`）、`settings_menu`、`AppearanceSecondarySettingsTests`、`SendButtonReturnModeMenuTests` 与 `APPEARANCE_SECONDARY_SOURCE_PASS` 均已通过。
- **改动文件**：`scripts/appearance_secondary_regression.py`（改为直接编译 `src/ios/Shared/BundleLanguageOverride.swift`）；同步更新 `MINISMOD-MASTER-GUIDE.md`、`MOD-CHANGELOG.md`、`docs/minismod/upgrade-1.16/TESTS.md`。
- **验证状态**：`py_compile`、`minismod_regression --generate-only`、`chat_swipe_back_regression`（86 项）、`home_settings_swipe_regression`（17 项）、`genui_height_regression --source-only`（14/14）、`thinking_transaction_regression --source-only` 全部通过；即将推送并重触发 `build-ios.yml`（`scope=full`）。

### 2026-12-13 · 补齐 macOS UIKit 回归夹具 1.16 符号依赖（`mod-upstream-116-integration`，父 `c08fe26c`，提交 `bf842878`，未合入正式 `mod`）

- **目的**：修复首轮 macOS CI（Run `49045525362`）在 `theme_matrix_regression.py` 暴露的 `SceneMetrics` 缺漏，并顺带审计并一次性补齐全部其余 macOS UIKit 回归夹具在 1.16 生产代码演进后新增的符号与切片边界，零修改生产业务逻辑。
- **改动文件**：
  - `scripts/theme_matrix_regression.py`：编译列表加入生产 `SceneMetrics.swift`（供 `ImageAttachment.swift` 的 `SceneMetrics.bounds.height / 2` 使用）。
  - `scripts/appearance_secondary_regression.py`：`bridges` 补齐 1.16 新增的 `AIChatViewModel.autoCompactKey`、`AutoGroupingSetting` 与 `ProtectedDataGate`。
  - `scripts/minismod_accordion_regression.py`、`scripts/accordion-tests/RowClippingTests.swift`、`WrappedRowGeometryTests.swift`、`AccordionTestApp.swift`：修正 `ProductionUsageCapsule` 切片终点（避开 1.16 文件末尾新增的 `CompletedAtFormat`）、在 `ProductionStackRow` 补齐 `dropRole` 与 `SessionRowInsets`、链接真实 `UnreadPartition.swift`，并补齐 1.16 侧栏测试替身与 `ChatSession`/`MenuKey`/`SidebarGroup` 新增字段。
  - `scripts/genui-height-tests/ProductionStubs.swift`、`scripts/thinking-transaction-tests/ProductionStubs.swift`：补齐 `AssistantTextVisibility` 供 `MessageListLayout.swift` 编译（同时覆盖 `genui_height`、`thinking_transaction` 与 `ask_card_anchor_uikit`）。
  - 同步更新 `MINISMOD-MASTER-GUIDE.md`、`MOD-CHANGELOG.md`、`docs/minismod/upgrade-1.16/TESTS.md`。
- **验证状态**：修改的 3 份 Python 脚本语法编译、`theme_matrix_regression.py --source-only`、`bundle_identity_check.py`、Nagram 118 项接线以及全部生成切片与测试桩 Swift 5 parse 通过；即将推送并重跑 macOS CI（`scope=full`）。

### 2026-12-13 · 同步 1.16 AOT `aot-bd14aa62` 目录与 CI 下载配置（`mod-upstream-116-integration`，父 `e9597c01`，提交 `c08fe26c`，未合入正式 `mod`）

- **目的**：接入在独立分支 `aot-record-bd14aa62`（Run `49043292785`，`ef6a6f63`）真实录制并发布的 `OpenMinis/ish-arm64` `8a61cd5d`（`JIT_CODE_VERSION 10`，ABI `bd14aa62`）全 6 组 25 项 AOT 镜像 Release `aot-bd14aa62`，同步 15 项 Alpine 3.21 最新 `apk add` 包的真实包版本与 40 位 build-id，解除 1.16 远端构建阻断。
- **改动文件**：
  - `src/ios/Agent/ISH/AOJITCatalog.swift`、`src/ios/MinisTests/Standalone/AOJITTests.swift`、`deps/aot/README.md`、`deps/aot/tools/record_local.sh`：保持 5 项 Alpine 3.21.0 捆绑核心库及 sqlite/pillow/webp/jpeg/numpy 共 10 项版本与 build-id 不变；同步 `python3`（`3.12.16-r0` + 10 个 lib-dynload）、`nodejs`（`22.23.5-r0`）、`pcre2`（`10.43-r1`）、`openssh-client-default`/`common`（`9.9_p2-r1`）共 15 项实录文件名、build-id 与 `apkSpec`。
  - `.github/workflows/build-ios.yml`：`AOJIT images` 步骤改为拉取 `aot-bd14aa62` 的 6 份归档（`core imaging node python ssh pcre2`），按目录映射 25 份 `aot_*.S`、清理 `rel.json` 并运行 `verify_aot_inputs.py`。
  - `docs/minismod/MINISMOD-MASTER-GUIDE.md`、`docs/minismod/MOD-CHANGELOG.md`、`docs/minismod/upgrade-1.16/PROGRESS.md`、`docs/minismod/upgrade-1.16/TESTS.md`：同步记录录制、核验与推流状态。
- **验证状态**：`verify_aot_inputs.py` 目录与 `aot-bd14aa62-manifest.json` 25/25 100% 匹配（`abi=bd14aa62`）；抽检 `aot-pcre2.tar.xz` 尾表通过；`AOJITCatalog.swift` Swift 5/6 解析通过；`AOJITTests.swift` 107/107 项全过（`FAIL_COUNT=0`）；`SendButtonReturnModeMenuTests.swift` 与 `bundle_identity_check.py`（`targets=4 legacy_entries=14`）均通过。即将推送并触发 `build-ios.yml`（`scope=full`）做 macOS 全量回归与打包验证。

### 2026-12-13 · 官方 OpenMinis 1.16 正式三方合并（`mod-upstream-116-integration`，双父 `cf87b36` + `91901db`，提交 `e9597c01`，未合入正式 `mod`）

- **目的与基线**：按方案 C 在独立集成分支以真实双父 Git 三方合并同步官方 OpenMinis 1.16（`91901db`，含 v1.16 `57175b98`，共同祖先 1.15 `6eda552`），完整保留上游历史与 MinisMod 全部视觉/交互/稳定性定制。
- **冲突与审查范围**：81/81 显式冲突（79 `UU` + 2 `UD`：删除已迁至 `Shared/Platform/MinisToast.swift` 的旧 `Markdown/Support/MinisToast.swift`，保留 `DraggableFAB.swift`）全部语义合并，116/116 自动合并双改文件全部人工核查完毕（共 197 项，逐项决策见 `docs/minismod/upgrade-1.16/DECISIONS.md`）。
- **核心合并变更**：
  - **身份与工程**：4 目标 / 12 配置（含 `Release-AppStore`）、Handoff 云容器、代理/挂载钥匙串严格保持 `com.minismod.*` / `minismod://` 独立共存；`Localizable.xcstrings` 合并为 4648 条（官方 4592 + Mod 56）；`build-ios.yml` 对齐 1.16 `ish-arm64 8a61cd5d` / `aot-bd14aa62` 25 项镜像校验。
  - **聊天、V3 列表与工具折叠**：融合首屏尾部预览、首填回调、原位测高、键盘跟随叠加 `composerDrop`/`previewTuck`、FNV 稳定 `foldKey`、`resumedFloor` + Mod 双开关（结束后默认开、实时默认关、0–3 尾项可见）、手动折叠锚点与孤儿块显式标记（`restoredWithoutToolResult`）；同步分享导出与 V3 列表。
  - **首页与侧栏**：统一以 1.16 `UnreadPartition`/`UnreadSectionModel` 为单源最近/未读分区，单向迁移旧 Mod 偏好键；保留原生手风琴、52pt 行/卡、顶部搜索栏、`DraggableFAB`（含 `homeFAB` 避让）与玻璃胶囊顶栏；玻璃右键菜单补齐标记已读/未读与移出分组。
  - **浏览器与浮窗**：`BrowserWebView` 迁至 `WebViewSlotView` + `WebViewPlacement` 并新增 `onRelinquish` 移交前恢复阅读器内边距；`BrowserSheetView` 融合 Mod 浮动阅读器与 1.16 标签页概览/全屏/接管交还；`BrowserUseManager` 4 处 KVO 回调补齐 `webView === wv` 校验；`WebPreviewSheet` 玻璃与原生菜单均接浮窗入口。
  - **外观、服务商与回归脚本**：承接 1.16 全部 25 项语言选项、100K–1M 上下文阶梯、`UsageReport`、自定义音色弹窗（补齐 `LiquidGlassNavBarPillChrome`）与跨平台权限列表；同步适配 `appearance_secondary_regression.py`（25 语种与 1.16 桥接）、`streaming_resume_regression.py`（宿主切片 `#if os(iOS)`）、`toolfold_fixture_lint.py`（本文件同名嵌套类型过滤）、`toolfold_uikit_regression.py`（切片边界与 5 项 1.16 桩）及分页/外观独立测试。
- **验证状态与阻断**：
  - Linux 已通过：全量 `src/ios` 898 份 Swift 文件 Swift 5/6 解析、`project.pbxproj` 引用核验、`bundle_identity_check.py`（`targets=4 legacy_entries=14`）、`nagram_optics_menu_regression` 118 项接线、`mod_stability`、`browser_reader_chrome`、`browser_tab_ui`、`sidebar_recent`、`image_geometry`(2251)、`ask_card_anchor`(30)、`statusbar_scroll`、`genui_fold_barrier`(188)、`toolfold_live_thinking_flash`、`attachment_url`、`streaming_resume`(70+30+selftest)、`streaming_resume_scope`(34)、`toolgroup_accordion`(27+284+48)、`toolfold_fixture_lint`、`toolfold_uikit --source-only`、`chart_layout`(3291)、`showui_interaction`(372)、`map_regression`(1294)、`accordion` 静态与 3 子脚本，以及折叠/分享/收缩/标题间隙/导航 UAF/FAB/分页/未读/外观/朗读浮囊/浮窗图文等全部独立单测（详见 `docs/minismod/upgrade-1.16/TESTS.md`）。
  - 待后续完成：macOS Xcode 全量编译与 UIKit 模拟器验收、**私仓 AOT `aot-bd14aa62` 真实录制产出（当前 404，严禁复用旧 `aot-1f3bb5a0`）**、隔离数据升级/回退演练及真机验收。尚未推送、未修改正式 `mod`、未安装。

### 2026-12-12 · 朗读悬浮喇叭锚点稳定（父 73f7cbf，独立候选）

- 录屏 video_41EBC725 中页面静止而喇叭跨过预览和麦克风；旧版本位置恢复吃到自动抬升后的坐标，产生重复限幅风险。
- `SpeechPlayerControl.swift`：无外边距尺寸 + 窗口安全区、右16/底12构造未抬升锚点；每播放器实例首次有效测量恢复一次，同窗超下限旧 Y 修正。避让只动显示；主动拖动接管可见位置，松手重新计算，取消时解除暂停。保留原顶部限制、收起、速度及关闭行为。
- `SpeechCapsuleGeometryTests.swift`：新增 390×844 / dy=94.33、尺寸切换与拖动接管；空轴断言直接比较 CGSize.zero 而非平台格式。Linux 拆跑生产几何与接线、万组随机窗口、Swift 5/6 parse 通过。完整构建待 CI；真机验带工具卡片静置、键盘开关、拖放、退出重进和旋转，未证实运行时唯一根因。

### 2026-12-12 · Sheet 后层圆角与长草稿回读（父 ccca365，独立候选）

- `NagramGroupedListStyle.swift`：旧玻璃 iPhone 上，前层 38pt 不动；仅对已裁切、有圆角且缩窄、露顶的 presenting view / 上层容器按显示宽度折算半径，不修改 UIWindow。关闭前还原，取消关闭重套，关玻璃还原。未匹配 UIKit 宿主时不动。真机验模型选择、连续开关与取消拖退。
- `ChatInputBar.swift`：只在溢出草稿手拖后抑制不变插入点的可见请求；不固定 offset。编辑、换选区、替换文本或失焦释放，输入法标记及 VoiceOver 放行；避免重复改色与滚动开关。真机验长中文停在开头、再输入、选区、上滑发送。
- 新 `scripts/mod_sheet_readback_regression.py` 跑生产方法及替身；本地几何、回读、IME 分支、Swift 5/6 parse、Nagram 通过。无真机事件追踪，不能据此断言 UIKit 实际裁切层和自动定位路径；完整编译待 CI。

### 2026-12-12 · 持久化顺序、诊断隐私与设置竞争（候选，父 4acb160）

- 独立后台快照可能乱序：共享 JSON 代次和 SQL 任务尾链，串接显式删除与恢复 diff，读回防旧；旧同步及恢复避免先报告后延迟发布。未改变合并优先级或引入跨库事务。
- 删除发送、草稿、分享、队列、停止、标题及分组建议诊断的正文片段，保留结构数据；不追溯清理旧日志，不代表全应用日志已审计。
- 审计查询只接收可见且版本相符的结果，日志路由白名单与加载代次，推理等级提交检查当前组与可选值。未改手势及动画。
- 本地 Swift 5/6 parse，新回归 80 快照/160 顺序事件、读回与路由，拆跑恢复接线及规则，侧滑和 Nagram 通过。Linux 无 xcrun，未验完整 iOS 编译、模拟器、真机和实际 iCloud 交错。双文档同提交。

### 2026-12-12｜紧凑首页列表与分组主题描边（快进合入 `mod`）

- 基线：原 `mod` 为 `f4c1e7d`，是 `c9df90c` 的祖先，本次快进保留原提交链；本组首页改动从 `fb77dc4`（共享页面滑动松手弹簧）起步。
- `c18a6c1` / `b1d2e1c`：普通 iPhone 首页分组卡片可见高度为 **52 pt**，左右各向内收 **6 pt**（外侧 12 pt + 内侧 4 pt），图标仍在原有 16 pt 网格，标题横向位置不变。44 pt 圆角方形和内部小圆不缩，方形底色覆 6% 黑；补齐 `SessionRow` 构造器的紧凑模式参数。搜索、多选、分栏沿用原布局。
- `247b3b1`：普通字号独立会话行本体 **52 pt**，相邻行之间另留 **8 pt**（不加尾部空档），44 pt 头像边到边 **16 pt**，与折叠分组的 44 pt 方形相邻留白相同；展开成员不插断卡片的空档。折叠动画遮罩及底弧使用卡片相同的 12 pt 侧距；外卡静态描边与动态底弧统一为 **1 pt**。
- `99a120b` / `c9df90c`：默认主题保留边框色，不强加方形白线；非默认主题仅在对比不足时补强外卡描边或给方形加内描边。UIKit 动态底弧和 SwiftUI 静态描边共用颜色策略，不改主题全局 `toolBorder`。`SidebarFolderPalette` 放在独立主题与 UIKit 回归目标都编译的 `NagramOptics.swift`，避免主题目标找不到符号。
- 源码提交 `c9df90c` 的 [全量构建 #48965232828](https://github.com/GP1250409/OpenMinis/actions/runs/48965232828) 成功，主题托管、MOD UIKit 和 IPA bundle 门禁通过；最终主题修正的真机外观仍需单独验收。合入后的文档提交不改构建源码。

### 2026-12-12｜共享页面滑动松手弹簧 A/B（父提交 `2d1a4a1`）

- 首页正文右滑打开设置、设置根页左滑退出、会话正文右滑返回、设置子页正文右滑返回共用一个驱动：拖动保持原有 1:1 和阈值，松手从最后进度以有符号速度接到 ζ=.85、response=.30s 的弹簧。系统取消不提交；减少动态效果沿用 UIKit 旧收尾。
- UIKit 仍管理完成、取消和路由交接。定时驱动按身份结束；会话正文已决定提交且素材完整时，固定顶栏在松手时启动原有形变，不等手势驱动到端点，不重复提交；原生边缘返回和点按不变。
- 不改 WebApp 松手触发关闭、系统边缘返回、列表滚动或控件按压；不支持弹簧中二次接管。生命周期替身测试执行共享生产驱动；真实 UIKit 交接、60/120 Hz 帧感及取消后快速重试仍需真机验证。

### 2026-12-12｜设置根页松手弹簧 A/B（父提交 `b875128`）

- 参考 Nagram-iOS [`4680227`](https://github.com/NextAlone/Nagram-iOS/tree/4680227) 中 `TouchEffect`、`NavigationTransitionSpring`、`NavigationContainer` 与 `NavigationTransitionCoordinator`。玻璃按钮已采用独立按下/松手参数与 presentation transform，不重复迁移；原版导航把追手目标与释放弹簧分离，并允许在弹簧途中再次接管。
- 仅设置根页左滑关闭：内容和右缘沿用既有跟手和提交阈值；松手后把有符号的 pt/s 除以宽度，让阻尼比 0.85、响应 0.30s 的弹簧接续当前位置与速度；系统取消不提交。屏幕刷新逐帧推进同一个 UIKit 交互时间轴，端点再 finish/cancel，不更换页面或重起一段动画。
- 不移植追手弹簧和二次接管，不改首页进设置、点「完成」、会话、菜单、子页及顶栏。减少动态效果继续走原有收尾。独立轨迹测试验证速度连续、反向、边界和有限收尾；iOS 编译和实机帧表现需另验。

### 2026-12-12｜设置根页向左关闭（父提交 `283fb7c`）

- 首页仍向右拉出左侧设置面板；设置根页改为向左拖动关闭，设置向左退出，首页从右侧露出。「完成」按钮共用同方向退场，非交互 Reduce Motion 渐隐路径保留。
- 内容与右缘分别接收左滑，位移与释放速度映射到同一个进度轴，沿用原跟手、取消和提交逻辑。设置子页仍按原有右滑 pop；不改会话返回、首页进设置、WebApp 或系统原生入口。设置搜索、控件和横向滚动不接管。
- 共享策略回归新增 11 项覆盖方向、右缘归属、进度、快速提交及反拉取消。真机验收重点：根页正文和最右边、反拉取消后重试、右滑不关闭根页、子页右滑仍只退一层。

### 2026-12-12｜固定会话返回路由与侧滑清理（父提交 `e58a35e`）

- 13 号包实机：左上返回有按压反馈、菜单可开，故障时原生左缘也不能退；录像期间导航路径未变。现有证据不能判定是触摸取消、SwiftUI 返回动作未生效，还是过渡状态所致。
- 紧凑会话的固定返回按钮仅在合法抬手后向 `ContentView` 请求移除当前栈顶一层；固定行不依赖缓存的页面 `dismiss`，过渡中的点击最多等一笔 UIKit 完成回调，届时重新确认窗口、宿主、栈顶、路由和呈现状态。快速换会话不消费旧行的请求。
- 内容侧滑仍用原来的跟手驱动；UIKit 完成或 animator 完成时按驱动身份收尾，启动失败时释放代理，兜底不抢占活跃过渡。原生边缘仍走系统识别器；已有旧玻璃恢复器拒绝重叠导航并记录判定。补 `ChatBack` / `ChatSwipeAB` 日志，不改胶囊尺寸、菜单或顶栏交接动画。
- 新增 15 项生产方法回归和 UIKit 控件的按下／抬手／取消断言，接入 MOD UIKit 门禁。iOS 编译及真机触摸与连续取消重试须另行验收。

### 2026-12-11｜点按返回首页保留设置按钮首击（父提交 `97af068`）

- 复现路径：会话页点按返回，首页齿轮一出现立即点击，设置不打开；页面稳住后再点才生效。旧版仅在 `UINavigationBar.hitTest` 内解除持隐，覆盖不到父栏不可命中或真实工具栏正在挂载的窗口。
- 仅在旧版玻璃紧凑栈、UIKit 已接受非交互会话返回且首页顶栏开始显现后，以真实齿轮静止区域挂载无视觉、无无障碍元素的临时触摸按钮。仅处理一次确实完成的 `touchUpInside`；如 UIKit 尚未交接，暂存意图，成功落地后走真实设置按钮共用的 `openSidebarSettings`。取消、离开前台、换页或销毁时不投递；完成后原生齿轮可命中则永远优先，临时热区最多再接受 0.25s（已按下的触摸可完成）。不合成触摸或修改视觉交接、侧滑、工具/闹钟、设置栈及原生玻璃。
- 新增生产首击状态 15 项回归，保留整栏交接 52 项；接入必跑 MOD UIKit 门禁，模拟器夹具另测 5 项真实 UIButton 的事件接线。HIT 流程、设置首击与原位动画是否完整仍以真机复测为准。

### 2026-12-11｜修复整栏返回回归脚本的 macOS 编译（父提交 `0925aea`）

- Run `48748817417` 在 `MOD UIKit regression tests` 的独立 Swift 测试编译阶段退出：macOS 的 Foundation 仅暴露 `CGRect` 声明，缺少坐标初始化器和 `minX` / `maxX`。`fixed_pop_regression.py` 按平台条件导入 `CoreGraphics`，保留 Linux 兼容；不改生产代码、不跳过任何测试。Linux 同一入口 52 项通过；macOS 和模拟器结果以新 CI 为准。

### 2026-12-11｜点按 / 已提交侧滑复用整栏交接，父栏对称恢复（父提交 `c6154c3`）

- 点按不再在 dismiss 前单独遮掉/定时淡掉旧标题；UIKit 接受非交互 pop 与确认侧滑提交后，都调用 `commitFixedChromePop`，复用已有 `startFixedChromeReleaseMorph` 绘制会话/首页两侧胶囊；中央首页标题固定在缓存的静止位置，按同一次页面 settle 的进度淡入，取消侧滑不启动提交动画。
- 删除 `c6154c3` 的子视图类型扫描抑制、仅恢复子 alpha、完成后额外 0.15s cross-fade 和保留标题副本分支；改为只持有父 navigationBar 的原 alpha，一次捕获、布局重申、取消还原，成功返回 Home 显式恢复父 alpha=1。UIKit completion 同一无动画事务隐藏两种临时表面、恢复真实栏；SwiftUI 托管内容仍下一主队列安全拆除，不再拆掉正在跑的淡出。
- 无 host / 标题副本 / 完整渲染素材，或开启 Reduce Motion，放弃接管并同时清掉标题与父栏抑制，走原生路径；不修改识别器、页面转场、设置/WebApp 导航或键盘布局。延续父提交已带的 `6eb5b7c`、`4c3adbc`，不混入其他分支。
- 涉及 `ChatFixedChromeHost.swift`、`NagramSettingsChrome.swift`、导航独立契约、Nagram 门禁；新增 `scripts/accordion-tests/fixed_pop_regression.py`，直接提取并执行生产 pop/alpha 方法 52 项，接入必跑 MOD UIKit 门禁，同时生成真实 UIKit 父栏恢复 5 项断言（CI 执行）。
- 本地 Swift 5/6 parse、生产方法 52 项、Nagram 118+7+1163+838（handoff 8）、状态栏 52+5+23+23 通过。广义导航独立脚本基线 4 失败，新版剩 2 项基线已有无关失败（按钮 padding / transcript dismiss），无新增。完整 UIKit/Xcode 编译与真机视觉、首击、快速重入、Reduce Motion 待 CI / 实机，不把静态回归当作验收。


### 2026-12-11｜点按返回改为与侧滑相同的原位交接（基线 `4c3adbc`）

- 录像对比：侧滑返回时顶栏整条原位淡出、首页标题「Minis」在原位淡入，没有横向位移；点按返回则旧标题一帧消失，随后首页自己的标题与终端按钮从屏幕左边缘横向扫入，顶栏出现两套控件。
- 点按也走侧滑那条路径：pop 期间隐藏入页导航栏内容，首页标题副本按静止位置绘制并淡入，旧会话标题 0.18s 淡出，交接时两条栏交叉淡出 0.15s。
- 侧滑分支与取消逻辑未改；没有标题副本时退回原生行为，不会把中间留空。

### 2026-12-11｜恢复原有边缘手势，修正返回标题和三处输入 / 朗读控件（基线 `b2a38f7`）

- 首页、会话、设置、沉浸式 WebApp 的手势恢复到 `678bc42`，撤掉后续自定义热区及其仲裁；保留与手势无关的首页滚动条和输入提示修正。
- 固定会话标题在真实返回按钮动作里先退场，再发出 dismiss；侧滑仍沿用旧路径，保留取消逻辑。只处理中央区域，左右按钮不随之隐藏。
- 扬声器浮层的关闭控件扩大可点区域并让按钮点击与拖动共存，统一由全局朗读状态关闭并停止。输入栏模型胶囊随剩余空间下的内容自然伸缩，两个按钮分别复用已有模型和推理面板。语音正中麦克风统一成 34pt，保留 44pt 点击区域。

### 2026-12-11｜点按返回时会话中央标题同步退场（基线 `87e94a2`）

- 录像 `video_D121BDB5.mp4`：点击返回后旧会话标题胶囊比首页退场慢；侧滑已正常。让非交互 Chat → Home 也使用 `2a6ebb0` 的同一呈现帧交接，点按从已提交状态开始，交互侧滑仍只在确认完成后淡出，取消不淡出。
- 过渡协调器晚到时在布局接管，仅匹配会话到首页端点。保留边侧按钮、原生轻动效路径与 UIKit 完成交接。真机待验。

### 2026-12-11｜修复 UIKit 手势编译与首页滚动指示条（基线 `4f7667a`）

- Run `48698613659` 在 `MOD UIKit regression tests` 失败：`UICollectionViewDelegate` 没有列表行滑动操作的两个 selector。清理设置根页、会话/设置子页和首页三处引用。保留 UITableView 合法的声明检查；UICollectionView 通过横向滚动与已接管的子手势仲裁，不调用配置闭包。
- 原生首页滚动指示条关闭 UIKit 的额外安全区调整，单独按导航栏与可见搜索槽定位；搜索展开且位于顶端时以搜索槽下的首分区为起点，不改内容 inset、偏移或分区布局。Swift 与回归本地校验，实际位置待真机。

### 2026-12-11｜补齐 MOD UIKit 模拟器回归的设置手势依赖（基线 `b2c9762`）

- Run `48696946967` 在 `MOD UIKit regression tests` 的独立 Swift 编译阶段失败：编译清单有 `NagramSettingsChrome.swift`，但漏了其新增依赖 `SettingsSwipeBackPolicy.swift` 和 `SettingsSwipeBackChrome.swift`。
- 在 `scripts/minismod_accordion_regression.py` 中添加两份生产源文件；不跳过回归，不改运行时行为。点按返回时标题延迟退场的问题留在后续独立修复。

### 2026-12-11｜内容区手势覆盖首页、设置、WebApp；紧凑提示单行（基线 `185b16b`）

- iPhone 首页普通内容右滑松手打开设置；设置根页跟手关闭，子页跟手 pop。WebApp 内容随手指移动，松手回弹或关闭原有盖板；保留横滚、缩放及正在处理的选字手势。未注入网页脚本，纯 JS 手势无法保证完全识别。
- 会话内容右滑及表格、代码卡整块让位继续保留；首页、设置、网页按命中视图及当前交互决定是否让位，不改 iPad 分栏。
- 紧凑输入占位固定一行；待机垂直居中，编辑和光标对齐。提示长则回退到本地化短句，不缩字、不滚长句；输入本文仍可换行，用量轮播仍按原逻辑工作。

### 2026-12-11｜会话内容区跟手右滑返回（基线 `01ca8ea`）

- 参考 `NextAlone/Nagram-iOS@4680227`：`NavigationContainer` 允许 `.right`（`rightEdge + rightCenter`），因此支持内容区起滑；识别器默认边缘 `16pt` 不是总热区。
- 在紧凑 iPhone 会话栈移植独立的公开 UIKit 百分比交互 pop：非系统边缘的内容区按水平意图接管，随手指移动；松手完成或回弹，系统取消永不提交。原生左缘返回不替换，设置、WebApp 与首页入口不扩成全页。
- 明确排除 Markdown 代码卡和表格（不靠 `contentSize` 猜测），保留横向分页/横滑、输入与选字、行操作及录音优先。涉及 `ChatSwipeBack*`、现有会话栈接线和表格/代码附件。

### 2026-12-11｜首页与 WebApp 左缘手势（基线 `678bc42`，前序 `f1ff2c8`）

- 紧凑 iPhone 首页左缘右滑打开现有设置，搜索、多选、会话页及导航转场期间禁用；原入口保留。
- `MinisLeftEdgePan` 统一首页设置与沉浸式 WebApp 关闭的 24pt 起手区；单指、方向门禁，松手 48pt，或 18pt 以上且速度至少 420pt/s。系统交互式返回不替换。
- 参考 `NextAlone/Nagram-iOS@4680227` 的 Display 识别器默认 16pt 边缘区与 `NavigationContainer` 的逐帧返回进度；24pt 是 MinisMod 试用值，不是 Nagram 参数。Swift 5/6 语法检查；真机手势仲裁与跟手效果待验。

### 2026-12-11｜统一会话输入框（父提交 `f4fd8c5`）

- iPhone 待机/语音 54pt，聚焦 92pt 起；统一外壳正圆弧，模型胶囊与加号同为 34pt 高，主按钮原位切换。键入 `/` 保留命令，移除紧凑编辑态的斜杠按钮。
- 模型沿用标题栏已有选择器。朗读最新回复沿用现有右侧播放控制，不另加播放条。
- 语音薄壳麦克风居中，现有上下文和额度提示同位轮播，识别完成后回填草稿、不自动发送。

### 2026-12-10｜侧滑返回时稳定首页顶部羽化与搜索框（父提交 `2a6ebb0`）

- 首页搜索框在侧滑期间仍可见却短暂上移到标题行，落定后再移回。紧凑原生首页仅在导航栏真实稳定时保存底边，未激活的搜索框用它补偿转场中的 SwiftUI overlay 起点变化；搜索框照常随首页水平移动。保留现有下拉高度、开关、输入焦点和分栏路径，不在 UIKit completion 追加动画。

- iOS 16–25 旧玻璃的普通紧凑首页由原生列表控制器持有顶部羽化，直接绘制在列表上方；沿用控制器缓存的首页导航栏底边，不再使用独立 SwiftUI 叠层的安全区变化来决定这一路径的羽化高度。确认返回、取消侧滑或点返回均不重挂羽化、不另做淡入，胶囊及标题转场保持不变。
- 搜索下拉继续按滚动进度调整羽化；搜索激活、选择、分栏和 iOS 26+ 保留原路径。新增 UIKit 所有权回归；最终逐帧合成需实机核查。

### 2026-12-10｜会话标题胶囊在侧滑返回时提前交接（父提交 `bfbd20c`）

- 录屏中首页已到位、两侧按钮已变形，旧会话标题仍和「Minis」重叠。只调整中央槽：拖动保持会话胶囊固定，首页标题裁切在露出区域且避开中央；确认返回后，以会话页剩余可见宽度为同一时钟，前 55% 淡完旧中央槽，随后 30% 打开首页中央裁切。取消不启退场。
- `NagramSettingsChrome.swift`、`ChatFixedChromeHost.swift`：形变层中央单独衰减；形变未能建立时只遮罩真实行中央，保留两侧；UIKit completion 同事务还原所有权，延后拆托管视图，不改手势、设置、iOS 26 原生玻璃或输入框。
- 验证：Swift 5/6 解析与侧滑标题几何回归；后续以 CI 产物检查慢拖取消、快速甩出、接近终点才松手，以及形变回退。

### 2026-12-10｜首页纯文本标题随侧滑露出（父提交 `11856ff`）
- 问题：固定会话顶栏把聊天胶囊挂在导航容器上后，Chat → Home 弹栈期间首页导航栏被整体压隐（`alpha = 0` + 按钮隐去），拖出的首页**没有标题**，直到 UIKit 完成才一帧内出现。本提交只补这一块：首页纯文本标题（原生 item 标题，否则应用显示名 `Minis`）随首页一起滑入、被已露出的首页区域裁切，落地即原生矩形。
- 参考 Nagram `NavigationBarTransitionLayer.liftedLayout`（L136-159）：到达侧栏内容抬到自己屏幕上、裁剪取「自己屏幕未被离开侧覆盖的一段」、内容按 `screen.minX` 平移（L146-152 / L156）。纯几何 `NagramHomePlainTitleRevealGeometry` 与该规则逐行对应，并可在 Linux 上用真实 `CGRect` 编译执行。
- 轻量非交互视图 `NagramHomePlainTitleRevealView`（`clipView` + `UILabel`）：`isUserInteractionEnabled = false`、**不重写 `hitTest`**、不装识别器、`isAccessibilityElement = false`，每帧动作在 `CATransaction.setDisableActions(true)` 内，不叠加任何自己的动画。
- 启动范围严格限定：仅 `!isPush && isInteractive`（真实交互式 coordinator）；push、静止页、程序化 pop 一律不建；Reduce Motion 下不建（系统此时交叉淡入，没有可裁的「已露出页面」）。视图插在 `navigationBar` **之下**，因此永远在恢复的原生栏与始终置顶的固定 Chat 行之下——**不解压整条导航栏、不动按钮 alpha**。
- 几何：每帧读 `.to`（Home）/ `.from`（Chat）两页面的 presentation 几何（`CALayer.presentation()` + `convert(_:to:)`，无动画回退 model），转到导航容器坐标；`CADisplayLink` 用 `.main` + `.common`（拖动时 `UITrackingRunLoopMode` 也跑），目标对象弱持有协调器。原生标题矩形优先取 `navigationBar.topItem?.titleView`（只读栏自身 item，**不扫描视图树**），SwiftUI `.principal` 未发布时用同字体、同 44pt 带、`restingSafeTop` 的居中度量为兜底；字符串优先原生 item 标题（`navigationItem.title` / bar item title / title view 的无障碍标签），否则应用显示名（默认 `Minis`，与首页 `.principal` 的默认值一致）；**不引入会话模块依赖**（UIKit 回归夹具单独编译该层）。
- 收尾同一事务、先于栏恢复：`finishFixedChromeHandover` 在 `nav.navigationBar.alpha = 1.0` 之前 `stopFixedChromeHomeTitleReveal()`（提交/取消同一路径，杜绝双标题）；`beginFixedChromeTransition` 开头回收上一轮残留；`finishHandover`、`teardown` 同样回收；另有 4.0s 上限与逐帧自检（无 window / 无拖动且无 `transitionCoordinator` 即退休）。`invalidate` + 所有权清空同步完成，只有「移除一个无内容普通 UIView」延后一个主线程 turn。
- 未改：手势识别与优先级、转场时长/弹簧、松手形变（`startFixedChromeReleaseMorph` 路径）、Home 胶囊几何、输入栏（composer 另开 worktree）。
- 真机核对：①慢拖侧滑，标题随首页从左侧滑入并被聊天页边缘裁切；②松手提交，标题随页面落位、完成瞬间由原生栏接替（不闪、不双）；③松手取消，标题随首页退回左侧消失，聊天胶囊不动；④打开「减弱动态效果」重复 ①–③，应保持旧行为（无额外标题）；⑤iPad / 关闭液态玻璃 / iOS 26 行为不变。
- 验证：`swiftc -parse -swift-version 5` 三个文件通过；几何枚举在 Linux 上用真实 `CGRect` 编译执行 10 组断言通过（起点/静止/拖动中/部分露出/终点/RTL/交叉淡入/零宽）；`ChatChromeRecurringInvariantsTests` 新增 **G 段 33 条全通过**，全文件失败集合与父提交 `11856ff` 完全一致（A/C 与 F 段 2 条既存失败，非本改动引入）。

### 2026-12-10｜固定会话顶栏「松手后单层胶囊动画」（父提交 `eac72d8`）
- 按 Nagram `NavigationBarPlatterTransitionView.endInteraction`（L662-679）与 `switchTo`（L682-803）的分段：拖动期间胶囊静止，**确认提交的松手**才在原地形变。上一版在 UIKit 完成时硬切，现补充这一次释放的视觉。
- 只在 `notifyWhenInteractionChanges` 的 `!isCancelled` 分支启动（取消的侧滑不建任何视图，固定行原样不动）；方向固定为 Chat → Home：渲染器 `bottom = Home`、`top = Chat`、`beginTransition(isInteractive: true, toTop: false)`，随后 `endInteraction(towardTop: false)`，绝不反向。复用既有 `NagramSettingsPlatterTransitionView`（同一套弹簧、原地 bloom/blur 消隐、materialize、reduce-motion），未新增依赖。
- 出站槽位取自固定行自身的度量与宿主自身 frame（`NagramChatFixedChromeMetrics` + host.frame，无页面树扫描）：返回/省略号沿用既有 glyph 助手，标题胶囊用桥接传入的**真实标题内容**并 `nagramSuppressGlassSurface = true`（只渲染内容，不叠加第二层玻璃）。Home 槽位走既有 `buildHomeSide`（真实缓存胶囊 ID/几何/染色）。
- 单一视觉所有者：同一 `CATransaction` 内隐藏固定行、显示渲染层；`refreshFixedChromeSuppression` 与 `takeFixedChromeOwnership` 在形变存续期间都不会把行恢复可见（重挂载/重试同样）。UIKit 完成（或既有有界兜底）时在同一事务内**同步**只做「隐藏渲染层 + 清所有权」，`stopAndClear()`/`removeFromSuperview()` 与临时 `UIHostingController` 标题的释放延后到下一次主线程 turn 并 `withExtendedLifetime` 持有，避免在转场回调内拆 SwiftUI 承载视图（d45 族崩溃/悬挂视图路径）；完成早于渲染器时只裁掉尾部，不留双面或空白；下一次转场先回收残留。
- 标题胶囊几何用公开 `UIHostingController.sizeThatFits(in:)`（iOS 16+）测量，并**明确标注为近似**：固定行未发布逐胶囊锚点，因此只在行自身的中段带宽内使用；若提案尺寸被撑满（内容自适应到给定宽度）即视为形状未知，**不启动形变**、退回原有一次交接，绝不猜形状或叠两层。
- 验证：`swiftc -parse` 两个改动文件通过；`ChatChromeRecurringInvariantsTests` 新增 F 段 11 条全部通过（A/C 两条既有失败与 `e727b28` 一致，与本改动无关）。CI 增量基线 `eac72d8`，改动文件均在 `ALLOWED_FIXED_CHROME_EXACT_FILES` 内，无需调整作用域脚本。

### 2026-12-10｜固定会话顶栏系统侧滑归属（`65ce826`，基线 `e727b28`）
- 按 Nagram 的拖动/松手分段，观察系统侧滑及真实转场端点，拖动和结算时保持会话固定行、压住首页工具胶囊。UIKit 完成才按取消/提交交接；缺回调的兜底只在系统无手势、无转场时生效。未改手势热区、设置栈或首击逻辑。
- CI 以上次成功的 `e727b28` 为增量基线，导航相关精确路径不回退全量渲染回归；保留真实 UIKit 门禁、App 编译及包标识校验。

### 2026-12-10｜固定会话顶栏 Swift 编译修复（父提交 `882e52d`）
- CI `#48470437207` 的模拟器编译开始检查真实宿主后，发现导航容器 view 的隐式解包丢失、跨文件调用了 `private` 查找函数。布局现在只读已加载并解包的容器 view；同模块共享导航查找函数。转场归属及门禁不变。

### 2026-12-10｜固定会话顶栏 UIKit 回归编译接线修复（父提交 `2cafeaa`）
- CI `#48468231960` 在 `MOD UIKit regression tests` 停止：独立模拟器夹具显式编译导航协调器，却未包含新增固定顶栏宿主。补入真实 `ChatFixedChromeHost.swift`、现有 `SpeedTier.swift` 和从生产文件原样抽取的标题键、返回胶囊声明。未跳过门禁，未修改 App 运行代码。

### 2026-12-10｜`mod-fixed-chat-chrome-20261210`（父提交 `815faa4`）
- 独立 A/B 候选：把聊天顶栏胶囊改为「独立固定层」，不再由页面内的行 + 转场浮层两份存在。新增 `NagramChatFixedChromeHost` 挂在导航容器 `UINavigationController.view` 上（页面与 `navigationBar` 之上），用独立 `UIHostingController` 承载真实可交互的返回、标题、`...` 菜单；页面 `.safeAreaInset` 只保留 48pt 占位与 banners。
- 归属：`NagramChatFixedChromeRegistry` 在聊天 VC 上记录 host；`NagramMainNavPlatterCoordinator` 改为固定层路径（不再对 Home↔Chat 建浮层）。Home 顶栏隐去与固定 Chat 行出现放在同一个 `CATransaction`；UIKit 完成（含取消侧滑）为唯一交棒点：Pop 提交隐藏固定行并恢复 Home 顶栏，取消则保留固定行。1.6s 仅作兜底，不再依据几何/透明度扫描。
- 返回路径：固定行使用 `AIChatView` 显式传入的 `onBack`（原 `dismiss` 动作），host 内不读取 `\.dismiss`。环境（appTheme/colorScheme/locale/layoutDirection/dynamicTypeSize/sizeClass/壁纸着色）显式注入，菜单与键盘行为不变；iOS 26+ 与设置页路径未改。
- 失败兜底为终态：host 安装失败（响应链无导航控制器）后该页放弃固定层并显示原页面行，二者不会同框；页面内行的挂载只发生在放弃之后。
- 权衡：Home→Chat 的 `⚙️↔‹` 原位形变动画不再经过浮层（改为 host 挂载瞬间的单帧交接，必要时保留 Home 行直至交接），换来「任意时刻只有一层」的结构性保证；真机需确认交接瞬间与侧滑中返回热区的观感。
- 验证：`swiftc -parse -swift-version 5/6`（4 个 Swift 文件）；`scripts/nagram_optics_menu_regression.py` 新增 7 条结构性契约 + 11 条可执行归属/取消/兜底断言（`NAGRAM_FIXED_CHROME_OWNERSHIP_OK`）。真机 iOS 16–25 与 iOS 26 需独立构建验收。

### 2026-12-10｜`mod-glass-handoff-d45c3c4-compare-20261210`（父提交 `d45c3c4`）
- 独立 A/B 构建候选。Home ↔ Chat 的浮层和实时按钮在 UIKit 完成（含取消侧滑）时交棒；不等玻璃回弹，不从 `hitTest` 临时补救。视觉尾段可早于旧版截断；真正的 UIKit 转场仍不合成点击。
- Chat 探针只在下一主队列批量发布边缘和中心可见性，旧探针拆卸不得释放新探针。浮层立即隐去、下一主队列移除其 SwiftUI 内容；临时压隐只还原实际记录的 alpha，探针未到时只压隐明确标记的 Chat 实按钮。
- 涉及 `NagramSettingsChrome.swift`、`ChatToolbarHost.swift`、`nagram_optics_menu_regression.py`；iOS/UIKit 运行态须用独立构建真机验收。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-10 · 转场只保留一套顶栏胶囊
- **实机问题**：进入会话的转场中出现两套胶囊（两个 `‹`、两份标题胶囊、两个右侧胶囊），其中叠加的一套不应出现。
- **改动**：共享浮层存在期间，每次导航布局都重新确认“真实顶栏持隐”。探针已挂载时由其统一隐藏；尚未挂载时，只在顶栏高度带内直接隐藏真实玻璃胶囊与两侧按钮，并记录原始透明度，交接时精确还原。标题只在浮层真正拥有中间槽位时隐藏，避免浮层无标题时留下空白。
- **验收**：进入会话、返回首页、侧滑来回都应只看到一套胶囊；停稳后真实按钮可点，搜索与底部输入框不受影响。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-10 · 统一设置与聊天顶栏的转场触摸交接
- **实机复现**：从某个技能编辑页返回技能列表，马上再点 `‹`，有时没反应。设置栈与 Chat → Home 不同，修复放在共享协调器而非技能页。
- **设置**：左侧返回和右侧操作胶囊都只从真实触摸且 UIKit 已落定时做视觉交接，取消浮层和重排延至命中测试出栈；返回热区不再依赖 UIKit 标题透明度。前次非交互转场未完成时，最多保留一次匹配目标控制器的返回请求并在落定后执行；交互手势、取消、另一次栈变动及超时均不得误退。
- **首页与会话**：保留首页三颗胶囊的即时触摸交接；推入聊天、或取消侧滑而留在聊天时，UIKit 落定就交还聊天返回、标题和菜单，避免继续持隐。
- **验收重点**：技能/模型分组/服务商等多层设置连续返回，右侧排序及添加，搜索激活/关闭，聊天推入及侧滑取消后的首击，首页齿轮/工具/闹钟。无需合成点击。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-10 · 修复返回首页后齿轮首击无效
- **问题**：Chat → Home 原生页面已返回，玻璃浮层仍在回弹；真实首页按钮还透明，画面上只显示不可点击的动画副本。
- **改动**：仅在 UIKit 确认返回完成且浮层仍在收尾时，真实 `home.nav.*` 胶囊热区内的触摸在导航栏原生 `hitTest` 前解除持隐。原始触摸交给真实控件，不模拟点击；浮层立即隐藏、下一主队列周期拆除。点击空白不打断回弹；取消返回、正常推入及未开旧版液态玻璃不触发这条路径。
- **真机验收**：分别点返回、侧滑松手后立刻点齿轮，应只按一次即进入设置；侧滑取消留在聊天，点击首页顶栏空白不误开设置。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-10 · 历史会话标题入场、同款胶囊弹簧回弹、输入框虹彩微光
- **历史会话标题**：`94a8ea1` 实机反馈标题晚出。Push 初始只预隐藏两侧，`.center` 槽位就绪后才由浮层持有中间标题；标题独立布局探针合并异步刷新，迟到槽位接管已可见标题时不二次淡入。已加载的本地历史会话预填列表标题，不等待 SQLite 异步刷新；草稿行为不变。未增加整页强制布局。
- **同款胶囊**：不同页面的同槽同图标（例如设置页 `‹ → ‹`）不再跳过原地 `ScalePulse`，保留单份图标，不交叉虚化；交互式返回在松手确认时触发，取消仍停在原页；尊重减少动态效果。
- **聊天输入框**：复用「虹彩微光胶囊」开关，在 iOS 16–25 为输入框外层增加青紫辉光与渐变描边，原生与回退路径均覆盖；保留连续圆角、键盘布局和用量警示，iOS 26+ 不变。
- **验收**：本地 Swift 5/6 语法检查与 Nagram 接线/逻辑回归通过；动态效果仍需实机验证。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-09 · 修复 `LogManagementView` 拆分 `LogFilesListView` 后 `tab` 作用域编译报错
- **问题根因**（CI Run `48303836625` / `4dbcb6c` `build.log` 唯一编译错误）：
  - `9740556` 将 `logsBody` 拆分为独立子视图 `LogFilesListView` 时，`.nagramSettingsTrailingBar` 内的 `if !vm.logFiles.isEmpty && tab == "logs"` 遗留在 `LogFilesListView` 中，导致 Xcode 报 `LogManagementView.swift:303:40: error: cannot find 'tab' in scope`。
- **改动方案**：
  - **`LogManagementView.swift`**：将 `@State private var showShareSheet`、`.nagramSettingsTrailingBar`（条件改为 `!vm.logFiles.isEmpty && displayedTab == "logs"`，与首切 0.26s 滑块延迟对齐避免滑行期触发导航栏重排）及 `.sheet(isPresented: $showShareSheet)` 上移至外层 `LogManagementView`，同时保持 `LogFilesListView(vm: vm)` 完全隔离、切 Tab 零重建。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-09 · 新增「虹彩微光胶囊」外观开关（仅 iOS 16–25，默认关闭）
- **改动目的**：应用户需求将 Stitch Loop (`_variant:glow`) 风格的青紫虹彩发光胶囊作为可选开关加入 MinisMod，且不改动 iOS 26+ 原生液态玻璃。
- **改动方案**：
  1. **`NagramOptics.swift`**：`NagramOpticsThemeBridge` 新增 `iridescentCapsuleGlowStorageKey = "iridescentCapsuleGlowEnabled"`、`iridescentCapsuleGlowDidChangeNotification` 与 `isIridescentCapsuleGlowEnabled`（iOS 26+ 恒为 `false`，且受 `liquidGlassLegacyEnabled` 总开关约束）。`NagramGlassUIView` 针对 `cornerMode == .capsule` 懒加载 4 层 CoreAnimation 光学层（底部宽域青绿→淡紫径向辉光 `#aef5ed → #b8baf88a → #b4b8ec24`、底部中心光斑 `#a2f2eac7`、暖白内反光 `#fff8e4b3` 与 `CAShapeLayer` 1pt 遮罩的 4 色渐变描边 `#bfc2f8 → #bce0f8 → #e2fafa → #faf7e6`），深色模式自动降饱和压暗保可读性，并完整接入 `animateShape` / `clearShapeAnimations` 120Hz 转场动画及 `NagramGlassSwiftUIBackdrop` 实时刷新。
  2. **`LiquidGlassSurface.swift`**：无 `CABackdropLayer` 兜底路径同步适配 `isIridescentCapsuleFallbackActive`（SwiftUI `RadialGradient` + `strokeBorder`）。
  3. **`AppearanceSettingsView.swift`**：在 `if #available(iOS 26.0, *)` 的 `else` 分支「液态玻璃」分组内新增 `虹彩微光胶囊` / `Iridescent Glow Capsules` 开关（受 `.disabled(!liquidGlassLegacyEnabled)` 约束，使用 `performLiquidGlassCrossDissolve` 平滑切换并广播通知）。
  4. **`scripts/nagram_optics_menu_regression.py`**：新增第 44 项接线契约校验。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-09 · 彻底根治推理强度与日志分段切换残余卡顿（子视图隔离 + 后台 WAL 异步读取 + 弹簧保活）
- **问题根因**（复核 `dc3772b` 源码）：
  1. `dc3772b` 的 CI (`48265277626`) 因 macOS runner 容量不足失败未产出 IPA，且其源码仍存在 3 处残余主线程卡顿风险：
     - `LiquidGlassSegmentedControl` 点击后通过无延时 `DispatchQueue.main.async` 立即回写外部 binding，导致 `ModelGroupDetailView` 改写页面级 `@State localThinkingLevel` 立刻全量重建整张大 `List`（第 1 帧重建 + `0.32s` 写 store 第二次重建），且 `LogManagementView` 改写 `@State tab` / `displayedTab` 时连带重算包含 `logsBody` 在内的整棵视图树（并反复 `.filter` 过滤文件数组）。
     - `LiquidGlassSegmentedControl` 文本 `.font(weight:)` 套了隐式弹簧动画，且 `LiquidGlassSegmentedThumbUIView.layoutSubviews()` 在宽/高微抖 `> 0.5pt` 时直接 `removeAnimation` 砍断进行中的 GPU 弹簧。
     - `ConfigAuditView.reload()` 仍在 `@MainActor` 主线程同步查询 200 条 SQLite 记录并解码 `ReadableSummary` JSON，同时 `coarseRelativeTime` 逐行新建 `DateFormatter`。
- **改动方案**：
  1. **`LiquidGlassSurface.swift`**：分段按钮文字改用 `.transaction { $0.animation = nil }` 防止父 `List` cell 重测尺寸；`LiquidGlassSegmentedThumbUIView.layoutSubviews()` 在检测到 `nagramSegmentSlide` 正在滑行时不再中断移除，而是从当前 `presentation` 位置平滑续接弹簧。
  2. **`ModelGroupDetailView.swift`**：将推理强度选择器与 `@State localThinkingLevel` / `0.32s` 防抖提交 / `onDisappear` flush 抽离至独立轻量子视图 `GroupThinkingIntensityControl`，点击分段时外层 `ModelGroupDetailView` 与 `List` 0 次重建。
  3. **`LogManagementView.swift`**：`LogManagementViewModel.loadAsync()` 在后台线程一次预分组 `runningFiles` / `crashFiles` 为存储属性；拆分独立的 `LogFilesListView` 与 `LogManagementView` 的 Tab 状态彻底隔离，切换 Tab 仅更新 GPU 合成层 `opacity` / `allowsHitTesting`，双 `List` 0 次重建。
  4. **`ConfigAuditLog.swift` + `ConfigAuditView.swift` + `ConfigAuditEntry.swift` + `ConfigReadable.swift`**：补齐 `Sendable` 声明；新增 `ConfigAuditLog.loadSnapshotAsync(limit:scope:)` 通过 `Task.detached` 打开独立 `SQLITE_OPEN_READONLY` WAL 只读连接在后台完成 SQLite 查询与 JSON 解码；`ConfigAuditView` 全面切换至 `reloadAsync()` 并复用静态 `shortDateFormatter`。
  5. **`scripts/nagram_optics_menu_regression.py`**：新增第 43 项接线契约。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-09 · 方案 A 零同框胶囊转场（含 Push/Pop 对称标题胶囊）+ 全站搜索栏 14pt 上下对称间距
- **问题根因**（对照 `NextAlone/Nagram-iOS` `NavigationBarTransitionLayer` / `NavigationBarPlatterTransitionView` 源码及三张 `@3x` 实机截图像素实测）：
  1. **转场中两屏胶囊可能同框或重影**：
     - `NagramChatLegacyBarProbe.applyDirectEdgeButtonHold` 此前仅同步隐藏左右 `UIButton`，未同步隐藏中间标题胶囊的 `NagramGlassUIView` 与文本视图；且 Home → Chat Push 故意传 `includeCenter: false`，导致聊天页真标题胶囊随页面滑入与首页胶囊同框，并在首次挂载时未在第 0 帧即持隐。
     - `NagramMainNavPlatterCoordinator` 仅按 `"ButtonBarButton"` 隐藏首页按钮，首页纯 UIKit `NagramNavBarIconCapsuleButton`（内含 `NagramGlassUIView`）可能在松手 `0.24s` 渐入 `Minis` 标题期间提前浮出重影；设置页 `layoutBackdrop()` 未将 `activePlatterView` 维持在最前层。
  2. **搜索栏上下间距失衡**：
     - 首页 `IMG_9080.JPG` 顶部胶囊底边至搜索框顶边实测仅 `4.3pt`（`SidebarTopSearchMetrics.topPadding = 4.0`），远小于技能/环境变量页的 `14.0pt`；下方 `置顶 >` 视觉底距 `17.7pt`（`bottomPadding 8pt + 32pt label 内边距 ~9.5pt`）。
     - 技能页 `IMG_9077.JPG` 与环境变量页 `IMG_9078.JPG` 搜索栏顶距为 `14.0pt`，但因 `44pt` 胶囊向下溢出 `52pt` `_UINavigationBarSearchContainer` 达 `+6pt`，叠加原生 `8pt` 底部内边距损失共吃掉 `14pt`，导致搜索栏底边至首个分组卡片仅剩 `0.33pt`（几乎贴死）。
- **改动方案**：
  1. **`NagramSettingsChrome.swift`**（严格对齐 Nagram 方案 A：交互拖拽全程仅显示出发屏固定胶囊，松手确认后原位 `Spring(0.416, bounce: 0.25)` 切换，两屏胶囊全程不同框）：
     - `NagramChatLegacyBarHoldState` 新增 `shouldStartNewChatBarHeld` 第 0 帧预持隐，Push 启动前预武装、交接完成自动清除；`applyDirectBarChromeHold(held:centerHeld:)` 同步隐藏/按原 `alpha` 恢复聊天顶栏全部 `UIButton`、`NagramGlassUIView` 与中间标题胶囊叶子视图。
     - `NagramMainNavPlatterCoordinator` 对 Home ↔ Chat 的 Push 与 Pop 均统一开启 `includeCenter: true`（Push 原位 `materialize`，Pop 原位 `dematerialize`）；Push 同步淡出首页 `Minis` 标题（`fadeHomeNavBarTitleOutForPush`）；新增 `isHomeBarCapsuleChrome` 同时覆盖 `NagramGlassUIView`、`ButtonBarButton`、`ButtonBarStackView` 与边缘 `UIButton`，确保松手淡入 `Minis` 标题时首页真实胶囊严格保持隐藏直至 `onSettled` 单帧交接；冷启动直入会话在 `syncNavBarDuringTransition` 静默补采首页完整槽位（不打断交互拖动手势）。
     - `NagramSettingsNavBackdropAttachment.layoutBackdrop()` 持续保底 `activePlatterView` 位于 `nav.view` 最顶层；`NagramSettingsPlatterTransitionView.updateSide` 补充 `minY` 变更判定。
  2. **`SidebarNavigationChrome.swift`**：以技能页 `14pt` 上边距为统一基准，调整 `SidebarTopSearchMetrics` 为 `topPadding = 14.0`、`bottomPadding = 5.0`（配合 `32pt` 列表标题内部 `~9.5pt` 顶距实现视觉底距 `~14.5pt` 上下对称）、`activeTopPadding = 5.0`（激活态 `slotHeight(63) - 5 - 44 = 14.0pt` 底距对称）。
  3. **`NagramGroupedListStyle.swift`**：新增 `searchBarDrawerBottomCompensation = 14.0` / `searchBarActiveBottomCompensation = 3.0` 与 `syncSearchBarBottomSpacingIfNeeded`，为全部挂载 `UISearchController` 的 `.searchable` SwiftUI `List`（含技能页、环境变量页及各搜索 Sheet）精准补足 `contentInset.top` 并保护静止顶偏不触发误展开，使底距由 `0.33pt` 恢复至 `~14pt`（与顶距 `14pt` 严格上下对称），关闭液态玻璃时自动完整还原。
  4. **`scripts/nagram_optics_menu_regression.py`**：更新第 36 项并新增第 42 项方案 A 转场与 14pt 对称间距接线契约。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-09 · 分段滑块升级 120Hz GPU `CASpringAnimation` + 点击用户消息显示时间单帧零抖动
- **问题根因**（实机验收 `d32d2f5` 与 `点击发送消息显示时间页面抖动.MP4` 反馈）：
  1. **日志与推理强度分段选择仍有轻微卡顿**：`LiquidGlassSegmentedControl` 仍依赖 SwiftUI 主线程 `.offset` 动画，而 `ModelGroupDetailView`（`0.08s`）与 `LogManagementView`（`0.06s`）在滑块滑行中途触发 `ProviderConfigStore.updateGroup` / 首次挂载 `ConfigAuditView`，造成主线程抢帧。
  2. **点击已发消息显示/隐藏时间页面抖动**：`BridgedWholeMessageV3.toggleUserTimestamp()` 在第 0 帧先翻转 `bridge.showUsage`，再通过 `NotificationCenter.receive(on: DispatchQueue.main)` 延迟到第 1 帧才执行 `reconfigureUserTimestampCell`；第 0 帧新内容在旧高度 cell 内垂直居中使气泡跳动 ±11pt，第 1 帧 `ds.apply` 又先回退估算高度再自测高且未做 `preResizeOffset` / `cardAnchorPlan` 锚定。
- **改动方案**：
  1. **`LiquidGlassSurface.swift` + `ModelGroupDetailView.swift` + `LogManagementView.swift`**：将 `LiquidGlassSegmentedControl` 滑块升级为纯 UIKit 渲染服务层 `LiquidGlassSegmentedThumbUIView`（`CASpringAnimation(keyPath: "position")` + `120Hz CAFrameRateRange`），点击瞬间先向 GPU 渲染服务提交弹簧动画再于下一周期提交外部 binding，全 App 5 处分段控件彻底免疫主线程 SwiftUI `List` 重建；同时将推理强度 store 写入与日志「配置变更」首次挂载分别顺延至滑块落地后（`0.32s` / `0.26s`）。
  2. **`MessageListInfrastructure.swift` + `MessageListV3Coordinator+BridgeUpdates.swift` + `BridgedWholeMessageV3.swift` + `MessageListV3Coordinator+FooterHeight.swift`**：新增直连回调 `CellStateBridgeV2.onToggleUserTimestamp` → `toggleUserTimestampInPlace(messageId:)`，彻底消除异步 `NotificationCenter` 跳帧，在同一 RunLoop 周期内原子完成状态切换、精确自测高、`ToggleAnchorMath.preResizeOffset` 预钳位、`setMeasuredHeight` 布局与 `cardAnchorPlan` 像素锁顶，消除 ±11pt 双段抖动。
  3. **`scripts/nagram_optics_menu_regression.py`**：新增第 41 项接线契约。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-09 · 对齐 Nagram 交互式右滑返回与导航栏胶囊转场动画
- **问题根因**（对比 `minismod转场胶囊动画.MP4` 与 `nagram转场胶囊动画.MP4`）：
  1. **1.6s 安全兜底在慢速手势拖拽中途提前销毁转场层**：`NagramMainNavPlatterCoordinator` 与 `NagramSettingsGlassHold` 在转场启动瞬间即启动 1.6s 定时器，未区分 `isInteractive == true`；实机慢速右滑返回超过 1.6s 时 `activePlatterView` 被提前拆除。
  2. **`NagramChatLegacyBarProbe` 在 `layoutSubviews()` / `updateUIView()` 内同步修改 `@Published var isHeld`**：iOS 16 SwiftUI 禁止布局周期内发布状态变更，导致 `<` / `...` 的 `.opacity` 可能失同步或卡死在透明态。
  3. **中央标题胶囊切片丢失 `horizontalSizeClass` 且离屏首帧未布局**：`ChatLegacyGlassNavBar` 传给 `NagramPlatterContentSliceView` 的 `titleContentOnly` 未转发 `.environment(\.horizontalSizeClass, horizontalSizeClass)`，`UIHostingController` 内 `usesCompactGlassNav` 退化为 `false`，且未在 `didMoveToWindow()` 刷新布局；同时 `LiquidGlassSurface` 未监听 `nagramSuppressGlassSurface`。
  4. **交互式右滑期间缺少层级与兜底保护**：UIKit `UINavigationController.viewWillLayoutSubviews()` 会将 `navigationBar` 重新提至 `platterView` 之上并恢复 `ButtonBarButton.alpha`；冷启动直入会话时 `cachedHomeSlots` 为空会直接放弃胶囊转场；`notifyWhenInteractionChanges` 使用异步 `Task` 延迟调用 `endInteraction` 造成松手卡顿与竞态。
- **改动方案**：
  1. **`NagramSettingsChrome.swift`**：
     - `NagramMainNavPlatterCoordinator` 与 `NagramSettingsGlassHold` 改为仅在非交互转场或手势松手（`notifyWhenInteractionChanges` / `markSettled`）后才启动 1.6s 兜底，拖拽全程（无论持续多久）顶部 `<`、标题胶囊、`...` 均稳固悬浮在屏幕顶部不动，完全对齐 Nagram。
     - `notifyWhenInteractionChanges` 与完成回调改用同步 `MainActor.assumeIsolated` 零帧延迟触发 `endInteraction(towardTop:)`（`< ↔ ⚙️`、`... ↔ >_` 按 `Spring(0.416, bounce: 0.25)` 原地变形，标题胶囊原地虚化淡出，同时首页 `Minis` 标题平滑渐入）。
     - `NagramSettingsNavRegistry` 接入 `prepareBeforeSetViewControllers`、`syncIfManaged`（`viewWillLayoutSubviews` 保底 `platterView` 最前层）与 `syncBarIfManaged`（持续隐藏首页 `ButtonBarButton` 并在交互拖拽期隐藏首页 `navigationBar` 避免重叠）。
     - `NagramChatLegacyBarProbe` 改为纯 UIKit `CATransaction` 同步隐藏/恢复 `<` 和 `...` 按钮（0ms 零闪烁），并将布局期 `@Published` 同步安全延后且在无转场时自愈恢复；新增 `NagramMainNavPlatterCoordinator.ensureInstalled(on:)` 与冷启动首页几何兜底槽位。
     - `SideSlot` / `Platter` 支持按侧控制 `suppressesShadowInLightMode`（聊天胶囊悬浮期保持 Nagram 浅色柔和阴影），`NagramPlatterContentSliceView` 在 `didMoveToWindow()` 强制无动画首帧布局。
  2. **`ChatToolbarHost.swift` + `LiquidGlassSurface.swift`**：`titleContentOnly` 转发 `horizontalSizeClass`、`chatWallpaperTintEnabled`、`dynamicTypeSize`；`LiquidGlassSurface` 响应 `nagramSuppressGlassSurface` 彻底屏蔽底层材质/描边/阴影。
  3. **`scripts/nagram_optics_menu_regression.py`**：新增第 40 项接线契约。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-09 · 技能/环境变量默认隐藏搜索框 + 设置二级页第 0 帧标题预填 + 日志页切换防卡顿
- **问题根因**：
  1. **「技能」和「环境变量」进页跳动**：两页均使用 `.searchable(..., placement: .navigationBarDrawer(displayMode: .always))`，push 进页时强制撑开搜索栏导致页面跳动。
  2. **设置二级页顶部标题延迟显示**：`5ccb0f7` 为消除 3× 整页同步布局卡顿移除了 `prepareBeforePush` 中的 `layoutIfNeeded()`，导致 iOS 16–18 下 `toVC.navigationItem.title` 在 push 启动瞬间尚未被 SwiftUI 写入，首帧结束后标题才突然弹出。
  3. **日志页「日志 / 配置变更」切换卡顿**：除公共分段控件问题外，`LogManagementView` 每次切换都销毁重建整张 `ConfigAuditView` 列表，且 `ConfigAuditView.onAppear` 在主线程同步读取 SQLite 并解码最多 200 条 JSON 审计记录，阻塞滑块首帧。
- **改动方案**：
  1. **`SkillsManagementView.swift` + `EnvironmentVariablesView.swift`**：将 `.searchable` 的 `displayMode` 改为 `.automatic`（默认收起、下拉露出，消除进页跳动）。
  2. **`NagramSettingsChrome.swift` + `SettingsSheet.swift` + `ModelGroupsView.swift` + `ProviderInstancesView.swift`**：新增无阻塞 `NagramSettingsTitlePreseed` + `.nagramPreseedNavTitle(_:)`（触摸按下时通过只读 `hitTest` 轻量记录目标标题，永远返回 `nil` 不拦截手势），在 `prepareBeforePush` 中 0ms 预填 `toVC.navigationItem.title`（零 `layoutIfNeeded()`），实现第 0 帧标题丝滑随页进入。
  3. **`LogManagementView.swift` + `ConfigAuditView.swift`**：首次切至「配置变更」时延迟 60ms 挂载并在 `ZStack` 中保活复用双列表（零销毁重建），同时将 `ConfigAuditView` 初始 SQLite 读取延后至 `.task` 的 50ms 之后执行，切换滑块全程 120fps 零掉帧。

### `mod-glass-alerts-accordion-polish-20261209` · 2026-12-09 · 全局带输入框玻璃弹窗 + 模型分组推理强度防卡顿 + 聊天长按玻璃菜单去白边 + 120Hz 临界阻尼手风琴弹簧动画
- **问题根因**（实机截图与录屏反馈）：
  1. **带输入框弹窗未适配液态玻璃面板**（如「新建模型分组」等全 App 8 处带 `TextField` 弹窗）：`NagramGlassActionSheetInterceptor.shouldStyle(_:)` 写死了 `guard (alert.textFields ?? []).isEmpty else { return false }`，导致全部输入弹窗回退为系统原生旧白盒。
  2. **模型分组「推理强度」选择卡顿**：`LiquidGlassSegmentedControl` 把 `selection = segment.option` 包在全局 `withAnimation` 内并用 `.matchedGeometryEffect` 切换滑块；`ModelGroupDetailView` 每次点击同步触发 `ProviderConfigStore.updateGroup` 全量 `@Published` 列表重算，并在主线程同步 `JSONEncoder().encode(config)` + `.atomic` 写盘整份 `provider-config.json`，直接卡住动画首帧。
  3. **聊天页长按消息未适配玻璃菜单且消息胶囊四角残留白边**：`ChatMessageRow.userRow`、`ToolCapsuleView` 与报错条仍走系统 `.contextMenu(preview:)`，系统预览底板以较小圆角白底托住 `20pt` 蓝色气泡造成四角白边残留。
  4. **首页分组展开/折叠动画生硬**：`NativeAccordionList` 的 `CADisplayLink` 硬锁 60fps、时长仅 `0.25s`、缓动为对称 smoothstep（`3x² - 2x³`，起手慢收尾急）、日期分组行无渐显随动、且动画中途连点被排队阻塞无法无缝反向。
- **改动方案**：
  1. **`LiquidGlassPopoverMenu.swift` + `GroupedListCornerTests.swift`**：放开 `.alert` 带 `textFields` 拦截，在 `NagramGlassAlertHostView` 新增 `AlertGlassTextField`（13pt 连续圆角半透明输入槽、聚焦主题高亮、实时同步回原 `UITextField`、自动聚焦接管、键盘高度动态避让、回车切下一项或提交默认按钮）。
  2. **`ProviderConfigStore.swift` + `LiquidGlassSurface.swift` + `ModelGroupDetailView.swift`**：`provider-config.json` 镜像编码与原子写盘移至串行后台队列（`JSONWriteCoalescer` 合并连续写）；`LiquidGlassSegmentedControl` 改为常驻滑块 + `GeometryReader` `.offset` 局部 `.interactiveSpring(response: 0.26, dampingFraction: 0.84)` 且不包裹外部 binding；`ModelGroupDetailView` 增加本地 `@State localThinkingLevel` 即时响应滑块并延迟无动画提交至 store（退出自动 flush）。
  3. **`LiquidGlassPopoverMenu.swift` + `ChatMessageViews.swift` + `AssistantBlockView.swift` + `BridgedAssistantFooterV3.swift`**：`LiquidGlassLongPressBridge` 支持 `UIHostingConfiguration` 的单 `UICollectionViewCell.contentView` 透明截图与监听；聊天用户气泡、工具胶囊与报错条在 iOS 16–25 液态玻璃下切换至 `LiquidGlassLongPressMenuModifier`（`20pt` 连续圆角透明快照，彻底消除白边残留），并为 `ContextMenuPreviewSurface` 补齐 `.clipShape`。
  4. **`AccordionCollectionLayout.swift` + `NativeAccordionList.swift` + `ContentView+SectionHeaders.swift` + `SidebarSurfaces.swift`**：放开 ProMotion `120Hz`（`60...120`）、`duration = 0.36s`、归一化临界阻尼弹簧曲线（`ζ = 1.0, ω = 6.5`）、非卡片日期分组行增加 `rowRevealAlpha` 渐显与轻微随动下滑、新增 `retargetMotion(to:)` 实现中途连点零跳动无缝反向，并同步统一文件夹/置顶/最近箭头弹簧旋转。
- **验证**：`nagram_optics_menu_regression.py` 102 项接线契约全部通过（含新增第 38 项），`bundle_identity_check.py` 全绿；待 macOS CI 实机出包验收。

### `mod-appearance-corners-20261208` · 2026-12-09 · 修复首页顶部搜索框输入首字符键盘退出 + 首页分组标题与左上角胶囊居中对齐
- **问题根因**（实机验收 `#48193300578` 反馈）：
  1. **搜索框输入第 1 个字符即退出键盘**：`ContentView+SessionList.swift` 的 `sessionList(useNavigationLinks:)` 使用透明容器 `Group { ... }` 包裹 `stackList`，SwiftUI 会将挂在 `Group` 上的 `.overlay(alignment: .top) { SidebarTopSearchBar(...) }` 与 `.modifier(SidebarNavigationChrome)` 分发到内部 `if/else` 两个分支；输入第 1 个字符使 `isSearching` 从 `false → true`，`stackList` 从 `nativeAccordionSidebar` 切换到 `ScrollViewReader` 时把原分支连同 `SidebarTopSearchBar` 及其 `TextField` 一起销毁重建，导致第一响应者丢失、键盘瞬间收起（同时 `stackList` 与 `stackListBody` 还叠加了两层 `56pt` 顶部 `safeAreaInset`）。
  2. **「置顶」「最近」「分组」标题相对左上角 `⚙️` 胶囊明显靠右**：左上角 `44pt` 圆形设置胶囊位于 `x = 16...60pt`（中心 `38pt`），而 `ContentView+NativeAccordion.swift` 使用了 `.padding(.leading, 27)`，使「分组」（`27...57pt`，中心 `42pt`）和「置顶 ⌄」（`27...72pt`，中心 `49.5pt`）整体向右偏移。
- **改动方案**：
  1. **`ContentView+SessionList.swift`**：将 `sessionList(useNavigationLinks:)` 外层透明 `Group` 改为具象 `ZStack`，让 `SidebarTopSearchBar`（及 `SidebarNavigationChrome`、空查询遮罩、迁移刷新 `.task`）真正锚定在身份稳定的根容器上，在 `nativeAccordionSidebar` 与 `ScrollViewReader` 切换时绝不销毁 `TextField` 或中断拼音输入；同步移除 `stackList` 上与 `stackListBody` 重复的 `.safeAreaInset(edge: .top)`。
  2. **`ContentView+NativeAccordion.swift`**：按实机 3x 像素实测（顶部 `⚙️` 胶囊中心 `37.17pt`、图标中心 `36.83pt`，15pt 苹方双字标题宽 `30pt`），将章节标签 `.padding(.leading, 27)` 调整为 `.padding(.leading, 22)`，使「分组」「本周」「最近」「置顶」全部保持同一垂直左缘且双字文字中心精准落在 `37.0pt`（不受「最近」「置顶」右侧 `>`/`⌄` 箭头影响）。
  3. **`scripts/nagram_optics_menu_regression.py`**：更新 `.padding(.leading, 22)` 契约并新增 `sessionList` 使用 `ZStack` 保持顶部搜索栏身份稳定的回归校验。

### `mod-appearance-corners-20261208` · 2026-12-09 · 收紧用量胶囊内用时与 Token 统计的间距
- **改动目的**：等宽字体下 `"3.4s · ctx:56k"` 中的 `" · "` 占满 3 个字符格、与后续 `ctx:56k in:56k` 间距不统一且浪费横向空间。
- **改动方案**：[BridgedAssistantFooterV3.swift](file:///home/iphone/OpenMinis/src/ios/Agent/MessageList/CollectionViewMessageListV3/Cells/BridgedAssistantFooterV3.swift) 与 [ChatMessageViews.swift](file:///home/iphone/OpenMinis/src/ios/Views/Chat/ChatMessageViews.swift) 去掉多余的 `" ·"` 分隔符，改为单空格拼接（`3.4s ctx:56k in:56k out:29 cache:256`），并将 `>= 60s` 格式同步收紧为 `1m12s` / `1h5m`。

### `mod-appearance-corners-20261208` · 2026-12-09 · 根治设置页 Push 延迟：消除 3× 同步整页 `layoutIfNeeded()`、去除逐行模型排序与主线程壁纸解码
- **二次复盘根因**（针对实机验收 `#48101472300` 反馈“上一版 P0+P1 优化未明显生效”）：
  1. **`NagramSettingsChrome.swift` 每次 push 触发 3 次同步整页 `layoutIfNeeded()`**：swizzle 的 `nagramSettings_pushViewController` 先在 `prepareBeforePush`（尚未入窗）强制跑一遍 `viewController.view.layoutIfNeeded()`，接着 `super.pushViewController` 入窗重排第二遍，紧接着 `startPlatterTransition` 又强制跑第三遍 `toVC.view.setNeedsLayout() + layoutIfNeeded()`！对于重表单/长列表（外观、模型分组、管理 AI 服务商），点击瞬间白白付出 3 倍同步 `UICollectionView` 构建耗时，而空首帧的「Token 用量」与 3 开关的「可用工具」受影响极小。
  2. **`ProviderInstancesView` 每行仍触发 `sortedByReleaseRank()`**：`InstanceRow.modelCount` 调用 `store.visibleEntries(for: instance.id).count`，内部会对每个服务商的全部模型执行 `ModelReleaseIndex` 排序（还叠加 3 次布局 Pass），且 `shadowVoiceProviders()` / `hasFoldedShadowDuplicates()` 在首帧同步全量扫描。
  3. **`ModelGroupsView` 逐成员 O(N²) 线性查找**：`GroupRow` 在 `memberSummary` 与 `topModalities` 中为每个成员重复调用 `store.entry(for:)` 线性遍历 `modelEntries`。
  4. **`AppearanceSettingsView` 首次进入仍同步解码 5 套 `TGPattern*` PNG 壁纸纹理**：`LazyHStack` 仍会在主线程同步光栅化首屏可见的 5 张缩略图。
- **改动方案**：
  1. **`NagramSettingsChrome.swift`**：移除 `prepareBeforePush` 与 `startPlatterTransition` 中的整页 `view.layoutIfNeeded()`（仅保留轻量 `ensureBackCapsule` 与 `syncPerVCChrome`；若右侧宿主在首帧挂载，既有 `handleTrailingHostUpdate` 会无缝 retarget 胶囊动画），把所有设置页 push 同步布局次数从 3× 降为 1×。
  2. **`ProviderConfigStore.swift` + `ProviderInstancesView.swift`**：新增单次 O(M) 计数 `visibleEntryCountsByInstance()`（零排序、零 `ModelReleaseIndex` 查询），单次 `Dictionary(grouping:)` 按厂商分组，并将 `shadowVoiceProviders()` 延迟到 `.task`。
  3. **`ModelGroupsView.swift`**：在 `body` 顶层一次构建 `entryById` 哈希表并传入 `GroupRow`，消除 O(N²) 线性扫描。
  4. **`ChatWallpaper.swift` + `SettingsSheet.swift`**：`drawPresetMeshAndPattern` 标为 `nonisolated`，`TelegramWallpaperPreviewTile` 未命中缓存时先用 0.05ms SwiftUI 渐变占位并在 `Task.detached` 异步解码渲染，同时在 `SettingsSheet.task` 后台预热前 6 张壁纸缩略图，点开外观时直接 0ms 命中缓存。
- **涉及文件**：`NagramSettingsChrome.swift`、`ProviderConfigStore.swift`、`ProviderInstancesView.swift`、`ModelGroupsView.swift`、`ChatWallpaper.swift`、`SettingsSheet.swift`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。

### `mod-appearance-corners-20261208` · 2026-12-09 · 修复首页搜索栏默认可见、进入会话标题延迟及首页顶栏胶囊按压动画
- **问题根因**（对应 `#48085043579` 实机验收 3 项反馈）：
  1. **进入首页搜索栏仍默认可见**：冷启动首帧 `viewDidLayoutSubviews()` 运行时 `sections` 尚未加载完或 `oldTop == 0`（导致 `wasAtExpandedTop = abs(0 + 0) <= 1.5` 误判为真），UIKit 先把 `contentOffset.y` 钳制到 `-top`（展开位 `progress = 1.0`）；随后 `ChatStore` 载入会话触发 `receive(_:)` 时未调用初始滚动位恢复，`viewWillDisappear` 也可能在 `!restored` 前写入未就绪偏移。
  2. **进入会话时标题延迟出现**：`Home -> Chat` push 阶段 `NagramMainNavPlatterCoordinator` 用 `barHoldState.isHeld = true` 整体隐藏了 `ChatLegacyGlassNavBar`（含中央 `title()`），但 `t = 0` 时 `title()` 尚未完成首帧布局导致 `buildChatSide` 回退仅生成 `<` 与 `...`、无 `.center` 槽位，之后 `NagramChatLegacyBarProbe` 外框未变不再触发 `layoutSubviews`，令真实标题被藏到弹簧落地（~0.6s）后才突然弹出。
  3. **首页左上角 `⚙️` 与右上角 `>_` 胶囊无按压放大动效**：SwiftUI `ToolbarItem { Button { ... } }` 在 iOS 16–18 会被桥接为 `_UIButtonBarButton`，内层 label 不接收独立手势，`NagramTouchAttachmentBridge` 无法像 `Settings <` / `Chat <` 那样直接驱动弹性放大。
- **改动方案**：
  1. **`NativeAccordionList.swift`**：新增 `restoreInitialOffsetIfNeeded()`（同时在 `viewDidLayoutSubviews` 与 `receive(_:)` 调用）及 `userHasInteractedWithScroll` 保护；以 `hasOldInset = oldTop > 1.0` 杜绝 `oldTop == 0` 误判展开态；未恢复前先停靠在 `-navTop` 并 `resetCollapsed()`；`viewWillDisappear` / `stop()` 仅在 `restored == true` 时保存且对搜索栏半开偏移钳回 `-navTop`。
  2. **`NagramSettingsChrome.swift` + `ChatToolbarHost.swift`**：将 `NagramChatLegacyBarHoldState` 拆分为 `isHeld`（仅控制 `<` 与 `...`）与 `isCenterHeld`（仅当转场实际持有 `.center` 槽位时隐藏标题）；`Home -> Chat` push 传 `includeCenter: false`，让真实会话标题胶囊从第 0 帧随页面零延迟滑入（同时省去 push 期新建 `UIHostingController`）。
  3. **`LiquidGlassSurface.swift` + `ContentView+SidebarToolbar.swift`**：新增纯 UIKit `NagramNavBarIconCapsuleButton: UIViewRepresentable`（结构 1:1 对齐 `NagramSettingsBackCapsuleButton` 与 `NagramChatBackCapsuleButton`：真实 `UIButton` + `NagramGlassUIView` + `UIImageView` + `NagramHighlightGestureRecognizer` + 解除至 `UINavigationBar` 裁剪 + `anchorView` 透传），替换首页 `⚙️`、`>_` 与 `alarm` 按钮。
- **涉及文件**：`NativeAccordionList.swift`、`NagramSettingsChrome.swift`、`ChatToolbarHost.swift`、`LiquidGlassSurface.swift`、`ContentView+SidebarToolbar.swift`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。

### `mod-appearance-corners-20261208` · 2026-12-08 · 全面消除设置页各二级入口 Push 延迟不均（P0 + P1 性能优化）
- **问题根因**（对应实机录屏 `/mnt/Swipterm/设置延迟响应.MP4` 与全部 20+ 设置二级页排查）：
  1. **P0-1 右侧胶囊转场同步新建 SwiftUI 容器**：`NagramSettingsTrailingHostView.makeContentSliceView(for:)` 在每次 `willShowViewController` 转场首帧为每个右侧胶囊同步构造新 `UIHostingController(rootView:)` 并强行执行 `layoutIfNeeded()`，令拥有多个右侧胶囊的页面（如「管理 AI 服务商」「模型分组」）在点击瞬间主线程卡顿明显慢于「可用工具」等页面。
  2. **P0-2 服务商列表首帧主线程同步 Keychain IPC**：`ProviderInstancesView` 的 `InstanceRow` 在 `body` 求值阶段对每个已配置服务商同步调用 `SecItemCopyMatching`（TTL 仅 30 秒），首帧 push 阶段串行阻塞主线程。
  3. **P1-1 外观页壁纸预览无缓存全量光栅化**：`AppearanceSettingsView` 横向壁纸条使用非懒加载 `HStack`，且 `TelegramWallpaperPreviewTile` 在每次 `body` 求值均同步用 `UIGraphicsImageRenderer` 重绘全部 8 套多径向渐变 + Telegram 底纹贴图。
  4. **P1-2 其余设置页主线程同步磁盘 / rclone 准备**：`MemoryManagementView`（含编辑器）、`SoulSettingsView`、`LogManagementView`（还存在双次 `logFiles()` 扫描）及 `BackupSettingsView` 在 `.onAppear` 同步阻塞主线程。
- **改动方案**：
  1. **`NagramSettingsChrome.swift`**：在 `extractCapsuleSlots` 单次隐藏玻璃背景并渲染一份 `@scale` `UIImage` 缓存（`cachedContentOnlySnapshot`，含可见像素校验），`makeContentSliceView(for:)` 直接裁切该缓存图（零额外 `UIHostingController`、零额外 `layoutIfNeeded()`），仅在极端空快照时保留原 `NagramPlatterContentSliceView` 兜底。
  2. **`ProviderInstancesView.swift` + `SettingsSheet.swift`**：将 `ProviderRowCredentialCache` 升级为 `ObservableObject`（`@MainActor @Published var cacheRevision` + `invalidationGeneration`，300s 兜底 TTL），`InstanceRow` 改为纯 O(1) 内存读取 `cachedValue(for:revision:)`（零主线程 Keychain IPC）；设置页打开（`SettingsSheet.task`）与进入服务商页（`ProviderInstancesView.task`）异步后台预热。
  3. **`ChatWallpaper.swift` + `AppearanceSettingsView.swift`**：为 `TelegramWallpaperPreviewTile` 增加进程级 `NSCache<NSString, UIImage>`（按 `preset.id | isDark | WxH` 缓存），外观页壁纸条改为 `LazyHStack(spacing: 10)` 按需渲染可见项。
  4. **`MemoryManagementView.swift` + `SoulSettingsView.swift` + `LogManagementView.swift` + `BackupSettingsView.swift`**：全部改为 `.task` + `Task.detached(priority: .userInitiated)` 异步读写（`LogManagementViewModel` 合并为单次目录扫描，`MemoryManagementView` 复用单一 `DateFormatter`，`BackupSettingsView` 将 `RcloneRemoteStore.syncToRclone()` 移入 `.task` 避免阻塞首帧且保持 `BackupUploadDeadlineTests` 契约不动）。
- **涉及文件**：`NagramSettingsChrome.swift`、`ProviderInstancesView.swift`、`SettingsSheet.swift`、`ChatWallpaper.swift`、`AppearanceSettingsView.swift`、`MemoryManagementView.swift`、`SoulSettingsView.swift`、`LogManagementView.swift`、`BackupSettingsView.swift`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。

### `mod-appearance-corners-20261208` · 2026-12-08 · 首页搜索栏改为 Nagram 默认隐藏下滑展开 + 聊天 `<` / 首页 `⚙️` `>_` 胶囊接入纯 CoreAnimation 按压放大动效
- **改动目的**（对应实机验收 `#48053482975` 与录屏 `/mnt/Swipterm/胶囊动画.MP4`）：
  1. **首页顶部搜索栏改为默认隐藏、下拉出现（1:1 对齐 Nagram `ChatListController` 原理）**：
     - `SidebarNavigationChrome.swift`：`SidebarTopSearchBarModel`、`SidebarTopSearchScrollBridge` 与 `SidebarTopEdgeEffectRepresentable` 初始 `expansionProgress = 0.0`（默认折叠隐藏），新增 `resetCollapsed()`。
     - `AccordionCollectionLayout.swift` + `NativeAccordionList.swift`：新增 `searchClearanceMinHeight` 保证即使会话少于一屏也能稳停在隐藏位 `defaultRestOffsetY() = -resolvedNavBarInset()`；首页打开时「置顶 / 分组」紧贴顶栏，下拉渐进展开搜索栏（过半或带下滑速度自动吸附展开，上滑或取消搜索自动收起隐藏）。
  2. **统一所有导航栏胶囊为 120fps 纯 CoreAnimation `NagramHighlightGestureRecognizer` 按压放大动效**：
     - `ChatToolbarHost.swift`：`ChatLegacyGlassNavBar` 左侧返回胶囊升级为纯 UIKit `NagramChatBackCapsuleButton`（`UIButton` + `NagramGlassUIView(usesWallpaperTint: true)` + `NagramHighlightGestureRecognizer`），与设置二级页返回胶囊 `NagramSettingsBackCapsuleButton` 保持 100% 一致的 `+20pt` 弹性按压放大、橡胶拉伸、300pt 径向高光与 `PlatterTransition` 实态交接。
     - `NagramOptics.swift` + `ContentView+SidebarToolbar.swift`：修复 `NagramTouchAttachmentBridge` 匹配 `_UIButtonBarButton` 后提前 `break` 导致导航栏祖先裁剪未解除的根因（始终向上解除至 `UINavigationBar`），并在单胶囊 `_UIButtonBarButton` / 单胶囊 `NagramSettingsTrailingHostView` 上直接挂载 `NagramHighlightGestureRecognizer` 驱动 `CASpringAnimation(keyPath: "sublayerTransform")`，同步在 `touchesBegan` 二次兜底防裁剪、为首页 `⚙️` 与 `>_` 按钮补充 `.buttonStyle(.plain)`，消除 SwiftUI 默认变暗并恢复与设置返回胶囊一致的按压放大手感。
- **涉及文件**：`AccordionCollectionLayout.swift`、`SidebarNavigationChrome.swift`、`NativeAccordionList.swift`、`NagramOptics.swift`、`ChatToolbarHost.swift`、`ContentView+SidebarToolbar.swift`、`AppearanceSettingsView.swift`、`Localizable.xcstrings`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。
- **本地化与激活态交互对齐 Nagram**：为 `Localizable.xcstrings` 补齐 `"Search"` 18 语种翻译（`zh-Hans`: `"搜索"`、`zh-Hant`: `"搜尋"`）；点击顶部搜索栏激活时隐藏首页导航栏，搜索输入框（占位 `"搜索"`、`17pt`）与右侧 `44×44pt` 圆形玻璃 `×` 按钮直接顶替到顶栏位，空查询时以纯主题背景遮罩覆盖列表，输入后在搜索栏下方安全区展示搜索结果。

### `mod-appearance-corners-20261208` · 2026-12-08 · 修复点按显示/隐藏时间戳时聊天页面上下跳动抖动
- **问题根因**（对应实机录屏 `/mnt/Swipterm/页面跳动.MP4`）：
  1. `MessageListLayout.invalidationContext(forPreferredLayoutAttributes:withOriginalAttributes:)` 对可见区域内发生高度变化的非流式 Cell 会直接写入 `ctx.contentOffsetAdjustment = CGPoint(x: 0, y: delta)`，且未限制到合法滚动范围 `[minOff, maxOff]`。在短会话（内容高度小于视口，`minOff == maxOff == -adjustedContentInset.top`）或列表顶部边缘，展开 `+22pt` / 收起 `-22pt` 会先把 `contentOffset.y` 强行拉出边界（如 `-116 → -94` 或 `-138`），随后 UIKit 立即弹回 `-116`，形成肉眼可见的整页上下跳动。
  2. 最后一条助手消息的 `.assistantFooter` 已存在于快照中（`isLastAssistant == true`），点按显隐时间戳触发 `applySnapshot(..., caller: "usageToggle")` 时因 `newItems == previousSnapshotIds` 直接 early-return，既未走 `suppressContentOffsetAdjustment` 也未设 `topAnchoredIndex`；隐藏时还残留了 `quietSeed = 21pt` 估算值。同时新增的用户气泡 `.wholeMessage` 点按时间戳重排路径也缺少 `topAnchoredIndex` 保护。
- **改动方案**：
  1. `MessageListLayout.swift`：对 `invalidationContext` 的 `contentOffsetAdjustment` 按 `[minOff, maxOff]` 做合法滚动区间钳制（`clampedDelta = min(max(viewportTop + delta, minOff), maxOff) - viewportTop`），彻底杜绝短会话与顶边越界回弹。
  2. `MessageListV3Coordinator+FooterHeight.swift` + `MessageListV3Coordinator+Bindings.swift` + `MessageListV3Coordinator+Snapshot.swift`：新增 `reconfigureUserTimestampCell(messageId:)`、`reconfigureInPlaceUsageFooters()` 与 `anchorInsertedUsageFooterIfNeeded(inserted:newItems:)`，在原地重算用户时间戳 / 最后一条助手 Footer / 新插入 Footer 时统一挂入 token-owned `beginTopAnchor(index:)`（`0.35s` 自动释放）并在同步 `layoutIfNeeded()` 期间抑制 `suppressContentOffsetAdjustment`；隐藏原地 Footer 时同步将估算高度归零（避免经 `quietSeed = 21pt` 折返）。
- **涉及文件**：`MessageListLayout.swift`、`MessageListV3Coordinator+FooterHeight.swift`、`MessageListV3Coordinator+Bindings.swift`、`MessageListV3Coordinator+Snapshot.swift`、`ChatModels.swift`、`ChatMessageViews.swift`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。
- **顺带修复（CI `#48056497192` 编译报错）**：恢复 `QueuedPrompt.timestamp = Date()` 默认值、修正 `MessageListItem.wholeMessage(messageId)` 无标签实参、为 `ChatMessageRow.userRow` 补齐 `@ViewBuilder`。

### `mod-appearance-corners-20261208` · 2026-12-08 · 发送消息点按时间戳（1A）+ 整轮回复总耗时统计（方案 B）
- **改动目的**（基于 `8bf1ade`）：
  1. **发送消息时间戳（方案 1A：点按用户气泡显隐，与回复消息样式完全一致）**：
     - `ChatModels.swift` + `RawMessage+Conversion.swift`：`ChatMessage` 构造函数新增 `timestamp: Date = Date()` 并在历史会话加载时还原数据库已持久化的 `RawMessage.createdAt`，确保历史发送消息显示真实发送时间而非打开会话时刻。
     - `ChatMessageViews.swift` + `BridgedWholeMessageV3.swift` + `MessageListV3Coordinator+FooterHeight.swift` + `MessageListV3Coordinator+Bindings.swift`：点击非排队状态的用户气泡平滑显隐右对齐时间戳胶囊（复用 `CompletionStampParts(message.timestamp)`，当天 `HH:mm`、跨天 `MM/dd EEE HH:mm`、`10pt monospaced` + `userBubble.opacity(0.6)`），并通过 `reconfigureItems([.wholeMessage(messageId)])` 精准重算单条 Cell 高度，不裁切且保持长按预览仅抬起气泡本身。
  2. **整轮回复总耗时（方案 B：显示于左侧 Usage 统计胶囊首部，右侧保持纯时间戳对称）**：
     - `ChatModels.swift` + `ChatStoreModels.swift` + `AIChatViewModel+Persistence.swift` + `RawMessage+Conversion.swift`：在 `TokenUsage` / `StoredTokenUsage` JSON 新增可选字段 `responseDurationSeconds: Double? = nil`（零数据库表迁移，兼容旧记录及跨端备份）。
     - `AIChatViewModel+AgentLoop.swift`：在 `runAgentLoopCore` 记录整轮活跃起点并在所有结束/持久化路径打点总耗时（涵盖思考 + 工具调用 + 流式输出 + 网络往返；Resume 续传自动累加前期活跃耗时；队列切入新回复时自动重置计时器）。
     - `BridgedAssistantFooterV3.swift` + `ChatMessageViews.swift` + `scripts/accordion-tests/UsageStampTests.swift`：在左侧统计胶囊内以 `18.4s · ctx:...` / `2m 10s · ctx:...` 展示整轮耗时，窄屏保持原单行截断及点击展开交互。
- **涉及文件**：`ChatModels.swift`、`ChatStoreModels.swift`、`RawMessage+Conversion.swift`、`AIChatViewModel+Persistence.swift`、`AIChatViewModel+AgentLoop.swift`、`ChatMessageViews.swift`、`BridgedWholeMessageV3.swift`、`BridgedAssistantFooterV3.swift`、`MessageListV3Coordinator+FooterHeight.swift`、`MessageListV3Coordinator+Bindings.swift`、`scripts/accordion-tests/UsageStampTests.swift`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。

### `mod-appearance-corners-20261208` · 2026-12-08 · 首页 Nagram 顶部折叠搜索栏开关 + 全量胶囊 Nagram 按压/过渡动效统一
- **改动目的**（基于 `31ad514`）：
  1. **外观设置新增「首页顶部搜索栏」开关（默认关闭，位于液态玻璃开关后）**：
     - `AppearanceSettingsView.swift` 新增独立字面量 `@AppStorage("sidebarTopSearchBarEnabled") = false`（保持 `appearance_secondary_regression.py` 独立编译零依赖及 6 个 menu picker 回归契约不变）。
     - `SidebarNavigationChrome.swift` 移植 Nagram-iOS 顶部搜索栏（`44pt` 全圆角胶囊、`16pt` 水平边距、居中放大镜与占位文字、上滑 `0.77~1.0` 内容淡出 / `0~0.30` 外框淡出渐进折叠；点击展开为液态玻璃输入胶囊 + `44×44pt` 圆形玻璃取消按钮）。
     - `NativeAccordionList.swift` + `AccordionCollectionLayout.swift` 通过零 `ContentView` 重算桥接 `SidebarTopSearchScrollBridge` 实时同步滚动折叠进度、吸顶标签位置、松手吸附与顶部羽化遮罩高度；开启顶部搜索栏时在 `ContentView+FAB.swift` 中隐藏左下角悬浮搜索按钮。
  2. **全应用胶囊按钮 Nagram `TouchEffect` 修复与补全**：
     - 修复 `NagramOptics.swift` 中 `unclipNavigationBarAncestorsIfNeeded()` 在浅色模式 `showsShadow == false` 时提前返回导致顶栏胶囊按压放大被裁剪的问题，并优化 `NagramTouchAttachmentBridge` 对 `_UIButtonBarButton` / `UIControl` 宿主的挂载与反裁剪。
     - 将 `SoulSettingsView`、`StorageManagementView`、`SkillsManagementView`（详情/文件编辑页）等剩余设置二级页统一迁移至 `.nagramSettingsTrailingBar`，全部纳入 0ms 零延迟托管与 `PlatterTransition`。
     - 为 `LiquidGlassProminentPillButtonStyle`、`LiquidGlassSecondaryPillButtonStyle`、`AccordionMiniBarSurface`、`MoveToPillSurface`、`MiniAudioPlayerGlassSurface`、`ChatShareFloatingButtonSurface` 统一补齐 `.nagramTouchEffect()`。
  3. **首页 ⇄ 会话页顶部胶囊接入 Nagram `PlatterTransition` 过渡动画**：
     - 扩展 `NagramSettingsPlatterTransitionView` 支持 `.center` 角色及 `usesWallpaperTint`，在 `NagramSettingsChrome.swift` 新增 `NagramMainNavPlatterCoordinator`、`NagramMainNavPlatterInstaller`、`NagramChatLegacyBarProbe` / `NagramChatLegacyBarHoldState`，在不触碰 `UINavigationController.isNavigationBarHidden` 的前提下实现 `⚙️ ⇄ <`、`>_ ⇄ ...` 原地液态形变、居中标题胶囊 Materialize/Dematerialize 及侧滑返回中途取消回弹。
- **涉及文件**：`AppearanceSettingsView.swift`、`SidebarNavigationChrome.swift`、`AccordionCollectionLayout.swift`、`NativeAccordionList.swift`、`ContentView.swift`、`ContentView+NativeAccordion.swift`、`ContentView+SessionList.swift`、`ContentView+FAB.swift`、`ContentView+SidebarToolbar.swift`、`ContentView+Layout.swift`、`NagramOptics.swift`、`LiquidGlassSurface.swift`、`NagramSettingsChrome.swift`、`ChatToolbarHost.swift`、`SoulSettingsView.swift`、`StorageManagementView.swift`、`SkillsManagementView.swift`、`AIChatView+InputBar.swift`、`AudioPlayback.swift`、`ChatShareSelectionView.swift`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。

### `mod-appearance-corners-20261208` · 2026-12-08 · 深色切回跟随系统即时生效 + 代码块/表格 20pt 胶囊圆角边框统一 + 文件/Markdown 预览顶栏半透明羽化
- **改动目的**（基于 `54f8bc7`）：
  1. **修复深色/浅色切回「跟随系统（System）」需重启才生效（FB8385094）**：
     - 在 `ChatColors.swift`（零依赖共享基础层，兼容 `settings_menu_regression.py` 等独立夹具编译）新增 `@MainActor enum AppAppearanceSync`，直接通过 `UIWindow.overrideUserInterfaceStyle` 驱动全部 `UIWindowScene` 窗口外观（显式跳过常亮黑屏 `AlwaysOnWindow`），监听 `UIWindow.didBecomeVisibleNotification` / `UIWindow.didBecomeKeyNotification` 并刷新状态栏。
     - `MinisApp.swift` 启动安装并监听 `appearanceMode`；`AppearanceSettingsView.swift` / `DebugRPCProviderChat.swift` 统一走 `AppAppearanceSync.apply(mode:)`；移除 `MinisApp.swift`、`SettingsSheet.swift`、`MinisMediaViews.swift`、`WebPreviewSheet.swift` 共 5 处黏滞 `.preferredColorScheme(appearanceMode == ...)`（终端 `.preferredColorScheme(.dark)` 保持不动）。
  2. **修复 Default 浅色代码块双重压暗 & 优化代码块/表格圆角与边框**：
     - `ChatColors.swift`：修复 `ChatMarkdownColors.resolvedCodeBackground`（Default 浅色改为 `clampHSB(..., maxSat: 0.40, minBri: 0.20, maxBri: 0.72)` @ `10%` 混入 `.black`，避免 `#040504` 双重压暗；非 Default 浅色补 `minBri: 0.84`），并新增 `ChatMarkdownColors.resolvedCodeBorder` 动态细边色。
     - `MarkdownTheme.swift` / `CodeBlockAttachment.swift` / `TableAttachment.swift`：代码块圆角统一为 `LiquidGlassPopupMetrics.cornerRadius`（`20pt` `.continuous`，配 `0.5pt` 动态细边 `CodeBlockContainerView` 及适配内边距）；Markdown 表格圆角由原 `8pt` 调整为 `14pt` `.continuous`（避免 `20pt` 吃掉 36pt 表头高度，兼顾圆润感与表头留白），实时视图与「复制为图片」同步圆角裁切与高度钳位。
  3. **会话内文件/Markdown/文本/网页预览与文件浏览器顶栏升级为半透明羽化效果**：
     - `LiquidGlassSurface.swift` / `NagramSettingsChrome.swift`：`LiquidGlassSheetChrome` 与 `NagramSettingsChrome` 新增 `usesPageBackgroundFeather: Bool = false`，为普通页面底色（`fallbackPageBackground`）提供无色差的可变模糊 + 渐变羽化顶栏。
     - `MinisMediaViews.swift`（`MinisMarkdownPreviewView`、`MinisTextPreviewView`、`MinisHTMLPreviewView` 同步升级 `NavigationStack`；`MinisTextPreviewView` 背景统一 `ChatColors.background` 并通过 `.ignoresSafeArea(.container, edges: [.top, .bottom])` + `MinisPreviewTextView` 自适应顶栏 `contentInset`，使 `.csv`/纯文本内容真正滚入半透明羽化顶栏后方而非在导航栏下沿硬裁切）、`WebPreviewSheet.swift`（`MinisLinkPreviewView` 去除生硬 `.toolbarBackground(.visible)` 实心块）、`FileBrowserView.swift`（`FilePreviewSheet` 及 `HTMLFilePreview` 延展至安全区上下沿）与 `AIChatView.swift`（三处 `FileBrowserView` 弹窗）统一挂载 `LiquidGlassSheetChrome(installsTopFeather: true, usesPageBackgroundFeather: true)`，滚动内容从半透明羽化顶栏下方自然滑过。
  4. **修复弹窗关闭后会话顶栏左右胶囊（`<` / `...`）偶发点击无响应**：
     - **根因**：`MessageListViewController` 内挂载的子 `UIHostingController`（`SheetOverlayView`）无条件写了 `.toolbar(.visible, for: .navigationBar)`。在 iOS 16–25 液态玻璃会话页（使用自定义 `ChatLegacyGlassNavBar` 并隐藏原生 `UINavigationBar`）关闭弹窗后，SwiftUI 导航栏状态桥接会被 `SheetOverlayView` 覆写为 `.visible`，唤出一个全透明的原生 `UINavigationBar` 覆盖在 `<` 和 `...` 正上方拦截所有点击（切后台回前台触发 `AIChatView` 重绘后才重新隐藏恢复）。
     - **修复**：`CollectionViewMessageListV3` / `SheetOverlayView` 透传 `usesCustomLegacyGlassBar`（`AIChatView+MessagesArea.swift` 置 `true`，`HelperTranscriptPage` 保持 `false` 不破坏 `[T-agent-transcript-navbar-lost]`），在液态玻璃会话页统一桥接 `.hidden`；同时在 `LiquidGlassInteractivePopRestorer` 中为处于栈顶静息态的会话页增加 `navigationBar.isHidden` KVO 兜底重藏（严格排除转场与弹窗期，不影响返回首页与手势右滑）。
  5. **首页分组标题左缘垂直对齐设置齿轮图标**：
     - `ContentView+NativeAccordion.swift` / `ContentView+SessionList.swift`：将「置顶 / 最近 / 分组 / 今天 / …」等首页分组标题左边距由 `16pt` 调整至 `27pt`（与左上角 `44pt` 设置圆形按钮内的齿轮图标左缘垂直对齐，右边距保持 `16pt`）。
  6. **回归合约**：`scripts/nagram_optics_menu_regression.py` 新增合约 #28（总计 92 项）。

### `mod-global-theme-20261206` · 2026-12-08 · 会话「选择模型」及带搜索框弹窗启用同款顶部羽化渐隐遮罩
- **改动目的**：修复会话页点击标题胶囊弹出「选择模型」弹窗下滑列表时，顶栏标题（「选择模型」/「完成」）与搜索框（「🔍 搜索模型」）因全透明导致与下方白色模型卡片叠字难辨的问题，对齐「环境变量」页的顶部羽化层次：
  1. `NagramSettingsChrome.swift`：拆分 `installsTopFeather`（控制 `NagramEdgeEffectUIView` 顶部羽化）与 `enablesTrailingHost`（控制全屏设置专属 trailing host），并在 `layoutStationaryEdgeEffect` 中放宽为 `installsTopFeather || activeSearchBar != nil`，使所有含 `.searchable` 搜索框的玻璃弹窗均自动获得与「环境变量」一致的 `groupedPageBackground` + 实时可变模糊顶部羽化带（紧贴搜索框底部向下 10pt、`featherHeight = 24pt`）。
  2. `LiquidGlassSurface.swift`：`LiquidGlassSheetChrome` 新增 `installsTopFeather: Bool = false` 参数并固定 `enablesTrailingHost: false`。
  3. `AIChatView.swift` / `UnifiedModelPicker.swift`：为 `SessionModelPicker` 与新建分组 `UnifiedModelPicker` 弹窗启用 `LiquidGlassSheetChrome(installsTopFeather: true)`，确保首帧即带顶部羽化遮罩。
  4. `scripts/nagram_optics_menu_regression.py`：接线合约更新至 88 项。
- **涉及文件**：`NagramSettingsChrome.swift`、`LiquidGlassSurface.swift`、`AIChatView.swift`、`UnifiedModelPicker.swift`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。

### `mod-global-theme-20261206` · 2026-12-08 · 设置页水平左→右进出转场 + 设置根页交互式右滑返回首页
- **改动目的**：将设置页的满屏进出转场从系统默认竖向滑出升级为与左上角设置齿轮及全站右滑返回习惯一致的水平左→右推动转场，并支持在设置根页跟手右滑回到会话列表首页：
  1. **自定义 UIKit 水平转场与跟手手势（`NagramSettingsChrome.swift`）**：
     - 新增 `NagramHorizontalSlideAnimator`（`modalPresentationStyle = .fullScreen`）：
       - **进入设置（首页 → 设置）**：设置页从左侧（`-W → 0`）左→右平滑展开，同时首页向右做 30% 视差退让 + 轻微阴影与 `0.14` 压暗层；
       - **退出设置（设置 → 首页）**：点击「完成」或交互式右滑均将设置页左→右（`0 → +W`）推离屏幕，首页从左侧（`-30%W → 0`）视差滑回原位；开启「减少动态效果」时自动降级为柔和淡入淡出。
     - 新增 `NagramHorizontalSlideTransitionDelegate` + `UIPercentDrivenInteractiveTransition`：
       - 在设置根页（`nav.viewControllers.count <= 1` 且无子弹窗/滑块/横向滚动冲突）支持左边缘优先及全屏水平右滑（`vx > 0 && |vx| > 1.25|vy|`）1:1 跟手返回首页（进度 `> 32%` 或速度 `> 650pt/s` 顺滑完成，否则弹性回弹取消）；
       - 进入二级/三级设置页（`depth >= 2`）自动让位于原生 `UINavigationController.interactivePopGestureRecognizer`，互不冲突。
     - 新增 `View.nagramHorizontalSlideCover`（透传 `appTheme`、`tint`、`NagramGroupedListEnvironmentModifier`、`locale`、`layoutDirection`、`dynamicTypeSize` 并支持语言切换重建安全拆装）。
  2. **接入设置页路由（`BrowserSheetView.swift`）**：
     - `BrowserReaderPresentation` 将 `isFullScreen && !usesRaisedPanel`（即 `.settings`）路由至 `.nagramHorizontalSlideCover`，保持浏览器抬升面板（`.fullScreenCover`）与其他普通 `.sheet` 零干扰。
  3. **回归覆盖（`GroupedListCornerTests.swift` / `nagram_optics_menu_regression.py`）**：
     - 新增真实模拟器根页/二级页 `canBeginRootDismiss` 门控断言及 `NagramHorizontalSlideTransitionDelegate` 真实 present/dismiss 闭环测试；接线合约扩展至 87 项。
- **涉及文件**：`NagramSettingsChrome.swift`、`BrowserSheetView.swift`、`scripts/accordion-tests/GroupedListCornerTests.swift`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。

### `mod-global-theme-20261206` · 2026-12-08 · 修复 iOS 16 打开设置页 `UIViewControllerHierarchyInconsistency` 闪退
- **根因定位（真机崩溃日志 `Minis-2026-12-08-110446.ips`）**：
  - `NagramSettingsTrailingHostView.attach(to: vc)` 无条件调用了 `vc.addChild(hostingController)`，紧接着 `NagramSettingsNavBackdropAttachment.syncPerVCChrome` 将 `trailingHost` 插入到祖先控制器视图 `nav.view` 中（`nav.view.insertSubview(trailingHost, aboveSubview: bar)`）。
  - UIKit 在 `_associatedViewControllerForwardsAppearanceCallbacks:performHierarchyCheck:isRoot:` 检测到子控制器（`hostingController.parent == vc`）的视图被插入了祖先控制器（`nav !== vc`）视图，抛出 `NSInternalInconsistencyException`（`SIGABRT`），导致 iOS 16 点击进入设置页瞬间闪退。
- **修复方案**：
  1. `NagramSettingsChrome.swift`：在 `NagramSettingsTrailingHostView` 新增 `detachFromParentControllerIfNeeded()`；当 `vc.navigationController != nil`（由 `nav.view` 托管）时不再调用 `vc.addChild(hostingController)`，保持 `hostingController.parent == nil`（其 `colorScheme`/`appTheme`/`locale`/`layoutDirection` 已由 `NagramSettingsTrailingBarModifier` 显式注入）；并在 `syncPerVCChrome` 插入 `nav.view` 前强制调用 `trailingHost.detachFromParentControllerIfNeeded()` 双重兜底。
  2. `scripts/accordion-tests/GroupedListCornerTests.swift`：在 `SettingsNavFixture` 根页与二级页补齐真实 `.nagramSettingsTrailingBar` 挂载，断言根页「Done」、push 子页及 pop 回根页均在 `nav.view` 正常显示且 `hostingController.parent == nil`、零崩溃。
  3. `scripts/nagram_optics_menu_regression.py`：新增第 86 项接线合约锁死 `detachFromParentControllerIfNeeded()` 与 Simulator 回归覆盖。
- **涉及文件**：`NagramSettingsChrome.swift`、`scripts/accordion-tests/GroupedListCornerTests.swift`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。

### `mod-global-theme-20261206` · 2026-12-08 · 会话视觉配色联动：壁纸代表色缓存 + ShowUI 卡片/代码块/行内代码随壁纸混色 + Markdown 表格细线随主题色 + V3 实时刷新
- **改动目的**：打通聊天壁纸与主题色在会话内容区的最后 4 处视觉断层，同时严守 `ChatColors.swift` / `MinisUI*` 零依赖隔离红线与长会话无模糊滚动性能：
  1. **壁纸代表色统一缓存（`ChatWallpaper.swift`）**：
     - 新增 `ChatWallpaperStore.representativeColor(isDark: Bool) -> UIColor?` 与 `wallpaperColorRevision`：无壁纸返回 `nil`；8 套预设取 sRGB 均值；自定义图片使用 `CIAreaAverage`（回退 16×16 `CGContext`）+ HSB 温和钳位（`S <= 0.45`，浅色 `B ∈ [0.65, 0.88]`、深色 `B ∈ [0.16, 0.34]`），再按 `dimOpacityPercent` 折算混入黑/白遮罩（`min(dim/100 * 0.70, 0.50)`）；缓存随 `invalidateRenderedCache()` 同步失效。
     - 通过零依赖闭包 `ChatColors.wallpaperRepresentativeColor` / `ChatColors.wallpaperColorRevision` 由 `NagramOpticsBridgeInstaller` 注入，保持 `ChatColors` / `MinisUI*` 在 6 套独立回归夹具中零外部依赖。
  2. **ShowUI 外层 `MUCard` 随壁纸不透明 sRGB 混色（`MinisUIView.swift` / `MinisUIMapView.swift`）**：
     - 顶层 `MUCard` 走 `ChatColors.showUICardSurface(UIColor)`（浅色 15% / 深色 16% 壁纸代表色不透明混入 `secondaryBgUIColor`），通过 `MUCardSurface` 将实际不透明 `surface` 透传给 `\.muSurface`，内部图表/表格 `genuiChartPalette` 独立配色保持不变。
  3. **Markdown 代码块与行内代码随壁纸混色（`MarkdownTheme.swift` / `CodeBlockAttachment.swift` / `MinisLayoutManager.swift` / `TableCellViews.swift`）**：
     - 代码块使用低饱和 sRGB 混色（自定义主题 12%，Default 浅色黑底绿字采用压暗色偏 14% 混入以保持高对比度），并在 `CodeBlockAttachment.updateExistingView` 同步刷新复用容器底色与 Chrome 色；
     - 行内代码三处绘制（`MarkdownTheme`、`MinisLayoutManager`、`TableCellViews`）统一收口到单一来源 `ChatMarkdownColors.resolvedInlineCodeBackground`（浅色 18% / 深色 20% + 深色亮度底限 `>= 0.23`）。
  4. **Markdown 表格细线边框随主题色（`ChatColors.swift` / `MarkdownTheme.swift` / `TableAttachment.swift`）**：
     - `ChatMarkdownColors.resolvedTableBorder` 在各主题中性分隔线基础上混入 12% `controlTintUIColor`，覆盖外框、列/行分隔线与「复制为图片」全部 4 处。
  5. **V3 消息列表壁纸变更实时刷新（`MessageListV3Coordinator.swift` / `+Bindings.swift`）**：
     - 订阅 `NagramOpticsThemeBridge.wallpaperDidChangeNotification` 并按 `lastWallpaperColorRevision` 去重，壁纸/暗度/模糊有效变化时自动清 Markdown 缓存并重绘已挂载 cell，无壁纸状态零开销。
- **涉及文件**：`ChatColors.swift`、`ChatWallpaper.swift`、`MinisUIView.swift`、`MinisUIMapView.swift`、`MarkdownTheme.swift`、`CodeBlockAttachment.swift`、`MinisLayoutManager.swift`、`TableCellViews.swift`、`MessageListV3Coordinator.swift`、`MessageListV3Coordinator+Bindings.swift`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。

### `mod-global-theme-20261206` · 2026-12-08 · Phase 3：首页侧边栏 / 浏览器 / 模型选择器全局 `AppTheme` 适配与 Markdown Revision 收口
- **改动目的**：完成全应用主题变量化架构 Phase 3 收口，打通首页侧边栏、内置浏览器、模型选择器与剩余交互控件的 `AppTheme` 随色，同时保持 Default Theme 像素 100% 不变与 UIKit `NativeAccordionList`（`duration = 0.25`）不动：
  1. **首页侧边栏与 `NativeAccordionList` 随色**：
     - `NativeAccordionList.swift`：`applyThemeBackground()` 同步刷新 `liveBottomCapLayer.strokeColor`（走 `NagramOpticsThemeBridge.sidebarCardEdgeColor()`）、`miniBarHost` 与可见 cell；`AccordionMiniBarView` 接入 `@Environment(\.appTheme)`。
     - `SidebarSurfaces.swift` / `SessionRow.swift` / `SessionListRows.swift` / `SidebarNavigationChrome.swift`：`FolderSurface` / `FolderCardFill` / `FolderCardBackground` / `SearchBarSurface` / `PinnedSectionHeaderRow` / `RecentSectionHeaderRow` / `SessionRow` / `RemoteSessionRow` / `SessionSplitRow` / `ThemedSidebarPageBackground` 接入 `@Environment(\.appTheme)`（Default Theme 原值回退）；`StablePinnedTitle` 订阅 `themeDidChangeNotification` 同步底色与标题/箭头色。
     - `ContentView+SectionHeaders.swift` / `ContentView+FAB.swift` / `ContentView+SidebarToolbar.swift` / `ContentView+NativeAccordion.swift` / `ContentView+SessionList.swift` / `ContentView+EmptyState.swift`：文件夹标题、分组标题、搜索高亮、FAB 按钮与引导步骤卡片接入 `AppTheme` / `NagramOpticsThemeBridge`（保持 `ProductionFolderHeaderFixture` 独立编译及 `DraggableFAB` 零 `self` 捕获约束）。
  2. **内置浏览器、模型选择器与残余 `.tint(.blue)` 清理**：
     - `BrowserSheetView.swift`：工具栏、地址栏、标签页、阅读页底色、Loading 进度与接管按钮接入 `@Environment(\.appTheme)`（完整保留 `browser_reader_chrome_regression.py` 全部几何约束）。
     - `UnifiedModelPicker.swift` & `AgentLoopModelsView.swift`：清理分组图标、默认标签与勾选态的硬编码 `.blue`，统一使用 `appTheme.controlTint`。
     - 清理 `ProviderInstancesView.swift`、`ModelGroupsView.swift`、`MCPIntegrationsView.swift`、`ICloudBackupView.swift`、`BackupSettingsView.swift`、`RcloneAddServerView.swift` 中的硬编码 `.tint(.blue)` / 选中态 `.blue`，以及 `ScheduledTaskDetailView.swift`、`ModelQuickTestSheet.swift` 中的硬编码 `.systemGroupedBackground` / `.secondarySystemGroupedBackground`。
  3. **Markdown 缓存失效键收口**：
     - `SelectableMarkdownView.swift` / `SelectableMarkdownView+Coordinator.swift` 与 `ChatWallpaper.swift` 统一以 `NagramOpticsThemeBridge.themeRevision()`（对齐 `AppTheme.revision`）作为 Markdown 渲染缓存键，为后续自定义强调色/暗夜底面扩展做好准备。
- **涉及文件**：`NativeAccordionList.swift`、`SidebarSurfaces.swift`、`SessionRow.swift`、`SessionListRows.swift`、`SidebarNavigationChrome.swift`、`ContentView+SectionHeaders.swift`、`ContentView+FAB.swift`、`ContentView+SidebarToolbar.swift`、`ContentView+NativeAccordion.swift`、`ContentView+SessionList.swift`、`ContentView+EmptyState.swift`、`BrowserSheetView.swift`、`UnifiedModelPicker.swift`、`AgentLoopModelsView.swift`、`ProviderInstancesView.swift`、`ModelGroupsView.swift`、`MCPIntegrationsView.swift`、`ICloudBackupView.swift`、`BackupSettingsView.swift`、`RcloneAddServerView.swift`、`ScheduledTaskDetailView.swift`、`ModelQuickTestSheet.swift`、`SelectableMarkdownView.swift`、`SelectableMarkdownView+Coordinator.swift`、`ChatWallpaper.swift`、`scripts/nagram_optics_menu_regression.py`、`docs/minismod/MOD-CHANGELOG.md`。

### `mod-global-theme-20261206` · 2026-12-08 · 全站卡片与菜单面板统一 `20pt` 圆角（设置页 `20pt / 56pt`）+ 全局 `UIAlertController(.alert)` 液态玻璃与壁纸/主题随色适配
- **改动目的**：按真机体验反馈收齐所有非圆形卡片、弹出菜单、底部操作表与居中确认弹窗的圆角、行高与玻璃随色体验：
  1. **设置页分组卡片统一为 `20pt` 连续圆角 / `56pt` 行高（`NagramGroupedListStyle.swift`）**：
     - 将 `NagramGroupedListMetrics.cornerRadius` 由 `26.0pt` 调整为 `20.0pt`，`minRowHeight` 由 `52.0pt` 调整为 `56.0pt`，与聊天页思考/工具/提问卡片、工具展示栏及输入弹窗视觉曲率 100% 统一。
  2. **弹出菜单与操作表统一对齐 `20pt` 圆角 + 壁纸随色（`LiquidGlassPopoverMenu.swift`）**：
     - 将 `NagramContextMenuOverlayView`（`+` 菜单与顶栏下拉菜单）圆角由 `22pt` 收齐至 `20pt`；
     - 将 `NagramGlassActionSheetHostView` 圆角同步对齐至 `20pt` 并接入 `isChatWallpaperVisibleInWindow` 壁纸随色。
  3. **全局 `UIAlertController(.alert)` 液态玻璃与壁纸/主题随色适配（`LiquidGlassPopoverMenu.swift`）**：
     - 扩展 `NagramGlassActionSheetInterceptor` 同步接管无输入框的 `.alert` 居中确认弹窗（覆盖聊天页「停止此任务？」及全站确认面板，含输入框的 alert 安全保留原生）；
     - 新增 `NagramGlassAlertHostView`：`20pt` `.continuous` 实时 `NagramGlassUIView` 玻璃卡片（聊天页开启壁纸时自动和谐随色、非壁纸/设置页跟随 `AppTheme`）+ `44pt` 全圆角语义胶囊按钮（取消为中性半透明主色文字、危险操作为 `dangerColor` 柔和着色胶囊、默认操作为 `controlTintColor` 胶囊，彻底告别原生灰底与系统蓝），配弹性入场/收起动效。
- **验证与 CI**：
  - `nagram_optics_menu_regression.py` 扩展至 `83` 项接线合约并同步更新 `20pt / 56pt` Swift 单元测试用例；推送 `mod-global-theme-20261206` 触发 `build-ios.yml` 增量构建（`baseline_sha=58e76b4`）。

### `mod-global-theme-20261206` · 2026-12-08 · 根治设置首页「设置/完成」消失、1:1 复刻 Nagram-iOS `TouchEffect` 按压液态膨胀与高光、对齐单层固定羽化与实时按压交接
- **改动目的**：针对实机录屏（`RPReplay_Final1796661698.mp4`）反馈的三项核心问题一次性 1:1 补齐至 `NextAlone/Nagram-iOS` 同源标准：
  1. **根治进入/返回设置首页时「设置」标题与「完成」胶囊消失（`NagramSettingsChrome.swift`）**：
     - 根因：`NagramSettingsTrailingBarModifier` 用 `AnyView(content)` 包裹了根页视图导致 iOS 16 `NavigationStack` 吞掉根页 `.navigationTitle("Settings")` 与 `_UINavigationBarContentView.alpha` 归零，进而触发 `layoutPersistentBackButton` 将 `trailingHost.alpha` 置 `0`；
     - 修复：改用 `@ViewBuilder` 彻底移除 `AnyView(content)`，并在 `layoutPersistentBackButton` 中不再依据 `contentAlpha <= 0.05` 隐藏 `trailingHost`，恢复根页「设置」标题与「完成」胶囊首帧与返回后 100% 稳定可见。
  2. **1:1 复刻 `NextAlone/Nagram-iOS/TouchEffect.swift` 全站胶囊按压膨胀、方向橡皮拉伸与径向光晕（`NagramOptics.swift`、`LiquidGlassSurface.swift`、`ContentView+FAB.swift`、`ChatToolbarHost.swift`、`NagramSettingsChrome.swift`）**：
     - 定位原 `.nagramTouchEffect` 失效根因：旧版把 `UIGestureRecognizer` 挂在 `.background(...allowsHitTesting(false))` 的禁用 `PlatformViewHost` 上，触摸完全不触发且只缩放空包装视图，同时 `pressedScale` 被锁死在微弱的 `1.05–1.08`；
     - 完整重写为 `NagramTouchPhysics`（逐行复刻 `TouchEffect.swift`：`liftOn` `1.36/568/39.7`、`liftOff` `2.0/460/21.8`、`pressedSizeIncrease = 20.0pt` → `44pt` 圆胶囊自然胀至 `~1.45×`、`72pt` 药丸 `~1.28×`、方向橡皮拉伸 `maxOffset = 24pt`）+ `NagramGlassUIView.updateRadialTouchHighlight`（8-stop 三次贝塞尔 300pt 径向白光随手指移动、`0.12s/0.22s` 淡入淡出）+ 挂载于最近可交互祖先视图且按 bounds 精准命中的非阻塞 `NagramHitScopedTouchRecognizer`；同时为 UIKit `<` 返回钮与聊天 `...` 钮接入同款 `TouchEffect`。
  3. **打磨 1:1 Nagram-iOS 顶层浮层转场连贯度（`NagramSettingsChrome.swift`、`NagramOptics.swift`）**：
     - 将顶部羽化层收束为 `nav.view` 下位于 `UINavigationBar` 之下的**单层固定 `edgeEffectView`**（消除双页滑移中缝），静息态右侧胶囊宿主直接挂在 `nav.view` 之上与浮层同坐标系（彻底杜绝真宿主横移与浮层打架），并增加退栈孤儿宿主清理；
     - 为浮层补齐 **`pressRelease` 实时按压缩放无缝交接**（`Spring(dampingRatio: 0.375, response: 0.4)`）、**推入首帧后抵达按钮实时中途接管 `updateSide(isTop:side:)`**、`NagramSettingsGlassHold.isSettledLingering` 防转场中误打断，以及前景内容高斯模糊 `normalizeEdges: false`（消除矩形亮边）。
- **验证与 CI**：
  - `nagram_optics_menu_regression.py` 82 项契约与括号静态检查全通过；推送 `mod-global-theme-20261206` 触发 `build-ios.yml` 增量构建（`baseline_sha=58e76b4`）。

### `mod-global-theme-20261206` · 2026-12-07 · 完整复刻 NextAlone/Nagram-iOS 顶层浮层胶囊转场（解析弹簧 + 槽位配对原地变形 + 关键帧形变 + 滞留移交）
- **改动目的**：基于 `NextAlone/Nagram-iOS` 最新 `main` 分支源码（`NavigationTransitionSpring.swift`、`NavigationBarGlassAnimation.swift`、`NavigationBarPlatterTransitionView.swift`、`NavigationBarGlassHold.swift`、`NavigationBarTransitionLayer.swift`、`GlassBackgroundComponent.swift`），在方案 A（每页脱离 SwiftUI `.toolbar` 的独立胶囊宿主）基础上升级为真正的顶层浮层胶囊转场，适配 iOS 16–25：
  1. **解析解弹簧、脉冲/甩动曲线与 Render-Server 关键帧形变（`NagramOptics.swift`）**：
     - 1:1 移植 `NagramNavigationSpring`（精确阻尼谐振解析解与 SwiftUI `Spring(duration:bounce:)` 映射）、`NagramNavigationGlassSettings`（`Spring(0.416, bounce: 0.25)`、`blurRadius = 10`、`matchScale = 0.2`、`ScalePulse` `1.2×` 峰值 + `0.113s / 0.142s` 双轴回落、`TranslationKick` `Δ / 6.0`、`matchedMinDelay = 0.083s`、`tintCrossFade response = 0.3`）、`NagramSpringCurve`（支持 `retargeted(at:)` 与 `rebased(by:)`）、`NagramGlassPulseCurve`、`NagramKickCurve` 及 120Hz `NagramKeyframeTiming`；
     - 为 `NagramGlassUIView` 新增 `animateShape(sizes:cornerRadii:timing:)` 与 `clearShapeAnimations()`，同步为 `clipContainer`、`CABackdropLayer`、`fillLayer`、`innerRimLayer`、`outerHairlineLayer` 及 `shadowPath` 挂载 `CAKeyframeAnimation` 关键帧，形变全程运行于 Render Server 零撕裂；
     - 新增 `@Environment(\.nagramSuppressGlassSurface)`，支持转场浮层以零快照、纯矢量方式复刻单个胶囊内部文字/图标切片，首帧无模糊、无 `afterScreenUpdates: true` 风险。
  2. **顶层独立浮层配对变形与滞留移交状态机（`NagramSettingsChrome.swift`）**：
     - `NagramSettingsTrailingHostView` 支持按外侧优先提取单个胶囊槽位（`extractCapsuleSlots`）与纯内容矢量切片（`NagramPlatterContentSliceView`），并与 `NagramSettingsBackCapsuleButton` 共同支持 `isHeldByTransition`（视觉隐藏但保持 `hitTest` 热区武装，用户触摸瞬间零丢点击打断交还）；
     - 新增 `NagramSettingsPlatterTransitionView` 挂载于 `UINavigationController.view` 顶层，实现按 `.leading` / `.trailing(0)` / `.trailing(1)` 角色配对的三种 Nagram 过渡策略：**同槽位原地变形 + `ScalePulse` + `0.2×` 虚化交叉换字 + 着色淡变**、**右侧多出胶囊带 `0.083s` 延迟与 `Δ/6` 甩动缩入/长出相邻胶囊**、**无伙伴胶囊 `1.2×`（单轴上限 `+16pt`）+ `blur 10` 原地消融/显形**；
     - 右滑返回交互期间保持当前页胶囊悬停待命，经 `coordinator.notifyWhenInteractionChanges` 在松手瞬间调用 `endInteraction(towardTop:)` 一次性切换；页面滑完后由 `NagramSettingsGlassHold` 滞留压住目标页真胶囊至回弹自然落稳（含触摸打断、布局变动打断与 `1.6s` 安全上限兜底）。
- **验证与 CI**：
  - `nagram_optics_menu_regression.py` 扩展至 `82` 项接线合约；全部本地回归通过后推送 `mod-global-theme-20261206` 触发 `build-ios.yml` 增量构建。

### `mod-global-theme-20261206` · 2026-12-07 · 方案 A：设置页对齐 Nagram 页面自持有右上角胶囊（0ms 随页滑入滑出）+ 液态玻璃开关全窗口快照柔化过渡
- **改动目的**：根治 iOS 16 `NavigationStack` 异步 `.toolbar` 桥接导致的设置页右上角胶囊进出二级页延迟，并解决液态玻璃开关切换在去滑落后偏生硬的问题：
  1. **方案 A：设置页每页自持有顶栏羽化与右上角胶囊宿主（`NagramSettingsChrome.swift` + 14 个设置页）**：
     - 定位本质原因：iOS 16 SwiftUI `NavigationStack` 的 `ToolbarBridge` 在 push/pop 转场结束（`didShowViewController`）后才异步回填/重建 `UINavigationItem.rightBarButtonItems`，而 Nagram（Telegram-iOS）每个控制器自己持有顶栏，按钮随页面第 0 帧直接滑入滑出。
     - 架构落地：在 `NagramSettingsChrome.swift` 中将顶栏羽化层下沉为每页独立 `perVCEdgeEffects`，新增 `NagramSettingsTrailingHostView` 与 `.nagramSettingsTrailingBar { ... }`（iOS 16–25 液态玻璃开启时将右侧胶囊直接挂载在页面自身的 `vc.view` 顶部、位于每页羽化层之上并与 `<` 严格水平镜像对齐；iOS 26+ 或关闭液态玻璃时自动退回原生 `.toolbar`）；新增受管 `UINavigationBar.hitTest` 局部穿透（仅穿透至可见右侧胶囊区域，完全不影响 `<`、搜索栏及原生控件），并在 `prepareBeforePush` 同步预热挂载、搜索激活时同步淡隐避让 `×` 按钮。
     - 全量接入 `SettingsSheet`、`SkillsManagementView`、`EnvironmentVariablesView`、`ProviderInstancesView`、`ProviderInstanceDetailView`、`ModelGroupsView`、`ModelGroupDetailView`、`HelperSettingsView`、`MemoryManagementView`、`MCPIntegrationsView`、`MountedFoldersSettingsView`、`OffloadPermissionSettingsView`、`LogManagementView`、`MountDetailView`、`BackupHistoryDetailView`、`CloudSyncSettingsView`。
  2. **液态玻璃开关全窗口快照柔化过渡（`AppearanceSettingsView.swift`）**：
     - 借鉴 Telegram/Nagram 主题切换机制，新增 `performLiquidGlassCrossDissolve`：开关翻转瞬间抓取 `window.snapshotView(afterScreenUpdates: false)` 覆盖顶层，在快照背后瞬时完成行高（`52pt ↔ 44pt`）、圆角（`26pt ↔ 10pt`）、边距与导航栏切换（彻底杜绝底部页面滑落），随后 `0.26s` 柔和淡出快照，呈现丝滑无跳变的原地渐融效果。
- **验证与 CI**：
  - `nagram_optics_menu_regression.py` 扩展至 `81` 项接线合约；全部本地回归通过后推送 `mod-global-theme-20261206` 触发 `build-ios.yml` 增量构建。

### `mod-global-theme-20261206` · 2026-12-07 · 统一聊天页胶囊/卡片 20pt 圆角、消除设置页右上角胶囊转场延迟、根治切回默认主题圆角跳变与关闭液态玻璃底部滑落
- **改动目的**：针对实测截图与三段对比录屏反馈的 4 项精细打磨一次性落地：
  1. **聊天页五类胶囊/卡片统一 `20pt` `.continuous` 连续圆角**：
     - 将工具调用胶囊（`AssistantBlockView.swift` `ToolCapsuleView`）、深度思考条（`ThinkingBlockView`）、提问卡片四态（`UserAskCardView.swift`）、子代理卡片（`HelperBlockView.swift`）及用户消息气泡与长按预览（`ChatMessageViews.swift` + `LiquidGlassSurface.swift` `.bubble`）全部对齐底部悬浮工具条与输入弹窗的 `LiquidGlassPopupMetrics.cornerRadius`（`20pt` 连续超椭圆圆角）。
  2. **设置页进出二级页右上角胶囊与左上角 `<` 同步显形、零延迟（`NagramSettingsChrome.swift`）**：
     - 推入前在 `prepareBeforePush` 中对目标 `UIHostingController` 同步预热布局，确保 SwiftUI `.toolbar { ToolbarItem(.topBarTrailing) }` 在第 0 帧即写入 `rightBarButtonItems`；
     - 新增 `snapshotTrailingButtonsBeforeTransition` 与 `accelerateTrailingBarTransition`，在非交互 push/pop 时解除 UIKit `_UINavigationBarTransitionContext` 对右侧按钮 `0%–50%` 的串行等待，旧按钮 `0.11s` 利落淡出、新按钮与 `<` 同步在 `t = 0` 执行 `0.20s` 弹性微缩放（`0.88 → 1.0`）入场（左滑手势仍保持 1:1 跟手）。
  3. **根治从自定义主题切回「默认主题」时的分组卡片 `26pt → 10pt → 26pt` 圆角跳变（`NagramGroupedListStyle.swift`）**：
     - `AppThemeGroupedSurfaceStyler` 切回默认主题时直接按备份颜色平滑过渡底色，不再在 `0.20s` 动画期间无条件触发 `listCell.setNeedsUpdateConfiguration()`；仅对极少数原色为 `nil` 的单元格通过 `restoreNeedsConfigUpdate` 在 `CATransaction.setDisableActions(true)` + `UIView.performWithoutAnimation` 中原子重建并立即重锁 `26pt` 圆角。
  4. **消除关闭「液态玻璃效果」时页面底部滑落一层内容的错位（`NagramGroupedListStyle.swift` + `AppearanceSettingsView.swift`）**：
     - 移除 `NagramGroupedListEnvironmentModifier`（App 根节点）与开关绑定上的全局 `0.26s` 布局/安全区隐式动画，移除 `refreshAllActiveCollectionViews` 内的 `UIView.animate` + `window.layoutIfNeeded()`，将液态玻璃开关过渡严格收敛为原地圆角 `CABasicAnimation` + 导航栏 `transitionCrossDissolve`。
- **验证与 CI**：
  - `nagram_optics_menu_regression.py` 扩展至 `80` 项接线合约；全部本地回归通过后推送 `mod-global-theme-20261206` 触发 `build-ios.yml` 增量构建。

### `mod-global-theme-20261206` · 2026-12-07 · 根治输入框四角弧线、底部安全区白条、环境变量搜索闪跳与设置页顶栏胶囊入场延迟
- **改动目的**：针对真机截图与录屏反馈的 4 项视觉/动效问题集中根治：
  1. **消除大圆角输入框 4 个角的双重圆弧线（`NagramOptics.swift`）**：
     - 根因：`NagramGlassUIView` 裁切容器使用 `.continuous` 超椭圆曲线（Dock 38pt 大圆角），但原先 `innerRimLayer`/`outerHairlineLayer` 用 `CAShapeLayer` + `UIBezierPath(roundedRect:cornerRadius:)`（永远为 `.circular` 圆弧），在 38pt 处曲率明显偏离超椭圆并从四角内侧切过。
     - 修复：将 `innerRimLayer` 与 `outerHairlineLayer` 改为原生 `CALayer`（共用 `cornerCurve = isCapsule ? .circular : .continuous` 与 `borderWidth`/`borderColor`），实现与超椭圆外框 0px 偏差贴合，并在 `didMoveToWindow()` 预排版消除首帧延迟。
  2. **消除聊天页输入框下方 34pt 横向白条（`AIChatView.swift`）**：
     - 根因：`.background { ChatWallpaperBackdropView() }` 位于 `.ignoresSafeArea(.container, edges: .bottom)` 外层，SwiftUI 闭包背景默认遵守安全区导致全屏壁纸在底边 34pt 处被截断，露出纯白底层叠加 75% 底部羽化层。
     - 修复：在 `ChatWallpaperBackdropView()` 上附加 `.ignoresSafeArea()`，使壁纸无接缝延伸至物理屏幕最底边。
  3. **消除「环境变量」进入瞬间的搜索胶囊/隐私模式闪跳（`EnvironmentVariablesView.swift`）**：
     - 根因：`.searchable` 缺省 `placement: .automatic` 在 iOS 16 `.inline` 标题页推入第 0 帧先展开搜索栏、推入结束又自动收起。
     - 修复：与其他全部可搜索页面（技能/MCP/模型选择器）对齐，显式指定 `placement: .navigationBarDrawer(displayMode: .always)`，从首帧稳定常驻零跳动。
  4. **优化设置页顶栏左右胶囊进入子页的响应速度与顺滑度（`NagramSettingsChrome.swift` + `NagramOptics.swift`）**：
     - 非交互点击 push/pop 时，`<` 返回胶囊采用前置弹簧显形（`0.20s`、`0.86 → 1.0` 缩放 + `0 → 1` 渐现，收起 `0.16s`），不再拖满 0.35s 推入尾声才看清（左滑返回手势仍保持 1:1 跟随 `transitionCoordinator` 且支持取消回弹）；
     - `syncBarIfManaged` 同步触发 `syncNavBarGlassCapsulesIfEnabled` 并在 `NagramGlassUIView` 首次入窗立即排版，微调浅色外细边至 `0.06` 提升入场可读性。
- **验证与 CI**：
  - `nagram_optics_menu_regression.py` 扩展至 `79` 项接线合约；全部本地回归通过后推送 `mod-global-theme-20261206` 触发 `build-ios.yml` 增量构建。

### `mod-global-theme-20261206` · 2026-12-07 · 输入栏/语音面板内置按钮随壁纸配色、液态玻璃切换顺滑过渡、根治 iOS 16 ChatGPT 主题标签卡住与切换卡顿
- **改动目的**：针对真机录屏与实测反馈的 4 项细节问题一次性集中修复：
  1. **输入栏与语音输入面板内置圆钮同步壁纸色系**：
     - `ChatWallpaper.swift` 新增 `harmonizedControlSurfaceColor`、`harmonizedControlBorderColor`、`harmonizedMicFocalColor`、`harmonizedSendDisabledColor` 及 `ChatWallpaperControlColors` 辅助层；
     - `AIChatView+ComposerControls.swift`、`MicButton.swift`、`ChatSendButton.swift`、`InlineVoiceInputView.swift` 与 `AIChatView.swift` 接入壁纸控制色：`+`、`/`、`⌨`、`∨`、`🌐` 在开启壁纸时呈柔和同色半透明融底，核心大 `🎙` 保持柔和浅亮同色焦点，发送禁用态 `↑` 收拢为同色系低透明，关闭壁纸 100% 保持原貌。
  2. **液态玻璃效果开关平滑过渡（消除一帧硬跳）**：
     - `NagramGroupedListStyle.swift` 为液态玻璃开关切换路径增加 `0.28s` 圆角 `CABasicAnimation(keyPath: "cornerRadius")` + `UIView.animate` 布局过渡，并在 `NagramGroupedListEnvironmentModifier` 附带 `0.26s` 行高/组距缓动；
     - `NagramSettingsChrome.swift` 切换开关时改为同步主线程响应并对导航栏外观、`edgeEffectView` 羽化层与 `<` 返回胶囊执行 `0.24s` 柔和交叉淡入淡出。
  3. **根治 iOS 16 切换到 ChatGPT 主题时 Picker 标签仍卡在「默认主题」的故障**：
     - 录屏实证切换至 `ChatGPT` 后底部开关已即时变翡翠绿且菜单勾选已移至 `✓ ChatGPT`，但按钮标签仍滞留在「默认主题」；根因是 iOS 16 SwiftUI `Picker(.menu)` 混写静态 `Text("Default Theme")` 与 `ForEach(ChatTheme.custom)` 触发 `UIPopUpButton` 标题不同步，且 `chatThemeBinding` 未同步写回 `@AppStorage`。
     - 修复：将 `Picker("Chat Theme")` 改为与其他 5 个菜单选择器一致的 7 个纯静态 `Text(...).tag(...)` 选项，并在 `chatThemeBinding.set` 中同步写入 `chatThemeId = newId` + `ChatThemeStore.select(newId)`。
  4. **消除主题切换名称跳动与多帧卡顿**：
     - `ChatColors.swift` 改造 `ChatThemeStore.select(_:)` 先更新 `cachedId` 再写 `UserDefaults` 并同步在主线程发出单次 `.chatThemeChanged`；`NagramSettingsChrome` 移除冗余异步 `Task` 跳转并按 `themeRevision` 去重；`AppThemeGroupedSurfaceStyler` 增加 `0.20s` 平滑底色过渡、跳过无关 cell 的 `setNeedsUpdateConfiguration()` 并同步可见 `UISwitch.onTintColor`；`Picker("Chat Theme")` 挂载 `.transaction { $0.animation = nil }` 防止文字宽度跳动；`LiquidGlassPopoverMenu` 缩短收起至 `0.13s` 并在系统菜单回调中强持有 `sender` 防偶发丢点击。
- **验证与 CI**：
  - `nagram_optics_menu_regression.py` 扩展至 `78` 项接线合约；全部本地源码回归通过，推送 `mod-global-theme-20261206` 并触发 `build-ios.yml` 增量构建。

### `mod-global-theme-20261206` · 2026-12-07 · 升级会话页三层同色系壁纸随色并根治浅色壁纸胶囊过曝发白
- **改动目的**：真机复测发现浅色壁纸（如 `Aurora`）下用户气泡已正确呈现紫蓝随色，但顶部胶囊、输入框、底部工具条、提问卡与工具/思考胶囊仍接近纯白（实测 RGB `(249,249,249)`–`(255,255,255)`，色差 `0–8`）：
  1. **根因定位**：
     - `NagramGlassUIView.rebuildFilters()` 叠了 Nagram 的 `colorMatrix` 滤镜（三行系数和为 `1.50×` 亮度增益），把浅色柔和壁纸的实时底层直接截断过曝成 `#FFFFFF` 纯白；叠加 `70%` 纯白稀释后的底色导致顶部胶囊与输入框完全失色。
     - `LiquidGlassChatCardSurface` 用 `66%` 纯白稀释低饱和壁纸均值并叠加 `.ultraThinMaterial` 与白色高光，导致工具/思考/提问卡同样接近白底。
  2. **三层同色系和谐色板（`ChatWallpaper.swift` + `NagramOptics.swift` + `LiquidGlassSurface.swift`）**：
     - 启用聊天壁纸时，`NagramGlassUIView` 跳过 `1.50×` 过曝色彩矩阵、改用自然柔和 `gaussianBlur(r=6.0)`，避免漂白底层壁纸（无壁纸/首页/设置页完全保留原矩阵）。
     - `ChatWallpaperStore` 导出与壁纸同色相的三层和谐色阶（全支持日/夜模式与自定义相册壁纸，保持 >10:1 高对比度）：
       - **Tier 1 悬浮玻璃 Chrome**（顶部胶囊 / 输入框 / 悬浮工具条 / 弹出菜单 / 回底圆钮，`harmonizedChromeSurfaceColor`）：日间 `S 15–22% · B 96% @ 0.80` / 夜间 `S 32–48% · B 16–23% @ 0.82`，搭配同色内外描边。
       - **Tier 2 内嵌卡片/胶囊**（工具调用 / 深度思考 / UserAsk / 子代理卡，`harmonizedCardSurfaceColor`）：日间 `S 18–26% · B 94% @ 0.82` / 夜间 `S 36–50% · B 21–28% @ 0.82`，并大幅削减多余白色高光。
       - **Tier 3 用户消息气泡**（`harmonizedBubbleColor`）：日间 `S 22–30% · B 91% @ 0.90` / 夜间 `S 40–54% · B 26–35% @ 0.92`，层次清晰统一。
- **验证与 CI**：
  - 更新 `nagram_optics_menu_regression.py` 接线合约与 `GroupedListCornerTests.swift` 淡紫 `Aurora` 真实像素断言（断言聊天气泡/胶囊蓝红通道色差 `> 20` 不再过曝发白，非聊天玻璃保持中性）。

### `mod-global-theme-20261206` · 2026-12-07 · 聊天页全元素壁纸随色（方案 1）与设置页分组间横向分割条根治
- **改动目的**：针对真机实测的两项视觉反馈进行定向优化与根治：
  1. **聊天页全元素跟随壁纸色调（方案 1，仅限会话页作用域，零外泄至首页/设置）**：
     - `ChatWallpaperStore`（`ChatWallpaper.swift`）新增缓存化壁纸代表主色提取 `representativeTintColor(isDark:)`（8 套预设壁纸取 4 色均值，自定义相册壁纸 `16×16` CPU 快速均值采样并按日/夜 HSB 安全域归一化，联动暗化百分比）与 Telegram 风格气泡色 `harmonizedBubbleColor(isDark:)`；`NagramWallpaperHostUIView` 维护弱引用注册表并提供 `isVisibleWallpaperActive(in:)` 精确判定当前窗口是否处于无弹窗遮挡的会话壁纸场景。
     - `NagramOptics.swift` 扩展 `NagramOpticsThemeBridge`（`activeWallpaperTintColor` / `activeWallpaperBubbleColor` / `isChatWallpaperVisibleInWindow`）、新增 `@Environment(\.chatWallpaperTintEnabled)`，并让 `NagramGlassUIView` 在 `usesWallpaperTint == true` 时混入壁纸主色（日间 30% @ 0.66、夜间 46% @ 0.76 + 28% 同色内高光）且实时监听壁纸变更通知。
     - `AIChatView.swift`、`ChatToolbarHost.swift`、`LiquidGlassSurface.swift`、`LiquidGlassPopoverMenu.swift` 与 `ChatMessageViews.swift` 全链路接线：顶部胶囊（返回 / 标题 / 更多）、用户消息气泡、工具调用胶囊、深度思考胶囊、子代理/提问卡、底部悬浮工具条、输入框、输入弹窗及聊天页弹出菜单全部随壁纸柔和着染（同时削减 `LiquidGlassChatCardSurface` 多余白雾高光），关闭壁纸时 100% 保持原貌；首页与设置页玻璃完全不受聊天壁纸染色干扰。
  2. **根治 iOS 16 设置页分组间隙中的全宽淡色横向分割条**：
     - 定位根因：`NagramGroupedListStyle.swift` 原先在 iOS 16 上将 `UICollectionViewCompositionalLayout.configuration.interSectionSpacing` 设为 `4.0pt`（`iOS16InterSectionSpacingDelta`），将 UIKit 每组自带的 `_UICollectionViewListLayoutSectionBackgroundColorDecorationView` 扯开了一条 `4pt` 宽缝，导致浅色下露出 `(239,238,243)` vs `(242,241,246)` 淡灰横条、深色自定义主题下露出 `#171717` vs `#000000` 横条。
     - 修复：将 `iOS16InterSectionSpacingDelta` 归零保持无缝贴合；并在 `AppThemeGroupedSurfaceStyler.styleCollectionViewThemeIfNeeded(_:)` 同步着色与还原所有 `SectionBackground` 装饰视图，消除全部组间割裂线并使自定义主题底色完整覆盖整个分组画布。
  3. **恢复「外观」二级设置页左侧边缘右滑返回手势（`AppearanceSettingsView.swift` + `NagramSettingsChrome.swift`）**：
     - 定位根因：`AppearanceSettingsView` 底部挂载了历史遗留的 `InteractivePopGestureDisabler()`，进入页面时直接将 `nav.interactivePopGestureRecognizer?.isEnabled = false`，导致整个外观页无法像其他二级设置页一样从左边缘右滑返回。
     - 修复：移除整页禁用器 `InteractivePopGestureDisabler`，并在 `NagramSettingsPopGestureDelegate.gestureRecognizerShouldBegin` 中增加 `hit is UISlider` 局部让权，既保留滑块拖动顺畅又完整恢复原生左边缘右滑返回。
- **验证与 CI**：
  - `nagram_optics_menu_regression.py` 新增壁纸随色接线与无组间横条合约校验；`GroupedListCornerTests.swift` 新增真模拟器组间边距像素一致性、SectionBackground 主题染色及 `NagramGlassUIView` 聊天/首页作用域隔离像素断言。

### `mod-global-theme-20261206` · 2026-12-07 · 合入最新 `310f537` 并修复分组页 Header/Footer 误染卡片底色重叠问题（Phase 1 + Phase 2）
- **改动目的**：基于最新 `mod-nagram-clean-20261205`（`310f537` / `1de2887`），落地全应用 Apple HIG 语义主题底座 + Nagram 标杆主题预设 + 全局分组/设置页/弹窗换肤，并根治真机反馈的设置项 Header/Footer 卡片重叠问题：
  1. **根治 iOS 16 分组列表 Section Header / Footer 误染卡片底色与误圆角重叠**：
     - 定位根因：iOS 16 SwiftUI `List(.insetGrouped)` 的 Section Header / Footer 底层同样是 `UICollectionViewListCell` 辅助视图（`representedElementCategory == .supplementaryView`，`indexPath(for:) == nil`）；原先 `nagramGrouped_apply(_:)` 未拦截 `.supplementaryView` 且 `AppThemeGroupedSurfaceStyler` 把 `originalColor == nil` 误判为不透明并强行涂上 `groupedCardBackground`，导致 Header/Footer 变成与数据卡片贴在一起的 `#252525` 圆角胶囊。
     - 修复：新增 `isDataRowListCell` + `isThemeableGroupedDataCell` 三重过滤（排除 `Header`/`Footer` 类名、要求 `collectionView.indexPath(for: cell) != nil` 且 `nagramGrouped_apply` 严格门控 `representedElementCategory == .cell`、并校验 `backgroundConfiguration.resolvedBackgroundColor` 非透明）；修正 `BackgroundColorBackup` 区分 `nil` 与显式 `.clear`（`.scrollContentBackground(.hidden)`），并在 `GroupedListCornerTests.swift` 新增真实模拟器验证断言确保 Header/Footer 永不染色、数据卡正常换肤且切回 Default Theme 即时还原。
  2. **零依赖全局主题底座（`NagramOptics.swift` + `ChatWallpaper.swift`）**：
     - 新增不可变预构造快照 `AppTheme`、`@Environment(\.appTheme)` 与 `@MainActor AppThemeStore.shared`（同步全窗口 `UIWindow.tintColor`），扩展 `NagramOpticsThemeBridge` 并保持 `Support/` 零 `ChatColors` / `ChatThemeStore` 依赖。
  3. **修复既有 3 套主题全局分层与安全强调色 + 新增 3 套 Nagram 标杆主题（`ChatColors.swift` + `Localizable.xcstrings`）**：
     - 保持 `chatgpt` / `claude` / `deepseek` 原有聊天区 RGB 不变，补齐 Apple HIG 双层 `groupedPageBg` / `groupedCardBg` 与安全 `controlTint`（ChatGPT 走品牌绿 `#10A37F`/`#19C37D` 避免深色白底白球 Toggle，DeepSeek 深色提亮至 `#6E8AFF`）；
     - 新增 **Telegram Day（晴空蓝）**、**Night Tinted（午夜蓝）**、**Night Pure Black（纯黑暗夜）** 3 套 Nagram-iOS 标杆预设。
  4. **全 App 根注入 + 设置页/分组列表/弹窗集中接管（`MinisApp.swift`、`NagramGroupedListStyle.swift`、`NagramSettingsChrome.swift`、`LiquidGlassSurface.swift`、`NativeAccordionList.swift`、`AppearanceSettingsView.swift`、`BackupAndRestoreView.swift`、`LogManagementView.swift`）**。
- **验证与 CI**：
  - 全部本地源码回归与新增 `GroupedListCornerTests` 模拟器主题/Header 隔离校验通过；推送 `mod-global-theme-20261206` 并触发 `build-ios.yml`（`macos-latest`、`scope=incremental`、`baseline_sha=310f537...`）。

### `1de2887` · 2026-12-07 · 根治技能页进入时延、搜索栏顶距提升至 14pt、强制生效 44pt 圆形玻璃 `×` 取消按钮并统一会话内搜索栏
- **改动目的**：针对真机复测反馈（设置点击技能页面时延、技能/环境变量等全部 `.searchable` 页面搜索框与顶部胶囊间距仍仅 `6pt`、搜索激活态右侧「取消」仍为蓝色文字，以及全项目其余搜索入口排查）：
  1. **彻底消除技能页面进入时延（`SkillsManagementView` & `SessionSkillsView`）**：
     - 定位根因：`.onAppear { store.reload() }` 在主线程同步执行 SQLite 查询 + 逐条读取全部 78 个 `SKILL.md`（约 648 KB）+ 78 次 YAML 解析 + 循环内 78 次 `@Published skills.append` 广播 + 80 次目录 stat，直接阻塞 push 动画首帧（而环境变量页直接读内存故无时延）。
     - 修复：`Skill` 遵守 `Equatable`，`SkillStore.parse(skillMD:)` 标记为 `nonisolated`，`loadSkills()` 改为先组装局部数组后一次性赋值；新增 `SkillStore.reloadAsync()` 将全部磁盘读取、YAML 解析与目录扫描移入 `Task.detached(priority: .userInitiated)` 后台线程，仅在内容变化时单次更新 `@Published skills` 且保留扫描期间的开关/计数改动；`SkillsManagementView` 与 `SessionSkillsView` 全部改用 `.task { await store.reloadAsync() }`。
  2. **修复全部 9 个 `.searchable` 页面顶部胶囊间距被压至 `6pt` 的根因（`6pt → 14pt`）**：
     - 定位根因：UIKit `_UINavigationBarSearchContainer` 实测固定 `barHeight = 52pt`，原 `maxYInBar = barHeight - targetHeight - 2.0 = 6.0pt` 将 `desiredYInBar` 硬截断为 `6pt`（真机实测 `18px`）。
     - 修复：将 `searchBarTopCapsuleGap` 提升至 `14.0pt`；在完全展开态（`barHeight >= 48pt` 或搜索激活）对 `searchBar`、`container` 与中间搜索容器关闭 `clipsToBounds` 并放开底部 6pt 溢出限幅与 `point(inside:with:)` 命中区，折叠态（`< 48pt`）自动恢复裁切防止收缩溢出。
  3. **根治搜索激活态右侧蓝字「取消」未被替换为 `44×44pt` 圆形液态玻璃 `×` 胶囊的 4 处根因**：
     - 新增 `UISearchBar.setShowsCancelButton(_:animated:)`、`showsCancelButton` setter、`_UISearchBarSearchContainerView.layoutSubviews` 及 `UISearchTextField.layoutSubviews` 联动钩子，移除 `showsCancelButton == true` 时误拦截动画初帧（`alpha == 0`）的 `alpha > 0.01` 门槛，并增加防重入锁 `isStylingSearchBar`。
     - 扩展 `findCancelButton` 兼容 `UIButton.Configuration` / `titleLabel` / `attributedTitle` 与相邻搜索容器；完整隐藏 `setTitleColor(.clear)`、`tintColor = .clear`、`configuration.baseForegroundColor` / `attributedTitle.uiKit.foregroundColor`、`titleLabel.isHidden` 与全部子 `UILabel`，并在 `NagramSearchCancelGlassOverlay` 内同步主题前景色与持续抑制文字回显；修正跨容器 `button.frame` 坐标换算与关闭玻璃时的完整复原。
  4. **全项目其余搜索入口排查与统一（共 11 处搜索入口）**：
     - 全部 9 处 `.searchable` 页面均通过上述全局 `NagramGroupedListStyle` 统一直通修复；首页底部搜索栏（`ContentView+FAB.swift`）已是 `56pt` 胶囊玻璃 + 图标关闭，无此问题。
     - 会话内搜索栏（`ChatSearchBar.swift`）原为 `10pt` 方角输入框 + 蓝色 `"Done"` 文字 + `4pt` 顶距，已在 iOS 16–25 液态玻璃下同步升级为全胶囊外/内框、`8pt` 顶部呼吸边距与 `32×32pt` 圆形 `×` 图标关闭按钮（保留 `chatSearchDone` 无障碍标识，iOS 26+ 及关闭玻璃不变）。
- **涉及文件（7 个文件）**：
  - `src/ios/Views/ContentView/Support/NagramGroupedListStyle.swift`
  - `src/ios/Agent/Session/SkillStore.swift`
  - `src/ios/Views/Skills/SkillsManagementView.swift`
  - `src/ios/Views/Chat/SessionSkillsView.swift`
  - `src/ios/Views/Chat/AIChatView/Overlays/ChatSearchBar.swift`
  - `scripts/accordion-tests/GroupedListCornerTests.swift`
  - `scripts/nagram_optics_menu_regression.py`
- **验证与 CI**：
  - 全部 6 个修改 Swift 文件 `swiftc -parse -swift-version 5` / `6` 全过，`nagram_optics_menu_regression.py`（`checks=71` 接线 / `1163` 逻辑）及 `glass_home_popup_chrome` / `browser_reader_chrome` / `sidebar_recent` / `bundle_identity_check` 全绿；`GroupedListCornerTests.swift` 新增 `52pt` 抽屉下 `>= 12pt` 顶距与 `44×44pt` `NagramSearchCancelGlassOverlay` 替换及蓝字隐藏的真实 UIKit 模拟器断言。
  - 前序 CI `#47659709193`（`dd3138b`）已 `completed/success`；本次推送 `mod-nagram-clean-20261205` 并触发增量构建 `build-ios.yml`（`scope=incremental`、`baseline_sha=dd3138b`、`runner=macos-latest`）。

### `3458649` · 2026-12-06 · 修复 CI 构建 #47655585356 的 `NagramSettingsChromeBridge` 方法名编译错误
- **改动目的**：修复 `692ab86` 触发的 `build-ios.yml` Run `#47655585356`（Step #16 `MOD UIKit regression tests`）编译报错：`NagramSettingsChromeBridge.syncSearchState(on:)` 误调用了不存在的 `NagramSettingsNavRegistry.navigationBarDidLayout(_:)`，更正为实际存在的 `NagramSettingsNavRegistry.syncBarIfManaged(_:)`。
- **涉及文件（1 个文件）**：
  - `src/ios/Views/ContentView/Support/NagramSettingsChrome.swift`
- **验证与 CI**：
  - `swiftc -parse -swift-version 5` / `6` 通过，`nagram_optics_menu_regression.py` 全绿（`71` 项接线合约 / `1163` 项逻辑断言），复核其余 12 个业务页面 Swift 改动无跨类型/签名错误。
  - 推送 `mod-nagram-clean-20261205` 并重新触发 `build-ios.yml`（`scope=incremental`、`baseline_sha=b7b26e0`、`runner=macos-latest`）。

### `692ab86` · 2026-12-06 · 全面对齐 Nagram 液态玻璃：44pt 搜索栏/圆形×取消/防重叠闪烁、全局 Picker/Menu 与 ActionSheet 玻璃化、全胶囊分段控件及输入框同款半透明主题会话卡片
- **改动目的**：针对真机汇总的 13 项视觉与交互反馈（含 MCP 集成页 `+` 菜单截图），严格对照 `NextAlone/Nagram-iOS` 源码参数（`SearchBarNode.swift`、`NavigationBarSearchContentNode.swift`、`SearchBarPlaceholderNode.swift`、`ActionSheetControllerNode.swift`）统一落地，所有改动严格限定 iOS 16–25 液态玻璃开启态，iOS 26+ 保持 no-op，关闭液态玻璃即时还原：
  1. **全局 `.searchable` 搜索栏按 Nagram `SearchBarNode(.glass)` 重构（覆盖全部 9 个搜索页）**：
     - 胶囊高度对齐 Nagram `44pt`（`22pt` 圆角、`60pt` 展开抽屉高），与顶部 `44pt` 导航胶囊及右侧 `44×44pt` 圆形 `×` 关闭胶囊严格等高，为顶部留出清晰 `10pt` 呼吸边距；
     - 放大镜图标右移 `+6pt`（距左弧边 ~`14–16pt`）、文字右移 `+4pt`、清除按钮对称内收 `-4pt`；
     - 折叠态防闪烁（`EnvironmentVariablesView` 等 5 个默认折叠搜索页）：隐藏/折叠态不再强行撑高或触发首次 `invalidateIntrinsicContentSize()`，并按 Nagram `SearchBarPlaceholderNode` 规则在高度 `< 36pt` 时平滑淡出；
     - 收紧搜索态顶部羽化遮罩（移除 `0.98` 近纯黑覆盖与过长 `36pt` 延伸，改为 `24pt` 自然羽化 + `10pt` 延伸），彻底消除展开搜索时压暗裁切首张卡片（「隐私模式」）上半截的问题；
     - 通过 `NagramSettingsChromeBridge` 与 `isSearchActive` 在搜索激活时即时隐藏常驻 `<` 返回胶囊，彻底消除 `<` 压在搜索框左端上的重叠；
     - 搜索激活态右侧蓝字「取消」升级为 Nagram 同款 `44×44pt` 圆形液态玻璃 `×` 胶囊（`NagramSearchCancelGlassOverlay`，`16pt` 右边距、与搜索胶囊间隔 `8pt`），关闭玻璃即时复原。
  2. **全局 `⌃⌄` `Picker` 下拉选项面板（~37 处）与原生 `Menu`（含 MCP 集成 `+`、技能排序/`+` 等）液态玻璃化**：
     - 在 `LiquidGlassPopoverMenu.swift` 为 `LiquidGlassMenuItem` 补充 `uiImage` 图标支持，新增全局 `NagramSystemMenuInterceptor`（拦截 `UIControl` / `UIButton` 主交互 `UIMenu` 并通过公开 `UIMenuLeaf.performWithSender(_:target:)` 执行原操作，跳过 `UIDatePicker` / 自定义预览 / 延迟菜单安全回退）；
     - `MCPIntegrationsView.swift` 与 `SkillsManagementView.swift` 顶栏菜单额外直接接入 `LiquidGlassAnchorMenuButton` 实现双保险。
  3. **全局 `.confirmationDialog` / `UIAlertController(.actionSheet)` 底部弹出面板液态玻璃化（全部 23 处）**：
     - 新增 `NagramGlassActionSheetInterceptor` + `NagramGlassActionSheetHostView`（安全捕获 `UIAlertAction` 回调 + `class_addMethod` 子类安全 swizzle + 零 1 帧原生灰框闪现），复刻 Nagram 分离式底部动作卡（`26pt` 连续玻璃卡片、`54pt` 行高、独立底部 `Cancel` 玻璃胶囊、弹簧入场动画），完整保留 `UIAlertController` 生命周期、`isPresented` 绑定同步与 `AlwaysOnController` 识别。
  4. **用量页与推理规则页 `DisclosureGroup` 蓝色 `>` 改自适应白色**：
     - `UsageStatsView.swift` 与 `ThinkingRulesSection.swift` 统一添加 `.tint(.primary)`。
  5. **全项目 5 处分段切换器统一升级为共享 `LiquidGlassSegmentedControl` 全胶囊玻璃控件**：
     - 在 `LiquidGlassSurface.swift` 新增共享 `LiquidGlassSegmentedControl`（`.pageHeader` `52pt/26pt` + `.inline` `40pt/20pt`、`matchedGeometryEffect` 同心滑块）；
     - 全面接入 `BackupAndRestoreView.swift`、`LogManagementView.swift`（升级 `52pt/26pt` + 顶部 `12pt` / 左右 `16pt` 边距）、`ModelGroupDetailView.swift`（推理强度）、`HelperSettingsView.swift`（子代理推理强度）与 `SkillsManagementView.swift`（导入方式）。
  6. **会话页主题元素统一升级为输入框同款半透明主题玻璃**：
     - 在 `NagramOpticsThemeBridge` 与 `ChatWallpaper.swift` 补齐 `customThemeInputBorderColor` 桥接，在 `LiquidGlassSurface.swift` 新增无外阴影裁切的 `LiquidGlassChatCardSurface`（`.ultraThinMaterial` + 主题表面半透明层 + 主题边框色 + 内高光，实时监听 `chatThemeId`）；
     - 统一接入深度思考（`AssistantBlockView.ThinkingBlockView`）、工具调用胶囊（`AssistantBlockView.ToolBlockView`）、提问卡片全部 4 种状态（`UserAskCardView`）及子代理卡片（`HelperBlockView`）。
- **涉及文件（19 个文件）**：
  - `src/ios/Views/ContentView/Support/NagramOptics.swift`
  - `src/ios/Views/ContentView/Support/LiquidGlassSurface.swift`
  - `src/ios/Views/ContentView/Support/LiquidGlassPopoverMenu.swift`
  - `src/ios/Views/ContentView/Support/NagramGroupedListStyle.swift`
  - `src/ios/Views/ContentView/Support/NagramSettingsChrome.swift`
  - `src/ios/Views/Chat/AIChatView/Support/ChatWallpaper.swift`
  - `src/ios/Views/Chat/AssistantBlockView.swift`
  - `src/ios/Views/Chat/UserAskCardView.swift`
  - `src/ios/Views/Chat/HelperBlockView.swift`
  - `src/ios/Views/Chat/UsageStatsView.swift`
  - `src/ios/Views/Providers/ThinkingRulesSection.swift`
  - `src/ios/Views/Providers/ModelGroupDetailView.swift`
  - `src/ios/Views/Settings/BackupAndRestoreView.swift`
  - `src/ios/Views/Settings/LogManagementView.swift`
  - `src/ios/Views/Settings/HelperSettingsView.swift`
  - `src/ios/Views/Skills/SkillsManagementView.swift`
  - `src/ios/Views/MCP/MCPIntegrationsView.swift`
  - `scripts/accordion-tests/GroupedListCornerTests.swift`
  - `scripts/nagram_optics_menu_regression.py`
- **验证与 CI**：
  - 全部 18 个修改 Swift 文件 `swiftc -parse -swift-version 5` / `6` 通过；`NagramOptics` / `LiquidGlassSurface` / `LiquidGlassPopoverMenu` 零 `ChatColors` / `ChatThemeStore` 依赖泄露。
  - 本地回归全绿：`nagram_optics_menu_regression.py`（`checks=71` 接线 / `1163` 逻辑）、`glass_home_popup_chrome_regression.py`（`checks=7`）、`browser_reader_chrome_regression.py`（`checks=436`）、`browser_tab_ui_regression.py`（`checks=24`）、`sidebar_recent_regression.py`、`bundle_identity_check.py`、`launch_session_regression.py`。
  - 推送 `mod-nagram-clean-20261205` 并触发 `build-ios.yml`（`scope=incremental`、`baseline_sha=b7b26e0`、`runner=macos-latest`）。

### `b3ba3ae` · 2026-12-06 · 修复 CI 构建 #47630274712 的 `intrinsicContentSize` selector 编译错误与 `@MainActor` 隔离警告
- **改动目的**：修复 `5d3aef5` 触发的 `build-ios.yml` Run `#47630274712`（Step #16 `MOD UIKit regression tests`）在 Xcode macOS Swift 编译器下的 1 处编译报错与 6 处主线程隔离警告：
  1. **补齐属性 getter selector 语法**：`NagramGroupedListStyle.swift` 中 `UISearchBar.nagramGrouped_searchBarIntrinsicContentSize` 是 `@objc var` 计算属性，将 `swizzleInstanceMethod` 的 `swizzled:` 参数由 `#selector(UISearchBar.nagramGrouped_searchBarIntrinsicContentSize)` 修正为 `#selector(getter: UISearchBar.nagramGrouped_searchBarIntrinsicContentSize)`。
  2. **消除 `SearchTextFieldBackup` 的 6 处 `@MainActor` 警告**：为嵌套类 `SearchTextFieldBackup` 标注 `@MainActor`，使其 `init(textField:)` 访问 `UISearchTextField.backgroundColor` 与 `layer` 属性完全满足 Swift 严格并发隔离要求。
- **涉及文件（1 个文件）**：
  - `src/ios/Views/ContentView/Support/NagramGroupedListStyle.swift`
- **验证与 CI**：
  - `swiftc -parse -swift-version 5` / `6` 通过。
  - `python3 scripts/nagram_optics_menu_regression.py` 全绿（`NAGRAM_WIRING_CONTRACTS_OK checks=68`、`NAGRAM_OPTICS_MENU_LOGIC_OK checks=1163`），全量核对 `Support/` 下所有 `#selector(...)` 声明无遗漏。
  - 推送 `mod-nagram-clean-20261205` 并重新触发 `build-ios.yml`。

### `5d3aef5` · 2026-12-06 · 导航栏常驻零闪烁返回胶囊、52pt/26pt 胶囊搜索栏及备份与恢复 52pt 切换器
- **改动目的**：针对 `f0f3bec` 真机录屏与截图反馈，修复 3 项导航与分组控件视觉细节（严格限定 iOS 16–25 液态玻璃开启态，iOS 26+ 保持 no-op，关闭玻璃即时还原）：
  1. **二级 / 三级页面切换左侧 `<` 返回胶囊零闪烁（对齐 Nagram）**：在 `NagramSettingsChrome` 中将原先每页 `leftBarButtonItems` 各自创建的 `NagramSettingsBackCapsuleButton` 改为 `UINavigationBar` 上**唯一常驻**的 `persistentBackButton`（`44×44pt`，居中对齐 `_UINavigationBarContentView`，支持 RTL 及搜索激活时跟随顶栏内容行隐藏），并在入栈 VC 的 `leftBarButtonItems` 放置透明 `44×1pt` 占位视图 `NagramSettingsBackSpacerView` 以保留左侧 44pt 标题边距。新增 `popViewController` / `popToViewController` / `popToRootViewController` 与 `UINavigationBar.layoutSubviews` 钩子：在 `depth ≥ 2 ↔ depth ≥ 2`（如 `AI 服务商` ↔ `RNCPA`）切换时保持常驻胶囊全程 `alpha = 1` 静止不动、彻底消除 ~12 帧淡出重建闪烁；仅在 `depth 1 ↔ depth 2` 边界随 `transitionCoordinator` 平滑淡入/淡出并支持侧滑返回中途取消复原。
  2. **全局 `.searchable` 搜索栏升级至 `52pt` 高度（`26pt` 全胶囊圆角）+ `10pt` 顶部胶囊间距**：在 `NagramGroupedListStyle` 中为 `UISearchBar` 提供深浅色动态 `52pt` 高可拉伸胶囊 `searchFieldBackgroundImage`（圆角 `26pt`，浅色 `white @ 0.96` + `0.5pt` `black @ 0.08` 描边，深色 `white 0.16 @ 0.96` + `0.5pt` `white @ 0.14` 亮边），并 swizzle `UISearchBar.sizeThatFits(_:)` 与 `intrinsicContentSize` 将导航栏内搜索栏自然高度扩展至 `70pt`（`10pt` 顶距 + `52pt` 胶囊 + `8pt` 底距），由导航栏自然推开下方列表且保留滚动折叠；同时按 `_UINavigationBarContentView` 顶行实时换算与 `44pt` 顶部胶囊底边的 `10pt` 间距、同步垂直居中 Cancel 按钮，并修复带 `.searchable` Sheet（如「浏览器设置」）的 `38pt` 同心圆顶部安全区改用顶行高度计算；`NagramSettingsChrome.layoutBackdrop()` 同步扩展遮罩覆盖至 `52pt` 搜索栏底边。
  3. **「备份与恢复」分段切换按钮升级为 `52pt` 高度 / `26pt` 大圆角胶囊**：在 `BackupAndRestoreView` 中为 iOS 16–25 液态玻璃模式实现 `glassTabSwitcher`（外槽高 `52pt`、连续圆角 `26pt`、内边距 `4pt`、选中滑块高 `44pt` 同心圆角 `22pt`、`matchedGeometryEffect` 弹簧过渡、左右 `16pt` 边距对齐下方卡片），保持 `ZStack` 双 Tab 状态保活不变，关闭玻璃或 iOS 26+ 自动回退原生 `.segmented`。
- **涉及文件（5 个文件）**：
  - `src/ios/Views/ContentView/Support/NagramSettingsChrome.swift`
  - `src/ios/Views/ContentView/Support/NagramGroupedListStyle.swift`
  - `src/ios/Views/Settings/BackupAndRestoreView.swift`
  - `scripts/accordion-tests/GroupedListCornerTests.swift`
  - `scripts/nagram_optics_menu_regression.py`
- **验证与 CI**：
  - `swiftc -parse -swift-version 5` / `6` 全部 4 个 Swift 文件通过。
  - 本地 7 套回归全绿：`nagram_optics_menu_regression.py`（`checks=68` 接线 / `1163` 逻辑）、`glass_home_popup_chrome_regression.py`（`checks=7`）、`browser_reader_chrome_regression.py`（`checks=436`）、`browser_tab_ui_regression.py`（`checks=24`）、`sidebar_recent_regression.py`、`bundle_identity_check.py`、`launch_session_regression.py`。
  - `GroupedListCornerTests.swift` 更新为断言唯一常驻 `<` 胶囊实例跨三级页面不变（`===`）、`52pt/26pt` 搜索栏与 `70pt` 展开高度及关闭玻璃即时复原。
  - 推送 `mod-nagram-clean-20261205` 并触发 `build-ios.yml`。

### `f95f064` · 2026-12-06 · 全局搜索栏胶囊圆角与遮罩防重叠、终端深色导航胶囊及二级页零闪现返回拦截
- **改动目的**：针对 `0fb73c9` 真机测试反馈，一次性修复 4 项 UI 与交互细节（严格限定 iOS 16–25 液态玻璃开启态，iOS 26+ 保持 no-op，关闭玻璃即时还原）：
  1. **全局 `.searchable` 胶囊圆角与导航栏下移间距**：在 `NagramGroupedListStyler` 中新增 `UISearchBar` 与 `UISearchTextField` 的 `layoutSubviews` 运行时样式化，覆盖技能、环境变量、浏览器设置、模型选择、会话移动等全部 9 个 `.searchable` 页面。统一将 `UISearchTextField` 及其内部 `_UISearchBarSearchFieldBackgroundView` 设为完整圆形胶囊（`height * 0.5`，`.circular`），应用高可读液态玻璃胶囊底色（浅色 `white @ 0.94` + `0.5pt` `black @ 0.08` 细边；深色 `white 0.14 @ 0.94` + `0.5pt` `white @ 0.14` 细边），并在导航栏内的搜索栏上应用 `+5pt` 垂直偏移（`searchFieldBackgroundPositionAdjustment`）以拉开与顶部 `44pt` 圆形按钮的距离；同时为 `SkillsManagementView` 补齐 `.navigationBarTitleDisplayMode(.inline)`。
  2. **带搜索栏设置页顶部遮罩防滚动重叠**：`NagramEdgeEffectUIView` 新增可选 `solidTopAlphaOverride`；`NagramSettingsChrome.layoutBackdrop()` 检测到导航栏内存在可见 `UISearchBar` 时，动态切换顶部遮罩为 `solidTopAlphaOverride = 0.98`、`featherHeight = 32`、高度 `barBottom + 28`，使技能/环境变量等列表滑动时在搜索栏正下方平滑羽化消失，不再透出与“搜索技能”重叠；无搜索栏页面维持原 Nagram 方案 A 参数（`featherHeight = 80`、`alpha = 0.85`）。
  3. **终端（Minis Shell）导航栏强制深色玻璃胶囊**：为 `ISHTerminalView` 及其全部 3 处 `.fullScreenCover` 容器（`ContentView`、`AIChatView`、`ToolLiveSheet`）显式固定 `.preferredColorScheme(.dark)` 与 `.toolbarColorScheme(.dark, for: .navigationBar)`，顶部 `xmark` / `paintbrush` 使用深色胶囊 + 白色图标；同时 `NagramGlassSwiftUIBackdrop` 同步 SwiftUI `colorScheme` 至 `NagramGlassUIView.overrideUserInterfaceStyle`，防止浅色模式下终端顶栏胶囊变白、标题变黑不可见。
  4. **彻底消除二级/三级页闪现蓝色 `< 设置` / `< AI 服务商`**：在 `NagramSettingsChrome` 中构建三层同步防护——① 对已注册的二级+ `UINavigationItem` 同步 swizzle `setHidesBackButton(_:animated:)`、`hidesBackButton` setter、`leftItemsSupplementBackButton` setter、`setLeftBarButtonItems(_:animated:)` 与 `leftBarButtonItems` setter，0 帧阻断 SwiftUI 刷新重置；② 在 `pushViewController` / `setViewControllers` 调用 UIKit 原方法前预注入 `<` 玻璃胶囊与 `hidesBackButton = true`；③ 在 `transparentAppearance` 上将原生 `backIndicatorImage` 设为 1×1 透明图并透明化 `backButtonAppearance` 文本色，关闭液态玻璃时立即恢复原生返回键与外观。
- **涉及文件（10 个文件）**：
  - `src/ios/Views/ContentView/Support/NagramOptics.swift`
  - `src/ios/Views/ContentView/Support/NagramSettingsChrome.swift`
  - `src/ios/Views/ContentView/Support/NagramGroupedListStyle.swift`
  - `src/ios/Views/Skills/SkillsManagementView.swift`
  - `src/ios/Views/Rootfs/ISHTerminalView.swift`
  - `src/ios/Views/ContentView/ContentView.swift`
  - `src/ios/Views/Chat/AIChatView/AIChatView.swift`
  - `src/ios/Views/Chat/ToolLiveSheet.swift`
  - `scripts/nagram_optics_menu_regression.py`
  - `scripts/accordion-tests/GroupedListCornerTests.swift`
- **验证与 CI**：
  - `swiftc -parse -swift-version 5` / `6` 全部 9 个 Swift 文件通过。
  - 本地回归全绿：`nagram_optics_menu_regression.py`（`checks=66` / `1163`）、`glass_home_popup_chrome_regression.py`（`checks=7`）、`browser_reader_chrome_regression.py`（`checks=436`）、`browser_tab_ui_regression.py`（`checks=24`）、`sidebar_recent_regression.py`、`bundle_identity_check.py`、`launch_session_regression.py`。
  - `GroupedListCornerTests.swift` 新增同步零延时返回键拦截与 `UISearchBar` 胶囊圆角/偏移/关闭复原 UIKit 模拟器断言。
  - 推送 `mod-nagram-clean-20261205` 并触发 `build-ios.yml`。

### `ed6b77b` · 2026-12-06 · 修复 CI 编译错误：`nagramTouchEffect` 参数顺序 & KVO 回调 MainActor 读取
- **改动目的**：修复 `build-ios.yml` Run `#47603044857` 在第 16 步 `MOD UIKit regression tests` 报出的 2 处 Swift 编译器参数顺序错误，并顺带消除 `BrowserUseManager` 新增 KVO 闭包内的跨隔离区 `WKWebView` 属性读取隐患：
  1. `LiquidGlassSurface.swift`（L505 / L541）：`NagramOptics.swift` 中定义为 `nagramTouchEffect(pressedScale:sizeIncrease:enabled:)`，将 `.nagramTouchEffect(enabled: isEnabled, pressedScale: ...)` 更正为 `.nagramTouchEffect(pressedScale: ..., enabled: isEnabled)`。
  2. `BrowserUseManager.swift`（L154 / L167）：在 `observe(\.isLoading)` 与 `observe(\.estimatedProgress)` 的 `@Sendable` KVO 回调中改为仅捕获 `change.newValue`，并将 `self.webView.estimatedProgress` / `self.webView.isLoading` 的读取移入 `Task { @MainActor [weak self] in ... }` 内执行，与既有 `canGoBack` / `canGoForward` 写法保持一致。
- **涉及文件（2 个文件）**：
  - `src/ios/Views/ContentView/Support/LiquidGlassSurface.swift`
  - `src/ios/Agent/BrowserUse/BrowserUseManager.swift`
- **验证与 CI**：
  - `swiftc -parse -swift-version 5` / `6` 通过。
  - 本地回归通过：`nagram_optics_menu_regression.py`（`checks=63` / `1163`）、`glass_home_popup_chrome_regression.py`（`checks=7`）、`browser_reader_chrome_regression.py`（`checks=436`）、`browser_tab_ui_regression.py`（`checks=24`）。
  - 推送 `mod-nagram-clean-20261205` 并重新触发 `build-ios.yml`。

### `ad8e835` · 2026-12-06 · 38pt 弹窗同心布局、浅色导航栏阴影去裁切、双返回键 KVO 防护、全量顶栏玻璃化与浏览器加载进度条
- **改动目的**：集中修复真机巡检中发现的 7 类界面与交互一致性问题：
  1. **38pt 弹窗卡片与 44pt 导航胶囊同心对齐**：补齐弹窗顶部同心下移，避免左上/右上 `44pt` 胶囊顶贴或穿出 `38pt` 弹窗圆角。
  2. **修复浅色模式下导航栏「灰色横带」与阴影裁切**：清除 `UINavigationBar` 中间容器对玻璃胶囊阴影的裁剪，并在设置页与模态弹窗导航栏默认抑制浅色模式外阴影（深色模式保留层次感、关闭玻璃时完整还原）。
  3. **根治双返回按钮（`< 设置` + 圆形 `[<]`）**：在 `NagramSettingsChrome` 中为 `navigationItem.hidesBackButton` 与 `leftItemsSupplementBackButton` 增加 KVO 监听，防止 SwiftUI `.searchable` / `.toolbar` 刷新时重置原生返回键。
  4. **修复 `FileBrowserView` 底部半透明留白**：为文件浏览器及目录选择器隐藏列表默认背景并补齐延伸至底部安全区的 `systemBackground`。
  5. **分组标题内联 `EditButton()` 迁至右上角玻璃胶囊**：将「模型分组」「Agent Loop 模型」「子代理设置」的蓝色内联「编辑」移入顶栏右上角 `LiquidGlassNavBarPillChrome()` 胶囊并与 `+` 并列。
  6. **全量顶栏工具栏液态玻璃化 & 设置首页精简**：完成 Settings / Providers / MCP / Skills / Chat / Rootfs / Sync / ConfigConfirm / WebApp / BrowserUse 共 40+ 视图顶栏按钮的 `LiquidGlassNavBarIconChrome` / `LiquidGlassNavBarPillChrome` 统一适配（补齐禁用态 `0.38` 透明度与可选 `foregroundTint`），并移除设置首页 7 个顶层分组的外部 Header/Footer 文本以保持清爽分组卡片间距。
  7. **浏览器 Nagram 风格加载进度条**：在悬浮地址栏底部内嵌 `2pt` 强调色进度条（`12pt` 水平内缩、`1pt` 圆角、弹簧推进、完成后 `0.3s` 淡出）。
- **涉及文件（54 个文件）**：
  - **基础光学与导航栏/弹窗基础设施**：
    - `src/ios/Views/ContentView/Support/LiquidGlassSurface.swift`：新增 `LiquidGlassSheetMetrics.concentricTopInset`（`38 - 22 = 16pt`，在 `56pt` 导航栏上追加 `10pt` 安全区增量）；为 `LiquidGlassNavBarIconChrome` / `LiquidGlassNavBarPillChrome` 增加禁用态 `0.38` 透明度、`foregroundTint` 及浅色阴影抑制默认策略（`.noneInLightMode`）。
    - `src/ios/Views/ContentView/Support/NagramOptics.swift`：`NagramGlassUIView` 新增 `unclipNavigationBarAncestorsIfNeeded()` 解除导航栏子容器裁剪、`suppressesShadowInLightMode` 及 `UINavigationBar.nagramSuppressesLightModeGlassShadow` 关联标记。
    - `src/ios/Views/ContentView/Support/NagramSettingsChrome.swift`：新增 `hidesBackButton` / `leftItemsSupplementBackButton` KVO 防护以彻底消除双返回键；开启浅色模式导航栏玻璃外阴影抑制并在停用玻璃时完整还原。
    - `src/ios/Views/ContentView/Support/NagramGroupedListStyle.swift`：`styleSheetPresentationIfNeeded` 自动计算并应用 `38pt` 同心 `additionalSafeAreaInsets.top`、同步 `nagramSuppressesLightModeGlassShadow`，关闭玻璃时恢复原值。
  - **页面修复与设置首页精简**：
    - `src/ios/Views/Rootfs/FileBrowserView.swift`：`FileBrowserView` 与 `DirectoryPickerView` 增加 `.scrollContentBackground(.hidden)` + `.background(Color(UIColor.systemBackground).ignoresSafeArea(edges: .bottom))`。
    - `src/ios/Views/Settings/SettingsSheet.swift`：移除 7 个顶层分组的外部 section header/footer。
    - `src/ios/Views/Providers/ModelGroupsView.swift`、`AgentLoopModelsView.swift`、`src/ios/Views/Settings/HelperSettingsView.swift`：移除分组头内联 `EditButton()`，迁至右上角 `LiquidGlassNavBarPillChrome()` 胶囊。
  - **全量顶栏工具栏液态玻璃适配（40+ 视图）**：覆盖 `src/ios/Views/Settings/*`、`src/ios/Views/Providers/*`、`src/ios/Views/MCP/*`、`src/ios/Views/Skills/SkillsManagementView.swift`、`src/ios/Views/Chat/*`、`src/ios/Views/ContentView/*`、`src/ios/Views/Rootfs/ISHTerminalView.swift`、`src/ios/Views/Sync/SyncMigrationDetailView.swift`、`src/ios/Shared/Config/Confirm/ConfigConfirmSheet.swift`、`src/ios/WebApp/WebAppAddToHomeSheet.swift`、`src/ios/Agent/MessageList/CollectionViewMessageListV3/Sheets/RetryLogSheet.swift`、`src/ios/Agent/BrowserUse/BrowserHistory.swift` & `BrowserManagementView.swift`。
  - **浏览器加载进度条**：
    - `src/ios/Agent/BrowserUse/BrowserUseManager.swift`：通过 KVO 监听 `WKWebView.estimatedProgress` / `isLoading`，发布 `@Published var pageLoadProgress: Double = 0.0`（遵守 `browser_reader_chrome_regression` 解耦约束，不向 `BrowserSheetView` 暴露 `estimatedProgress` 字面量）。
    - `src/ios/Agent/BrowserUse/BrowserSheetView.swift`：在悬浮地址胶囊底部嵌入 `BrowserReaderLoadingProgressBar`。
  - **回归测试**：
    - `scripts/nagram_optics_menu_regression.py`：新增 7 项源码接线契约（总计 63 项）。
    - `scripts/accordion-tests/GroupedListCornerTests.swift`：新增双返回键 KVO 防护与 `nagramSuppressesLightModeGlassShadow` 断言。
- **验证与 CI**：
  - 全部 53 个变更 `.swift` 文件通过 `swiftc -parse -swift-version 5` 与 `-swift-version 6`（`SWIFTC_PARSE_ALL_OK`）。
  - 本地 7 项回归全绿：`nagram_optics_menu_regression.py`（`checks=63` 接线 / `checks=1163` 逻辑）、`browser_reader_chrome_regression.py`（`checks=436`）、`browser_tab_ui_regression.py`（`checks=24`）、`glass_home_popup_chrome_regression.py`（`checks=7`）、`sidebar_recent_regression.py`（`48` 源码 / `42` 逻辑）、`bundle_identity_check.py`（`targets=4`）、`launch_session_regression.py`（`55` 断言）。
  - 推送 `mod-nagram-clean-20261205` 并触发 `build-ios.yml` 构建。

### `4093061` · 2026-12-06 · 全面治理会话页面不同主题下的配色同步与硬编码系统/RGB 配色
- **改动目的**：解决在「设置 → 外观 → 聊天主题（`chatThemeId`：Default / ChatGPT / Claude / DeepSeek）」切换主题后，会话页光学边缘羽化、液态玻璃控件、弹出菜单、输入栏、工具胶囊、消息页脚、交互卡片、子 Agent/工具详情弹窗、媒体与导出渲染仍残留硬编码系统色或旧主题缓存的问题，同时保持 Default Theme 像素级兼容、`NagramOptics` 零业务依赖与既有主题矩阵/暗色卡片/ShowUI 回归全绿。
- **涉及文件（33 个文件）**：
  - **主题 Token 与光学桥接基础层**：
    - `src/ios/Views/Chat/AIChatView/Support/ChatColors.swift`：补充并缓存 `primaryTextUIColor`/`secondaryTextUIColor`/`tertiaryTextUIColor`/`placeholderTextUIColor`/`dividerUIColor`/`sheetBgUIColor`/`inputBgUIColor`/`userBubbleUIColor`/`toolBgUIColor`/`toolBorderUIColor` 及 `toolPillBg`/`toolCardBg`/`toolCardHeaderBg`/`toolCardSubtleBg`/`toolCardBorder`/`divider`/`uiSuccess`。
    - `src/ios/Views/ContentView/Support/NagramOptics.swift` & `src/ios/Views/Chat/AIChatView/Support/ChatWallpaper.swift`：扩展零依赖 `NagramOpticsThemeBridge`（新增 `primaryTextColor`/`secondaryTextColor`/`tertiaryTextColor`/`dangerColor`/`tintColor`/`borderColor`/`customThemeBubbleSurfaceColor`/`themeDidChangeNotification`/`themeStorageKey`），在 `NagramOpticsBridgeInstaller` 注入全部语义色；`NagramGlassUIView` 改用 `.chatThemeChanged` 消除 `UserDefaults.didChangeNotification` 竞态并优化主题色融合（34% 面板混合与柔化内描边）；`NagramEdgeEffectUIView` 与 `NagramChatEdgeEffect` 同步监听主题切换，彻底修复顶底边缘羽化滞留旧主题色问题。
    - `src/ios/Views/ContentView/Support/LiquidGlassSurface.swift`、`LiquidGlassPopoverMenu.swift`、`NagramSettingsChrome.swift`：全部顶栏 44pt 胶囊/圆钮、`44pt` `<` 返回胶囊、次级 CTA、48pt 悬浮圆钮、弹窗降级背景与弹出菜单文字/副标题/分组标题/危险项/高亮条/分隔线均接入 `NagramOpticsThemeBridge`；`LiquidGlassProminentPillButtonStyle` 新增 `foreground` 参数以适配 `ChatColors.onTint`。
  - **P0 会话主屏高频控件**：`ChatToolbarHost.swift`（改用原生 `primaryTextUIColor` 并监听 `.chatThemeChanged`）、`AIChatView+NavigationTitle.swift`（思考强度小徽章）、`ComposerSurface.swift`、`ChatInputBar.swift`（`UITextView` 正文/光标/占位文字实时随主题刷新 + 6 处附件描边与占位瓦片）、`AIChatView+InputPopups.swift`、`AIChatView+ComposerControls.swift`、`AIChatView+InputBar.swift`、`AIChatView+Banners.swift`、`SessionLockGateOverlay.swift`。
  - **P1 消息流卡片、页脚与媒体/语音**：`AssistantBlockView.swift`（修复 L466 工具胶囊写死 `systemGray6`、`ThinkingLevelSheetView` 列表行配色）、`BridgedAssistantFooterV3.swift`（错误/重试/恢复横幅改用 `ChatColors.danger`/`warning`/`secondaryText`）、`ChatMessageViews.swift`、`UserAskCardView.swift`（卡片底色/描边/胶囊 + 主按钮前景默认改用 `ChatColors.onTint` 修复 ChatGPT 暗色对比度发白问题）、`HelperBlockView.swift`（`AgentDetailCard` 容器与文字接入 `ChatColors.toolCard*`）、`MinisToast.swift`、`AudioPreview.swift`、`SpeechPlayerControl.swift`、`InlineVoiceInputView.swift`、`MinisMediaViews.swift`。
  - **P2 工具/子 Agent 详情、分享导出与权限弹窗**：`ToolLiveSheet.swift`（卡片顶栏/主体/次级容器/边框与文字统一接入 `ChatColors.toolCard*`/`primaryText`/`secondaryText`/`tertiaryText`/`divider` 与 `ToolStatusBarSurface` 降级底色同步，保留终端深色输出块）、`SubAgentRunDetail.swift`、`ChatShareSelectionView.swift`（分享 CTA 传 `ChatColors.onTint`）、`ChatExportRenderer.swift`（导出长图/PDF 页面底色与页脚随主题渲染）、`ChatTurnScreenshot.swift`、`OffloadPermissionDialog.swift`、`MoveToSessionSheet.swift`。
  - **防回流契约**：`scripts/nagram_optics_menu_regression.py` 新增 8 项主题配色与零依赖防回流契约（总计 56 项）。
- **验证与 CI**：32 个修改 Swift 文件 `swiftc -parse -swift-version 5` & `6` 全过；7 项本地回归脚本全绿（`NAGRAM_WIRING_CONTRACTS_OK checks=56`、`NAGRAM_OPTICS_MENU_LOGIC_OK checks=1163`、`GLASS_CHROME_POLICIES_OK checks=7`、`BROWSER_READER_LOGIC_OK checks=436`、`BROWSER_TAB_UI_LOGIC_OK checks=24`、`SIDEBAR_RECENT_OK`、`BUNDLE_ID_SOURCE_PASS`、`launch_session_regression`）。

### `1768331` · 2026-12-06 · 修复 `ContentView+SelectionToolbar.swift` `selectionToolbar` 缺少 `@ViewBuilder` 的编译错误
- **改动目的**：修复 `0c790fa` 在 `var selectionToolbar: some View` 引入局部常量 `usesNagramFloatingCircles` 后因未标注 `@ViewBuilder` 触发的 Xcode 隐式返回类型推导编译失败（Run `#47582216774` 全部 UIKit/模拟器回归已过，仅此处 1 行编译报错）。
- **涉及文件**：`src/ios/Views/ContentView/ContentView+SelectionToolbar.swift`（补充 `@ViewBuilder`）。
- **验证与 CI**：Swift 5/6 parse + `nagram_optics_menu_regression.py`（48 项合约 + 1163 项逻辑）全过；CI Run `#47586153892`（`@ c12f593`）已成功通过（`conclusion=success`）。

### `0c790fa` · 2026-12-06 · 对齐 Nagram 44pt 顶栏/返回胶囊、38pt 弹窗顶角、50pt 底部主 CTA、48pt 独立悬浮圆钮及会话 `...` 二级菜单
- **改动目的（1:1 对齐 Nagram-iOS 源码与实机截图基线）**：
  1. 将设置页面与所有弹窗内推进子页面的蓝色 `< 设置` / `< AI 服务商` / `< 会话中的技能` 等文字返回键统一替换为 Nagram `44×44pt` 圆形 `<` 液态玻璃胶囊，同时保留边缘右滑返回并支持开关即时还原。
  2. 按 Nagram `NavigationBarRowLayout.swift` 规范处理多按钮顶栏：左侧仅保留 `<`，其余动作（如「编辑」）移至右侧为独立 `44pt` 胶囊（`[编辑] [+]`），全应用顶栏圆钮与文字胶囊统一从 `34pt` 对齐至 Nagram `44pt`。
  3. 按 Nagram `SheetComponent.swift` 规范将全应用弹窗（`.sheet`）顶部连续圆角统一为 `38pt`（同心对齐 `16pt` 内缩的 `44pt` 顶角圆钮），底部主确认 CTA 升级为 `50pt` 全宽 `Capsule()`，底部多选/导出动作条升级为无底板 `48×48pt` 独立悬浮圆形玻璃按钮。
  4. 同步升级会话右上角 `...` 菜单打开的全部二级/三级弹窗界面（分享会话选择与预览、浏览对话文件及预览/目录选择、压缩消息、会话中的记忆详情、会话中的技能/MCP 详情、模型分组弹窗等）。
- **涉及文件**：
  - `src/ios/Views/ContentView/Support/NagramSettingsChrome.swift`：新增 `NagramSettingsBackCapsuleButton`（`44×44pt` `NagramGlassUIView` + `chevron.left` + `NagramTouchAnimator`）、`NagramSettingsPopGestureDelegate`、弱引用注册表 `NagramSettingsNavRegistry`（安全 swizzle `pushViewController`/`setViewControllers`/`viewWillLayoutSubviews` 自动替换全部 `index >= 1` 返回按钮），并新增 `installsTopFeather: Bool`（弹窗内 `false` 仅接管返回胶囊与透明顶栏、不遮挡弹窗磨砂底）与模态边界截断查找。
  - `src/ios/Views/ContentView/Support/LiquidGlassSurface.swift`：新增 `LiquidGlassSheetMetrics`（`cornerRadius = 38`、`ctaHeight = 50`、`actionCircleDiameter = 48`）；`LiquidGlassNavBarIconChrome` / `LiquidGlassNavBarPillChrome` 默认尺寸对齐 `44pt`；`LiquidGlassSheetChrome` 接入 `.presentationCornerRadius(38)`、`LegacySheetGlassBackdropHelper` 38pt 兜底及 `NagramSettingsChrome(installsTopFeather: false)`；新增 `LiquidGlassProminentPillButtonStyle`、`LiquidGlassSecondaryPillButtonStyle`、`LiquidGlassFloatingActionCircle`。
  - `src/ios/Views/ContentView/Support/NagramGroupedListStyle.swift`：新增全局 `UISheetPresentationController` 安全 swizzle，为全应用 iOS 16–25 液态玻璃弹窗统一施加 `38pt` 顶角（豁免自定义 `>= 16pt` 圆角，关闭玻璃即时还原，iOS 26+ no-op）。
  - `src/ios/Views/Providers/ProviderInstancesView.swift` & `UnifiedModelPicker.swift`：移除 `.topBarLeading` `EditButton()`，改为右侧独立 `44pt`「编辑」胶囊 + `+` 圆形胶囊；补齐新建分组弹窗 `LiquidGlassSheetChrome()`。
  - `src/ios/Views/ContentView/Sheets/DeleteConfirmSheet.swift`、`ContentView+SelectionToolbar.swift`、`ExportPreviewSheet.swift`：删除确认升级 `50pt` 主/次胶囊 CTA；首页多选与导出预览底部动作栏升级为独立悬浮 `48×48pt` 圆形玻璃按钮（无 `.bar` 矩形底板）。
  - `src/ios/Views/Chat/AIChatView/AIChatView.swift`、`ChatShareSelectionView.swift`、`CompactSummarySheet.swift`、`SessionMemoryView.swift`、`src/ios/Views/Rootfs/FileBrowserView.swift`：全面同步会话 `...` 二级/三级弹窗的 `LiquidGlassSheetChrome()`（`38pt` 圆角 + `44pt` `<` 返回胶囊）、`44pt` 顶栏胶囊/圆钮、`50pt`「分享 (N)」/「撤销压缩」底部 CTA 及分享预览底部悬浮 `26pt` 玻璃控制条。
  - `scripts/accordion-tests/GroupedListCornerTests.swift`、`scripts/minismod_accordion_regression.py`、`scripts/nagram_optics_menu_regression.py`：新增 `settingsBackCapsuleTest()` 模拟器回归（校验 `44×44pt` `<` 胶囊、点击返回、右滑手势与关闭玻璃还原）及 8 项新增源码接线契约（总计 48 项）。
- **验证与 CI**：Swift 5/6 parse（14 个修改文件）+ 全套 6 项本地回归全部通过（`NAGRAM_WIRING_CONTRACTS_OK checks=48`、`NAGRAM_OPTICS_MENU_LOGIC_OK checks=1163`、`BROWSER_READER_LOGIC_OK checks=436`、`GLASS_CHROME_POLICIES_OK checks=7`、`SIDEBAR_RECENT_OK`、`BUNDLE_ID_SOURCE_PASS`、`launch_session_regression`）；推送并触发 `build-ios.yml` 构建。

### `41edcf5` · 2026-12-06 · 修复 `NagramGroupedListStyle` 26pt 分组卡片圆角在 `backgroundConfiguration` 模式下未生效的根因并新增模拟器像素回归
- **根因定位（真机截图像素实测 + iOS 16.5 SDK `UICollectionViewCell.h` 核证）**：
  - 真机截图实测行高已生效为 `52pt`（`156px @3x`），但分组卡片圆角仍为系统默认 `10pt`（`30px`）。
  - 原因：SwiftUI `List` / `UICollectionViewListCell` 使用 `UIBackgroundConfiguration`，而 `UICollectionViewCell.h` 明确规定「只要 `backgroundConfiguration != nil`，`cell.backgroundView` 与 `cell.selectedBackgroundView` 必然返回 `nil`」，UIKit 实际把 `_UISystemBackgroundView` 直接挂在 `cell.subviews` 里（位于 `cell.contentView` 后方）。导致原 `styleListCellIfNeeded`（读 `cell.backgroundView`）、`styleSystemBackgroundViewIfNeeded`（校验 `cell.backgroundView === backgroundView`）和 `restoreCellBackgroundsIfNeeded` 全部短路跳过。
- **涉及文件**：
  - `src/ios/Views/ContentView/Support/NagramGroupedListStyle.swift`：
    1. 新增 `resolveCellBackgroundViews(of:)` 直接从 `cell.subviews` 发现 `_UISystemBackgroundView`（排除 `cell.contentView`），同时兼容 `cell.backgroundView` / `selectedBackgroundView`；修复 `styleListCellIfNeeded`、`styleSystemBackgroundViewIfNeeded` 与 `restoreCellBackgroundsIfNeeded`。
    2. 新增运行时类型编码校验的安全 swizzle `-[_UISystemBackgroundView setConfiguration:]`（仅在参数编码为 `@` 时生效），防止点击高亮/复用/切换深浅色时回闪 `10pt` 圆角。
    3. `apply(_ layoutAttributes:)` 透传 `layoutAttributes.indexPath` 作为 `hintIndexPath` 兜底；仅当 UIKit 自身在 `cell.layer` 上写入了原生 `8–13pt` 圆角时同步更新 `cell.layer`（避免误裁 `.listRowBackground(Color.clear)` 自定义横幅）；`isInsetGroupedCell` 同步支持检查背景视图内缩几何。
  - `scripts/accordion-tests/GroupedListCornerTests.swift`（新增）+ `scripts/accordion-tests/AccordionTestApp.swift` + `scripts/minismod_accordion_regression.py`：在 macOS CI 真机模拟器中挂载真实 SwiftUI `.insetGrouped` `List` 与 `NagramGroupedListStyler`，同时断言图层圆角（单行 26pt 全胶囊 / 多行首行上两角 / 中间行 0pt / 末行下两角）、实际合成像素 `(4pt, 4pt)` 位于 26pt 弧外为纯底色（而在 10pt 弧内为卡片色），以及关闭玻璃开关后即时还原 10pt。
  - `scripts/nagram_optics_menu_regression.py`：新增 `resolveCellBackgroundViews`、`SystemBackgroundView`、`nagramGrouped_systemBgSetConfiguration` 合约并禁止 `cell.backgroundView === backgroundView` 回归。
- **验证与 CI**：Swift 5/6 parse + 全套 6 项本地回归全部通过（`NAGRAM_WIRING_CONTRACTS_OK checks=40`、`NAGRAM_OPTICS_MENU_LOGIC_OK checks=1163` 等）；推送并触发 CI（含新增模拟器真机像素校验）。

### `3d0feae` · 2026-12-05 · 修复 `NagramSettingsChrome` 子级 `UINavigationController` 解析并合并推送构建
- **改动目的**：
  1. 修复 `NagramSettingsChrome` 挂在 `SettingsSheet` `NavigationStack` 外侧时，`findNavigationController()` 仅沿 responder chain 向上查找可能返回 `nil`、导致顶部透明羽化导航栏在真机上未挂上的隐患；同时继续保持 probe 位于 `NavigationStack` 外侧，确保 push 二级/三级设置页面时不会因根视图离屏（`window == nil`）误拆羽化层。
  2. 防止 SwiftUI push 二级页面时覆盖 `UINavigationBarAppearance`（新增 `compactScrollEdgeAppearance` 同步与 O(1) 引用校验），并监听 `navigationBar.isHidden` / `alpha` 同步显隐羽化层。
- **涉及文件**：
  - `src/ios/Views/ContentView/Support/NagramSettingsChrome.swift`：`findNavigationController()` 改为向上查找 + 宿主 VC 子树 BFS（`findDescendantNavigationController`）双保险；新增 `layoutSubviews()` 补挂载与最多 3 次短延迟发现重试；新增 `ensureTransparentAppearance`（含 `compactScrollEdgeAppearance`）与 `bar.isHidden` / `bar.alpha` KVO 同步；`observations`/`settingsObserver` 标记 `nonisolated(unsafe)` 对齐 Swift 6 并发规则。
  - `scripts/nagram_optics_menu_regression.py`：补充 `findDescendantNavigationController` 与 `compactScrollEdgeAppearance` 合约断言（40 项合约 + 1163 项逻辑全过）。
- **验证与 CI**：Swift 5/6 parse + 6 项本地回归全部通过；连同 `2f1dfc2` 与 `bc1e4ec` fast-forward 合入 `mod-nagram-clean-20261205` 并推送触发 CI 构建。

### `bc1e4ec` · 2026-12-05 · 设置页面改标准满屏、全栈透明羽化顶栏与 29×29pt 系统/Nagram 级设置图标
- **改动目的**：
  1. 解决设置页面以 `.sheet` 弹出时顶部明显露出底层缩小首页会话列表的问题，改为标准满屏（`.fullScreenCover`）呈现。
  2. 解决设置主页及二级设置菜单图标（旧 `21×21pt` 小圆圈及前 3 项裸 SF Symbol）偏小且风格不统一的问题，统一升级为对齐 iOS 系统设置（`29×29pt`）与 Nagram（`30×30pt`）的 `29×29pt` 连续圆角渐变徽章。
  3. 与 `2f1dfc2`（`NagramGroupedListStyle.swift` 的 `26pt` 分组圆角 / `52pt` 行高 / `16pt` 边距 / `24pt` 分组间距）协同，为设置主页及全部二级/三级设置菜单补充顶部透明羽化导航栏（`NagramEdgeEffectUIView`）。
- **涉及文件**：
  - `src/ios/Views/ContentView/Support/NagramSettingsChrome.swift`（新增）：定义 `NagramSettingsIconMetrics`（`29pt` 徽章 / `7.5pt` 连续圆角 / `15pt` 符号）、`NagramSettingsIconBadge`、`NagramSettingsAssetIconBadge`，以及挂载于 `SettingsSheet` 根 `NavigationStack` 的 `NagramSettingsChrome`（透明顶栏 + 方案 A `NagramEdgeEffectUIView`，无重复 cell swizzle）。
  - `src/ios/Agent/BrowserUse/BrowserSheetView.swift`、`src/ios/Views/ContentView/ContentView.swift`：`browserAwareSheet` 新增可选 `isFullScreen` 路由（复用单一 `.fullScreenCover` 避免 SwiftUI 同级多 fullScreenCover 冲突，并保留 `route(raised:)` 兼容浏览器回归），将 `.settings` 路由为标准满屏。
  - `src/ios/Views/Settings/SettingsSheet.swift`：替换 `.modifier(LiquidGlassSheetChrome())` 为 `.modifier(NagramSettingsChrome())`，并将全部 21 个设置入口图标统一升级为 `NagramSettingsIconBadge`。
  - `src/ios/Views/Settings/BackupCategoryIcon.swift`、`SharedFoldersSettingsView.swift`、`StorageManagementView.swift`、`MountDetailView.swift`、`BackupSettingsView.swift`、`CloudSyncSettingsView.swift`、`EnvironmentVariablesView.swift`、`HelperSettingsView.swift`：统一升级二级设置菜单中的旧 `21×21pt` 图标为 `29×29pt` `NagramSettingsIconBadge` / `NagramSettingsAssetIconBadge`。
  - `scripts/nagram_optics_menu_regression.py`：新增设置满屏路由、单一 `fullScreenCover`、无重复 cell swizzle 及 29pt 一级/二级图标合约断言（总计 40 项合约）。
- **验证与 CI**：Swift 5/6 parse（全部 13 个相关 Swift 文件）+ 全套本地回归通过（`NAGRAM_WIRING_CONTRACTS_OK checks=40`、`NAGRAM_OPTICS_MENU_LOGIC_OK checks=1163`、`BROWSER_READER_LOGIC_OK checks=436`、`GLASS_CHROME_POLICIES_OK checks=7`、`SIDEBAR_RECENT_OK`、`BUNDLE_ID_SOURCE_PASS`、`launch_session_regression`、`AppearanceSecondarySettingsTests` ALL PASSED）；保留在本地分支 `mod-nagram-grouped-list-26pt-20261205` 待用户确认后推送构建。

### `2f1dfc2` · 2026-12-05 · 玻璃效果主题下全局圆角分组页面对齐 Nagram 26pt 参数
- **改动目的**：
  1. 在 `fa166d6` 基础上，为 iOS 16–25 液态玻璃主题下的全 App 系统圆角分组页面（设置主页、全部设置子页、Providers/ModelGroups/Skills/MCP/Memory/Storage/Backup/Alarms 等 `List` / `Form` `.insetGrouped` 页面）统一对齐 Nagram-iOS 实测与源码参数。
  2. 严格保留所有已经自定义过的圆角（首页手风琴卡片、消息气泡、输入框、弹出菜单、顶栏胶囊、行内图标/缩略图等）以及所有 `.listStyle(.plain)` 列表原貌不变。
- **涉及文件**：
  - `src/ios/Views/ContentView/Support/NagramGroupedListStyle.swift`（新增）：定义 `NagramGroupedListMetrics`（`26pt` `.continuous` 圆角、`52pt` 最小行高、`16pt` 紧凑左右边距、`24pt` 分组间距）、根环境修饰器 `NagramGroupedListEnvironmentModifier`（先 `AnyView` 擦除防 WMO 膨胀），以及 `NagramGroupedListStyler`（安全 swizzle `UICollectionViewListCell`、`UICollectionView` 与 `_UISystemBackgroundView`，按实时 `indexPath` 精确区分单行胶囊/首行/中间行直角/末行，禁用隐式动画，并监听 `LiquidGlassLegacySettings.didChangeNotification` 实现开关切换即时还原）。
  - `src/ios/MinisApp.swift`：启动调用 `NagramGroupedListStyler.installIfNeeded()`，根视图挂载 `.modifier(NagramGroupedListEnvironmentModifier())`。
  - `src/ios/Views/Rootfs/FileBrowserView.swift`、`src/ios/Agent/BrowserUse/BrowserSheetView.swift`、`src/ios/Views/ContentView/ContentView+SessionList.swift`：全项目 5 处非 Debug `.listStyle(.plain)` 显式保留 `.environment(\.defaultMinListRowHeight, 44)`，与分组圆角页面隔离。
  - `scripts/nagram_optics_menu_regression.py`：新增 5 项接线合约与 64 项 `NagramGroupedListMetrics` 可执行 Swift 逻辑断言（覆盖单行/多行/矮行/高行/还原 10pt/横竖屏 insetGrouped 识别/自定义圆角豁免）。
- **验证与 CI**：Swift 5/6 parse 与全套本地回归通过（`NAGRAM_WIRING_CONTRACTS_OK checks=36`、`NAGRAM_OPTICS_MENU_LOGIC_OK checks=1163`、`BROWSER_READER_LOGIC_OK checks=436`、`BROWSER_TAB_UI_LOGIC_OK checks=24`、`GLASS_CHROME_POLICIES_OK checks=7`、`launch_session_regression`、`BUNDLE_ID_SOURCE_PASS`）；按用户要求仅保留在本地分支 `mod-nagram-grouped-list-26pt-20261205`，未推送、未触发 CI。

### `267f5f0` · 2026-12-05 · 首页列表延伸至透明顶栏背后（对齐会话页方案 A）+ 吸顶分组标签去背景
- **改动目的**：
  1. 解决首页会话列表在导航栏底边被截断、顶部看不到列表内容透出（与会话页/Nagram 首页不一致）的问题。
  2. 按真机视觉方案将首页「置顶 / 最近 / 分组 / 本周」等吸顶标签背景彻底去掉（纯透明），同时保持原有吸顶固定行为。
- **涉及文件**：
  - `src/ios/Views/ContentView/Sidebar/FloatingSidebarSurface.swift`：开启液态玻璃时（iOS 26+ 或 iOS 16–25 `liquidGlassLegacyEnabled`）将滚动列表由 `.ignoresSafeArea(.container, edges: .bottom)` 扩展为 `[.top, .bottom]`，使列表行真实滚入顶部导航栏与 `NagramEdgeEffectUIView` 羽化层后方。
  - `src/ios/Views/ContentView/Sidebar/NativeAccordionList.swift`：新增 `resolvedTopInset()`、`viewSafeAreaInsetsDidChange()` 与 `lastKnownNavBarBottom` 缓存，精准对齐 `collection.contentInset.top` 与折叠悬浮迷你条 `AccordionMiniBarView` 的顶距，避免早帧首行被压和 push/swipe-back 过渡期跳动。
  - `src/ios/Views/ContentView/ContentView+NativeAccordion.swift`：`StickySectionLabelBackdrop` 在液态玻璃且未开启「降低透明度」时改为 `Color.clear` 无背景（关闭液态玻璃或开启降低透明度时回退主题页底色）；保留 `AccordionCollectionLayout` 吸顶逻辑。
  - `scripts/nagram_optics_menu_regression.py`、`scripts/accordion-tests/SidebarChromeTests.swift`：补充首页顶栏延展、顶距防跳动、无背景吸顶标签源码合约，以及模拟器 UIKit 顶栏穿透与内边距几何断言。
- **验证与 CI**：Swift 5/6 parse + 6 项本地回归全部通过（`NAGRAM_WIRING_CONTRACTS_OK checks=31`、`NAGRAM_OPTICS_MENU_LOGIC_OK checks=1099`、`BROWSER_READER_LOGIC_OK checks=436`、`GLASS_CHROME_POLICIES_OK checks=7`、`SIDEBAR_RECENT_OK`、`BUNDLE_ID_SOURCE_PASS`、`launch_session_regression`）；CI Run `#47527632704` 构建成功。

### `91313b0` · 2026-12-05 · 顶栏方案 A 光学对齐、浏览器展开态吸顶净空、首页置顶栏去灰条
- **改动目的**：
  1. 将聊天页与边缘过渡顶栏完全对齐 Nagram 视觉比例（方案 A）。
  2. 修复内置浏览器下拉再上滑展开 `X / github.com / ...` 后，网页吸顶栏（如 GitHub `Not planned`）仍轻微压到展开胶囊底边的问题。
  3. 修复首页会话列表 `置顶 ∨` 出现一条突兀灰色模糊条的问题，并使首页顶部导航区域与聊天页顶栏光学统一。
- **涉及文件**：
  - `src/ios/Views/Chat/AIChatView/Toolbar/NavBarModifiers.swift`：`veilHeight` 改为 `topSafeArea + 84`（`chatCapsuleHeight + 40`）。
  - `src/ios/Views/ContentView/Support/NagramOptics.swift`：`maxBlurRadius = 1.0`、`blurHeight = height - 24.0`、顶栏透明度改为壁纸 `0.75` / 纯色 `0.85`。
  - `src/ios/Agent/BrowserUse/BrowserWebView.swift`、`BrowserSheetView.swift`：`stickyTopClearance` 升至 `68pt`（原生 Sheet `60pt`），拆分 `foldedVeilHeight`（`49pt` / `48pt`）。
  - `src/ios/Views/ContentView/ContentView+NativeAccordion.swift`、`SidebarNavigationChrome.swift`：`StickySectionLabelBackdrop` 移除 `.ultraThinMaterial` 改用主题背景渐隐；首页 `topChromeFade` 高度设为 `band + 24`。
  - `scripts/browser_reader_chrome_regression.py`、`scripts/nagram_optics_menu_regression.py`：补充展开态吸顶、方案 A 参数及置顶栏去灰条断言。
- **验证与 CI**：Swift 5/6 parse + 5 项本地回归全部通过；CI Run `#47515328028` 构建成功；**2026-12-05 真机实测验收通过（暂未发现问题）**。

### `cae0b91` · 2026-12-05 · 行内子菜单、`+` 菜单实时追踪、长菜单键盘上方滚动、浏览器初步吸顶留白
- **改动目的**：
  1. 弹出子菜单改为行内展开（无翻页跳变），左侧留白槽统一放置 `>` / `v` / `✓`，菜单标题与上下行左对齐。
  2. 聊天输入栏 `+` 附件菜单左侧对齐工具调用条、底边对齐工具预览小窗，通过 `CADisplayLink` 在键盘弹出/收起期间平滑跟随。
  3. 新增全局 `NagramKeyboardTracker`，使顶栏 `...` 等长菜单在键盘上方自动限高并可顺畅滚动到末尾选项。
  4. 为内置浏览器引入静态 `topViewportOffset` + `clipsToBounds = false` 机制，使折叠态网页吸顶栏不再撞击域名胶囊。
- **涉及文件**：`LiquidGlassPopoverMenu.swift`、`AIChatView.swift`、`AIChatView+InputBar.swift`、`AIChatView+ComposerControls.swift`、`ChatToolbarHost.swift`、`BrowserSheetView.swift`、`BrowserWebView.swift`、`nagram_optics_menu_regression.py`、`browser_reader_chrome_regression.py`。
- **验证与 CI**：本地回归通过；CI Run `#47502397119` 编译通过。

### `f178f8f` · 2026-12-05 · 修复 `NagramMenuPageView` Swift 初始化顺序编译错误
- **改动目的**：在 `super.init` 前完成 `NagramMenuPageView.naturalSize` 初始化，修复 iOS Release 构建报错。
- **涉及文件**：`src/ios/Views/ContentView/Support/LiquidGlassPopoverMenu.swift`。

### `76a1188` · 2026-12-05 · Nagram-iOS 光学体系、边缘羽化、纯 UIKit 菜单与壁纸系统大重构
- **改动目的**：从 Nagram-iOS 完整移植高保真液态玻璃光学与交互体验：
  1. 新增 `NagramOptics.swift`（`CABackdropLayer` + 饱和度 `colorMatrix` + `variableBlur` 90-stop LUT + `NagramEdgeEffectUIView` + 非阻塞按压弹性动效）。
  2. 新增 `ChatWallpaper.swift` 与 8 套 `TGPattern*.imageset` 壁纸及外观设置入口，实现聊天顶底边缘壁纸无缝克隆。
  3. 重写 `LiquidGlassPopoverMenu.swift` 为纯 UIKit `UIWindow` 承载层，彻底解决弹出菜单导致键盘收起问题。
  4. 新增 `NagramSendFlightAnimator.swift` 发送飞行动画，并修复 `SelfSizingCell.prepareForReuse` 复用残留。
  5. 聊天外链统一走主 `BrowserSheetView`，`BrowserUseManager` 通过 KVO 监听 `WKWebView.canGoBack` / `canGoForward`；首页搜索 FAB 与新建对话 FAB 同步渲染并同步自定义主题背景。
- **涉及文件**：共 56 个文件（核心新增见 1.1 节；同步新增 `scripts/nagram_optics_menu_regression.py`）。

---

### 历史阶段里程碑摘要（2026-11-12 ~ 2026-12-02）

| 日期范围 | 代表提交 | 核心改造内容 |
| --- | --- | --- |
| 2026-12-01 ~ 12-02 | `99fcfbd` ~ `8b92f65` | 内置浏览器抬升面板与 iPhone 物理屏幕圆角同心对齐、消除 4pt 顶裁、滚动缩入顶角、半透明底栏与聊天气泡/侧边栏顶部渐隐、冷启动直达会话（`62aaa2e`）。 |
| 2026-11-28 ~ 12-01 | `55f4fe4` ~ `c67e68f` | iOS 16–25 全站液态玻璃（Liquid Glass）体系落地：44pt 悬浮聊天顶栏与阅读进度条、Dock 12pt 同心圆角输入栏、键盘零抖动 UIKit safe-area 同步、长按悬浮预览卡、浏览器悬浮阅读模式（`4e8c7d2`、`e32b0fd`、`799975f`）。 |
| 2026-11-27 ~ 11-28 | `f9e9ae2` ~ `76a751a` | 首页侧边栏新增「最近」分组（未读角标、全部已读、1 小时半透明冷却）、支持「置顶」手风琴折叠与 0.25s 统一展开动效、复刻官方 2×2 文件夹图标卡片。 |
| 2026-11-26 | `6a7635b` / `252237e` | 地图 GPU `Canvas` 零拷贝渲染、无锁包解码、Markdown 表格与图片缓存优化（详见 [HANDOFF-20261126-CHAT-SCROLL-PERF.md](./HANDOFF-20261126-CHAT-SCROLL-PERF.md)）。 |
| 2026-11-19 ~ 11-24 | `6e1cb88` ~ `3b1b58d` | 工具折叠切换事务、流式恢复防重入、`user_ask` 卡片边框与单次无动画切换、`show_ui` 地图高光标签优化、CI `macos-latest` 与 Bark 通知。 |
| 2026-11-12 | `a0dc132` ~ `83db623` | `show_ui` 原生交互卡片与工具过程总折叠基线（详见 [CHANGELOG-20261112.md](./CHANGELOG-20261112.md)）。 |

### 2026-12-12 · Chat → Home content swipe A/B (base `01c735a`)

- Compact iPhone Chat → Home only. Native leading strip, Home settings shortcut, Settings, WebApp and iPad unchanged. Keep native-only with Reduce Motion or RTL.
- Raw window-coordinate touch samples drive linear UIKit progress from the original touch-down. Vertical intent yields without scroll disable/offset restoration; controls and horizontal children keep their gestures. The shared fixed-chrome gesture lifecycle starts before UIKit pop; UIKit owns commit/cancel and handoff.
- Timestamped release projection and bounded direction-sensitive UIKit completion speed (not Telegram’s spring and not interruptible). `ChatSwipeAB` debug records describe input/driver timing, not actual presentation frames.

### 2026-12-12 · Global iPhone content right-swipe candidate (base `65a4844`)

- Chat now ignores the exact passive Markdown selection observer when no selection/editing is active. Real text selection, controls, code blocks and tables keep priority.
- Home opens Settings on commit. Settings subpages pop interactively; the full-screen root dismisses through its existing interactive transition. WebApp expands its close shortcut on release; its native edge fallback and content security policy are unchanged. Zoom, horizontal document scrolling and active native child gestures take priority. No iPad/RTL/Reduce Motion expansion.

### 2026-12-12 · Interactive Home → Settings presentation

- Home’s accepted rightward drag starts the existing Settings cover on gesture begin. The cover moves from the left with linear progress based on window-coordinate touch distance; finish/cancel uses the same release policy as Chat → Home. Only a successful transition claims the Settings item. The gear button retains its noninteractive spring. Chat, Settings dismissal and WebApp are unchanged.
