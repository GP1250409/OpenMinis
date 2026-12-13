# MinisMod 1.16｜集成工作记录

仅 `mod-upstream-116-integration`，不改正式 mod。2026-12-12 核验上游 main 91901db77349579890c2449d607a19e93caf5274 已包含 v1.16 57175b98；共同祖先 6eda5523a9c14fa8edc4fd9fb72e643fe47f23be。私仓 mod 4acb1601a774c9289685368c0f0b6417f048e857 → ccca365 → 73f7cbf → 第一父 cf87b367bf6b092a400d0d2276b7098835a20d40。起点 CI 48989162158 初查 in_progress，不能代替本次验收。交接包 SHA256SUMS 七项通过。

## 规程
- 工作树 `/var/minis/workspace/mod116`，共享 Git 主库 `/var/minis/shared/OpenMinis` 不切分支。先查 HEAD / MERGE_HEAD / ls-files -u，未结束的合并不要再 merge。跨会话优先读共享检查点，不要误把另一个会话的同名工作区当作此树。
- P0 真实三方合并 → P1 工程、身份、资源 → P2 存储、同步、模型、网络与任务 → P3 视图与交互 → P4 全量门禁、副本与真机。文件状态详见 DECISIONS.md；已暂存不等于已通过测试。
- 仅全部解决且审查后提交双父 merge，同时更新 MASTER-GUIDE 和 CHANGELOG 第四节；后续每提交同样。禁止 squash、强推、直接安装和生产数据试迁移。测试与回退分别记入 TESTS.md、ROLLBACK.md，功能矩阵见 FEATURES.md。

## CP01 · 2026-12-13 00:22 +08
- 已执行 `git merge --no-ff --no-commit`，MERGE_HEAD 为 91901db，AUTO_MERGE `d8841b7074c6971c07ca5de03ded54f30e898691`。初始 79 UU、2 UD，双改 197 与预演完全相符。**合并进行中，不是已提交版本**。起点 48989162158 attempt 1 复查仍在 Build app；主题、UIKit 与源身份阶段成功，不能当作最终成功。
- 已暂存解决 33/81；自动合并已审 43/116；未解 48、自动待审 73。已做工程和身份、词典、启动、聊天引擎、技能、部分设置、日志、输入和语音控制。详见 DECISIONS。新增文件中的 Handoff 云容器、代理/挂载钥匙串和未报冲突的 Release-AppStore 标识均已纠正。备份入口已改从静默窗口取快照、拒绝降级基线、依序等待 dirty；语音关闭兼顾无控制器和快捷指令；触发词随异步扫描恢复，受保护文件不当作删除。日志列表/详情只分享脱敏副本。
- 下一批建议：核对候选 CI；审查锁机时 V3 入站直接行写入与恢复的竞态，补隔离样本。解 ProviderInstances、CloudSync、AOJIT（注意移动）、环境变量与外观；ToolFoldPlanner + 两测试 + 列表/快照/导出统一后再处理首页、固定栏、输入、语音和浏览器。DraggableFAB 是待决 UD，不得直接丢弃菜单抑制。审全 197 后再提交双父。不要把上游原生空白错误或本地缺少 Xcode 算作通过。

