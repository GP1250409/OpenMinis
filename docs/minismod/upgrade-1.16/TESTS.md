# 1.16 回归记录

## CP01 · 2026-12-13，Linux Swift 6.4.2

- `git diff --no-renames` 双侧路径交集精确等于预演 197；真实 U 79 UU + 2 UD。`git diff AUTO_MERGE --check` 用于逐段增量；`git diff --cached --check` 全树仍有 14 个上游空白问题（Android、跨端手册和生成的 MinisManualPayload），不改测试样本/生成文件掩盖，不计为通过。
- `bundle_identity_check.py` 源码通过，四目标 × Debug/Release/Release-AppStore，原有旧身份 14 条不增；新增 URL、Handoff、代理、网络盘、文件域和虚拟地址检查。IPA 另验版本 1.16/11601、部署目标、签名权限；不可沿用旧签名模板。
- 首轮 31 个已改 Swift 文件逐目标 Swift 5/6 parse 过；后补 12 文件逐个双版本过。最初混合多份顶层脚本的语法调用无效，已按入口分开。解析不是类型检查或 iOS 编译。
- `mod_stability_regression.py` 起初命中发送 Debug 泄露，修后 80 快照、160 有序事件、过期读回、5 路日志、设置和诊断通过。`mod_sheet_readback_regression.py` 几何、回读、选区、编辑、IME 通过。
- 官方 `BackupRestoreSemanticsGuardTests`（新增等待与 dirty 顺序断言）、`TTSRateShownVsPlayedTests` 直接运行通过。SkillTriggers 初次提取签名不匹配，适配 Sendable 加保护断言后，嵌套 Process 等待超时。另有测试依赖本机不存在的 /usr/bin/xcrun。`split.py` 只在临时副本中拆分生成、swiftc 真编译、实际执行、再交原断言；SkillTriggers、ShortcutSpeechMode、NetworkMount、BackupRestoreDeletedGroup 四组各阶段均退出 0。macOS 上原入口仍须跑。
- 词典三份输入及结果 JSON 重复键检测，官方键全覆盖，Mod 新增全覆盖；英文工具复数、中文新建标签页和葡语过滤词已审。未跑 Xcode 字符串编译。

## 仍须执行（不得跳过）
1. 所有 U 消失后检查冲突标记、双亲差异、全工程 Swift 5/6 解析、全量 CI、所有官方改动相关测试和 Mod UIKit、主题、Nagram、侧栏、浏览器、消息折叠/提问/重入/截图、启动、附件、手势、语音几何；另查独立脚本历史失败，不能削弱断言。检查 `Thinking & list transaction` 是否实际执行。原生依赖键应覆盖 iSH 和 rclone-mobile，确认 AOJIT 镜像可用性。须另验干净 1.16 对照。
2. 数据：按 ROLLBACK.md 用隔离快照验迁移、失败恢复、重启、锁机、空/损坏 JSON、跨库顺序、V3 双向、同名组、删除墓碑、凭据冲突、恢复覆盖、Handoff 范围及排除项。检查新增入口是否绕开保护、跨端重复/丢失。禁连正式数据。
3. 网络：代理、DNS、Tailscale 路由切换/故障/诊断、MCP OAuth、Wi-Fi/蜂窝、文件夹重授权、网络盘读写和离线，两类容量互不阻塞。分享扩展/文件域、后台任务、音频抢占。
4. 真机首选 13 Pro 16.6；另测 iPad、新系统、RTL、减弱动态与透明、VoiceOver。首页折叠和下拉搜索首字、未读、切页首击、连续侧滑取消、设置返回、长中文回读、工具折叠与流式回读、朗读浮钮、浮窗拖动/交还/键盘和浏览器净空，逐项记录。未获安装授权。

## CP02 · 新增
- 朗读生产几何和原测试、4 个页脚/列表相关文件及 UsageStampRow、3 个移动来源与 3 个对应新文件均 Swift 5/6 解析过。`multisplit.py` 按原输入分进程编译、执行、核验退出码和输出；Linux 几何只用 Foundation 提供的 CGRect；日志临时副本只加非 ObjC 的 autoreleasepool 直接执行闭包，不等于验证了 Darwin 内存行为。首次 Swift 前端异常，复跑成功。`SpeechCapsuleGeometryTests` 含 1 万组随机 `PROP=0,0`、拖动、吸边和原断言通过；FAB 仍有冲突，不能视作首页接线通过。`ModelsLogsChannelTests` 初次命中静态重试分母，修复真实 V3 页脚后再次运行各步成功，含单文件与列表脱敏。日志改后稳定性回归通过。
- AOJIT 目录解析 25 项，空目录拒绝；无实物镜像，未完成头部核验；工程依赖缺口见 PROGRESS。`git diff --check AUTO_MERGE` 通过。全量缓存区空白检查的 14 处涉及 8 个文件，逐文件确认与第二父完全相同，仍需最终处理。源码四目标身份门禁再过。

## CP03 · 2026-12-13 00:51
3 个 Swift 文件双版本 parse；生产导入导出 + 原测试向量在 Linux 临时补 CoreFoundation 后 37+41 通过；缓存生产 publish/lookup + 假 Display 九断言过。身份、稳定性、AUTO_MERGE 增量空白检查过。尚未 UIKit 编译。

## CP04
Swift 5/6 parse（bare slash）；拆跑原始生成片段、逻辑输出回输断言：折叠261项、分享104项、收缩45项、标题间隙33项、导航UAF50项，243向量56适配器15接线、genui 188步、直播防闪、稳定性及身份过。未跑 UIKit。旧 wiring 9358 ps 仍 RW，未复用；脚本内子进程改先排空管道。scroll_bottom_regression 旧字面 !isAnimatingScrollToBottom 与策略冲突；Nagram 在未决 FAB 失败，待处理。

