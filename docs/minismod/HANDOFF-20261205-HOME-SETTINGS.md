# MinisMod 阶段交接文档：首页会话列表 & 设置页面改造（2026-12-05）

## 1. 当前已验收基线

- **仓库与远端**：`GP1250409/OpenMinis`
- **当前维护分支**：`mod-nagram-clean-20261205`
- **已真机验收代码提交**：`91313b0`（CI Run `#47515328028` 构建完成，2026-12-05 真机实测暂未发现问题）
  - 范围涵盖：Nagram-iOS 液态玻璃光学引擎（方案 A）、聊天页顶底边缘羽化与壁纸无缝克隆、纯 UIKit 弹出菜单（行内子菜单 + 键盘追踪/防遮挡 + `+` 菜单 `CADisplayLink` 跟随）、发送飞行动画、内置浏览器展开/折叠态吸顶净空、首页 `置顶` 吸顶栏去灰条。
- **总改造记录与上游合并地图**：[MOD-CHANGELOG.md](./MOD-CHANGELOG.md)

## 2. 跨会话持久化路径（新会话开局速查）

| 资源 | 路径 | 说明 |
| --- | --- | --- |
| 主 Git 仓库 | `/var/minis/shared/OpenMinis` | 已直接切至最新分支 `mod-nagram-clean-20261205`，包含完整源码、`docs/minismod/` 与最新版 `scripts/*.py`。 |
| 总改造文档副本 | `/var/minis/shared/MOD-CHANGELOG.md` | 与仓库内 `docs/minismod/MOD-CHANGELOG.md` 同步。 |
| 本交接文档副本 | `/var/minis/shared/HANDOFF-20261205-HOME-SETTINGS.md` | 与仓库内 `docs/minismod/HANDOFF-20261205-HOME-SETTINGS.md` 同步。 |
| Nagram 参考源码 | `/var/minis/shared/nagram-ref/` | 16 个 Nagram-iOS Swift 参考文件（`GlassBackgroundComponent.swift`、`EdgeEffect.swift`、`LegacyGlassView.swift`、`TouchEffect.swift`、`ContextActionsContainerNode.swift`、`BrowserAddressBarComponent.swift` 等）。 |

> 建议新会话在 `/var/minis/shared/OpenMinis` 上继续开发，或基于当前 HEAD 切出新特性分支（如 `mod-home-settings-20261206`）进行隔离改造。

## 3. 可直接复用的现有光学与 UI 基础设施

改造首页与设置页时，优先复用已有组件以保持全 App 视觉与手势一致，避免重复实现：

1. **Nagram 光学引擎**（`src/ios/Views/ContentView/Support/NagramOptics.swift`）
   - `NagramGlassUIView` / `NagramGlassView`：零依赖 `CABackdropLayer` + `gaussianBlur` + `colorMatrix`（饱和度 2.67）液态玻璃表面。
   - `NagramEdgeEffectUIView` / `NagramChatEdgeEffect`：90-stop `variableBlur` 边缘渐变羽化（方案 A 参数：`maxBlurRadius = 1.0`、`blurHeight = height - 24`、顶部壁纸 `0.75` / 纯色 `0.85`、底部 `0.94`、降低透明度 `0.96`）。
   - `NagramHighlightGestureRecognizer`：非阻塞弹性按压高亮手势。
   - `NagramOpticsThemeBridge`：主题背景色与深浅色桥接（`fallbackPageBackground()` 等）。
2. **液态玻璃公共度量与容器**（`src/ios/Views/ContentView/Support/LiquidGlassSurface.swift`）
   - `LiquidGlassNavBarMetrics`：44pt 顶栏胶囊/圆形按钮、Sheet 与弹窗圆角/描边/阴影统一规范。
3. **纯 UIKit 弹出菜单**（`src/ios/Views/ContentView/Support/LiquidGlassPopoverMenu.swift`）
   - 直接挂在 `UIWindow`，不弹 Modal VC、不收起键盘；支持行内子菜单、溢出自动滚动、`NagramKeyboardTracker` 避让键盘及 `LiquidGlassAnchorProbe` 锚点跟随。

## 4. 下一阶段任务地图

### 4.1 首页会话列表界面（`src/ios/Views/ContentView/`）

**核心文件定位**：
- 根容器与布局：`ContentView.swift`、`ContentView+Layout.swift`、`ContentView+SessionList.swift`、`ContentView+Navigation.swift`、`ContentView+Launch.swift`
- 顶部导航与工具栏：`Sidebar/SidebarNavigationChrome.swift`（`topChromeFade` 高度 `band + 24`，已与聊天页光学统一）、`ContentView+SidebarToolbar.swift`
- 原生手风琴列表与吸顶分组头：`ContentView+NativeAccordion.swift`、`Sidebar/NativeAccordionList.swift`、`Sidebar/AccordionCollectionLayout.swift`、`ContentView+SectionHeaders.swift`、`ContentView+SidebarGrouping.swift`、`Sidebar/SidebarGroups.swift`
- 会话行与表面材质：`Sidebar/SessionRow.swift`、`Sidebar/SessionListRows.swift`、`Sidebar/SidebarSurfaces.swift`、`Sidebar/FloatingSidebarSurface.swift`、`Sidebar/SyncStatusIndicators.swift`
- 搜索、悬浮按钮与菜单：`ContentView+Search.swift`、`ContentView+FAB.swift`、`Sidebar/DraggableFAB.swift`、`Sidebar/SessionContextMenu.swift`、`ContentView+SessionMenu.swift`、`ContentView+SelectionToolbar.swift`
- 辅助弹窗：`Sheets/SessionEditSheet.swift`、`Sheets/DeleteConfirmSheet.swift`、`Sheets/ExportPreviewSheet.swift`、`Sidebar/FolderPickerSheet.swift`

