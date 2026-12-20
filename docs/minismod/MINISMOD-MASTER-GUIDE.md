# MinisMod 完整改造总览与上游更新续改指南

> **用途**：本文件是 MinisMod（基于 OpenMinis iOS 的深度魔改分支）的**唯一总入口交接文档**。清空历史会话后，下一次上游 OpenMinis 发布新版本或继续二次开发时，让新会话先通读本文档即可恢复全部上下文，无需翻找旧聊天记录。

---

### 2026-12-20 · 浏览器可见页保护（`b5bbd0f`，独立分支待验收）

上游合并时保留 `BrowserTabPool.protectsReader`：读者可见性与 Agent `inUse` 分离，不能仅看 `window != nil`（隐藏锚点也在窗口）。内存、计时和跨池抢占均要检查。普通与全屏视图独立登记，显式关闭不触发补收，WebContent 终止的自动恢复不重放表单。回归入口 `python3 scripts/browser_visible_regression.py`（需要 Swift）。

### 2026-12-20 · `mod` 当前接续点：`7edc0b2`（取代下方历史候选说明）

- 正式分支从 `cf7d10e` 合入 `mod-share-handoff-20261220`。本次合并的非文档树与成功构建 [#50549832385](https://github.com/GP1250409/OpenMinis/actions/runs/50549832385) 的源码一致。详细变更及逐提交链接见 [变更日志第四节](./MOD-CHANGELOG.md#四逐次提交变更日志倒序最新在最前)。
- **打包与签名**：`3bfb7a0` 起主 App / 可执行文件为 `MinisMod.app/MinisMod`，模块仍为 `Minis`。不要把早期 `Minis.app/Minis` 路径复制回工程、检查脚本或 CI。保持 `com.minismod` 及三个扩展、共享组身份；跑 `python3 scripts/bundle_identity_check.py`。
- **分享**：`7edc0b2` 的透明扩展等 `viewDidAppear` 才启动一次，不要把处理移回 `viewDidLoad`；先完成请求，再尽力跳转，保留前台 `.active` 和首次出现的补收及去重路径。不要在源 App 强拆系统视图。升级检查 `scripts/share_handoff_regression.py` 及两份独立 Swift 分享测试。用户反馈已恢复；未覆盖 Bot 接收端。
- **界面**：胶囊跟随顶栏，单击进入、上下换会话、左右换分类，不恢复老版长按进入。保留 `50510ed` 圆形运行边框、`0ea5c66` 底部输入框稳定挂载、`a391956` 搜索定位与表格高亮、`7f128c8` 草稿模型优先级。日志导出保留流式脱敏与可取消单任务。

### 2026-12-15 · 首页最近 / 置顶单分类胶囊（历史初稿，已由上文替代）

- **入口**：外观 →「最近与置顶悬浮胶囊」，`nagramRecentPinnedCapsuleEnabled` 默认关闭。新组件 `Sidebar/RecentPinnedFloatingCapsule.swift`；数据与 sheet 接线 `ContentView+RecentPinnedCapsule.swift`。两者处于 `ContentView` 文件系统同步组，无需手工增 pbxproj 引用。
- **定稿交互**：右侧一个主题色圆钮 = 三条错落列表短线 + 当前分类图标（最近 `clock.arrow.circlepath` / 置顶直立 `pin.fill`），点击打开当前分类 sheet；左滑最近 → 置顶、右滑返回；跟手拖动不足 44pt 或退回取消。主体点击循环，单条直接进入，长按 0.35s 进入。分类水平过渡、会话纵向 ±10pt / 0.2s；空类跳过、全空隐藏且高度归零。
- **不可破坏**：最近复用 `partitionUnread` 与 `unreadSection.snapshot`（完整 rows，含 folders 镜像，不套旧 above-fold 门槛，尊重启用设置）；置顶包含文件夹内非 child 会话。仅隐藏旧独立最近 / 置顶分区，日期行和文件夹成员原样保留，搜索 / 选择模式用原路径。完整列表复用 `SessionRow`，sheet 的 `onDismiss` 后才打开会话；锁定标题不经胶囊泄漏。
- **布局**：稳定根 overlay 用 `SidebarTopSearchPageAnchor`；原生 `topAccessoryInset` 与 `resolvedRestTopInset`、fallback/split 留白和去重必须同步。高度 52/48pt、两侧 16pt、上 8pt / 下 6pt；与 44/40pt 设置同帧刷新。iOS 16–25 复用共享 `NagramGlassSwiftUIBackdrop`，禁止另叠描边。
- **回归**：`python3 scripts/recent_pinned_capsule_regression.py`（51 项 PASS）、`python3 scripts/sidebar_recent_regression.py --source-only`（56 项 PASS）、`git diff --check` PASS；本地无 Swift，编译 / UIKit / 真机验收留待 full CI，不把源码断言当作运行验证。详细参数与验收矩阵见 [MOD-CHANGELOG.md](./MOD-CHANGELOG.md) 最新条目。

### 2026-12-15 · 全屏媒体预览深色按钮对比度修复 + 「壁纸同时应用于首页」开关 + 定时任务卡片与详情页液态玻璃适配（`mod-card-fold-motion-20261215`，父 `f8bcdeb9`，未合入 `mod`）

- **全屏媒体预览深色画布对比度（`ImagePreview.swift`、`MessageImageGallery.swift`、`VideoPlayer.swift`、`MinisMediaViews.swift`、`AudioPreview.swift`）**：黑底媒体预览页的悬浮圆钮栏与底部标题胶囊强制 `.environment(\.colorScheme, .dark)` + 白色前景，并将 `pip.enter` 按钮统一迁入 `LiquidGlassFloatingSurface(shape: Circle())`；音频预览页按是否存在封面图动态切换深色/主题顶栏。
- **「壁纸同时应用于首页」开关（`NagramOptics.swift`、`ChatWallpaper.swift`、`AppearanceSettingsView.swift`、`ContentView+SessionList.swift`、`SidebarNavigationChrome.swift`、`NativeAccordionList.swift`、`SessionListRows.swift`、`SidebarSurfaces.swift`、`ContentView+SidebarToolbar.swift`、`LiquidGlassSurface.swift`、`NagramSettingsChrome.swift`）**：新增默认关闭的 `nagramHomeWallpaperEnabled` 开关，开启后通过 `NagramOpticsThemeBridge.hasActiveHomeWallpaper` 联动首页壁纸背景、动态顶栏同源壁纸羽化（`usesChatWallpaperProvider`）、透明行背景、半透明壁纸协调分组卡片与顶栏/转场胶囊着色。
- **定时任务卡片与详情页液态玻璃适配（`AgentCallbackCellView.swift`、`ScheduledTaskDetailView.swift`）**：聊天内回调卡片接入 `LiquidGlassChatCardSurface`（`20pt` 连续圆角）与 `LiquidGlassLongPressMenuModifier`；iOS 定时任务详情页改用 `NavigationStack` + `LiquidGlassNavBarIconChrome` + `LiquidGlassSheetChrome(installsTopFeather: true)` + `20pt` 玻璃卡片与胶囊操作钮。

### 2026-12-15 · 深度思考块与提问卡片 120Hz 纯展示层折叠动效（`mod-card-fold-motion-20261215`，父 `1fcdd5de`，未合入 `mod`）

- **纯展示层 120Hz 卡片折叠驱动 `NagramCardFoldMotion`（`NagramSendFlightAnimator.swift`、`MessageListV3Coordinator+Snapshot.swift`、`MessageListInfrastructure.swift`）**：完全不改动 `thinkingToggleAnchored`、`remeasureKeepingTop`、`remeasureInPlace` 原子布局与锚定事务，在 `thinkingToggleSub` 外侧包裹 120Hz 临界阻尼弹簧（`stiffness: 256, damping: 32`，对齐 `NagramToolGroupMotion`）：展开用连续圆角临时遮罩（`nagramCardFoldMask`）同步舒展，收起用 `zPosition = -1` 底部连续圆角快照容器上收淡出，并与全部相邻消息及底边 clamp 位移逐帧同步；`SelfSizingCell.prepareForReuse()` 与会话切换自动回收遮罩与动画键，保持全套思考事务/提问卡锚定 UIKit 回归零破坏。

### 2026-12-15 · 同步 CI 产物 SHA 命名、跳过回归开关与上传重试（`mod-chat-top-feather-nagram-20261215`，父 `0cd6564d`，cherry-pick 自 `aaa2dee1`，未合入 `mod`）

- **CI 构建工作流增强（`.github/workflows/build-ios.yml`、`scripts/ci_validation_scope.py`）**：新增 `skip_regressions`（默认 `false`）开关可跳过全部 12 组回归套件仅保留 `Bundle identity` 门禁与编译打包；打包文件名与上传工件名统一带上 8 位短提交号（`Minis-mod-unsigned-<sha>.ipa` / `Minis-mod-unsigned-<sha>`）；`Upload unsigned IPA` 增加一次 15 秒重试防御瞬时 DNS 故障。

### 2026-12-15 · iOS 16–25 聊天页顶部羽化参数对齐 Nagram 频道效果（不动胶囊位置，`mod-chat-top-feather-nagram-20261215`，父 `db92e216`，未合入 `mod`）

- **全参数对齐 Nagram `WallpaperEdgeEffectNodeImpl`（`NagramOptics.swift`、`ChatWallpaper.swift`、`NavBarModifiers.swift`、`AIChatView.swift`）**：
  - 保持 `NagramChatFixedChromeHost`、`ChatLegacyGlassNavBar` 与 `.safeAreaInset` 胶囊位置与占位槽 100% 不变，无横幅时保留胶囊行下缘下方 `36pt`（`topSafeArea + chatCapsuleHeight + 40`）。
  - `NagramOpticsThemeBridge.isCustomImageWallpaper` 桥接 `ChatWallpaperStore.shared.isCustomActive`，自定义图片壁纸顶部 `maskedContainer.alpha = 0.70`（预设渐变/图案壁纸 `0.75`，纯色 `0.85`）。
  - `NagramEdgeEffectUIView` 新增 `trimsBlurFeather: Bool = true`，聊天页 `NagramChatEdgeEffect` 默认 `false`，使 `NagramVariableBlurUIView` 接收完整 `80.0pt` 模糊羽化高度（不再减 `4pt`）。
  - `NavBarStyleModifier` 透传 `topBannersHeight` 到 `ChatLegacyTopEdgeBlurVeil`，有顶部横幅时自动叠延高度并保底 `max(100.0, ...)`。

### 2026-12-14 · Section Header 玻璃按钮全适配 + 分组卡片/长按预览底边框修复 + 120Hz Nagram 柔和展开折叠动效（`mod-nagram-composer-focus-20261213`，父 `93714cdf`，未合入 `mod`）

- **全站 Section Header 编辑/操作按钮液态玻璃适配（`LiquidGlassSurface.swift` + 6 个列表视图）**：新增 `LiquidGlassSectionHeaderPillChrome`（`26pt` 紧凑药丸玻璃胶囊）与 `LiquidGlassSectionHeaderIconChrome`（`28×28pt` 紧凑圆钮，支持非玻璃模式降级填充），统一覆盖 `UnifiedModelPicker`（模型分组「编辑」、各提供商「编辑」及 2 处折叠圆钮）、`ModelGroupDetailView`（模型区「编辑/完成」）、`ThinkingRulesSection`（移除最后 1 处原生 `EditButton()` 改为环境 `editMode` 玻璃胶囊）、`ProviderInstanceDetailView`（「刷新」）及 `BackupDestinationDetailView` / `RcloneAddServerView`（「新建文件夹」）。
- **首页分组卡片底边框与长按预览底边框修复（`SidebarSurfaces.swift`、`NativeAccordionList.swift`、`LiquidGlassPopoverMenu.swift`）**：
  - `FolderSegmentBorder.bottom` 与 `NativeAccordionList.updateLiveCardClips()` 的 `liveBottomCapLayer` 将底边内缩 `folderEdgeWidth * 0.5`（`0.5pt`），避免居中 `1pt` 描边下沿被 `AccordionHostingCell.clipsToBounds = true` 裁去一半；
  - `NagramContextMenuOverlayView.init` 改读已挂载 `hostWindow.traitCollection.userInterfaceStyle`（修复挂载前误判浅色导致深色模式绘黑边框的问题），并将预览卡外框升至 `1.0pt`（深色白 28%、浅色黑 10%），使展开分组头长按抬起后底部边框清晰完整。
- **120Hz Nagram 风格柔和展开/折叠动效（`NagramSendFlightAnimator.swift`、`MessageListV3Coordinator+ToolFolding.swift`、`MessageListInfrastructure.swift`、`LiquidGlassSurface.swift` + 11 个视图）**：
  - 在 `ToolGroupOriginalToggle.run` 原子布局事务外层叠加纯展示层 120Hz 临界阻尼弹簧驱动 `NagramToolGroupMotion`（`stiffness: 256, damping: 32`，零过冲、~0.36s 丝滑减速），展开时成员行从组头下方柔滑舒展并同步推动下方消息顺滑让位，收起时离场行在组头下方轻柔上收淡出并牵引下方消息顺滑合拢；同时保持原布局缓存、锚定偏移及 `ToolGroupOriginalToggle` CI 门禁 100% 零改动，并在 `SelfSizingCell.prepareForReuse()` 清理图层动画键；
  - 新增 `NagramMotion.smoothFold`（`.spring(response: 0.36, dampingFraction: 0.94)`），统一柔化模型选择器分组/提供商折叠（含 `chevron.down` 180° 平滑旋转）、外观图表预览、定时任务提示词、子代理运行详情、语音输入面板、工具实时浮窗、模型分组编辑态、隐藏模型/默认规则 `DisclosureGroup`、未读折叠、搜索栏与搜索分组折叠动效。

### 2026-12-14 · 浏览器 Tab Overview 液态玻璃适配 + 合入 `44694147`（120Hz ProMotion / 自定义玻璃色调强度 / 移除虹彩微光）（`mod-nagram-composer-focus-20261213`，父 `e99a7f65`，未合入 `mod`）

- **浏览器 Tab Overview 液态玻璃适配与本地化（`BrowserSheetView.swift`、`Localizable.xcstrings`）**：
  - `BrowserTabOverview` 挂载 `.modifier(LiquidGlassSheetChrome(installsTopFeather: true))`，左上 `+` 改为 `LiquidGlassNavBarIconChrome()` 圆形玻璃胶囊，右上 `Done` 改为 `LiquidGlassNavBarPillChrome()` 药丸玻璃胶囊，背景与 `BrowserTabCard` 占位底色/选中高亮同步兼容自定义 `appTheme`；`Localizable.xcstrings` 补齐 `"Tab Overview"`（简中「标签页总览」/ 繁中「標籤頁總覽」）。
- **合入 `44694147`（含 `b1ce43fc`）功能与测试替身**：
  - **120Hz ProMotion（`src/ios/Info.plist` + 6 处 `CADisplayLink`/`CAAnimation` 驱动）**：启用 `CADisableMinimumFrameDurationOnPhone = true`，并为 `NagramOptics.swift`、`ChatSwipeBackGesture.swift`、`NagramSendFlightAnimator.swift`、`NagramSettingsChrome.swift`、`ToolGroupAccordionFlight.swift`、`LiquidGlassPopoverMenu.swift` 声明 `preferredFrameRateRange = (60...120, preferred: 120)`，并同步 `scripts/home_settings_swipe_regression.py` 的 `CAFrameRateRange` 替身。
  - **自定义 Liquid Glass 与色调强度（0%–100%）**：在「外观 → 液态玻璃」区（与「胶囊与图标尺寸」共存）提供 `Liquid Glass`（`跟随系统` / `自定义`，`nagramGlassTransparencyMode`）与 `色调强度` 0%–100% 滑块（`nagramGlassTransparencyPercent`、`NagramGlassTintStrengthDidChange`），`NagramGlassUIView` 与 `LiquidGlassSurface` 实时插值色彩矩阵、叠色透明度和模糊半径。
  - **彻底移除虹彩微光胶囊**：清理 `NagramOptics.swift`、`LiquidGlassSurface.swift`、`ComposerSurface.swift` 与 `AppearanceSettingsView.swift` 全部 `iridescentCapsuleGlow` / `allowsIridescentGlow` 代码与开关。

### 2026-12-14 · 外观「胶囊与图标尺寸」44pt/40pt 联动切换 + 实机反馈多项精修（`mod-nagram-composer-focus-20261213`，父 `23526022`，未合入 `mod`）

- **方案 B「胶囊与图标尺寸」全站联动切换（默认 `标准 (44pt)` ↔ `紧凑 (40pt)`）**：
  - `LiquidGlassSurface.swift` 新增 `LiquidGlassChromeSizeSettings`（`defaultsKey = "compact40ptChromeEnabled"` 默认 `false`、`didChangeNotification`、`controlDiameter = 44/40`、`sheetCornerRadius = 38.0/36.0`）；`LiquidGlassNavBarMetrics.toolbarCapsuleDiameter` / `chatCapsuleHeight`、`LiquidGlassSheetMetrics.cornerRadius`、`NagramSettingsIconMetrics.backCapsuleDiameter`、`CompactSidebarRowMetrics`（`icon` / `folderCardCornerRadius` / `folderCardHeight` / `folderHeaderHeight`）、`SidebarTopSearchMetrics`（`barHeight` / `slotHeight`）、`NagramGroupedListStyler` 搜索胶囊高度/圆角/缓存、`BrowserReaderChrome.controlSize`（独立读 `UserDefaults` 保单测零耦合，底栏固定 `44pt`）及 11 个媒体/浏览器/浮窗/表单圆钮全部改为动态读取并支持热切换。
  - `AppearanceSettingsView.swift` 在「液态玻璃」分组新增 `.pickerStyle(.menu)`「胶囊与图标尺寸」（EN: `Capsule & Icon Size`）：`标准 (44pt)`（默认，38pt 弹窗圆角）/ `紧凑 (40pt)`（36pt 弹窗圆角），切换时触发 cross-dissolve 并广播 `LiquidGlassChromeSizeSettingsDidChange` 实时刷新导航栏、搜索栏、弹窗圆角及首页列表。
- **首页分节标题恢复 `22pt` 居中与长按预览统一对齐分组卡**：
  - `ContentView+NativeAccordion.swift` 恢复 `.padding(.leading, 22)`，`ContentView+SessionList.swift` 还原 Section header 默认内边距。
  - `SidebarSurfaces.swift` 新增 `CompactSidebarRowMetrics.memberContextPreviewVerticalInset = 4`（不改变 `FolderMemberRowBackground` 焊接底墙使用的 `memberPreviewInset(compact: true) = 0`）；`SessionListRows.swift` 统一独立会话行、分组成员行与折叠分组卡片的长按抬起预览为 `12pt` 侧距、`icon + 8pt` 等高（`52pt` / `48pt`）与 `folderCardCornerRadius` 同心圆角。
- **聊天顶栏 `16pt` 屏距 + 输入框按钮浅色背景调淡**：
  - `ChatFixedChromeHost.swift`、`ChatToolbarHost.swift` 与 `NagramSettingsChrome.swift` 聊天顶栏水平边距统一从 `12pt` 改为 `16pt`，与首页一致。
  - `ChatColors.swift` 默认浅色主题 `inputIconBg` 由 `.secondarySystemBackground`（`RGB(242,242,247)`）调淡为 `RGB(246,246,249)`，深色模式及自定义主题不变。
- **分组列表展开/折叠圆角防闪变与防文字重叠 + 补齐遗漏导航胶囊**：
  - `NagramGroupedListStyle.swift`：`resolveCornerSpec` 拦截已离场/越界（`indexPath.item >= rowCount` 或 `liveIndexPath == nil && alreadyStyled`）及收拢中极矮单元格防止刷成 `0pt` 直角；`applyLayerSpec` 对 `UICollectionViewListCell` 始终保持 `masksToBounds = true` 杜绝折叠展开时中间行文字溢出重叠；`styleCollectionViewIfNeeded` 记录各 section 行数快照，变化当帧即时重刷可见单元格圆角。
  - 为 `ThinkingFullSheet.swift`、`FolderAlertsModifier.swift`、`EnvVarImportPreview.swift`、`EnvironmentVariablesView.swift`（导出弹窗）、`MountedFoldersSettingsView.swift`（网络磁盘弹窗）、`NetworkMountEditorView.swift` 的遗漏顶栏 `ToolbarItem` 补齐 `LiquidGlassNavBarPillChrome` / `LiquidGlassNavBarIconChrome`。
- **朗读悬浮胶囊喇叭改为暂停/继续并放大全排点击热区（系统语音保持原生）**：
  - `SpeechPlayerControl.swift`：`dragGesture` 最小拖动距离从 `3pt` 提至 `10pt`；主胶囊首钮改为 `36×40pt` `.contentShape(Rectangle())`（模型与倍速芯片同步 `minHeight: 40`），朗读中点击直接调用 `state.togglePause()` 并切换 `pause.fill` / `play.fill`（空闲回退静音切换）；系统语音保持原生 `AVSpeechSynthesizer` 流式朗读不变。

### 2026-12-14 · 全站 44pt 胶囊/圆形/分组方块统一收紧至 40pt（保留左右外边距与首页 `gear` 等径，`mod-nagram-composer-focus-20261213`，父 `136f9904`，未合入 `mod`）

- **全站 44pt 导航胶囊、搜索栏、会话头像与折叠分组方块统一收紧至 40pt**：
  - **导航栏胶囊与外边距对齐（`LiquidGlassSurface.swift`、`ContentView+SidebarToolbar.swift`、`NagramSettingsChrome.swift`）**：`LiquidGlassNavBarMetrics.toolbarCapsuleDiameter` 与 `chatCapsuleHeight` 从 `44` 降至 `40`，新增 `navSlotDiameter = 44` 保留 UIKit bar item `44×44pt` 布局槽位与触控热区；`NagramNavBarIconCapsuleButton` 新增 `leading: Bool` 属性，在 `44pt` 槽位内将 `40pt` 视觉胶囊贴紧外缘（leading 贴左、trailing 贴右，RTL 自动翻转），`LiquidGlassNavBarIconChrome` 新增 `alignsToNavSlotEdge` 与 `NagramNavEdgeSlotProbe` 同步执行 `±2pt` 外缘贴边偏移，确保左右胶囊距屏幕左右外边距仍严格保持 `16pt` 不变；`NagramSettingsBackCapsuleButton`、`NagramSettingsTrailingHostView`、聊天页 `NagramChatFixedChromeRow` 与 `ChatToolbarHost` 均复用 `toolbarCapsuleDiameter = 40` 且保持 `16pt` 外边距。
  - **首页左上 `gear` 图标与右上 `>_` 等径对齐（`ContentView+SidebarToolbar.swift`、`NagramSettingsChrome.swift`）**：首页设置按钮三个系统/玻璃分支及 `NagramMainNavPlatterCoordinator.makeHomeGlyphContentView` 的 `gear` `pointSize` 统一由 `16` 调至 `19.5`（实测 `18pt -> ~21.94pt`），与右侧 `TerminalCircle`（`24pt` 画框下约 `22pt`）视觉直径一致。
  - **顶部搜索胶囊与清除按钮（`SidebarNavigationChrome.swift`、`NagramGroupedListStyle.swift`）**：`SidebarTopSearchMetrics.barHeight = 40.0`（保留 `horizontalInset = 16.0`），`searchFieldTargetHeight = 40.0`、`searchFieldCornerRadius = 20.0`、`searchCancelCapsuleDiameter = 40.0`；搜索激活态 `xmark` 按钮传 `alignsToNavSlotEdge: false`。
  - **侧边栏会话头像与分组方块（`SidebarSurfaces.swift`、`SessionRow.swift`）**：`CompactSidebarRowMetrics.icon = 40`、`folderCardHeight = 48`、`folderHeaderHeight = 52`、`folderCardCornerRadius = 15`（`folderSideInset = 12` + `folderContentInset = 4` = `16pt` 图标网格不变）；`FolderComposedIcon.diameter = 40`（`scale = diameter / 44` 等比缩放内圆角 `10.91pt` 与内部小格）；`SessionRow`、`RemoteSessionRow` 头像圆与 `SpinningRing`/`SuspendedRing` 同步缩至 `40pt`（环 `38pt`）。
  - **首页左侧列垂直对齐（`ContentView+NativeAccordion.swift`、`ContentView+SessionList.swift`、`nagram_optics_menu_regression.py`）**：将手风琴分节标签（`"置顶"` / `"最近"` / `"分组"` / 日期）`.padding(.leading, 22)` 改为 `.padding(.leading, 16)`，并将 `stackList` `Section` `header` `.listRowInsets` 设为 `leading: 16`，使顶部设置圆（`40pt`，`16..56pt`）、分节标题（`16pt`）、会话头像圆（`40pt`，`16..56pt`）、折叠分组方块（`12 + 4 = 16pt`，`16..56pt`）与顶搜栏严格对齐同一条 `16pt` 左缘基准线。
  - **媒体预览、浏览器与浮窗/弹窗圆形按钮（`ImagePreview.swift`、`MessageImageGallery.swift`、`VideoPlayer.swift`、`AudioPreview.swift`、`MinisMediaViews.swift`、`BrowserWebView.swift`、`BrowserSheetView.swift`、`WebPreviewSheet.swift`、`FloatingDocumentContent.swift`、`SessionEditSheet.swift`、`ScheduledTaskDetailView.swift`）**：顶部圆形操作按钮与类别/任务图标圆统一改为 `40×40pt`，同时保留最左/最右按钮原有的外层水平 padding（`16pt` / `12pt`）不动。
  - **Modal Sheet 外框圆角收至 36pt（`LiquidGlassSurface.swift`、`NagramGroupedListStyle.swift`、`nagram_optics_menu_regression.py`）**：`LiquidGlassSheetMetrics.cornerRadius` 由 `38.0` 调至 `36.0`，使 `40pt`（`R = 20pt`）顶栏胶囊经 `concentricTopInset(forNavBarHeight:)` 计算后回到 `36 - 20 = 16pt` 顶部边距（`56pt` 弹窗导航栏增 `8pt`、`44pt` 标准导航栏增 `14pt`），与左右 `16pt` 屏缘距严格对称同心（`16 + 20 = 36pt`）。

### 2026-12-14 · 分组卡片恢复 52pt / 16pt 原行高（统一圆角常量 + 手风琴替身同步，`mod-nagram-composer-focus-20261213`，父 `988053fd`，未合入 `mod`）

- **紧凑首页分组卡片几何（`SidebarSurfaces.swift`、`ContentView+SectionHeaders.swift`、`SessionListRows.swift`、`NativeAccordionList.swift`）**：
  - 按用户要求恢复 `CompactSidebarRowMetrics` 为原 `52pt` 行高：分组卡片高 `52pt`（`44pt` 图标 + 上下左等距 `folderContentInset = 4pt`）、卡片外边距 `folderSideInset = 12pt`（保持 `12 + 4 = 16pt` 图标左缘网格不变）、右侧内边距 `10pt`（保持 `22pt` 距屏缘不变）、统一外卡圆角 `folderCardCornerRadius = 16pt`（与 `12pt` 流动方框严格同心 `12 + 4 = 16`），卡片间外缝保持 `8pt`（`folderOuterGap = 4pt`，步距 `60pt`）。
  - 独立会话（`52pt` + `8pt` 行距 = 步距 `60pt`）与展开组内成员（`60pt`）维持 `16pt` 图标净距不变。
  - 保留所有卡片绘制、焊接遮罩、长按菜单预览与手风琴收展裁剪统一引用 `CompactSidebarRowMetrics.folderCardCornerRadius` 的单一真相架构，后续若需切回 `56pt / 18pt`（见父提交 `988053fd`）仅改常量即可无撕裂切换。
- **CI 测试替身约定**：`NativeAccordionList.swift` 新增读取 `SidebarGroup` 字段时，务必同步补齐 `scripts/accordion-tests/AccordionTestApp.swift` 中的 `SidebarGroup` 测试替身。

### 2026-12-14 · iOS 16 分组方形流动边框安全恢复（`mod-nagram-composer-focus-20261213`，父 `56a26c23`，未合入 `mod`）

- **核心机制（`SessionRow.swift`）**：`FolderLoadingBorder` 将 SwiftUI `TimelineView(.animation)` 严格限定在 `if #available(iOS 17, *)` 之内（守住 `[FIX-261107-07]` / `INV-261104-04` 防 iOS 16 `PropertyList` 栈溢出红线）；iOS 16 分支改由 `FolderLoadingBorderCoreAnimationArc` + `FolderLoadingBorderCAView` 以纯 CoreAnimation `CAGradientLayer(type: .conic)` + 连续圆角 `CAShapeLayer` 遮罩 + `CABasicAnimation("transform.rotation.z")`（1.4s 周期，GPU 渲染，零 SwiftUI 逐帧失效）还原一致的顺时针流动光带，并严格遵守 Reduce Motion、`scenePhase != .active` 暂停、离屏/卸载停动画与 `AppTheme`/深浅模式同步。
- **合上游红线**：严禁在 iOS 16 重新放开 `TimelineView`；保留 `IOS16PropertyListMitigationTests.swift` 与 `nagram_optics_menu_regression.py` 对应校验。

### 2026-12-14 · 「最近」手风琴防串行复用 + 统一 40pt 玻璃分段胶囊与用量页适配（`mod-nagram-composer-focus-20261213`，父 `4e81ef0d`，未合入 `mod`）

- **「最近」分组手风琴隔离（`NativeAccordionList.swift`、`AccordionCollectionLayout.swift`、`UnreadSectionModel.swift`、`SidebarSurfaces.swift`）**：
  - `canStartReveal` 与 `dateBucketFoldChanged`、`clipsMembersFromTop` 均同步覆盖 `"Recent"` / `isUnreadSection`（`"u:unread"`），使「最近」与「置顶」共用 0.36s 手风琴顶部裁剪展开；
  - `AccordionHostingCell.set` 按唯一 `reuseIdentity` 设 `.id(...)` + `.transition(.identity)` + `.transaction { $0.animation = nil }` 并在无动画事务内同步刷新宿主视图，严禁复用 cell 把旧置顶行内容 crossfade 到新展开的最近行；
  - `UnreadSectionModel.toggleCollapsed()` 仅在挂载 `UnreadListProbe` 的普通 SwiftUI `List` 路径使用 `withAnimation(.easeInOut(duration: 0.25))`，手风琴路径不向 UIKit cell 泄漏 SwiftUI 事务。
- **玻璃分段胶囊与用量页（`LiquidGlassSurface.swift`、`UsageStatsView.swift`）**：
  - `LiquidGlassSegmentedControl.Size` 全部统一为推理强度胶囊参数（`40pt` 高、`3pt` 内边距、`13.5pt` 字号）；严禁在非默认主题将滑块色硬映射到 `appTheme.groupedCardBgUIColor`（会与所在分组卡片融为一体），改为深色透明白磨砂（轨道 `white 0.10` / 滑块 `white 0.24`）与浅色凹槽白胶囊（轨道 `black 0.08` / 滑块 `white 0.94`）；
  - `UsageStatsView` 两处分段控件（Range、Group by）均接入 `LiquidGlassSegmentedControl(..., size: .inline)` 与原生降级，且顶部线性加载条经 200ms 防抖（`showLoadingBar` + `loadGeneration`）避免快速切换时 1 帧横线闪现。

### 2026-12-14 · 微信键盘一次收起焦点仲裁 + 紧凑输入严格底边锚定形变（`mod-nagram-composer-focus-20261213`，父 `2c2a2023`，未合入 `mod`）

- **焦点仲裁（`ChatInputBar.swift`）**：新增 `ComposerFocusSyncGate`（单调 `syncGeneration` + `awaitingResignEcho`）与可取消 `pendingFocusWorkItem`，已于 13P 真机日志实证拦截微信键盘 `dismissKeyboard()` 后 `~10ms` 的陈旧 `updateUIView(true)`，实现微信键盘收起键一次彻底收起；同步补齐外部 resign 异步绑定写回兜底，并将 `isSyncingFocus` 收窄至真实 responder 调用期间。
- **紧凑输入严格底边锚定形变（`ComposerCompactLayout.swift`、`AIChatView+ComposerControls.swift`、`AIChatView+InputBar.swift`、`AIChatView.swift`）**：
  - 严禁对 `ComposerSurface` 挂无底边锚定的长尾弹簧（会因外层 `VStack` 0ms 缩成 54pt 而让外壳围绕中心点对称缩放，致底边越底并在 `+` 停住后仍拖尾回正，同时引发 `PastableUITextView` 12+ 次 `TextContainerGuard` 宽重排）。
  - 改由 `ComposerBottomAnchoredShellLayout` + `ComposerBottomAnchoredMorphContainer`（单标量 `Animatable`，内部 `.transaction { txn.animation = nil }`）在每帧将外壳 `originY = bounds.maxY - shellH` 绝对钉死在底边（误差 0pt），收起用有限 `0.16s easeOut`（早于 ~250ms 键盘落底收完，零长尾）、展开用 `0.24s` ease-out；`floatingToolPreview` 通过 `ComposerFloatingPreviewLiftModifier` 同步跟随外壳实时顶边；单行文字做纯 GPU 垂直滑移（零 TextKit 逐帧重排，多行/带附件自动归零），中间控件由同一进度淡入淡出并关闭非编辑态 `allowsHitTesting`。
- **合上游红线**：保留 `scripts/composer_focus_handoff_regression.py`、`chat_keyboard_viewport_regression.py` 与 `ComposerCompactLayoutTests.swift`；外层 dock 严禁 `value: composerCompactState.isEditingLayout` 弹簧。真机重点复测：微信键盘收起键一次收起、收起后半段 `+` 与外壳同帧停稳无回正、弹出/中途反向打断连续性、带工具预览条/多行草稿/附件/语音模式表现。

### 2026-12-13 · 1.16 集成：键盘收回与置顶手风琴（父 6ec35e1，未合入 mod）

- 下述历史 0.25s 置顶独立曲线、输入框整组 spring 已被本次取代。首页原生路径：置顶与普通分组共用 `beginMotion` / `retargetMotion` / `advance`、0.36s `AccordionMotion.ease`、固定高度行宿主和逐行裁剪。只对置顶单独切换允许 touch-up 尚在 tracking；保留真实拖动、减速、离窗与减弱动态效果保护。保留 32pt 原地标签、搜索栏锚点、组卡片焊接、Recent 行原样。
- iPhone 紧凑态：键盘安全区负责 dock 位置，禁止以编辑态为触发器再给工具栏和输入框整组施加弹簧。键盘过渡拥有实时 inset 不等于允许写 offset；有手势则让位，过渡和手势都结束再按 4pt 恢复跟随。保留首响门、语音/浮动键盘及发送高度账本。
- 合上游跑 `scripts/{chat_keyboard_viewport,pinned_motion}_regression.py` 和 `minismod_accordion_regression.py`。录屏只确认表象，未将某次跳动武断归因到具体回调。CI 与真机结论分开，真机重点为两种键盘、工具预览和置顶实点联动。

### 2026-12-12 · 朗读悬浮喇叭锚点稳定（父 73f7cbf，独立候选）

- 后续合上游要保留“只有尺寸参与测量”，不要从避让动画后的 global frame 反推锚点。
- `SpeechPlayerControl.swift`：无外边距尺寸 + 窗口安全区、右16/底12构造未抬升锚点；每播放器实例首次有效测量恢复一次，同窗超下限旧 Y 修正。避让只动显示；主动拖动接管可见位置，松手重新计算，取消时解除暂停。保留原顶部限制、收起、速度及关闭行为。
- `SpeechCapsuleGeometryTests.swift`：新增 390×844 / dy=94.33、尺寸切换与拖动接管；空轴断言直接比较 CGSize.zero 而非平台格式。Linux 拆跑生产几何与接线、万组随机窗口、Swift 5/6 parse 通过。完整构建待 CI；真机验带工具卡片静置、键盘开关、拖放、退出重进和旋转，未证实运行时唯一根因。

### 2026-12-12 · Sheet 后层圆角与长草稿回读（父 ccca365，独立候选）

- `NagramGroupedListStyle.swift`：旧玻璃 iPhone 上，前层 38pt 不动；仅对已裁切、有圆角且缩窄、露顶的 presenting view / 上层容器按显示宽度折算半径，不修改 UIWindow。关闭前还原，取消关闭重套，关玻璃还原。未匹配 UIKit 宿主时不动。真机验模型选择、连续开关与取消拖退。
- `ChatInputBar.swift`：只在溢出草稿手拖后抑制不变插入点的可见请求；不固定 offset。编辑、换选区、替换文本或失焦释放，输入法标记及 VoiceOver 放行；避免重复改色与滚动开关。真机验长中文停在开头、再输入、选区、上滑发送。
- 新 `scripts/mod_sheet_readback_regression.py` 跑生产方法及替身；本地几何、回读、IME 分支、Swift 5/6 parse、Nagram 通过。无真机事件追踪，不能据此断言 UIKit 实际裁切层和自动定位路径；完整编译待 CI。

### 2026-12-13 · 官方 OpenMinis 1.16 真实三方合并集成与 `aot-bd14aa62` 同步（`mod-upstream-116-integration`，未合入正式 `mod`）
- **合并结构**：真实双父三方合并 `e9597c01`（第一父 `cf87b36`，第二父上游 `main` / v1.16 `91901db`，共同祖先 1.15 `6eda552`）；81/81 显式冲突全部语义合并，116/116 自动合并双改文件全部人工审查完毕。
- **身份与数据隔离**：4 目标 / 12 构建配置（含新增 `Release-AppStore`）保持 `com.minismod.*`、`minismod://` 与独立 iCloud/Keychain 隔离；源码身份门禁 `bundle_identity_check.py` 与 Nagram 118 项接线契约全部通过。
- **架构融合要点**：
  - 最近/未读分区统一收口至 1.16 `UnreadPartition` / `UnreadSectionModel`（自动单向迁移旧 Mod `sidebarRecentSectionEnabled` / `Count` / `recentSectionCollapsed` 偏好），兼容原生手风琴与玻璃右键菜单。
  - 工具折叠保留 1.16 FNV 稳定键 + `resumedFloor` + 结束后默认开，同时保留 Mod 双开关、0–3 实时可见尾项、手动折叠锚点与孤儿块显式区分（`restoredWithoutToolResult`）。
  - 浏览器迁移至 `WebViewSlotView` / `WebViewPlacement`（新增 `onRelinquish` 移交前恢复阅读器内边距），融合浮动阅读器与官方 1.16 标签页概览/全屏/接管交还；KVO 回调补齐 `webView === wv` 防竞态。
  - 完整承接 1.16 浮窗系统、Tailscale/网络挂载、25 语种、100K–1M 上下文阶梯、UsageReport、自定义音色弹窗（补齐玻璃胶囊按钮）与 Handoff 能力。
- **AOT 原生依赖（`aot-bd14aa62`）**：已在独立分支 `aot-record-bd14aa62`（Run `49043292785`）基于 `deps/ish` `8a61cd5d`（`JIT_CODE_VERSION 10`，ABI `bd14aa62`）完成 6 组 25 项镜像录制并发布私仓 Release `aot-bd14aa62`；10 项核心/未变包与官方 build-id 一致，15 项 `apk add` 包同步至当前 Alpine 3.21 新版（`python3 3.12.16-r0`、`nodejs 22.23.5-r0`、`pcre2 10.43-r1`、`openssh 9.9_p2-r1`），目录/测试/工作流已 100% 对齐（`AOJITTests` 107/107 通过）。
- **验证与待办**：全量 `src/ios` 898 份 Swift 文件通过 Swift 5/6 解析；Linux 可执行回归与独立测试全绿（详见 `docs/minismod/upgrade-1.16/TESTS.md`）。源码提交 `b4b52b6d` 的 [全量构建 #49063729740](https://github.com/GP1250409/OpenMinis/actions/runs/49063729740)（`scope=full`，`macos-latest`）**全部通过（`completed/success`）**：命中由 Run `49056760361` 实编发布的预编译原生依赖缓存 `native-deps-1b6045e5468b660a`（含 25 项 `aot-bd14aa62`、`ish`+`libish_aot.a`、`ffmpeg`、`lame`、`rclone`、`alpine-rootfs`），全部全量 macOS/Simulator 回归通过，Xcode 26.6（iPhoneOS 26.5 SDK，自动附加 `NO_IOS27_SDK` 守卫）全量 Release 编译成功，打包产出 `Minis-mod-unsigned.ipa`（147,900,473 字节）并通过 `BUNDLE_ID_IPA_PASS` 四目标身份门禁（工件 `Minis-mod-unsigned` 已上传）。随后已根据首轮真机验收反馈完成 8 项 UI/交互修复（`f2d326bb`：分组内行距对齐 60pt、展开分组长按预览底部不裁切、Sheet 底层圆角弹出/关闭全程动画原地重定目标、移除分组方框静态边框、设置与网络子页 29×29 方形图标统一、聊天页固定玻璃顶栏隐藏系统导航栏、紧凑输入框随键盘平滑收缩及阻断第三方输入法收起时响应链回弹），并进一步修复置顶菜单展开/折叠动画中的标题位移问题（Header 与 Content 彻底分离、0.25s `easeInOut` 顶部锚定动态高度裁剪、零滚动补偿、仅箭头旋转动画），即将推送并触发新一轮 `build-ios.yml` 全量构建。隔离数据迁移演练与真机复测验收完成后，再由用户决定合入正式 `mod`（当前 `origin/mod` 仍为 `4acb160` 未修改）。

### 2026-12-12 稳定性候选（基于 mod 4acb160，未合入）
本候选不动导航、手势、布局。ProviderConfigStore 本地与入站快照共用 JSON 串行代次和 SQL 顺序任务链；不要合并掉本地与入站不同的 dirty / 本机字段保留策略。V3 读回需检查 revision；旧合并及恢复先等渲染安全窗口再取本机基线。两镜像不是跨库原子事务，直接行同步、进程中断及磁盘故障另验。审计仅可见时按版本取数；推理提交重新校验基线与档位。诊断不回填草稿、分享、排队及标题正文。合上游请跑 `python3 scripts/mod_stability_regression.py`、恢复规则、Nagram 和 iOS 编译；真机验连续编辑重启、恢复及跨设备同步。

## 一、仓库拓扑与当前基线（2026-12-20）

| 项目 | 当前值 |
| --- | --- |
| 本地路径 | `/home/iphone/OpenMinis` |
| 远端 `origin` | `https://github.com/GP1250409/OpenMinis.git`（私人魔改仓） |
| 远端 `upstream` | `https://github.com/OpenMinis/OpenMinis.git`（上游官方仓） |
| 主维护分支 | `mod`（2026-12-20 合入 `mod-share-handoff-20261220` @ `7edc0b2`，此前正式头 `cf7d10e`） |
| 本次成功构建 | [#50549832385](https://github.com/GP1250409/OpenMinis/actions/runs/50549832385) · `7edc0b2` · macos-26 |
| 上游共同基线 | `upstream` `1.16`（`91901db7`，含 tag `1.16` / `57175b98`） |
| 12 月 15 日全量 CI 绿包 | [#49411514425](https://github.com/GP1250409/OpenMinis/actions/runs/49411514425)（源码 `0cd6564d`；33/33 步全部成功，含 `1.16`、Runtime JIT 与顶部羽化对齐；随后 `1fcdd5de` 仅同步 CI 工作流与文档） |
| 历史真机基线 | CI Run `#48204884675`（commit `53f0800`，1.15 原验收记录） |
| 代码规模参考 | Swift 1,074 文件 / 42.9 万行（纯 SwiftUI 137 文件 / 5.8 万行，混编 150 文件 / 9.0 万行，纯 UIKit 140 文件 / 8.0 万行） |
| 架构原则 | **SwiftUI 壳子 + UIKit 关键热路径混编**：低频表单/配置页保留 SwiftUI 以保持上游可合并性；高频滚动、手势、光学、转场与顶栏胶囊采用 UIKit |
| Git 提交作者 | `git -c user.name="GP1250409" -c user.email="GP1250409@users.noreply.github.com"` |
| 变更记录约定 | 每次功能/修复提交须同步在 `docs/minismod/MOD-CHANGELOG.md` 顶部追加记录 |

### 关联专项文档
- 1.16 真实三方合并迁移文档：[PROGRESS.md](./upgrade-1.16/PROGRESS.md) · [DECISIONS.md](./upgrade-1.16/DECISIONS.md) · [FEATURES.md](./upgrade-1.16/FEATURES.md) · [TESTS.md](./upgrade-1.16/TESTS.md) · [ROLLBACK.md](./upgrade-1.16/ROLLBACK.md)
- 逐次提交详细变更日志：[MOD-CHANGELOG.md](./MOD-CHANGELOG.md)
- Bundle ID 与独立身份迁移：[../bundleid-com-minismod-migration.md](../bundleid-com-minismod-migration.md)
- 2026-12-06 全局主题与壁纸配色基线：[HANDOFF-20261206-CHAT-THEME-COLORS.md](./HANDOFF-20261206-CHAT-THEME-COLORS.md)
- 2026-12-05 首页与设置页改造基线：[HANDOFF-20261205-HOME-SETTINGS.md](./HANDOFF-20261205-HOME-SETTINGS.md)
- 2026-11-26 聊天滚动性能优化：[HANDOFF-20261126-CHAT-SCROLL-PERF.md](./HANDOFF-20261126-CHAT-SCROLL-PERF.md)
- 图表与离线地图增强：[CHARTS.md](./CHARTS.md) · [MAPS.md](./MAPS.md) · [CHANGELOG-20261112.md](./CHANGELOG-20261112.md)

---

## 二、身份隔离与硬性门禁（合并上游绝不可破坏）

1. **Bundle ID 与 URL Scheme 独立共存**：主 App、Widget、ShareExtension、FileProvider 均迁移至 `com.minismod.*` 与 `minismod://`，Keychain 与 AppGroup 采用新前缀写入 + 兼容读取旧凭据，以便与官方 Minis 同机共存。
2. **自动化门禁**：`scripts/bundle_identity_check.py` 同时在源码阶段和 IPA 打包后阶段做强校验，合并上游 `project.pbxproj` / `Info.plist` / `Entitlements` 时必须跑过此脚本。

---

## 三、十大改造子系统全景（文件、参数与防回归红线）

### 1. Nagram 光学引擎、液态玻璃与纯 UIKit 弹出菜单
- **独立核心文件**：
  - `src/ios/Views/ContentView/Support/NagramOptics.swift`
  - `src/ios/Views/ContentView/Support/LiquidGlassSurface.swift`
  - `src/ios/Views/ContentView/Support/LiquidGlassPopoverMenu.swift`
- **能力**：
  - iOS 16–25 零依赖复刻 Nagram 液态玻璃：`CABackdropLayer` + `gaussianBlur` + `colorMatrix`（饱和度 `2.67`）+ 90-stop 80pt `variableBlur` LUT（`NagramGlassUIView` / `NagramEdgeEffectUIView`）。iOS 26+ 自动走系统原生 `.glassEffect`，关闭 `liquidGlassLegacyEnabled` 即时免重启退回系统外观。
  - 全局非阻塞弹性按压放大：`NagramHighlightGestureRecognizer`（`.nagramTouchEffect()`）与纯 UIKit 导航栏胶囊按钮 `NagramNavBarIconCapsuleButton: UIViewRepresentable`（统一用于首页 `⚙️`、`>_`、`alarm` 及各导航胶囊，主动解除父链至 `UINavigationBar` 的 `clipsToBounds` 裁剪，亮色模式下 `showsShadow` 抑制但不阻断放大动效）。
  - `LiquidGlassPopoverMenu`：直接挂载 `UIWindow`，不弹 Modal VC、不顶掉键盘；`NagramKeyboardTracker` 在键盘上方自动限高滚动；`CADisplayLink` 锚点跟随；子菜单采用行内原地展开（`expandedItemID`）。
- **防回归红线**：
  - 禁止在液态玻璃表面外层套 `.compositingGroup()`（会破坏实时模糊）。
  - `NagramGlassUIView` 外观刷新方法为 `applyColors()`（不要误调不存在的方法）。
  - 亮色模式无阴影时必须保留弹性按压放大，不得在 `showsShadow == false` 时提前 return 阻断 `NagramHighlightGestureRecognizer`。

### 2. 全局主题、深浅色即时同步、Telegram 壁纸与圆角体系
- **核心文件**：
  - `src/ios/Views/Chat/AIChatView/Support/ChatColors.swift`（`AppTheme`、`AppAppearanceSync`）
  - `src/ios/Views/Chat/AIChatView/Support/ChatWallpaper.swift` + `Assets.xcassets/TGPattern*.imageset`（8 套矢量底纹）
  - `src/ios/Views/ContentView/Support/NagramGroupedListStyle.swift`
  - `src/ios/Views/Settings/AppearanceSettingsView.swift`
  - `src/ios/Views/Chat/Markdown/Attachments/CodeBlock/CodeBlockAttachment.swift`
  - `src/ios/Views/Chat/Markdown/Attachments/Table/TableAttachment.swift`
- **关键参数与机制**：
  - **外观即时同步**：`AppAppearanceSync` 通过 `UIWindow.overrideUserInterfaceStyle` 驱动浅色/深色/跟随系统即时生效；**禁止**在 `MinisApp` / `SettingsSheet` / `MinisMedia` / `WebPreview` 上挂粘性 `.preferredColorScheme(...)`（会导致从深/浅切回「跟随系统」失效）。
  - **全局 `.insetGrouped` 列表几何**：iOS 16–25 开启液态玻璃时由 `NagramGroupedListStyle` 统一为连续圆角 `26pt`（卡片/弹窗/代码块 `20pt`、Markdown 表格 `14pt`）、单行最小行高 `52pt` / 分组行 `56pt`、紧凑侧边距 `16pt`、分组间距 `24pt`，严格豁免 `.plain` 列表、`NativeAccordionList` 与 `MessageList`。
  - **聊天壁纸**：8 套内置 Telegram 底纹 + 相册自定义图片，支持顶底无缝克隆渲染；`drawPresetMeshAndPattern` 已标 `nonisolated`，`TelegramWallpaperPreviewTile` 走 `NSCache` + `Task.detached` 异步解码，并在 `SettingsSheet.task` 后台预热前 6 张，彻底消除进入「外观」页面的主线程卡顿。
  - **代码块/表格/ShowUI 协调**：`ChatColors` 避免 Default 浅色模式双重变暗（`minBri: 0.20, maxBri: 0.72`），代码块 `20pt` 连续圆角 + `0.5pt` 动态边框，表格 `14pt` 连续圆角。

### 3. 首页会话列表、手风琴、下拉顶部搜索栏与标题对齐
- **核心文件**：
  - `src/ios/Views/ContentView/ContentView+Launch.swift`（冷启动直达目标会话）
  - `src/ios/Views/ContentView/ContentView+SessionList.swift`
  - `src/ios/Views/ContentView/ContentView+NativeAccordion.swift`
  - `src/ios/Views/ContentView/ContentView+SidebarToolbar.swift`
  - `src/ios/Views/ContentView/ContentView+FAB.swift`
  - `src/ios/Views/ContentView/Sidebar/NativeAccordionList.swift`
  - `src/ios/Views/ContentView/Sidebar/AccordionCollectionLayout.swift`
  - `src/ios/Views/ContentView/Sidebar/FloatingSidebarSurface.swift`
  - `src/ios/Views/ContentView/Sidebar/SidebarNavigationChrome.swift`
  - `src/ios/Views/ContentView/Sidebar/SidebarSurfaces.swift`
- **关键机制与防回归红线**：
  - **「最近」与「置顶」手风琴分组**：`NativeAccordionList`（`UICollectionView`）驱动折叠动画；`FloatingSidebarSurface` 延伸内容至 `[.top, .bottom]` 穿透透明导航栏；`StickySectionLabelBackdrop` 液态玻璃下保持 `Color.clear` 透明吸顶（禁用 `.ultraThinMaterial`）。
  - **章节标题精准居中**：`ContentView+NativeAccordion.swift` 中「置顶 / 最近 / 分组 / 本周」统一使用 **`.padding(.leading, 22)`**，四组左缘垂直对齐，双字标题（`30pt` 宽）中心落在 `37.0pt`，精准对齐左上角 `44pt` `⚙️` 胶囊正下方（不受「最近 / 置顶」右侧 `>` / `⌄` 影响）。
  - **紧凑卡片、行距与对齐**：`CompactSidebarRowMetrics` 只接入普通手机原生首页；分组卡片可见高 52 pt，外侧 12 pt + 图标内侧 4 pt 保持原网格，44 pt 图标不动。普通字号单会话本体高 52 pt，相邻独立会话额外留 8 pt，和相邻分组图标一样得到 16 pt 边到边距离。会话行随 App 字号增高，额外间距不计入末行高度；展开成员与卡片连续，不插行间空档。不要把 60 pt 起点距离当成行内容高度。
  - **分组描边与折叠几何**：折叠过程的遮罩和底弧走 `AccordionSectionGeometry.liveCardRect`，从分组参数读取同一套侧距、顶部和末成员底边，避免旧 6 pt 侧距导致两侧露线。外卡描边和动画底弧共用 1 pt；默认主题保持原描边，非默认主题用 `SidebarFolderPalette` 对比不足才增强；内侧方形只在底色与卡片太接近时补线，不动小圆和全局主题色。该策略须在 `NagramOptics.swift` 保持可用，独立主题回归不编译侧栏渲染文件。
  - **Nagram 下拉顶部搜索栏**（开关 `sidebarTopSearchBarEnabled`，位于外观设置液态玻璃下方，默认 `false`；开启时自动隐藏底部搜索 FAB）：
    - 默认隐藏于导航栏上方，通过 `NativeAccordionList` 的 `restoreInitialOffsetIfNeeded()`（同时在 `viewDidLayoutSubviews` 与 `receive(_:)` 调用）和 `hasOldInset = oldTop > 1.0` 保证冷启动及异步载入后稳定停靠在收起态，下滑展开、上滑按 Nagram 曲线（`innerContentAlpha: 0.77...1.0`，`outerBackgroundAlpha: 0.0...0.30`）平滑折叠。
    - 激活态自动隐藏顶部导航栏、全中文「搜索」占位（已补齐 18 种语言本地化）、空白遮罩点击退出。
    - **铁律**：`ContentView+SessionList.swift` 的 `sessionList(useNavigationLinks:)` **必须使用具象 `ZStack`（严禁改回透明 `Group`）**，否则当输入第 1 个字符使 `isSearching` 从 `false → true`、`stackList` 从 `nativeAccordionSidebar` 切换到 `ScrollViewReader` 时，SwiftUI 会销毁并重建 `SidebarTopSearchBar` 及其 `TextField`，导致键盘瞬间收起并中断拼音输入。
    - `stackList` 不再重复添加 `.safeAreaInset(edge: .top)`，统一由 `stackListBody` 单处保留 `SidebarTopSearchMetrics.slotHeight`（`56pt`）。

### 4. 满屏设置页、羽化顶栏、29×29 图标与 Push 零延迟优化
- **核心文件**：
  - `src/ios/Views/ContentView/Support/NagramSettingsChrome.swift`
  - `src/ios/Views/Settings/SettingsSheet.swift`
  - `src/ios/Providers/ProviderConfigStore.swift`
  - `src/ios/Views/Providers/ProviderInstancesView.swift`
  - `src/ios/Views/Providers/ModelGroupsView.swift`
  - `src/ios/Views/Settings/MemoryManagementView.swift`、`SoulSettingsView.swift`、`LogManagementView.swift`、`BackupSettingsView.swift` 等
- **关键机制与防回归红线**：
  - `SettingsSheet` 通过 `.fullScreenCover` 全屏展示；`NagramSettingsChrome` 统一安装透明羽化顶栏、`29×29pt`（`cornerRadius = 7.5pt`）系统级图标、返回胶囊及 `.nagramSettingsTrailingBar` 跨页胶囊变形（`PlatterTransition`），支持交互式右滑返回。
  - **Push 零延迟铁律**：
    1. `NagramSettingsChrome` 在 `prepareBeforePush` 与 `startPlatterTransition` 中**严禁对目标 VC 调用整页同步 `view.layoutIfNeeded()`**（否则会把 push 同步布局放大到 3×，令重表单页明显卡顿）。
    2. `ProviderInstancesView` 使用 `ProviderConfigStore.visibleEntryCountsByInstance()` 单次 O(M) 计数（严禁逐行调用带排序的 `visibleEntries(for:)`），凭据缓存 `ProviderRowCredentialCache` 在 `SettingsSheet.task` 后台预热。
    3. `ModelGroupsView` 在 `body` 顶层一次构建 `entryById` 字典传入 `GroupRow`，杜绝 O(N²) 线性扫描。
    4. 磁盘扫描类设置页（记忆、SOUL、日志、备份）统一放 `.task` 后台加载。

### 5. 聊天页顶栏、发送飞行、点击显示时间与回复耗时胶囊
- **核心文件**：
  - `src/ios/Views/Chat/AIChatView/Toolbar/ChatToolbarHost.swift` & `NavBarModifiers.swift`
  - `src/ios/Views/Chat/AIChatView/Support/ChatCapsuleReadingProgressFill.swift` & `CompactChatCapsuleHitTargets.swift`
  - `src/ios/Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift`
  - `src/ios/Agent/Chat/ChatModels.swift`、`ChatStoreModels.swift`、`RawMessage+Conversion.swift`、`AIChatViewModel+AgentLoop.swift`、`AIChatViewModel+Persistence.swift`
  - `src/ios/Agent/MessageList/CollectionViewMessageListV3/Cells/BridgedWholeMessageV3.swift`、`BridgedAssistantFooterV3.swift`
  - `src/ios/Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+FooterHeight.swift`
  - `src/ios/Views/Chat/ChatMessageViews.swift`
- **关键机制**：
  - 聊天顶栏采用 44pt 悬浮胶囊 + Nagram 方案 A 羽化渐隐（`veilHeight = topSafeArea + 84`，`maxBlurRadius = 1.0`，壁纸 `0.75` / 纯色 `0.85`）；标题胶囊带阅读进度填充。
  - `Home <-> Chat` 主导航栈挂载 `NagramMainNavPlatterCoordinator`：`isHeld` 与 `isCenterHeld` 独立，Push 预持隐两侧，只有共享浮层拿到 `.center` 才隐藏真实标题；迟到的槽位由标题布局探针通知并无淡入交接，已加载的历史标题由列表快照预填。关闭预览 Sheet 后由 `LiquidGlassInteractivePopRestorer.enforceHiddenNavBarIfRestingTop()` 确保系统导航栏不复活遮挡 `<` 与 `...`。
  - **点击显示发送时间（1A）**：从 `RawMessage.createdAt` 恢复 `timestamp`，点击用户气泡切换显隐，通过 `withoutAnimation` + 锚点保持消除页面抖动。
  - **回复端到端耗时（Plan B）**：`responseDurationSeconds` 随消息持久化，在助手用量胶囊中以单空格紧凑前置显示（`3.4s ctx:56k in:56k out:29 cache:256`，超过 60s 为 `1m12s` / `1h5m`）。

### 6. 工具/思考过程折叠与消息列表稳定性
- **核心文件**：
  - `src/ios/Agent/MessageList/ToolFoldPlanner.swift`
  - `src/ios/Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+ToolFolding.swift`、`+Snapshot.swift`、`+Scroll.swift`、`+ScrollViewDelegate.swift`
  - `src/ios/Views/Chat/UserAskCardView.swift`
- **能力**：单次工具/思考独立折叠与过程计数、折叠展开锚点防跳动、`UserAskCardView` 与主题/壁纸统一。

### 7. 内置浏览器悬浮阅读栏与聊天预览页羽化
- **核心文件**：
  - `src/ios/Agent/BrowserUse/BrowserSheetView.swift`、`BrowserWebView.swift`、`BrowserUseManager.swift`、`BrowserHistory.swift`
  - `src/ios/Views/Chat/WebPreviewSheet.swift`、`src/ios/Views/Rootfs/FileBrowserView.swift`、`src/ios/Views/Chat/AIChatView/AIChatView+LinkAndDrop.swift`
- **能力**：聊天链接直走主 `BrowserSheetView`；滚动自动折叠/展开的悬浮阅读栏、同心屏幕圆角、`WKWebView` KVO 监听前进/后退、静态吸顶留白（面板 `68pt` / Sheet `60pt`）；Markdown/文本/HTML/链接/文件预览 Sheet 统一挂载页面底色羽化顶栏。

### 8. ShowUI / 图表 / 离线地图增强
- **核心文件**：`src/ios/Views/Chat/AIChatView/MinisUI/*.swift`、`src/ios/Resources/MapPacks/*`；详见 [CHARTS.md](./CHARTS.md) 与 [MAPS.md](./MAPS.md)。

### 9. 关键 `@AppStorage` 开关总表
| Key | 默认值 | 用途 | 所在文件 |
| --- | --- | --- | --- |
| `liquidGlassLegacyEnabled` | `true` | iOS 16–25 液态玻璃与圆角分组开关 | `LiquidGlassSurface.swift` / `AppearanceSettingsView.swift` |
| `sidebarTopSearchBarEnabled` | `false` | 首页 Nagram 下拉顶部搜索栏开关（开则隐底部搜索 FAB） | `SidebarNavigationChrome.swift` / `AppearanceSettingsView.swift` |
| `chatWallpaper*` / `appTheme*` | Default | 全局配色主题与 8 套内置/自定义壁纸 | `ChatWallpaper.swift` / `ChatColors.swift` / `AppearanceSettingsView.swift` |
| `appearanceMode` | system | 外观模式（由 `AppAppearanceSync` 同步至 `UIWindow`） | `ChatColors.swift` / `MinisApp.swift` |

### 10. 合并上游时的冲突热区速查
- **几乎零冲突（纯新增文件）**：`NagramOptics.swift`、`LiquidGlassSurface.swift`、`LiquidGlassPopoverMenu.swift`、`NagramGroupedListStyle.swift`、`NagramSettingsChrome.swift`、`ChatWallpaper.swift`、`NagramSendFlightAnimator.swift`、`ChatCapsuleReadingProgressFill.swift`、`CompactChatCapsuleHitTargets.swift`、`ContentView+Launch.swift`、`ContentView+NativeAccordion.swift`、`AccordionCollectionLayout.swift`、`FloatingSidebarSurface.swift`、`NativeAccordionList.swift`、`SidebarNavigationChrome.swift`、`MinisUI/*`、全部 `scripts/*_regression.py`。
- **重点核对冲突区（上游高频修改文件）**：
  1. `src/ios/Localizable.xcstrings`（改动最大，合入后检查新增英文/中文词条，尤其是「搜索」等词条不丢失）
  2. `src/ios/Agent/BrowserUse/BrowserSheetView.swift` & `BrowserWebView.swift`
  3. `src/ios/Agent/MessageList/ToolFoldPlanner.swift` & `MessageListV3Coordinator+ToolFolding.swift` / `+Snapshot.swift` / `+Scroll.swift` / `+FooterHeight.swift`
  4. `src/ios/Views/Chat/AIChatView/Support/ChatColors.swift` & `Toolbar/ChatToolbarHost.swift` & `ChatMessageViews.swift`
  5. `src/ios/Views/ContentView/ContentView.swift`、`+SessionList.swift`、`+SidebarToolbar.swift`、`+FAB.swift`、`+SectionHeaders.swift`、`Sidebar/SidebarSurfaces.swift`
  6. `src/ios/Views/Settings/SettingsSheet.swift`、`AppearanceSettingsView.swift`、`Providers/ProviderInstancesView.swift`、`ModelGroupsView.swift`
  7. `src/ios/MinisApp.swift`、`Minis.xcodeproj/project.pbxproj`、`Info.plist`（合并后务必跑 `bundle_identity_check.py`）

---

## 四、下次上游更新时的标准合入 SOP

### 第 1 步：拉取上游并开新集成分支（不在 `mod` 上直接硬改）
```bash
cd /home/iphone/OpenMinis
git fetch upstream --tags
git fetch origin
git checkout mod
git pull --ff-only origin mod
git checkout -b mod-upstream-merge-$(date +%Y%m%d)
git merge upstream/main   # 或具体 release tag，如 upstream/v1.16
```

### 第 2 步：解冲突核对原则
- 涉及 **Bundle ID / Entitlements / Info.plist**：严格保留 `com.minismod.*` 与 `minismod://`。
- 涉及 **Settings / Providers / Appearance**：保留 `NagramSettingsChrome`（无同步 `layoutIfNeeded`）、`visibleEntryCountsByInstance()`、`entryById`、异步壁纸渲染与 `AppAppearanceSync`（不要重新引入 `.preferredColorScheme`）。
- 涉及 **Home Sidebar**：保留 `sessionList` 外层 `ZStack`、`NativeAccordionList` 默认隐藏搜索栏逻辑、`.padding(.leading, 22)` 标题对齐、纯 UIKit 顶栏胶囊。
- 涉及 **Chat**：保留点击显时 `withoutAnimation`、用量胶囊紧凑耗时格式、预览 Sheet 羽化与 `enforceHiddenNavBarIfRestingTop()`。

### 第 3 步：Linux 本地快速门禁（推送前必跑）
```bash
cd /home/iphone/OpenMinis

# 1. Nagram / MinisMod 101+ 项源码接线契约校验（不依赖 macOS/swiftc）
python3 -c "import sys; sys.path.insert(0, 'scripts'); import nagram_optics_menu_regression as m; m.check_wiring_contracts(); print('WIRING_OK')"

# 2. Bundle ID 源码门禁
python3 scripts/bundle_identity_check.py

# 3. 如在 macOS 上，额外执行完整回归脚本：
# python3 scripts/nagram_optics_menu_regression.py
# python3 scripts/browser_reader_chrome_regression.py
# python3 scripts/glass_home_popup_chrome_regression.py
# python3 scripts/sidebar_recent_regression.py
```

### 第 4 步：提交、推送并触发 GitHub Actions 出包
```bash
git -c user.name="GP1250409" -c user.email="GP1250409@users.noreply.github.com" commit -m "..."
git push -u origin mod-upstream-merge-YYYYMMDD

# 触发 unsigned iOS IPA 构建（macos-latest 排队显著快于 macos-26）
gh workflow run build-ios.yml \
  --repo GP1250409/OpenMinis \
  --ref mod-upstream-merge-YYYYMMDD \
  -f runner=macos-latest
```
- **CI 运维经验**：
  - GitHub `macos-latest` 偶尔会因平台容量紧张触发 **15 分钟排队超时**（无代码报错、自动取消），直接重新触发即可。
  - 若 `MOD UIKit regression tests`（第 16 步）报错，先查 `scripts/nagram_optics_menu_regression.py` 及独立测试夹具（如 `SettingsMenuFixture.swift`、`SidebarChromeTests.swift`）是否需要同步上游新签名。
  - 实机验收通过后，同步更新 `docs/minismod/MOD-CHANGELOG.md`，再以 `git merge --no-ff <branch>` 合入 `mod` 并推送 `origin/mod`。

---

## 五、下次开新会话的推荐开场提示词

清空全部会话后，下次只需把下面这段发给新会话即可无缝衔接：

> 请先阅读 `/home/iphone/OpenMinis/docs/minismod/MINISMOD-MASTER-GUIDE.md`（需要历史细节时再查 `MOD-CHANGELOG.md`）。现在上游 OpenMinis 有更新（或我要继续改造某某功能），先帮我检查 `upstream/main` 与当前 `mod` 的差异并制定合并/改造方案。