## CP05 · 2026-12-13 07:33 +08（Linux 全量扫测结果，非 macOS/真机验收）
- **全量语法与工程引用**：`src/ios` 全部 898 个非独立测试 `.swift` 文件通过 Swift 5 与 Swift 6 `-frontend -parse -enable-bare-slash-regex`；`project.pbxproj` 核验所有非同步目录生产文件无缺失、无断链。
- **源码契约与身份门禁**：
  - `scripts/bundle_identity_check.py`：PASS（`targets=4 legacy_entries=14`）
  - `scripts/nagram_optics_menu_regression.py` (`check_wiring_contracts`)：PASS（`NAGRAM_WIRING_CONTRACTS_OK checks=118`）
  - `scripts/appearance_secondary_regression.py` 源码门禁：PASS（`checks=9 keys=20 langs=18`，已同步至 25 语种并补齐 CI 夹具桥接）
  - `scripts/settings_menu_regression.py --source-only`：PASS（`checks=11 keys=29 langs=18`）
  - `scripts/card_dark_regression.py --source-only`：PASS
  - `scripts/chart_render_regression.py --source-only`：PASS
  - `scripts/toolfold_fixture_lint.py`：PASS（`files=5 failed=0`）
  - `scripts/toolfold_uikit_regression.py --source-only`：PASS（`TOOLFOLD_UIKIT_SLICE_OK`，已修切片终点与 5 项 1.16 依赖桩）
  - `scripts/minismod_accordion_regression.py` 静态与子脚本：`fixed_pop` 52 项、`home_settings_tap` 15 项、`chat_back_reliability` 15 项、`TITLE_GLYPH_REMOVAL_OK` 与源码切片全部 PASS
- **Linux 可执行逻辑与切片回归**：
  - `scripts/mod_stability_regression.py`：PASS
  - `scripts/browser_reader_chrome_regression.py`：PASS；`scripts/browser_tab_ui_regression.py`：PASS
  - `scripts/sidebar_recent_regression.py`：PASS；`scripts/image_geometry_regression.py`：PASS（`checks=2251 wiring=9`）
  - `scripts/ask_card_anchor_regression.py`：PASS（`checks=30`）；`scripts/statusbar_scroll_regression.py`：PASS（纯逻辑）
  - `scripts/genui_fold_barrier_regression.py`：PASS（188 步）；`scripts/toolfold_live_thinking_flash_regression.py`：PASS
  - `scripts/attachment_url_regression.py`：PASS（`url=124 xml=86 source=28`）
  - `scripts/streaming_resume_regression.py`：PASS（`logic=70 wiring=30 + selftest`）；`scripts/streaming-resume-tests/scope_contract.py`：PASS（`checks=34`）
  - `scripts/toolgroup_accordion_regression.py`：PASS（`math=27 static=284 + original_toggle=48`）
  - `scripts/chart_layout_regression.py`：PASS（`source=84 checks=3291`）；`scripts/showui_interaction_regression.py`：PASS（`role_token=372`，UIKit 需 macOS）
  - `scripts/map_regression.py`：PASS（`packs=15 checks=1294`）
- **独立 Swift 单元测试**：`ToolFoldPlannerTests` 261、`ChatShareModelTests` 104、`ComposerShrinkAbsorptionTests` 45、`ChatNavTitleGapTests` 33、`NavMenuInstallerUAFTests` 50、`FABLabelSelfCaptureTests` 12、`FolderPagesTests` 60、`SearchFolderPagesTests` 40、`UnreadPartitionTests` 182、`AppearanceSecondarySettingsTests` 全过、`SpeechCapsuleGeometryTests`（含已解 `ContentView+FAB` 接线）与 `ModelsLogsChannelTests` 全过、`FloatingWebImageTests` 17、`SidebarSectionPositionKeyTests` 全过、`UsageStatsPageWiringTests` / `UsageToggleAnchorTests` / `BackupRestoreSemanticsGuardTests` / `SyncTypeWiringParityTests` 全过。
- **已知非回归差异说明**：
  - `scripts/scroll_bottom_regression.py` 为 1.15 已废弃分支工作流脚本（`mod-scroll-bottom-animation`），`HEAD`（`cf87b36`）早已由 `StatusBarScrollToTopPolicy` 取代，实际 CI 门禁 `statusbar_scroll_regression.py` 已通过。
  - `ModelsRefreshWindowTests.swift` 中 2 项源码字面检查源自上游 1.16 自身新增 `!versionChanged` 条件（未改动）；`UnreadSectionWiringTests` 50/56 通过，余 6 项为预期 Mod 适配（第三原生手风琴列表、主题色、`Recent` 标题分支及 1.16 自身 `unreadMirrorSelection` 签名更新）。
  - `git diff --cached --check` 报出的空白项全部来自上游 1.16 原生文件（Android 测试夹具与 `MinisManualPayload.swift` 等），非本轮引入。
- **未在 Linux 验证（必须由 macOS CI + 隔离设备验收）**：Xcode 全量类型检查与签名打包、所有 UIKit/Simulator 渲染与像素回归、AOT `aot-bd14aa62` 镜像二进制校验、SQLite/Keychain 升级迁移与回退演练、iOS 16.6/Tailscale/网络挂载/浮窗/Handoff 真机实测。

