# 1.16 双改审查账本

冲突已暂存 81/81，自动合并人工审查 116/116。暂存、代码审查均非运行验收。路径相对 src/ios。

|编号|文件|索引/审查|改动、决策与待验|
|---|---|---|---|
|C001|`Agent/BrowserUse/BrowserHistory.swift`|已审|双侧语义合并：移除已拆至 BrowserHistoryView.swift 的视图定义，保留官方存储结构与 Mod readerRecents 历史过滤逻辑。|
|C002|`Agent/BrowserUse/BrowserSheetView.swift`|已审|双侧语义合并：保留 Mod 浮动阅读器底栏/顶栏/进度条(BrowserReaderLoadingProgressBar)与手势，同时完整接入官方 1.16 标签页概览、FullscreenPage、Agent 活动卡片/光晕与接管交还流程。|
|C003|`Agent/BrowserUse/BrowserTabPool.swift`|已审|双侧语义合并：融合官方 1.16 anchorSyncNow/newTabForUI/agentActivities 状态与 Mod 活动计数及标签页配额约束，通过 browser_tab_ui_regression。|
|C004|`Agent/BrowserUse/BrowserWebView.swift`|已审|双侧语义合并：迁移至官方 1.16 WebViewSlotView 与 WebViewPlacement 托管，并新增 onRelinquish 回调确保移交前复原阅读器内边距；通过 browser_reader_chrome_regression。|
|C005|`Agent/Chat/AIChatViewModel+AgentLoop.swift`|已审|退出先清 resumedFloor 再发重排；恢复下限、整轮计时和按请求采集并存。待 Stop/Resume/队列测试。|
|C006|`Agent/Chat/AIChatViewModel+ConcurrentTools.swift`|已审|保留 ShowUI 成功重测高，状态日志改读 AppLifecycle；验卡片展开。|
|C007|`Agent/Chat/AIChatViewModel+Persistence.swift`|已审|按请求保存 scope/cache/reasoning 与可选整轮耗时；验多轮聚合及旧 JSON。|
|C008|`Agent/Chat/AIChatViewModel+Send.swift`|已审|保留两类附件来源，不二次遮蔽 pendingAttachments；Debug 也只记长度。验快捷指令不清草稿。|
|C009|`Agent/Chat/AIChatViewModel+TitleGeneration.swift`|已审|保留自动分类来源与活动标题回写，不记录目录名与标题正文。验首消息回退。|
|C010|`Agent/Chat/ChatModels.swift`|已审|TokenUsage 耗时独立于上游 reasoning/cache 的按字段归并；待 SSE 计量。|
|C011|`Agent/Chat/ChatStoreModels.swift`|已审|追加可选耗时、保留全部逐请求字段；待旧行解码和反向兼容。|
|C012|`Agent/MessageList/CollectionViewMessageListV3/Cells/BridgedAssistantFooterV3.swift`|已审|使用唯一 UsageStampRow 显示完整紧凑时间，原版多语言完成时间用作 VoiceOver 标签；动态重试上限和主题色共存。验窄屏。|
|C013|`Agent/MessageList/CollectionViewMessageListV3/CollectionViewMessageListV3.swift`|已审|首屏回调、Dock、旧玻璃、键盘活动高度与预览收起/竖栏下移统一扣减。|
|C014|`Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Scroll.swift`|已审|键盘固定不滑移；高度吸收按有效安全区限幅，滑移时长用官方 drop 规则。|
|C015|`Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Snapshot.swift`|已审|等转场后全量，预览先行，注册失败不悬停；保留首填上报、原位测高和用量/思考锚。|
|C016|`Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+ToolFolding.swift`|已审|恢复 floor、跨消息序号；预览临时 UUID 防同名串组，手动折叠与实时尾部保留。|
|C017|`Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator.swift`|已审|首填、竖栏 appliedDrop 与键盘订阅状态同时保留。|
|C018|`Agent/MessageList/MessageListInfrastructure.swift`|已审|保留安全区同步与新预览收纳 onListLayout，两个回调分开；验键盘与收纳。|
|C019|`Agent/MessageList/MessageListLayout.swift`|已审|独立保留手动思考事务 manualThinkingKey、待答卡 keepTopKey、已答卡 anchorTopKey。待 Snapshot 路由。|
|C020|`Agent/MessageList/ToolFoldPlanner.swift`|已审|稳定 FNV 键+序号，默认结束开/实时关，0–3 与单思考保留。无结果孤儿单标记，不计入已执行；真实取消仍统计。|
|C021|`Agent/Session/SkillStore.swift`|已审|保留 Equatable 和后台扫描；两路读 triggers，锁机/暂不可读不剪枝；并发修改时丢弃旧结果，开关/计数保留。测触发词和冷启。|
|C022|`Localizable.xcstrings`|已审|4592 官方键 + 56 Mod；pt-BR All 用 Tudo，新标签页两中文用 Mod，英语工具复数；结构回读通过，待 Xcode。|
|C023|`Minis.xcodeproj/project.pbxproj`|已审|官方 1.16 工程及新 Release-AppStore + Mod MapPacks/URL/XML，四目标三配置全隔离。待 xcodebuild。|
|C024|`MinisApp.swift`|已审|先开启受保护数据检测，再装玻璃/主题；保留新版浮窗和显式偏好，未设自动分组默认关；文件域熔断仅处理自身。验冷启/锁机/域快照。|
|C025|`MinisTests/Standalone/ChatShareModelTests.swift`|已审|共享 planner 及实际动作通道和窗口宽度测试。|
|C026|`MinisTests/Standalone/ToolFoldPlannerTests.swift`|已审|分开直播、已结束、孤儿三种向量；先排空管道后等待并校验子进程退出。|
|C027|`Providers/Anthropic/AnthropicModelsAPI.swift`|已审|Anthropic 采用 1.16 AppDirectories.caches，保持原 Mod 缓存子目录；验新旧缓存、刷新和列表完整性。|
|C028|`Providers/Antigravity/AntigravityModelsAPI.swift`|已审|Antigravity 采用 1.16 AppDirectories.caches，保持原 Mod 缓存子目录；验新旧缓存、刷新和列表完整性。|
|C029|`Providers/Gemini/GeminiModelsAPI.swift`|已审|Gemini 采用 1.16 AppDirectories.caches，保持原 Mod 缓存子目录；验新旧缓存、刷新和列表完整性。|
|C030|`Providers/ModelsDevAPI.swift`|已审|AppDirectories.caches + com.minismod.models-dev-cache/api.json；验目录缓存及覆盖优先级。|
|C031|`Providers/OpenAI/OpenAIModelsAPI.swift`|已审|OpenAI 采用 1.16 AppDirectories.caches，保持原 Mod 缓存子目录；验新旧缓存、刷新和列表完整性。|
|C032|`Providers/Voice/VoiceProviderResolver.swift`|已审|关闭时阻止快捷指令继续读，保留上次速率，无控制器也停；同步两套断言。待联测播放器。|
|C033|`Shared/Config/ConfigRegistry+Builtins.swift`|已审|新版折叠默认 true 与通知接线；保留独立实时折叠、0–3 可见数。待规划器统一。|
|C034|`Views/Chat/AIChatView/AIChatView+ComposerControls.swift`|已审|落点无障碍排序、固定输入框身份与房间探针，紧凑内距不变。|
|C035|`Views/Chat/AIChatView/AIChatView+InputBar.swift`|已审|保留 compact shell 与双行 edgeInset；实时测底行高度。|
|C036|`Views/Chat/AIChatView/AIChatView+MessagesArea.swift`|已审|首填动画关闭、导航标志和 Dock 传入同一 V3。|
|C037|`Views/Chat/AIChatView/AIChatView+NavigationTitle.swift`|已审|现代系统按实际间隙居中；旧玻璃模型、推理分点与进度装饰保留。|
|C038|`Views/Chat/AIChatView/AIChatView+Send.swift`|已审|SendPerf 起止与停音打点、发送前飞行都保留，日志仅字节数。待实机输入/停止。|
|C039|`Views/Chat/AIChatView/AIChatView.swift`|已审|显式初始会话优先，空时取 sessionSeeds；固定返回+待答跳转，浏览器交还避免二次 resume。|
|C040|`Views/Chat/AIChatView/Composer/ChatSendButton.swift`|已审|停止锁时间线及动作复核，保留危险色、紧凑热区。|
|C041|`Views/Chat/AIChatView/Toolbar/ChatToolbarHost.swift`|已审|26 以下禁安装器；原生重入门与竖栏独占，保留旧玻璃返回和三按钮换色，移除 GameController。|
|C042|`Views/Chat/AssistantBlockView.swift`|已审|玻璃点击形状 + 浮窗避让宽限与行标；完整思考页、不可见正文过滤、原生及玻璃菜单。|
|C043|`Views/Chat/ChatExportRenderer.swift`|已审|按相同 floor 和计划器导出，保留可见间隙、手动请求折叠。|
|C044|`Views/Chat/ChatInputBar.swift`|已审|保留占位刷新、长文回读、幂等主题色；追加 VoiceOver 会话焦点/测试 ID。验中文、iPad、高度和语音。|
|C045|`Views/Chat/ChatMessageViews.swift`|已审|嵌套气泡保留长按/点击显时；按内容 RTL，助手备用行用 CompletedAtFormat，去掉已失去 formatter 的残留方法。|
|C046|`Views/Chat/Markdown/Attachments/ImageAttachment.swift`|已审|以 SceneMetrics 限高，加载/已知/视图用同一等比几何。|
|C047|`Views/Chat/Markdown/Support/MinisToast.swift`|已审|玻璃和降低透明度迁至 Shared/Platform 的 iOS 分支；保留键盘避让、macOS 路径。旧路径移除并更新回归。|
|C048|`Views/Chat/MinisMediaViews.swift`|已审|玻璃关闭按钮保留，先 disarm 下拉再退出。验快速拖放及预览。|
|C049|`Views/Chat/ScheduledTaskDetailView.swift`|已审|模型与详情 store 迁入 Jobs，移植强调色，保留主题卡面和玻璃横幅、Mac 标题及新调度。验任务抢占/倒计时。|
|C050|`Views/Chat/ToolLiveSheet.swift`|已审|接管入口已经调用 onBrowserTakeover；传 active=true 和 onHandBack，关闭后沿原 onDismiss 恢复代理。待 BrowserSheet 配合。|
|C051|`Views/Chat/UsageStatsView.swift`|已审|采用 1.16 UsageReport 范围、分组、趋势、缓存口径，删除失效旧 vm 引用。|
|C052|`Views/Chat/UserAskCardView.swift`|已审|玻璃卡片、主题确认底色；仅以新索引恢复翻页高度并 keepTop。|
|C053|`Views/Chat/Voice/InlineVoiceInputView.swift`|已审|保留紧凑停止和轮播；非紧凑房间/滚动探针、编辑裁切、粘贴及实时波形。|
|C054|`Views/Chat/Voice/SpeechPlayerControl.swift`|已审|上游可见性/工具栏所有权、浮窗障碍、拖动吸边、音量静音、倍速 overlay 和 Presence；Mod 裸尺寸、一次恢复、44pt 关闭与玻璃；在最终吸边位置重算。验浮窗/工具/键盘。|
|C055|`Views/Chat/WebPreviewSheet.swift`|已审|普通/全屏、玻璃/原生都能将同一 holder 浮窗化，成功才关闭。|
|C056|`Views/ContentView/ContentView+FAB.swift`|已审|双侧语义合并：保留 Mod DraggableFAB、主题图标色、顶部搜索栏互斥与折叠避让，同时整合官方 1.16 顶栏搜索/新建工具栏按钮与垂直栏搜索行；通过 FABLabelSelfCaptureTests 与 Nagram 接线。|
|C057|`Views/ContentView/ContentView+SectionHeaders.swift`|已审|双侧语义合并：保留 Mod 玻璃/原生分组右键菜单、FolderDropZone、FolderCardRing、FolderComposedIcon 主题参数及全部已读路由至 UnreadSectionModel，同时合并官方 1.16 搜索内折叠箭头与未读区头部。|
|C058|`Views/ContentView/ContentView+SessionList.swift`|已审|双侧语义合并：保留 Mod 置顶边界探测、顶部搜索栏槽位、语音浮囊避让与原生手风琴入口，合并官方 1.16 UnreadPartition 行映射、SplitColumnSurface、SidebarResizeHandle 与 UnreadListProbe；通过分页与未读测试。|
|C059|`Views/ContentView/ContentView+SessionRefresh.swift`|已审|双侧语义合并：结合官方 1.16 延迟刷新/滚动空闲等待与 Mod HomeListDragGuard 拖拽防打断保护。|
|C060|`Views/ContentView/ContentView+SidebarGrouping.swift`|已审|双侧语义合并：统一以官方 1.16 UnreadPartition/UnreadSectionModel 作为单源最近/未读分区，并保留 Mod 手风琴成员/隐藏数、分页与宽屏缓存键；通过 sidebar_recent_regression 与分页测试。|
|C061|`Views/ContentView/ContentView+SidebarToolbar.swift`|已审|双侧语义合并：保留 Mod 玻璃胶囊顶栏按钮、挂载重新授权红点与无障碍标签，同时融合官方 1.16 底部工具栏与垂直栏布局。|
|C062|`Views/ContentView/Sidebar/DraggableFAB.swift`|已审|UD 保留 Mod 实现：非垂直栏模式仍依赖 DraggableFAB 拖拽悬浮按钮与胶囊保护区域；已通过 Swift 5/6 语法检查与 Nagram 接线检查。|
|C063|`Views/ContentView/Sidebar/SessionListRows.swift`|已审|双侧语义合并：保留 Mod 玻璃右键菜单、主题样式与多选高亮，合并官方 1.16 FolderDropRole、未读来源徽章与紧凑侧边栏行布局。|
|C064|`Views/ContentView/Sidebar/SessionRow.swift`|已审|双侧语义合并：保留 Mod 视觉层级与主题着色，合并官方 1.16 未读状态高亮、来源图标与搜索命中片段展示。|
|C065|`Views/ContentView/Sidebar/SidebarGroups.swift`|已审|双侧语义合并：保留 Mod 手风琴展开成员辅助属性，合并官方 1.16 UnreadSection 分区与分页字段。|
|C066|`Views/ContentView/Sidebar/SidebarSurfaces.swift`|已审|双侧语义合并：保留 Mod iOS 16–18 液态玻璃分组卡片表面与主题配色，合并官方 1.16 SplitColumnSurface 深色背景。|
|C067|`Views/MCP/MCPFormSheet.swift`|已审|复用新版 exportMenu，iOS 将玻璃置于共用菜单 label，保留 iPad 下一轮复制和分享。验授权与保存。|
|C068|`Views/MCP/MCPIntegrationsView.swift`|已审|三种添加菜单在数据不可用时均不可操作；保留加载等待提示及 JSON 导入。验解锁后恢复。|
|C069|`Views/Providers/OnboardingModelSelectionView.swift`|已审|按平台选 Skip/Next 位置，保留胶囊和选择禁用。验空列表。|
|C070|`Views/Providers/ProviderInstancesView.swift`|已审|新独立 ProviderRowCredentialCache 文件在 iOS 走异步探测、代次+revision 双校验；非 iOS 保留原缓存。语音行单独 voiceRowID，按 configRevision 更新，依旧 O(M) 计数。验重授权与快速失效。|
|C071|`Views/Rootfs/AOJITSettingsView.swift`|已审|新版 Catalog 独立，旧 Mod 两行 build-id 只能匹配 1.15 镜像；1.16 按官方 25 模块/家族和 ABI 校验，禁止复用旧资产。尚需重新录制。|
|C072|`Views/Settings/AppearanceSettingsView.swift`|已审|官方最近模型和浮窗开关，保留壁纸、玻璃、菜单主题、二级图标/语言；旧偏好接入随首页。|
|C073|`Views/Settings/BackupHistoryDetailView.swift`|已审|读取新版 KeepAlive.Backup，保留右侧删除胶囊、活动任务限制与确认。验保活开关。|
|C074|`Views/Settings/CloudSyncSettingsView.swift`|已审|同步日志拆入新文件，iOS 玻璃分享及清空、官方脱敏和 Mac 分支并存；保留云设置徽章和 17+ 限制。验系统版本。|
|C075|`Views/Settings/EnvironmentVariablesView.swift`|已审|三项玻璃入口放入现有 trailing host；保留导入预览、导出确认与剪贴板过期。锁机和已有面板时延后 Mod 深链，按请求 ID 确认。待 iOS16 真机验证取消和多次进入。|
|C076|`Views/Settings/LogManagementView.swift`|已审|保留审计延迟挂载和可见性；将官方列表批量脱敏归到父层，详情仅分享脱敏副本；验失败不退原文。|
|C077|`Views/Settings/MemoryManagementView.swift`|已审|memoryFilesDidChange 已迁至 Shared/Notifications+App，使用 Mod 独立名；保留异步加载。验云刷新。|
|C078|`Views/Settings/MountedFoldersSettingsView.swift`|已审|重新授权通知、进入重试、独立容量和等待保护；统一玻璃加号指向文件夹或网络盘。验一种满额仍可加另一种。|
|C079|`Views/Settings/SettingsSheet.swift`|已审|接入路由、代理、Tailscale、DNS、Bonjour、RTL；无外标题，图标 29、预填标题、预热与手势不变。不叠加 preferredColorScheme。验深链。|
|C080|`Views/Settings/StorageManagementView.swift`|已审|保留 Mac 刷新命令及 iOS 选择胶囊，复用新负载/清理互斥。验多选和下拉。|
|C081|`Views/Skills/SkillsManagementView.swift`|已审|原生导入选择器隐藏标签，玻璃分段不重复挂样式；采用 sheetCancel 及胶囊。验长度提示和文件导入。|
|A001|`Agent/Background/BackgroundKeepAliveManager.swift`|已审|新后台保活完整，continued 前缀对应主 plist 的 Mod 通配符；验新系统调度。|
|A002|`Agent/Backup/BackupDelivery.swift`|已审|分享 UI 已拆 BackupShareSheet，仍从 BackupDelivery 取 Mod UTI。待 iPad 导出校验字节。|
|A003|`Agent/Backup/Remote/RcloneRemoteStore.swift`|已审|保留 com.minismod.rclone；仅新增复制到网络盘用的读取接口；新盘账户 mount: 前缀。验独立修改。|
|A004|`Agent/BrowserUse/BrowserManagementView.swift`|已审|人工审查通过：保留 Mod 顶栏液态玻璃胶囊 Done 按钮，无损承接官方 1.16 改动。|
|A005|`Agent/BrowserUse/BrowserUseManager.swift`|已审|人工审查并加固：保留 Mod pageLoadProgress 及 KVO 观察，并为 4 处异步 MainActor KVO 回调补齐 webView === wv 实例核验，避免切换视图竞态；完整承接官方 1.16 浏览器能力。|
|A006|`Agent/Chat/AIChatViewModel+Attachments.swift`|已审|写 XML 仍经 AttachmentXMLCodec；保留上游附件流程。验特殊字符。|
|A007|`Agent/Chat/AIChatViewModel+BackgroundTask.swift`|已审|补 genui 工具名，不改后台任务状态流；验 ShowUI 后台切换。|
|A008|`Agent/Chat/AIChatViewModel+DebugDumps.swift`|已审|去消息/排队/停止预览，保留结构及 genui 枚举。验日志。|
|A009|`Agent/Chat/AIChatViewModel+Lifecycle.swift`|已审|交互卡不作普通工具状态覆盖，保留 1.16 生命周期；验前后台卡片。|
|A010|`Agent/Chat/AIChatViewModel+Misc.swift`|已审|程序化排队不清草稿，候选只记 ID。验混合队列。|
|A011|`Agent/Chat/AIChatViewModel+PromptQueue.swift`|已审|保留新版排队行为，错误不写正文与尾部消息。验失败重试。|
|A012|`Agent/Chat/AIChatViewModel+SSEStream.swift`|已审|首答和空闲两种超时、拒答详情与直播首段思考过滤并存。|
|A013|`Agent/Chat/AIChatViewModel+StreamingUI.swift`|已审|主线程恢复合并通知保留，平台收窄。|
|A014|`Agent/Chat/AIChatViewModel+SystemPrompt.swift`|已审|保留网络盘及提问指引；按 genuiExposed 添加 show_ui。验子代理不曝光。|
|A015|`Agent/Chat/AIChatViewModel+ToolDefinitions.swift`|已审|只在主会话且开关允许时注册 genui，与提示词匹配；验工具清单。|
|A016|`Agent/Chat/AIChatViewModel+TurnCompletion.swift`|已审|取消清理完成追加折叠信号，保留新版收尾；待重排幂等。|
|A017|`Agent/Chat/AIChatViewModel.swift`|已审|保留双门控恢复状态、阅读进度与结束信号；删除 Debug 旧草稿。待流式联测。|
|A018|`Agent/Chat/AlwaysOnController.swift`|已审|生命周期通知统一 AppLifecycle，保持常亮控制。|
|A019|`Agent/Chat/ChatStore+SessionList.swift`|已审|人工审查通过：保留 Mod 冷启动 latestSessionForLaunch 与 preview_text 短路查询，完整承接官方 1.16 尾部追加列 folder_source(19)、lineage(20) 及 title 预览回退。|
|A020|`Agent/Chat/RawMessage+Conversion.swift`|已审|标记式 XML 解码，恢复 ShowUI、createdAt 和耗时；保留旧 YAML。验 &amp; 历史。|
|A021|`Agent/Jobs/SubAgentTermination.swift`|已审|新增 genui 名映射，保留官方终止机制；验停止后回读。|
|A022|`Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Bindings.swift`|已审|待答跳转和 tuck 订阅、静态缓存清理与键盘订阅解绑。|
|A023|`Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+BridgeUpdates.swift`|已审|仅未排队用户行挂同步时间戳回调，其余清空；新增 autoRetryMax 从活跃 vm 透传。验复用。|
|A024|`Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+CellConfiguration.swift`|已审|气泡限宽及空正文过滤，保留工具手势。|
|A025|`Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+FooterHeight.swift`|已审|按消息集合一次清理 footer 与可见 cell 缓存。|
|A026|`Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+HeightEstimation.swift`|已审|空正文与配置一致，按窗口限高。|
|A027|`Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+ScrollingScreenshot.swift`|已审|保持官方截图实现，截图接管偏移前终止原生状态栏滚动。验取消及恢复。|
|A028|`Agent/Session/MCPOAuthController.swift`|已审|保留动态注册、loopback 与自定义 ASWebAuthenticationSession；服务名独立。需真机验已配自定义回调。|
|A029|`Agent/Sync/CloudSyncEngine.swift`|已审|云容器隔离；合并前等静默窗口、读本地后到应用无 await；保留恢复逐记录 dirty。待双设备交错。|
|A030|`Agent/Sync/ICloudBackupManager.swift`|已审|与官方差异仅 iCloud.com.minismod；验可用性与非授权回退。|
|A031|`Agent/Sync/V2/ChatStoreSyncHydrators.swift`|已审|V3 改走 refreshAfterInboundRows：先排空、有 revision 复查；待并发写。|
|A032|`Agent/Sync/V2/ICloudSharedZoneTransport.swift`|已审|新版 zone、etag 等照常，容器 iCloud.com.minismod；待 CloudKit 授权测试。|
|A033|`AppDelegate.swift`|已审|快捷操作注册后安装玻璃栏外观，未动上游启动路径；验启动首帧。|
|A034|`Debug/DebugJSONRPC.swift`|已审|三个云查询、App Group、默认目标改为 Mod；调试仅限隔离环境。|
|A035|`Debug/DebugRPCProviderChat.swift`|已审|外观调试写 defaults 后统一走 AppAppearanceSync；验跟随系统。|
|A036|`Info.plist`|已审|Bonjour/6 语种/定位说明保留；两种 Mod 入口 + minismod-mcp，不注册 minis 或 minis-mcp；验旧自定义 OAuth。|
|A037|`Minis.entitlements`|已审|保留扩展虚拟地址、Mod 组与云容器；签名前须取本提交模板，验证系统授权。|
|A038|`MinisTests/Standalone/ComposerShrinkAbsorptionTests.swift`|已审|真实收缩向量和滑移时长，增加键盘安全区断言。|
|A039|`MinisTests/Standalone/ImageCtxIosETests.swift`|已审|预算上限和 pending session 夹具匹配新签名。|
|A040|`MinisTests/Standalone/SpeechCapsuleGeometryTests.swift`|已审|新增吸边和 FAB 断言与原稳定锚点、万组随机并存；再加三项单向障碍、让权与吸边后重算检查。首页 FAB 尚未解冲突，需解后重跑。|
|A041|`Providers/Anthropic/OAuth/ClaudeOAuthManager.swift`|已审|Claude 官方授权流程保留；legacy 仅旧 Mod 服务/迁移键，不读官方凭据；验刷新和重登。|
|A042|`Providers/Gemini/OAuth/GeminiOAuthManager.swift`|已审|Gemini 官方授权流程保留；legacy 仅旧 Mod 服务/迁移键，不读官方凭据；验刷新和重登。|
|A043|`Providers/OpenAI/OAuth/CodexOAuthManager.swift`|已审|Codex 官方授权流程保留；legacy 仅旧 Mod 服务/迁移键，不读官方凭据；验刷新和重登。|
|A044|`Providers/OpenRouter/OpenRouterModelsAPI.swift`|已审|新版网络与不完整语音目录保护；仍使用 Mod v2 缓存。验语音端点失败不误删。|
|A045|`Providers/ProviderConfigStore.swift`|已审|保留 1.16 目录、模型清理和受保护读取；本地/同步 JSON 代次、SQL 串行、显式删除及入站本地字段区分；解锁恢复递增 revision。新备份入口另修。非跨库原子。|
|A046|`Providers/ProviderInstance.swift`|已审|实例服务名 com.minismod.provider.<id> 与读写助手一致，保留 1.16 字段；验凭据空值。|
|A047|`Providers/Voice/VoiceActivityDetector.swift`|已审|保留新版检测，仅 VAD 队列标签独立；验录音暂停。|
|A048|`Shared/AppLogger.swift`|已审|默认子系统隔离并保留线程递归预算；既有 com.minismodlogger 为线程内部键，不参与存储。验递归日志。|
|A049|`Shared/AudioTogglePlaybackIntent.swift`|已审|Darwin 名称与 VoiceProviderResolver 同源，不串官方 Widget；验实时活动。|
|A050|`Shared/Config/Audit/ConfigAuditLog.swift`|已审|比对两查询列顺序相同，后台 WAL 只读连接保留，解码静态；待审计并发和可见切换。|
|A051|`Shared/Config/Confirm/ConfigConfirmSheet.swift`|已审|人工审查通过：保留 Mod 液态玻璃导航栏胶囊按钮，承接官方 1.16 精简。|
|A052|`Shared/DeepLinkCoordinator.swift`|已审|新网络目的地与 Mod 环境变量请求 UUID、展示状态并存。待设置页联调。|
|A053|`Shared/DeepLinkRouter.swift`|已审|内部兼容 minis 与 minismod，系统不抢 minis；保留网络、MCP 新路由。验冷启动目标。|
|A054|`Shared/DeviceIdentity.swift`|已审|ProtectedFile/ProtectedDataGate 使用官方逻辑；设备服务 com.minismod.device。验锁机后恢复。|
|A055|`Shared/EnvVarStore.swift`|已审|按新版导入导出与保护流程，服务为 com.minismod.envvar。验空值、拒绝覆盖。|
|A056|`Shared/ShareCoordinator.swift`|已审|磁盘缓冲 TTL 和封面退出仍走同一 raisePendingShare；验快速启动分享优先。|
|A057|`Shared/SharedContainerStore.swift`|已审|Share 扩展仍走 FileManager 与 Mod App Group，macOS 才使用 AppDirectories。验共享附件可读。|
|A058|`Views/Chat/AIChatView/AIChatView+Banners.swift`|已审|错误玻璃保留，去游戏键盘引用。|
|A059|`Views/Chat/AIChatView/AIChatView+InputPopups.swift`|已审|键盘弹层按窗口宽度，选中色跟随主题。|
|A060|`Views/Chat/AIChatView/AIChatView+LinkAndDrop.swift`|已审|投递分类、action、网络工厂和 QuickLook 快照并存；链接入口需浏览器联验。|
|A061|`Views/Chat/AIChatView/AIChatView+ShareInjection.swift`|已审|保留新分享处理，只记长度/存在，不记内容路径；验转入已有会话。|
|A062|`Views/Chat/AIChatView/Composer/ComposerSurface.swift`|已审|输入玻璃/警告色，移除游戏键盘。|
|A063|`Views/Chat/AIChatView/Composer/MicButton.swift`|已审|麦克风热区与壁纸配色不变。|
|A064|`Views/Chat/AIChatView/Overlays/SessionLockGateOverlay.swift`|已审|锁定态遮罩和文字跟随主题。|
|A065|`Views/Chat/AIChatView/Sheets/CompactSummarySheet.swift`|已审|压缩摘要危险操作胶囊保留。|
|A066|`Views/Chat/AIChatView/Sheets/MoveToSessionSheet.swift`|已审|移动会话面板保留，去旧框架。|
|A067|`Views/Chat/AIChatView/Sheets/SpeechLanguagePickerSheet.swift`|已审|语言选择与主题样式无冲突。|
|A068|`Views/Chat/AIChatView/Sheets/TokenUsageSheet.swift`|已审|用量面板不重新引入游戏键盘。|
|A069|`Views/Chat/AIChatView/Support/ChatColors.swift`|已审|语义颜色保持单一来源。|
|A070|`Views/Chat/AIChatView/Toolbar/NavBarModifiers.swift`|已审|固定栏修饰器与隐藏状态保持。|
|A071|`Views/Chat/AgentCallbackCellView.swift`|已审|expiring、interrupted 回调和统一通知声明。|
|A072|`Views/Chat/AlwaysOnOverlay.swift`|已审|SoulDiag 元数据和官方响应标签。|
|A073|`Views/Chat/ChatShareSelectionView.swift`|已审|分享宽度按窗口，非硬件；思考组隐藏逻辑在。|
|A074|`Views/Chat/HelperBlockView.swift`|已审|解析移至 Agent/Chat，原卡片主题仍在。|
|A075|`Views/Chat/HelperSheet.swift`|已审|子任务表头胶囊、危险按钮与导航样式。|
|A076|`Views/Chat/Markdown/Attachments/CodeBlockAttachment.swift`|已审|复制以 uptime 去重，仅记长度、触点和变化次数。|
|A077|`Views/Chat/Markdown/Attachments/Table/TableAttachment.swift`|已审|表格内 HTML 样式递归与链接遍历。|
|A078|`Views/Chat/Markdown/Bridge/SelectableMarkdownView+Coordinator.swift`|已审|长按浮窗动作加入链接、图片与旧系统菜单。|
|A079|`Views/Chat/Markdown/Bridge/SelectableMarkdownView.swift`|已审|整答复制绑定创建和更新两条路径，递归 HTML。|
|A080|`Views/Chat/Markdown/TextKit/SelectableMarkdownTextView+AttachmentViews.swift`|已审|附件重建后失效固有尺寸。|
|A081|`Views/Chat/Markdown/TextKit/SelectableMarkdownTextView.swift`|已审|本地化复制提示和整答来源字段。|
|A082|`Views/Chat/MarkdownRenderView.swift`|已审|公式重建标志优先，提示本地化。|
|A083|`Views/Chat/Media/AudioPlayback.swift`|已审|播放器移至 Providers/Voice，保留胶囊按压和主题。|
|A084|`Views/Chat/Media/AudioPreview.swift`|已审|封面色、玻璃控件和浮窗移交。|
|A085|`Views/Chat/Media/ImagePreview.swift`|已审|图片下拉浮动探针与按钮外观共存。|
|A086|`Views/Chat/Media/MessageImageGallery.swift`|已审|画廊传递 onFloat、索引与胶囊。|
|A087|`Views/Chat/Media/VideoPlayer.swift`|已审|视频同一播放器回图标、主题控件。|
|A088|`Views/Chat/OffloadPermissionDialog.swift`|已审|权限描述本地化并保留警示色。|
|A089|`Views/Chat/SessionMemoryView.swift`|已审|统一 Toast、带来源的 Soul 刷新。|
|A090|`Views/Chat/SessionSkillsView.swift`|已审|按 task 异步重载 + Sheet 玻璃/完成按钮；核对触发词不丢。|
|A091|`Views/ContentView/ContentView+Layout.swift`|已审|人工审查通过：保留 Mod Nagram 主导航托盘与 iPhone 返回手势安装器及 initialSession 透传，与官方 1.16 双栏分屏、远程会话与路由协同正常。|
|A092|`Views/ContentView/ContentView+Navigation.swift`|已审|人工审查通过：保留 Mod 导航与草稿管理逻辑，完整承接官方 1.16 closeListDrawerForNewChat 与 adoptStackSessionIntoSplit 双栏切换衔接。|
|A093|`Views/ContentView/ContentView.swift`|已审|人工审查通过：保留 Mod 启动路由门控(launchSidebarGate)、顶部搜索栏开关、browserAwareSheet 与 ExportHUDCardSurface，完整承接官方 1.16 UnreadSectionModel、侧栏宽度拖拽、垂直栏、SceneMetrics 与环境变量深链。|
|A094|`Views/ContentView/Sidebar/FolderPickerSheet.swift`|已审|人工审查通过：保留 Mod LiquidGlassSheetListBackground 与液态玻璃 Cancel 按钮，无损承接官方 1.16 标题本地化与列表改动。|
|A095|`Views/ContentView/Sidebar/SessionContextMenu.swift`|已审|人工审查并补齐：为 iOS 16–25 液态玻璃右键菜单(liquidGlassSections)同步补齐官方 1.16 标记已读/未读及移出分组项，确保原生与玻璃菜单功能一致。|
|A096|`Views/MCP/MCPJSONImportSheet.swift`|已审|人工审查通过：保留 Mod 顶栏液态玻璃胶囊按钮，无损承接官方 1.16 导入改动。|
|A097|`Views/Providers/AddProviderView.swift`|已审|人工审查通过：保留 Mod 顶栏液态玻璃 Back/Cancel/关闭图标按钮，完整承接官方 1.16 487 行新增服务商引导流程与跨平台 placement。|
|A098|`Views/Providers/CopilotDeviceLoginSheet.swift`|已审|人工审查通过：保留 Mod 液态玻璃 Cancel 按钮，完整承接官方 1.16 登录流改动。|
|A099|`Views/Providers/KimiDeviceLoginSheet.swift`|已审|人工审查通过：保留 Mod 液态玻璃 Cancel 按钮，完整承接官方 1.16 登录流改动。|
|A100|`Views/Providers/ModelGroupDetailView.swift`|已审|人工审查通过：保留 Mod 液态玻璃分段控件与 nagramSettingsTrailingBar 菜单，完整承接官方 1.16 Pasteboard 抽象与 100K–1M 上下文阶梯滑块。|
|A101|`Views/Providers/ModelQuickTestSheet.swift`|已审|人工审查通过：保留 Mod 液态玻璃顶栏 Done/重测按钮，无损承接官方 1.16 测试流程。|
|A102|`Views/Providers/ProviderInstanceDetailView.swift`|已审|人工审查并补齐：保留 Mod nagramSettingsTrailingBar 与编辑/自定义模型弹窗玻璃样式，同时为官方 1.16 新增 AddCustomVoiceSheet 顶栏 Cancel/Add 按钮补齐 LiquidGlassNavBarPillChrome，完整承接 253 行上游功能。|
|A103|`Views/Providers/SessionModelPicker.swift`|已审|人工审查通过：保留 Mod usesLegacyGlassSheet: true 传参，完整承接官方 1.16 模型分组选择与 Agent 兼容性提示。|
|A104|`Views/Providers/UnifiedModelPicker.swift`|已审|人工审查通过：保留 Mod usesLegacyGlassSheet 背景与 appTheme，完整承接官方 1.16 语音输入过滤 Realtime 模型(#545)等改动。|
|A105|`Views/Rootfs/FileBrowserView.swift`|已审|人工审查通过：保留 Mod iOS 液态玻璃顶栏、弹窗羽化与列表背景，完整承接官方 1.16 条件编译与文件浏览/预览增强（#if os(iOS) 配对无误）。|
|A106|`Views/Rootfs/ISHTerminalView.swift`|已审|人工审查通过：保留 Mod 深色终端顶栏与白色玻璃图标样式，完整承接官方 1.16 终端改动。|
|A107|`Views/Settings/BackupAndRestoreView.swift`|已审|人工审查通过：保留 Mod iOS 16–25 液态玻璃胶囊切换器与主题适配，完整承接官方 1.16 备份目录选择器抽取重构。|
|A108|`Views/Settings/BackupDestinationDetailView.swift`|已审|远端文件夹选择和连接编辑保留取消、保存回调和加载禁用，只改胶囊样式。验列举中不可保存。|
|A109|`Views/Settings/BackupDestinationPicker.swift`|已审|Done 改用胶囊，继续 dismiss，不改选择状态逻辑。验备份目的地。|
|A110|`Views/Settings/BackupRestoreView.swift`|已审|服务器恢复取消按钮保留原 dismiss 与 Mod 胶囊，不改官方恢复文本和范围；验取消。|
|A111|`Views/Settings/BackupSettingsView.swift`|已审|保留任务延迟加载 Rclone、29pt 图标和主题色，保留上游远端准备。验首次进入与冷启动。|
|A112|`Views/Settings/HelperSettingsView.swift`|已审|人工审查通过：保留 Mod nagramSettingsTrailingBar 编辑按钮与玻璃分段器，无损承接官方 1.16 子代理配置。|
|A113|`Views/Settings/OffloadPermissionSettingsView.swift`|已审|人工审查通过：保留 Mod nagramSettingsTrailingBar 全部放行按钮，完整承接官方 1.16 跨平台 PermissionsList、能力过滤与运行时本地化键修复。|
|A114|`Views/Settings/RcloneAddServerView.swift`|已审|取消清理、选定目录和列举禁用保留，后端选中按主题。验添加及取消。|
|A115|`Views/Settings/SoulSettingsView.swift`|已审|人工审查通过：保留 Mod nagramSettingsTrailingBar 保存按钮与异步 reloadAsync，完整承接官方 1.16 SettingsFormField 与无障碍标签改进。|
|A116|`Views/Sync/SyncMigrationDetailView.swift`|已审|保留暂停同步的 onCancel 语义，增加取消胶囊。验云迁移页。|
