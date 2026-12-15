# 功能对照（不是验收结论）

|领域|1.16 侧|Mod 侧及交界|当前状态|
|---|---|---|---|
|工程|Release-AppStore、Platform、Network、Handoff、虚拟地址、iSH 8a61cd5d、Rclone|三配置四目标、MapPacks 和两附件 codec、CI 11601|已接，需 Xcode、原生依赖与签名验收|
|共存|AppDirectories、共享目录、文件域熔断、Bonjour|Mod 专有标识、云容器、Keychain、注册 URL；仅解析历史 minis 链接|源码门禁过。自定义 MCP 回调仍由授权会话按配置接收；未注册官方 minis-mcp，需验证兼容|
|存储|启动保护、V3 同步、BackupProviderMerge、凭据政策、子代理/思考规则|JSON 代次、SQL 排队、恢复差异、安全窗口；锁机扫描不剪枝|部分合入，待库副本和恢复故障测试|
|网络|Tailscale、自定义控制端、路由代理、DNS、诊断、网络盘|设置入口、独立网络服务账户、挂载重试和双限额菜单|已接入口；未连接网络盘和 VPN，需编译与联调|
|模型与工具|不完整列表保护、MCP OAuth、触发词、导入导出|保留 Mod 缓存与凭据、异步技能、诊断隐私|部分，服务商管理/环境变量待解|
|聊天|按请求计量、Stop/Resume、快捷指令、VoiceOver、提问横幅|整轮耗时、时间戳、XML、飞行、ShowUI、长文回读|引擎主冲突已解；列表、折叠、顶部与输入宿主待解|
|首页|未读/最近、搜索、定时任务、浮窗标记|原生手风琴、52pt、22pt、固定顶栏、双向跟手/弹簧、启动直达|待解；旧 DraggableFAB 有防止菜单误触的修改，需移植到新入口|
|浏览器/浮窗|多页、接管交还、窗口及后台请求、全局音频|阅读栏、净空、KVO、预览羽化、工具栏和键盘|启动与工具接管入口已接，宿主待解|
|语音|播放速率、快捷指令、外部暂停、SpeechCapsulePlacement|全局关闭、裸尺寸稳定锚点、居中麦克风和草稿模式|控制器合入；播放器和语音面板待解|
|视觉|RTL、旧系统可用性与新设置|Nagram、主题、壁纸、Sheet、全屏导航、按压、冷启动预热|设置根/部分子页合入，旧玻璃开关两态及 iOS26 原生均未验|

升级不将 1.17 二进制功能或 Android 专有功能算入本版本。新增独有路径仍需按调用链复核，不能只看 197 个交集文件。

## CP02 更新（覆盖上表相应进度）
- AOJIT 目录改接官方 Agent/ISH/AOJITCatalog，需匹配 ABI 的真实 25 项录制，未解决制品来源。
- SpeechPlayerControl 已整合浮窗障碍、竖栏接管、音量与静音、吸边及倍速角标。未改官方 SpeechCapsulePlacement；保留稳定锚点、展开拖动和 44pt 关闭。语音输入仍待合。
- 桥、页脚、消息气泡已接 RTL/重试/独立时钟；计划任务数据模型和同步日志迁往上游新位置。快照/折叠、首页、浏览器、完整 UI 类型检查仍未完成。

## CP03 · 2026-12-13 00:51
服务商行缓存迁至新文件，语音行独立 ID，异步结果按代次和授权 revision 过滤；环境变量添加、预览导入和导出共用玻璃栏，深链等待解锁和面板让位。待真机。

## CP04
已并 V3 首帧与手动锚、工具双开关及恢复、声音/分享、竖栏/菜单、媒体浮窗。最近偏好、浏览器交还待关联。

## CP05 · 2026-12-13 07:33 +08
- **首页与侧栏**：统一以官方 1.16 `UnreadPartition`/`UnreadSectionModel` 为最近/未读单一数据源，并将旧 Mod 偏好（`sidebarRecentSectionEnabled`/`sidebarRecentSectionCount`/`recentSectionCollapsed`）单向兼容迁移；保留原生手风琴、`DraggableFAB`（含 `homeFAB` 障碍避让）、置顶边界探测、顶部搜索栏、玻璃胶囊顶栏与挂载重新授权红点，玻璃右键菜单补齐「标为已读/未读」与「移出分组」。
- **浏览器与浮窗**：`BrowserWebView` 迁至官方 1.16 `WebViewSlotView` + `WebViewPlacement` 并新增 `onRelinquish` 移交前恢复阅读器内边距；`BrowserSheetView` 融合 Mod 浮动阅读器控制栏/进度条与官方 1.16 标签页概览、全屏页、Agent 活动光晕及接管交还；`BrowserUseManager` 为 4 处 KVO 异步回调补齐 `webView === wv` 防竞态。
- **外观、服务商与设置**：完整承接官方 1.16 全部 25 项语言选项（System + 24 语种）、100K–1M 上下文阶梯、自定义音色弹窗（同步补齐液态玻璃胶囊按钮）、语音输入过滤 Realtime 模型、跨平台权限列表与表单无障碍标签；保留 Mod 全套主题/壁纸/液态玻璃/Nagram 顶栏与双开关工具折叠。
- **待验收项**：macOS Xcode 全量编译、UIKit/模拟器像素回归、AOT `aot-bd14aa62` 真实录制、隔离库升级/回退演练与真机实测均待下一阶段执行。