## 2026-12-13 · `aot-bd14aa62` 录制产出与目录同步验证（推送构建前）
- **远端录制与发布**：GitHub Actions Run `49043292785`（分支 `aot-record-bd14aa62`，`ef6a6f63`）全 7 个 job（`core`/`python`/`imaging`/`ssh`/`node`/`pcre2` + `publish`）均 `success`，发布 `aot-bd14aa62`（含 6 份 `aot-*.tar.xz` 与 `aot-bd14aa62-manifest.json`）；全部 25 项镜像 ABI 校验 `bd14aa62`（`3172248162`），`crypto` 19036 tr、`ssl` 7324 tr、`pcre2` 5149 tr、`python` 48064 tr、`node` 157456 tr、`ssh` 8849 tr、`scp` 1588 tr。
- **目录与产成品核验**：
  - `verify_aot_inputs.py` `catalog()` 与 `aot-bd14aa62-manifest.json` 交叉比对：`CATALOG_MANIFEST_100PCT_MATCH count=25 abi=bd14aa62`。
  - 实抽下载 `aot-pcre2.tar.xz` 解包验证 `.S` 尾表 `.asciz` 模块路径、`Lfamily`、20 字节 build-id、`, 3172248162` 与 `_ish_aot_module_pcre2` 均与 `verify_aot_inputs.py` 完全匹配。
  - `AOJITCatalog.swift` Swift 5 / Swift 6 `-frontend -parse -enable-bare-slash-regex` 通过；`AOJITTests.swift` 完整运行 107/107 PASS（`FAIL_COUNT=0`，含更新后 `apkSpec` 校验）；`SendButtonReturnModeMenuTests.swift` PASS；`bundle_identity_check.py` PASS（`targets=4 legacy_entries=14`）。
- **待本轮 macOS CI 验收**：推送 `mod-upstream-116-integration` 后触发 `build-ios.yml`（`scope=full`）完成全量 macOS UIKit/Simulator 回归、25 项 `aot-*.S` 下载校验与 `libish_aot.a` 汇编链接、原生依赖缓存发布、Xcode Release 编译及 IPA 身份门禁。
  - 首轮 Run `49045525362`（`c08fe26c`）：`Determine validation scope`、`Bundle identity source gate`、`Xcode 26.6 & Metal toolchain`、`Card dark real hosting` 与 `image_geometry_regression`（`checks=2251 wiring=9`）全部通过；`theme_matrix_regression.py` 报 `cannot find 'SceneMetrics' in scope`（1.16 `ImageAttachment.swift` 改用 `SceneMetrics.bounds.height / 2`）。
  - 随即全量审计所有 macOS UIKit 回归脚本并一次性补齐：`theme_matrix_regression.py` 加入 `SceneMetrics.swift`；`appearance_secondary_regression.py` 补齐 `AIChatViewModel.autoCompactKey` / `AutoGroupingSetting` / `ProtectedDataGate`；`minismod_accordion_regression.py` 修正 `usageCapsule` 切片终点（避开 1.16 `CompletedAtFormat`）、补齐 `dropRole`/`SessionRowInsets`/`UnreadPartition.swift` 及侧栏测试替身字段；`genui-height-tests` 与 `thinking-transaction-tests` 的 `ProductionStubs.swift` 补齐 `AssistantTextVisibility`。本地语法/切片/源码门禁均通过，重触发 macOS CI。
  - 次轮 Run `49049002161`（`bf842878`）：`Card dark`、`image_geometry`、`theme_matrix`（720 项 + 99 PNG + `IMAGE_REFLOW_UIKIT_PASS`）、`settings_menu`、`AppearanceSecondarySettingsTests`、`SendButtonReturnModeMenuTests` 与 `APPEARANCE_SECONDARY_SOURCE_PASS` 全部通过；`appearance_secondary_regression.py` 报 `extension Bundle {` 不在 `MinisApp.swift`（1.16 已迁入 `src/ios/Shared/BundleLanguageOverride.swift`）。已改为直接编译 `BundleLanguageOverride.swift`，并本地预跑通过 `minismod_regression --generate-only`、`chat_swipe_back_regression`（86）、`home_settings_swipe_regression`（17）、`genui_height_regression --source-only`（14/14）与 `thinking_transaction_regression --source-only`，继续重触发 macOS CI。
  - 三轮 Run `49049892778`（`fe60e7fb`）：`appearance_secondary_regression.py` 仅剩 1 处 `settingsRowButton()` 缺失（位于 `src/ios/Shared/Platform/SettingsList.swift`）；已将该文件加入编译列表并重触发 macOS CI。
  - 四轮 Run `49051994884`（`abb47315`）：步骤 1–15 全绿（`Card dark`、`Layered theme` + `appearance_secondary`、`Attachment URL`、`Status-bar scroll`、`Streaming resume`、`ShowUI interaction`、`Map` 模拟器渲染均通过）；步骤 16 `minismod_regression.py` 报 `Pinned.swift` 缺 `UnreadSectionModel` 桩。同步对步骤 16–20 做静态类型闭包与断言审计，提前发现 `genui-height-tests` 与 `thinking-transaction-tests`（含 `ask_card_anchor_uikit`）的 `ProductionStubs.swift` 缺少 1.16 `MessageListLayout.deinit` 所需的 `AppLogger.fault(_:)`，一并补齐并通过本地 Swift 5/6 解析与 selftest，重触发 macOS CI。
  - 五轮 Run `49054947322`（`886f7ad1`）：步骤 1–15、步骤 16 `MINISMOD_REGRESSION_PASS 10` 及手风琴前 3 项子脚本全通过；`minismod_accordion_regression.py` 编译 26 份真实 UIKit 源码时检出唯一真实生产代码编译缺口——Mod 独有文件 `ChatFixedChromeHost.swift` 的 `placeholderKey` 缺少 1.16 `ChatToolbarKey.overlayCloseEpoch`。已补齐 `overlayCloseEpoch: 0` 并排查全部 43 份 Mod 独有 Swift 文件，本地校验通过后重触发 macOS CI。
  - 六轮 Run `49056760361`（`2da970b7`，`scope=full`）：步骤 1–24 全绿（含步骤 9–16、18–20 全部回归，步骤 21 25 项 `aot-bd14aa62` 校验，步骤 22 全量编译 `lame`/`ffmpeg`/`ish`+`libish_aot.a`/`alpine-rootfs`/`rclone`，步骤 23 发布预编译原生依赖缓存 Release `native-deps-1b6045e5468b660a`；注：步骤 17 `Thinking & list transaction` 按 `ci_validation_scope.py` 默认 `full` 模式 `not_in_default_full_workflow` 设计跳过，与 `cf87b36` 一致）。步骤 25 `Build app` 报 27 处编译错：1 处 `BrowserSheetView.swift:614` 缺 `tabLabel(for:)`；26 处系 GitHub 托管 `macos-latest`（Xcode 26.6 / iPhoneOS 26.5 SDK）缺少上游 1.16 的 iOS 27.0/27.1 iPhone Duo API。已恢复 `tabLabel(for:)`、为 5 文件 14 处引用添加 `#if !NO_IOS27_SDK` 守卫并在 `build-ios.yml` 自动按 SDK 主版本注入 `NO_IOS27_SDK`；本地双模式 Swift 5/6 解析、守卫扫描（`matches=14 unguarded=0`）、浏览器阅读/标签回归（436+27）、`TerminalCloseToolbarTests`、Nagram 118 项接线与身份门禁全绿，重触发 macOS CI。
  - 七轮 Run `49063729740`（`b4b52b6d`，`scope=full`，`macos-latest`）：**全量绿包通过（`completed/success`）**！`BUNDLE_ID_SOURCE_PASS targets=4 legacy_entries=14`；`PREBUILT_DEPS_HIT tag=native-deps-1b6045e5468b660a size=70825452 sha256=7ac1e58e0a5b`；步骤 9–16、18–20 全部 macOS/Simulator 回归通过（步骤 17 按 `full` 默认配置跳过）；步骤 25 `[SDK] iPhoneOS SDK 26.5 < 27.0: passing NO_IOS27_SDK guard for iOS 27 Duo APIs` → `** BUILD SUCCEEDED **`；步骤 26 打包 `Minis-mod-unsigned.ipa`（147,900,473 字节）；步骤 27 `BUNDLE_ID_IPA_PASS signed=False`（`com.minismod` / `AgentWidget` / `FileProvider` / `ShareExtension` 四目标全通过）；上传工件 `Minis-mod-unsigned`（146,822,310 字节）与 `mod-validation-logs`（108,374,381 字节）。仍待用户安排隔离数据迁移演练与真机验收（本轮不代表真机实测通过）。