**防回归红线（改造时务必守住）**：
1. `ContentView+NativeAccordion.swift` 中的 `StickySectionLabelBackdrop` 已移除系统毛玻璃灰条，改用 `NagramOpticsThemeBridge.fallbackPageBackground()` 主题色渐隐；`nagram_optics_menu_regression.py` 会显式断言该文件不包含 `.ultraThinMaterial` 字面量（注释中也不要写）。
2. `glass_home_popup_chrome_regression.py` 保护首页亮色 opt-out、44pt 控件/rim/material 以及弹窗与工具条的圆角/阴影一致性。
3. `sidebar_recent_regression.py` 保护「最近」分组（未读角标、全部已读、1 小时半透明冷却）与「置顶」手风琴折叠逻辑。
4. `ContentView+SidebarToolbar.swift` 中的 `migrationSubtitleLoop()` 带有 `[T-ios-migration-timer-sessionlist-uaf-crash]` 生命周期保护，切勿退回 `Timer.publish().autoconnect()`。
5. 冷启动快路径（`ContentView+Launch.swift`，由 `launch_session_regression.py` 守护）不可破坏。

### 4.2 设置页面改造（`src/ios/Views/Settings/`）

**核心文件定位**：
- 总入口与导航路由：`SettingsSheet.swift`（`NavigationStack(path: $navPath)` + `SettingsDestination` 枚举 + `DeepLinkCoordinator.shared` 深链路由）
- 外观与壁纸：`AppearanceSettingsView.swift`（已接入外观模式、液态玻璃开关、8 套内置底纹及自定义相册壁纸）、`SharedFolderVisibility.swift`
- 模型 / 工具 / Agent：`ToolsSettingsView.swift`、`SoulSettingsView.swift`、`MemoryManagementView.swift`、`HelperSettingsView.swift`、`EnvironmentVariablesView.swift`、`OffloadPermissionSettingsView.swift`
- 存储 / 同步 / 备份：`StorageManagementView.swift`、`CloudSyncSettingsView.swift`、`BackupAndRestoreView.swift`、`BackupSettingsView.swift`、`BackupRestoreView.swift`、`BackupDestinationDetailView.swift`、`BackupDestinationPicker.swift`、`BackupHistoryDetailView.swift`、`BackupSkippedFilesView.swift`、`BackupCategoryIcon.swift`、`BackupHUD.swift`、`MountedFoldersSettingsView.swift`、`MountedFolderCoordinator.swift`、`MountedFoldersManager.swift`、`MountDetailView.swift`、`SharedFoldersSettingsView.swift`、`RcloneAddServerView.swift`
- 安全 / 诊断 / 关于：`FaceIDProtectionSettingsView.swift`、`AppLockOverlay.swift`、`EnhancedBackgroundSettingsView.swift`、`ConfigAuditView.swift`、`ConfigAuditDetailView.swift`、`LogManagementView.swift`、`CrashDiagnosticsView.swift`、`AboutView.swift`

**改造注意要点**：
1. 保持 `SettingsDestination` 枚举与 `DeepLinkCoordinator` 所有既有路由兼容（如 `providers`、`modelGroups`、`mcpIntegrations`、`soul`、`tools`、`appearance`、`background` 等），不要破坏从聊天页/外部触发的深链跳转。
2. 同时兼容 **iOS 16–25**（自定义 Nagram / Liquid Glass 风格）与 **iOS 26+**（`if #available(iOS 26, *)` 原生 Glass 分支），避免在 iOS 16 上出现未判断版本的 API 编译错误。
3. 尽量保持对上游业务子页（如 Provider、Backup、Sync、MCP）逻辑零侵入，将视觉/容器/分组卡片/导航壳层改造集中在 `SettingsSheet.swift`、公共样式组件和外观相关视图中，降低未来合并上游 OpenMinis 更新（如 Tailscale、定时任务优化等）的冲突面。
4. 所有新增或修改的用户可见文案同步维护 `Localizable.xcstrings`（中/英）。

## 5. 开发、文档与 CI 交付流程约定

1. **先对齐需求再动手**：新会话开始后，先向用户确认首页会话列表与设置页的具体视觉目标/参考图（例如是否参考 Nagram / Telegram iOS 列表样式与分组设置卡片、是否调整顶栏/搜索栏/底栏布局等）。
2. **本地必跑验证**（在仓库根目录执行）：
   ```bash
   # Swift 5 & 6 语法检查（包含本次改动的所有 .swift 文件）
   swiftc -parse -swift-version 5 <changed_swift_files...>
   swiftc -parse -swift-version 6 <changed_swift_files...>

   # 核心回归脚本
   python3 scripts/nagram_optics_menu_regression.py
   python3 scripts/browser_reader_chrome_regression.py
   python3 scripts/glass_home_popup_chrome_regression.py
   python3 scripts/sidebar_recent_regression.py
   python3 scripts/bundle_identity_check.py
   python3 scripts/launch_session_regression.py
   ```
   （如针对首页/设置页引入新不变量，补充对应的脚本校验。）
3. **每次代码提交同步更新文档**：
   - 更新 `docs/minismod/MOD-CHANGELOG.md`（「四、逐次提交变更日志」倒序置顶；如有新增文件或关键参数变更同步更新第一、二节）。
   - 复制最新文档覆盖 `/var/minis/shared/MOD-CHANGELOG.md`。
4. **推送与 CI 构建**：
   - 推送凭据环境变量：`GH_TOKEN_GP1250409`（勿打印明文）。
   - 纯文档提交不触发 CI；代码提交推送后触发 `build-ios.yml`（`macos-latest`）编译并交付待签包。