## CP02 · 2026-12-13 00:38 +08（当前）
- 候选 `cf87b367bf6b092a400d0d2276b7098835a20d40`，Run 48989162158 attempt 1 **completed/success**（00:34:20 +08），Build app / Package / IPA gate / 上传均成功。`Minis-mod-unsigned` 归档 137788262 字节，GitHub digest `6f3d22199d455c5f92a97213b698762b7f77bbe520949c13bc43c15aa2e59bfc`（不是 IPA 哈希）。这是第一父，不是 1.16 验收。正式远端 mod 仍 4acb160。
- **41/81 已解并暂存，52/116 自动合并已审，40 个 U + 64 个未审。** 无提交、推送或安装。CP01 后新增朗读器九处、消息页脚、时间戳气泡、布局桥、任务模型、同步日志和 AOJIT 移动。按新路径保留单一定义和 Mod 特性。当前不允许发布。
- **原生依赖阻断**：GitHub 精确核对 `OpenMinis/ish-arm64` 0fd17a13 的 `asbestos/guest-arm64/jit.c` 为 JIT_CODE_VERSION 8，而 8a61cd5d 为 10。官方 `deps/aot/README.md` 与 `AOJITTests.swift` 目标 ABI bd14aa62（3172248162）。旧私仓 `aot-1f3bb5a0` 不可链接凑数。已按官方目录调整工作流、缓存输入、25 个镜像强制校验。**所需私仓 tag aot-bd14aa62 是待生成目标，不是已发布品**；同名官方、私仓和当前 native-deps-b369dd55a37e96cf 均 404。需按 `origin/aot-record` 的流水线另开适配（原分支指针仍旧，不得覆盖），核对 8a61cd5d 的训练脚本、family、真实 ABI、25 项 build-id 和包版本，再产出独立新版制品或同 CI 内传递，不能改版本字面量伪装或用空库。Node/pcre2 旧 Pod 目录所用的两个版本和官方表不同，若需调整必须真实重录并同步目录、文档与测试。未发起远端录制或发布。
- 下一批：先处理以上依赖与剩余配置/列表，再查折叠、首页、浮窗和浏览器。重点：`SpeechCapsuleGeometryTests` 对 homeFAB 的源码匹配目前读到未解文件，首页完成必须复跑。`LogManagementView` 与动态重试分母已通过 Linux 拆分回归。保持双父，完成前禁止把进度性提交插入合并。恢复看 CP02/README.md。

## CP03 · 2026-12-13 00:51
CP02 原工作树续做：43/81 已暂存、52/116 已审，余 38 U 和 64 自动待审。新解 ProviderInstancesView、EnvironmentVariablesView。原生资产阻断同 CP02；尚未提交。

## CP04 12-13 06:19
从 CP03-WIP 原树继续。66/81 暂存，92/116 自动已审，余首页11、浏览器4和24个自动。AOT 阻断未变，未提交。

## CP05 · 2026-12-13 07:33 +08（合并就绪检查点）
- **81/81 显式冲突全部语义合并并暂存（剩余 U = 0），116/116 自动合并双改文件全部人工审查完成（197/197 完毕）**。全量 `src/ios` 共 898 个非独立测试 Swift 文件通过 Swift 5 与 Swift 6 `-frontend -parse -enable-bare-slash-regex` 解析；`project.pbxproj` 核验全部非同步目录生产文件无缺漏、无死链。
- 本轮完成剩余 15 个冲突（浏览器 4 项 + 首页/侧栏 11 项含 `DraggableFAB` UD 保留）、`WebViewPlacement` 移交前回调、`UnreadSectionModel` 旧偏好迁移、`SessionContextMenu` 玻璃菜单补齐已读/移出分组、`ProviderInstanceDetailView` 新增 `AddCustomVoiceSheet` 顶栏玻璃按钮一致化，以及全部 24 项自动合并文件人工核查。
- 同步修复了全量扫测中发现的 5 处 CI/测试适配问题：分页测试 `.wrappedValue`/`rowId`/`folderShowMoreRow` 断言、外观二级回归 19→25 语言及 CI 夹具 1.16 符号桥接、`streaming_resume_regression.py` 宿主切片 `#if os(iOS)` 激活、`toolfold_fixture_lint.py` 本文件同名嵌套类型误报、`toolfold_uikit_regression.py` 切片终点与 1.16 新增依赖桩。
- **尚未推送、未修改正式 `mod`、未安装、未触碰生产数据**。CP05 验证 `INDEX_REPLAY_OK` 后将同步更新 `MINISMOD-MASTER-GUIDE.md` 与 `MOD-CHANGELOG.md` 并创建真实双父合并提交。
- **唯一剩余远端构建阻断**：AOT 原生依赖 `aot-bd14aa62`（`OpenMinis/ish-arm64` `8a61cd5d`，`JIT_CODE_VERSION 10`，25 项镜像）在私仓 Releases 仍 404，需用户批准后另开适配录制产出或决定远端推送/CI 流程，禁止复用旧 `aot-1f3bb5a0`。