## 2026-12-13 · 真机首轮反馈 8 项 UI 与输入交互修复（Linux 本地全门禁）
- **修复范围**：
  1. 分组内会话与未分组会话间距对齐（`CompactSidebarRowMetrics.folderMemberVerticalInset = 8pt` / `folderMemberHeight = 60pt`）。
  2. 长按展开分组标题下方边框截断（`FolderHeaderContextMenuModifier` `previewInsets.bottom = isExpanded ? 0 : 4`）。
  3. Sheet 底层页面圆角弹出与关闭全程动画原地重定目标（`NagramGroupedListStyle.swift` `containerViewDidLayoutSubviews`、`beginRearPresentation` / `beginRearDismissal` / `finishRearDismissal`、`retargetRearCornerAnimationValues` 同时支持非加性与加性 `CABasicAnimation`/`CASpringAnimation`、`patchedDismissalFromValue`）。
  4. 移除分组圆角正方形图标静态边框线（`FolderComposedIcon` 去 `plateEdge` 描边，保留填充与加载环）。
  5. 设置与网络/Rootfs/服务商/技能子页图标统一为 29×29 圆角方形（`NagramSettingsIconBadge` / `NagramSettingsAssetIconBadge`）。
  6. 聊天页固定玻璃顶栏隐藏系统导航栏（`.toolbar(usesFixedChatChrome ? .hidden : .visible, for: .navigationBar)`），消除顶栏胶囊下移与 `< 返回` 闪现。
  7. 紧凑输入框随键盘平滑收缩（`composerKeyboardHiding` + `keyboardWillHideNotification`/`keyboardWillShowNotification` + `isEditingLayout` 弹簧动画与子元素 `.transition(.opacity)`）。
  8. 点击第三方输入法收起键盘按钮一次彻底收起（`PastableUITextView.resignFirstResponder()` 立即置 `allowsFirstResponder = false`、`textViewDidEndEditing` 双重关闸、`hitTest` 仅 `event?.type == .touches` 开闸、`textViewDidBeginEditing` 同步 `lastRequestedFocus` 与异步写回保护）。
