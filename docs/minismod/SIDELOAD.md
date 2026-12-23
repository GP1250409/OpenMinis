# MinisMod 原生侧载候选版

基线：`e6fcb73b86ced48eb92d635ad6987b4f31ade5c4`。不把任何证书、描述文件、Team ID 或用户的固定包名提交到仓库。每次运行只产出一个版本。

## Build iOS (unsigned)

- `flavor=original`（默认）：原四个 target；仍需原签名与权限环境，原门禁保持不变。
- `flavor=sideload`：Swift 与 Objective-C 同时编译 `MINIS_SIDELOAD`。先对未签名的四目标构建运行原 IPA 身份检查，再仅在打包阶段剔除 PlugIns。输出 `MinisMod-Sideload-unsigned-<sha8>.ipa`。`MinisSideload=true` 是包标记，并非权限。
- 公开 CI 的 `sideload_bundle_id` 建议留空。该字段可被仓库访问者看到，切勿填写秘密。留空为 `com.minismod`，可在本地签名前改包名，但也要同步 Info.plist 中 BGTaskSchedulerPermittedIdentifiers 的两个前缀。备份 UTI、OAuth URL scheme、数据目录保持协议常量，不做全局替换。不要与另一款 App 共用身份。
- 使用本地签名工具和匹配的 profile 重签主程序及所有内嵌框架；不要再注入 GroupFix、修改越狱依赖或移除描述文件。不要用原四目标巨魔脚本给此单目标包签名。确认实际 signed `application-identifier` 的后缀与 `CFBundleIdentifier` 完全一致，CodeDirectory ID、Team、设备、期限和权限均符合 profile。CI 不等于 P12 签名验证。

## 行为边界

主 App 单独持有 `Library/AppGroupFallback/group.com.minismod/`，沿用 V2 的 `MinisFileProvider` 与 `MinisConfig`。不尝试访问描述文件里的其他共享组。无小组件、分享扩展、自有 FileProvider；外部目录使用系统原位选择、scope 和 bookmark，区别于普通文件复制导入。运行时 JIT 使用下述授权策略；AOJIT 保留原默认开启与手动设置。关闭本构建的 iCloud 同步入口及引擎启动；不迁移或删除云端数据。非动态代码授权、外部文件夹权限仍由系统决定。

## Runtime JIT：单主程序策略

参考 [官方 1.17 build16 发布说明](https://github.com/OpenMinis/OpenMinis/releases/download/ios-v1.17-beta-build16/README.md) 的能力分级：basic 为主程序，group 增加共享组与扩展，full 需要更多服务授权，trollstore 是不同的安装环境。四包携带引擎并不代表能够启用。这里仅实现类似 basic 的侧载构建，不移植官方未公开脚本，不提供授权工具，不改原四目标构建策略。

- 终端容器已安装时，Rootfs 管理 → JIT 可选「自动（需授权）」或「禁用运行时 JIT」。复用 `runtimeJITEnabled`，未设置或旧 true 只表示自动，false 保持禁用。切换后完全退出重启；`aojitEnabled` 独立，关闭后新翻译的块不再采用镜像，不强制清掉已安装代码。
- 侧载只在 iOS 16/17/18 arm64 真机、当前进程签名分类为开发、签名有效且已验证权限、有 get-task-allow、系统已标记允许调试无效页、没有 HARD/KILL/KILLED 时才允许尝试映射。依据 XNU [标志定义](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/cs_blobs.h)、[分类查询](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/kern_proc.c) 及 [调试授权语义](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/kern_cs.c)。`csops` 非公开接口，失败即拒绝；CS_DEBUGGED 并不表示调试器仍连接。此白名单是保守实现，并非已通过各系统真机认证。
- 分发/企业签名、仅开发签名、未知状态、模拟器、iOS 26+ 一律不走动态路径。未实现官方 26+ 配套启动协议。无试执行、无仅凭映射成功放行。启动时拒绝锁存，首个 guest 翻译前通过强链接回调再判定，未初始化也拒绝。所有终端入口共享同一 `pthread_once`，不跨进程保存授权。映射失败或无授权时走原生无代码区路径，强制 PIC；无有效镜像时回退 gadgets。
- `head -n 7 /proc/ish/jit`：`mode` 表示内核实际模式，`policy` 表示判定（manual/restricted/debug/unsupported/unknown/mapping/authorized），`AOT` 是新块镜像开关。启动前 `pending` 不冒充已启用。界面前台可见时每两秒刷新，状态不表示每条命令都命中镜像。检查 ABI `bd14aa62`、25 in use、0 rejected 和 AOT installs 变化。
- 锁定 `deps/ish` 为 `8a61cd5d3a6e226d6a56cfd556123b8658225f69`。原始 `jit_init` 在尝试映射和生成 stub 后才检查 AOT 环境变量，且依赖 PIC。`MM_FLAVOR=sideload ./deps/build_ish.sh` 仅在临时副本通过 `deps/sideload_jit.py` 校验原文件 SHA256 并插入映射前检查。不改 gitlink、不改翻译布局、不重录 AOT。必须和 Swift / ObjC 的 `MINIS_SIDELOAD` 同时使用，切换构建类型时重新生成依赖。CI 按 flavor 分缓存、检查 libish_emu 符号、原四目标 IPA 身份，再检查单目标包标记并排除旧策略。

## 真机验收与回退

1. 保留可工作的 V2 及其安装材料。先导出加密备份到 App 外并确认能读取预览；另行备份 Rootfs，勿假定 `.minisbak` 覆盖所有 Linux 文件。若包名、签名团队、数据归属或目标 App 不一致，停止，不要卸载重试。首次优先用独立测试设备或有权使用的另一套身份。相同身份安装通常覆盖旧版，不是并存。
2. 验证冷启动、设置、SOUL、旧会话/配置、Shell 两个入口，`head -n 6 /proc/ish/jit` 在分发签名且 AOJIT 默认开启时应为 AOT images only，不能出现 code region。分别验证旧 true／false、切换重启、前后台和授权消失后重新启动。确认 `/var/minis/shared/MMTest/check.txt` 与原环境一致；新容器本来没有该文件。
3. 选取 TXT、PDF、PNG、多选与取消；检查附件实际内容。创建测试备份并仅查看恢复预览。挂载测试文件夹，分别在系统文件和 Shell 写入、相互读取，冷启动不重新授权再读。不要对生产数据做恢复演练。
4. 验证 iCloud 设置不可启用、未注册 FileProvider 域，目录权限拒绝后不会误写其他位置。异常先保留现场与 .ips，不自动卸载或重置 Rootfs。若需要回退，先确认数据格式和签名身份，再考虑同身份重签 V2；回退不能保证无损。

回归（先初始化锁定子模块）：`python3 scripts/test_jit.py`、`(cd src/ios/MinisTests/Standalone && swift AOJITTests.swift)`、`python3 scripts/test_sideload.py`、`bash scripts/test_sideload_storage.sh`、`python3 scripts/bundle_identity_check.py`。模拟包与本地 Swift 不能替代 iOS SDK 编译、P12 验签和真机测试。