## 2026-12-13 · 双父合并提交 `e9597c01` + `aot-bd14aa62` 真实录制发布与目录同步
- 已完成真实双父合并提交 `e9597c0147f5df14680277d8f98b4004dd8f04d7`（父 `cf87b367` + `91901db7`）。
- 按用户明确指令，在独立分支 `aot-record-bd14aa62`（提交 `1ffef2a8`、`ef6a6f63`，未动 `origin/aot-record` 与 `origin/mod`）通过 GitHub Actions Run `49043292785` 完成 `OpenMinis/ish-arm64` `8a61cd5d`（`JIT_CODE_VERSION 10`，ABI `bd14aa62` / `3172248162`）全 6 组 25 项 AOT 镜像录制与校验，并发布私仓 Release `aot-bd14aa62`（6 份 `aot-*.tar.xz` + `aot-bd14aa62-manifest.json`）。
- Alpine 3.21.0 捆绑的 5 项核心库（musl/busybox/zlib/libcrypto/libssl）及 sqlite/pillow/webp/jpeg/numpy 共 10 项保持与官方 1.16 完全一致的包版本与 40 位 build-id；其余 15 项 `apk add` 镜像实录为当前 Alpine 3.21 仓库新版（`python3 3.12.16-r0` + 10 个 dynload、`nodejs 22.23.5-r0`、`pcre2 10.43-r1`、`openssh-client-default/common 9.9_p2-r1`），已完整同步至 `AOJITCatalog.swift`、`AOJITTests.swift`、`deps/aot/README.md`、`deps/aot/tools/record_local.sh` 与 `.github/workflows/build-ios.yml`。
- 下一步：在 `mod-upstream-116-integration` 提交 AOT 同步与文档，推送远端分支并触发 `build-ios.yml`（`scope=full`, `runner=macos-latest`）执行 macOS 全量回归、原生依赖构建/缓存发布、Xcode Release 编译与 IPA 身份门禁。正式 `mod` 仍未修改。

## 2026-12-13 · 全量 macOS CI 绿包验收（Run `49063729740`，`b4b52b6d`）
- **CI 结果**：GitHub Actions Run `49063729740`（`scope=full`，`runner=macos-latest`，提交 `b4b52b6d1771250b6bfe983fb9d2c448581e0172`）**全部通过（`completed/success`）**。
  - 源码门禁：`BUNDLE_ID_SOURCE_PASS targets=4 legacy_entries=14`。
  - 预编译原生依赖缓存：`PREBUILT_DEPS_HIT tag=native-deps-1b6045e5468b660a size=70825452 sha256=7ac1e58e0a5b`（由 Run `49056760361` 基于 25 项 `aot-bd14aa62` 与 `ish`/`ffmpeg`/`lame`/`rclone`/`alpine-rootfs` 全量实编并发布）。
  - 全部全量 macOS/Simulator 回归通过：步骤 9（Card dark）、10（Layered theme + image geometry + appearance_secondary）、11（Attachment URL & XML）、12（Status-bar scroll）、13（Streaming resume）、14（ShowUI interaction）、15（Map）、16（MOD UIKit + 手风琴）、18（Chart layout）、19（Chart bitmap）、20（Tool fold + ask_card_anchor UIKit）。（注：步骤 17 `Thinking & list transaction` 按 `ci_validation_scope.py` 默认 `full` 规则跳过，与基线 `cf87b36` 一致。）
  - Release 全量构建：`[SDK] iPhoneOS SDK 26.5 < 27.0: passing NO_IOS27_SDK guard for iOS 27 Duo APIs` → `** BUILD SUCCEEDED **`。
  - 打包与 IPA 身份门禁：`Minis-mod-unsigned.ipa`（147,900,473 字节），`BUNDLE_ID_IPA_PASS signed=False`（四目标 `com.minismod` / `AgentWidget` / `FileProvider` / `ShareExtension` 全通过）。
  - 工件上传：`Minis-mod-unsigned`（146,822,310 字节）、`mod-validation-logs`（108,374,381 字节）。
- **分支与数据安全状态**：正式 `origin/mod` 仍停留在 `4acb160` 未改；`origin/aot-record` 未改；未强推、未安装、未触碰正式用户数据。
- **剩余人工/真机阶段**：按 `TESTS.md` 与 `ROLLBACK.md` 完成隔离数据迁移演练及真机验收（iOS 16.6、Tailscale、网络挂载、浮窗、Handoff、侧栏手风琴、固定导航栏、输入框回读、工具折叠、朗读悬浮按钮、浏览器净空）后，再由用户决定是否合入正式 `mod`。