- **本地验证**：
  - 全部 17 份非脚本改动 Swift 文件通过 Swift 5 与 Swift 6 `-frontend -parse -enable-bare-slash-regex`。
  - `scripts/mod_sheet_readback_regression.py`：PASS（几何 + 非加性/加性重定目标 + 关闭修补 + 回读/选区/IME）。
  - `scripts/nagram_optics_menu_regression.py` (`check_wiring_contracts`)：PASS（`checks=118`）。
  - `scripts/bundle_identity_check.py`：PASS（`targets=4 legacy_entries=14`）。
  - `scripts/sidebar_recent_regression.py`：PASS（`56+42`）；`scripts/toolfold_fixture_lint.py`：PASS（`files=5 failed=0`）；`scripts/mod_stability_regression.py`：PASS。
  - 手风琴 `fixed_pop`（52）/ `home_settings_tap`（15）/ `chat_back_reliability`（15）/ `TITLE_GLYPH_REMOVAL_OK` + 14 份切片 Swift 5 解析：PASS。
  - `TerminalCloseToolbarTests`、`AppearanceSecondarySettingsTests`、`SendButtonReturnModeMenuTests`：ALL PASSED。
- **待 CI 与真机复验**：推送 `mod-upstream-116-integration` 并触发 `build-ios.yml`（`scope=full`）完成 macOS/Simulator 实测与出包，随后由用户真机逐项复验上述 8 项修复。

## 2026-12-13 · 置顶菜单平滑展开折叠零标题位移修复（Linux 本地门禁）
- **修复内容**：Header 与 Content 彻底分离——`PinnedSectionHeaderRow` 将 `0.25s easeInOut` 旋转动画仅绑定到箭头图标；`AccordionCollectionLayout` 新增 `AccordionMotion.easeInOut`、`visualHeaderY` 与 `anchoredFoldingLabelSection` 固定 Header 位置与 `alpha = 1`；`NativeAccordionList` 为置顶分区采用 `0.25s easeInOut`、顶部锚定动态高度裁剪（`slidesDuringReveal = false`）、以 `inset.top - stickyTopOffset` 与 `max(naturalHeight, searchClearanceMinHeight)` 消除搜索栏 52pt 补偿位移与粘性挤压，并在动画期跳过 `.label` 重建；`AccordionTestApp.swift` 新增 `pinnedHeaderStationaryFoldTest()`。
- **本地验证**：3 份 Swift 文件通过 Swift 5/6 解析；`sidebar_recent_regression.py`、`toolgroup_accordion_regression.py`、`nagram_optics_menu_regression.py`（118 项）、`bundle_identity_check.py`、手风琴 14 份切片 Swift 5 解析与置顶零位移数学测试（含顶搜隐藏态与粘性吸顶态）全部通过。

## 2026-12-13 · 父 6ec35e1：收键盘与置顶手风琴复测
- 旧版失败：键盘 6 条新接线断言、置顶专有时钟断言；之前的几何和非触摸通知测试未覆盖此问题。
- Linux：改动 Swift 5/6 parse、键盘几何 8 + 所有权 8 + 账本 9 + 接线 10、置顶准入 32 + 双向动画采样 722 + 裁剪 2166、Nagram 118、状态栏 52/5/23/23、流式恢复 70/30/反例、工具手风琴 27/284/48、身份 4 目标/14 条通过。紧凑输入完整测试通过；收缩吸收原入口嵌套进程超时，临时拆跑 24 项向量 + 接线 + 时长规则通过；最近分区 56 项源码通过，优化编译超时后单跑产出二进制 42 项通过。
- 真机待验：空草稿与长中文、键盘收起键/列表拖收/立即重开、已有工具预览、流式、回读中不强贴底；置顶与商务邮件分别实点展开、收起、连续反向，顶搜隐藏时标题仍固定，分组标题、卡片和余下列表无瞬切。CI 只验模拟器与构建，不视作真机验收。

## 2026-12-13 · 父 2c2a2023：微信键盘一次收起焦点仲裁 + 单实例临界阻尼形变
- Linux 本地门禁：5 份改动 Swift 源码均通过 Swift 5 与 Swift 6 `-frontend -parse`；`scripts/composer_focus_handoff_regression.py`（Swift 5 & 6 编译执行生产 `ComposerFocusSyncGate` + 8 项接线）PASS；`scripts/chat_keyboard_viewport_regression.py`（8 几何 + 8 真值表 + 9 账本 + 10 接线）PASS；`scripts/pinned_motion_regression.py`（32/722/2166）PASS；`ComposerCompactLayoutTests.swift`、`ListDrawerAutoFocusTests.swift`、`ComposerKeyboardRulesTests.swift` 全通过；`bundle_identity_check.py`（4 目标 / 14 项）与 `nagram_optics_menu_regression`（118 项）PASS；`git diff --check` 无空白异常。
- 备注：`PopKeyboardReleaseTests.swift` 中全部 `ChatInputBar.swift` 焦点同步断言通过，仅 1 项既有间距断言（`hook sits on the same chain, just before onDisappear < 800`）因早先已存在的 `ChatSwipeBackScopeMarker()` 注释超长而失败（本次未改动 `AIChatView.swift`）。
- CI 与真机待验：推送独立分支 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`）；真机重点核验微信键盘收起键一次收起（无 `[rotate] focus gained` 二次回弹）、空/多行草稿单双行平滑形变无闪切无过冲、空闲态中间区域点击直达输入、语音模式中心麦与取消/键盘切换、工具预览条与列表滚动联动。

## 2026-12-14 · 父 a678832a：紧凑输入框严格底边锚定防后半段外壳回正
- 真机前测证据：`a678832a` 13P 真机确认微信键盘一次收起通过（日志 `[FocusGate]` 命中 2/2 次陈旧 `updateUIView(true)` 吸收）；但暴露出 `0.30s` 临界阻尼弹簧长尾（`+0.48s` 仍未收完）与中心锚点缩放导致 `+` 停住后外壳底边仍回正，并引发 `TextContainerGuard` 12+ 次逐帧刷屏。
- Linux 本地门禁：5 份改动 Swift 文件通过 Swift 5 & 6 `-frontend -parse`；`scripts/composer_focus_handoff_regression.py`（Swift 5 & 6 真编译执行 `ComposerFocusSyncGate` + `ComposerCompactMorphGeometry` 101 步零底边漂移与双向打断连续性 + 9 项接线）PASS；`scripts/chat_keyboard_viewport_regression.py`（8/8/9/10）PASS；`scripts/pinned_motion_regression.py`（32/722/2166）PASS；`ComposerCompactLayoutTests.swift`、`ListDrawerAutoFocusTests.swift`、`ComposerKeyboardRulesTests.swift` 全通过；`bundle_identity_check.py`（4/14）、`nagram_optics_menu_regression`（118 项）、`git diff --check` 全通过。
- CI 与真机待验：推送 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`）；真机重点核验收键盘后半段外壳与 `+` 同步静止无回正、展开/收起及连续反向打断无跳变、`floatingToolPreview` 紧贴卡片顶边无重叠、以及 `TextContainerGuard` 不再因收键盘连续刷屏。

## 2026-12-14 · 父 4e81ef0d：「最近」手风琴防复用淡变 + 用量页玻璃分段与非默认主题胶囊对比度
- 实证依据：60fps 录屏 `video_1AB84EA3.mp4` 证实「最近」展开 1 帧瞬切显示置顶首条后精确 0.250s 淡变成最近会话（三因：`toggleCollapsed()` 0.25s `withAnimation`、`canStartReveal` 漏豁免 `"Recent"`、`AccordionHostingCell` 未隔离复用身份与事务）；录屏 `video_17BA721A.mp4` 证实 `f039`/`f069` 顶部 1 帧横线为 `UsageStatsView` 无防抖线性 `ProgressView()`；截图 `photo_EC58B5C7.jpg` 证实非默认主题下 `groupedCardBgUIColor` 滑块与底卡同色对比度不足。
- Linux 本地门禁：6 份改动 Swift 文件全过 Swift 5 & 6 `-frontend -parse`；`scripts/pinned_motion_regression.py`（32/722/2166 + Recent 豁免/裁剪/cell 复用隔离/防 0.25s 泄漏）PASS；`scripts/sidebar_recent_regression.py`（56 源码 + 42 逻辑）PASS；`scripts/composer_focus_handoff_regression.py`（Swift 5/6 + 9 接线）PASS；`UsageStatsPageWiringTests.swift` PASS；`nagram_optics_menu_regression`（118 项，含 Usage 双分段 + 40pt 统一尺寸 + 高对比度磨砂 + 200ms 防抖加载条）PASS；`bundle_identity_check.py`（4/14）、`git diff --check` 全通过。
- CI 与真机待验：推送 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`）；真机重点核验：① 收起置顶再点「最近」平滑展开且绝不闪现置顶会话；② 用量页两处分段胶囊为 40pt 推理强度尺寸且切换时顶部无横线闪现；③ 备份恢复、日志、推理强度与用量页的玻璃胶囊在默认与 Night Tinted / Claude 等非默认深浅主题下清晰可辨。

## 2026-12-14 · 父 56a26c23：iOS 16 安全恢复分组方形流动边框（纯 CoreAnimation GPU 渲染）
- Linux 本地门禁：`SessionRow.swift` 通过 Swift 5 & 6 `-frontend -parse`；`IOS16PropertyListMitigationTests.swift`（`swiftc` 实编 9/9）全通过；`FolderLoadingBorderTests.swift` 瓦片与边框 9/9 项全通过；`sidebar_recent_regression.py --source-only`（56 项）、`nagram_optics_menu_regression.py`（118 项，新增 `FolderLoadingBorderCoreAnimationArc` / `.conic` / `transform.rotation.z` 校验）、`bundle_identity_check.py`（4/14）、`git diff --check` 全通过。
- CI 与真机待验：推送 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`）；真机重点核验：① iOS 16 折叠分组内有运行中会话时方形边框顺时针平滑流动、颜色随最新运行会话分类色/主题色变化且四个圆角无裁切；② 展开分组、会话结束、滚动离屏或切后台再回前台时动画启停正常且无卡顿/崩溃；③ 开启「减弱动态效果」时退回静态常亮环。

## 2026-12-14 · 父 75b45a6b：分组卡片 56pt / 18pt 同心圆角（方案 A）+ 修复手风琴 CI 替身编译
- CI 根因修正：Run `49148113435` / `49149498847` 在 `MOD UIKit regression tests` 报错 `value of type 'SidebarGroup' has no member 'isUnreadSection'`，已于 `scripts/accordion-tests/AccordionTestApp.swift` 补齐 `var isUnreadSection = false`。
- Linux 本地门禁：6 份改动 Swift 文件全过 Swift 5 & 6 `-frontend -parse`；模拟 `minismod_accordion_regression.py` 全部 4 份切片生成并过 Swift 5 解析；`CompactSidebarRowMetrics` 方案 A 实编验算（`card=56 pitch=64 radius=18 side=10 inner=6 loose=52+8 member=60`）PASS；`pinned_motion_regression.py`、`sidebar_recent_regression.py --source-only`(56)、`composer_focus_handoff_regression.py`、`nagram_optics_menu_regression.py`(118)、`bundle_identity_check.py`(4/14)、`fixed_pop`、`home_settings_tap`、`chat_back_reliability`、`git diff --check` 全通过。
- CI 与真机待验：推送 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`），重点确认 `MOD UIKit regression tests` 全绿出包；真机核验 56pt 分组卡片内 12pt 流动方框与 18pt 外卡圆角同心间距、长按预览遮罩及展开/折叠四角无残影（Run `49169879766` 已全绿出包）。

## 2026-12-14 · 父 988053fd：恢复分组卡片原 52pt 行高与 16pt 同心圆角（保留全部近期修复与 CI 替身修复）
- Linux 本地门禁：3 份改动 Swift 文件全过 Swift 5 & 6 `-frontend -parse`；`CompactSidebarRowMetrics` 实编验算（`card=52 pitch=60 radius=16 side=12 inner=4 loose=52+8 member=60`）PASS；`pinned_motion_regression.py`、`composer_focus_handoff_regression.py`、`sidebar_recent_regression.py --source-only`(56)、`nagram_optics_menu_regression.py`(118)、`bundle_identity_check.py`(4/14)、`fixed_pop`、`home_settings_tap`、`chat_back_reliability`、`git diff --check` 全通过。
- CI 与真机待验：推送 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`）；该版本与 `988053fd` 的唯一差异是分组卡片恢复原 `52pt / 16pt` 行高与圆角，其余修复（最近防闪现、用量页 40pt 玻璃分段、非默认主题对比度、iOS 16 CoreAnimation 流动边框）全部保留。

## 2026-12-14 · 父 136f9904：全站 44pt 胶囊/圆形/分组方块统一至 40pt（保留屏缘距与设置齿轮等径）
- Linux 本地门禁：18 份改动 Swift 文件全过 Swift 5 & 6 `-frontend -parse`；`FolderAppearanceTests.swift` & `GroupedListCornerTests.swift` 过 Swift 5 解析；`CompactSidebarRowMetrics` / `LiquidGlassNavBarMetrics` / `SidebarTopSearchMetrics` 实编验算（`icon=40 card=48 pitch=56 radius=15 side=12 inner=4 slot=44 nav=40 search=40`）与手风琴切片注入检查 PASS；`bundle_identity_check`(4/14)、`nagram_optics_menu_regression`(118/1163/838)、`browser_reader_chrome_regression`(436)、`sidebar_recent_regression --source-only`(56)、`composer_focus_handoff_regression`、`pinned_motion_regression`、`chat_keyboard_viewport_regression`、`chat_swipe_back_regression`、`home_settings_swipe_regression`、`statusbar_scroll_regression`、`streaming_resume_regression`(70/30)、`IOS16PropertyListMitigationTests`(9/9)、`fixed_pop`(52)、`home_settings_tap`(15)、`chat_back_reliability`(15)、`git diff --check` 全通过。
- CI 与真机待验：推送 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`）；真机重点核验：① 首页顶栏 `⚙️` / `>_`、顶搜条与列表 `40pt` 圆/方块对齐及左右屏距未内缩、`⚙️` 与 `>_` 外径一致；② 聊天页三胶囊 `40pt` 与 `12pt` 屏距；③ 图片/媒体预览、浏览器顶栏圆形菜单 `40pt` 及左右屏距一致；④ 设置根页/子页返回圆与右侧胶囊 `40pt` 及 `16pt` 屏距。

## 2026-12-14 · 父 d06599c5：首页左侧列（⚙️ / 置顶 / 头像 / 分组 / 分组方块）统一 16pt 左缘对齐
- Linux 本地门禁：`ContentView+NativeAccordion.swift` 与 `ContentView+SessionList.swift` 通过 Swift 5 & 6 `-frontend -parse`；`nagram_optics_menu_regression.py`（8/118/7/1163/838）、`bundle_identity_check.py`（4/14）、`pinned_motion_regression.py`（32/722/2166）、`sidebar_recent_regression.py --source-only`（56）、`settings_menu_regression.py` 源码门禁（11/29/18）、`home_settings_swipe_regression.py`（17）、`browser_reader_chrome_regression.py`（436）、`composer_focus_handoff_regression.py`（Swift 5/6 + wiring=9）、`chat_keyboard_viewport_regression.py`（8/9/10）、`chat_swipe_back_regression.py`（79）、`statusbar_scroll_regression.py`（46/6/52/23/23）与 `git diff --check` 全部通过。
- CI 与真机待验：推送 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`）；真机核验首页左上 `⚙️`、`"置顶"`、会话圆头像、`"分组"` 与折叠分组方块左缘垂直对齐（`16pt`）。

## 2026-12-14 · 父 cab9b9f5：Modal Sheet 外框圆角收至 36pt（与 40pt 胶囊 16pt 同心对齐）
- Linux 本地门禁：`LiquidGlassSurface.swift` 与 `NagramGroupedListStyle.swift` 通过 Swift 5 & 6 `-frontend -parse`；`LiquidGlassSheetMetrics` 实编几何验算（`radius=36.0, cap=40.0, inset56=8.0, inset44=14.0`）PASS；`nagram_optics_menu_regression.py`（8/118/7/1163/838）、`mod_sheet_readback_regression.py`、`browser_reader_chrome_regression.py`（436）、`home_settings_swipe_regression.py`（17）、`bundle_identity_check.py`（4/14）、`pinned_motion_regression.py`（32/722/2166）、`sidebar_recent_regression.py --source-only`（56）、`settings_menu_regression.py --source-only`（11/29/18）与 `git diff --check` 全部通过。
- CI 与真机待验：推送 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`）；真机核验 `选择模型`、`会话 Token 用量` 等 `.sheet` 弹窗外框 `36pt` 圆角与顶部 `40pt` 胶囊上/右同为 `16pt` 对称同心留白。

## 2026-12-14 · 父 23526022：方案 B「胶囊与图标尺寸」44pt/40pt 联动切换 + 实机反馈多项精修
- Linux 本地门禁：全部 36 份库 Swift 文件 + 2 份独立测试 Swift 文件通过 Swift 5 & 6 `-parse`；`nagram_optics_menu_regression.py`（838）、`browser_reader_chrome_regression.py`（44pt 默认 + 40pt 紧凑）、`bundle_identity_check.py`（4/14）、`composer_focus_handoff_regression.py`（Swift 5/6 + 9）、`sidebar_recent_regression.py --source-only`、`pinned_motion_regression.py`（32/722/2166）、`chat_swipe_back_regression.py --source-only`（86）、`settings_menu_regression.py --source-only`、`home_settings_swipe_regression.py`（17）、`chat_keyboard_viewport_regression.py`（8/10）、`statusbar_scroll_regression.py`、`streaming_resume_regression.py`（70）、`AppearanceSecondarySettingsTests.swift`（7 个灰色菜单 Picker 全过）、双模式几何实编（`std=44/38/10/16`、`compact=40/36/8/14`）、`minismod_accordion_regression.py` `SessionRow` 探针注入校核及 `git diff --check` 全部通过。
- CI 与真机待验：推送 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`）；真机核验：① 外观 → 液态玻璃「胶囊与图标尺寸」默认 `标准 (44pt)` 与切 `紧凑 (40pt)` 时全站胶囊/图标/搜索栏/弹窗圆角实时同步且严格对齐；② 首页分段标题 `22pt` 居中，独立会话/分组成员/分组卡长按预览 `12pt` 边距与行高一致；③ 聊天顶栏左右 `16pt` 边距、输入框浅色按钮背景更柔和；④ 模型选择器等分组列表折叠/展开无直角闪变与文字重叠，次级弹窗导航按钮统一玻璃胶囊；⑤ 朗读悬浮胶囊点一次暂停/继续且不误触发拖动。

## 2026-12-14 · 父 e99a7f65：浏览器 Tab Overview 液态玻璃适配 + 合入 44694147（120Hz ProMotion + 自定义玻璃色调强度 + 移除虹彩微光）
- Linux 本地门禁：`Info.plist` `CADisableMinimumFrameDurationOnPhone=true`、`Localizable.xcstrings` JSON 校验、10 份改动 Swift 文件 Swift 5 & 6 `-parse`、`src/ios` 零 `iridescent` 残留、`nagram_optics_menu_regression.py`（838）、`browser_reader_chrome_regression.py`、`browser_tab_ui_regression.py`、`bundle_identity_check.py`（4/14）、`composer_focus_handoff_regression.py`、`sidebar_recent_regression.py --source-only`、`pinned_motion_regression.py`（32/722/2166）、`chat_swipe_back_regression.py --source-only`（86）、`settings_menu_regression.py --source-only`、`home_settings_swipe_regression.py`（17）、`chat_keyboard_viewport_regression.py`（8/10）、`statusbar_scroll_regression.py`、`streaming_resume_regression.py`（70）、`AppearanceSecondarySettingsTests.swift` 与 `git diff --check` 全通过。
- CI 与真机待验：推送 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`）；真机核验：① 浏览器菜单「标签页总览」打开的 `BrowserTabOverview` 具备同心圆角、羽化顶栏、左上 `+` 圆玻璃胶囊与右上 `完成` 药丸玻璃胶囊（随 44pt/40pt 联动）；② 外观 → 液态玻璃同时具备 `Liquid Glass`（跟随系统 / 自定义 + 0%–100% 色调强度滑块）与「胶囊与图标尺寸」（标准 44pt / 紧凑 40pt），且无虹彩微光开关；③ 13 Pro 120Hz 动效与 0% 澄澈透明玻璃效果。

## 2026-12-14 · 父 93714cdf：Section Header 液态玻璃按钮全适配 + 分组卡片/长按预览底边框修复 + 120Hz Nagram 柔和展开折叠动效
- Linux 本地门禁：22 份库 Swift 文件 + `ModelPickerProviderEditTests.swift` 全过 Swift 5 & 6 `-parse`；`nagram_optics_menu_regression.py`（119 项契约 + 838，含第 53 条新增契约）、`toolgroup_accordion_regression.py`、`toolfold_linux_check.py`、`ask_card_anchor_regression.py`、`browser_reader_chrome_regression.py`、`browser_tab_ui_regression.py`、`bundle_identity_check.py`（4/14）、`composer_focus_handoff_regression.py`、`pinned_motion_regression.py`（32/722/2166）、`home_settings_swipe_regression.py`（17）、`chat_keyboard_viewport_regression.py`（8/10）、`statusbar_scroll_regression.py`、`streaming_resume_regression.py`（70）、`sidebar_recent_regression.py --source-only`、`chat_swipe_back_regression.py --source-only`（86）、`settings_menu_regression.py --source-only`、`ModelPickerProviderEditTests.swift`、`AppearanceSecondarySettingsTests.swift`、`FolderPagesTests.swift`、`ToggleAnchorMathTests.swift`、`SearchFolderPagesTests.swift` 及 `git diff --check` 全部通过。
- CI 与真机待验：推送 `mod-nagram-composer-focus-20261213` 触发 `build-ios.yml`（`scope=full`，`macos-latest`）；真机核验：① 模型选择器、模型分组详情、思考规则、提供商刷新、备份路径新建文件夹等 Section Header 按钮均为一致液态玻璃胶囊/圆钮；② 深色模式下展开分组卡片底边框与上/左/右等粗、长按展开分组头预览卡底边框清晰完整；③ 聊天内工具调用分组展开/折叠及模型选择器/设置预览/语音面板等各处展开折叠呈现 120Hz Nagram 丝滑临界阻尼过渡且无跳动。
