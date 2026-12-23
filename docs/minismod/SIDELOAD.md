# MinisMod 原生侧载候选版

基线：`aa12243037c30893944b53769e6c01849a9174b3`。不把任何证书、描述文件、Team ID 或用户的固定包名提交到仓库。每次运行只产出一个版本。

## Build iOS (unsigned)

- `flavor=original`（默认）：原四个 target；仍需原签名与权限环境，原门禁保持不变。
- `flavor=sideload`：Swift 与 Objective-C 同时编译 `MINIS_SIDELOAD`。先对未签名的四目标构建运行原 IPA 身份检查，再仅在打包阶段剔除 PlugIns。输出 `MinisMod-Sideload-unsigned-<sha8>.ipa`。`MinisSideload=true` 是包标记，并非权限。
- 固定 App ID 推荐在 `sideload_bundle_id` 填写有权使用的应用标识（不含 Team ID 前缀），使后台任务前缀也一致。该字段可被仓库访问者看到，切勿填写秘密。留空为 `com.minismod`，可在本地签名前改包名，但也要同步 Info.plist 中 BGTaskSchedulerPermittedIdentifiers 的两个前缀。备份 UTI、OAuth URL scheme、数据目录保持协议常量，不做全局替换。不要与另一款 App 共用身份。
- 使用本地签名工具和匹配的 profile 重签主程序及所有内嵌框架；不要再注入 GroupFix、修改越狱依赖或移除描述文件。不要用原四目标巨魔脚本给此单目标包签名。确认实际 signed `application-identifier` 的后缀与 `CFBundleIdentifier` 完全一致，CodeDirectory ID、Team、设备、期限和权限均符合 profile。CI 不等于 P12 签名验证。

## 行为边界

主 App 单独持有 `Library/AppGroupFallback/group.com.minismod/`，沿用 V2 的 `MinisFileProvider` 与 `MinisConfig`。不尝试访问描述文件里的其他共享组。无小组件、分享扩展、自有 FileProvider；外部目录使用系统原位选择、scope 和 bookmark，区别于普通文件复制导入。禁用运行时 JIT，即使旧偏好为开也不启用；AOJIT 保留原默认开启与手动设置。关闭本构建的 iCloud 同步入口及引擎启动；不迁移或删除云端数据。非动态代码授权、外部文件夹权限仍由系统决定。

## 真机验收与回退

1. 保留可工作的 V2 及其安装材料。先导出加密备份到 App 外并确认能读取预览；另行备份 Rootfs，勿假定 `.minisbak` 覆盖所有 Linux 文件。若包名、签名团队、数据归属或目标 App 不一致，停止，不要卸载重试。首次优先用独立测试设备或有权使用的另一套身份。相同身份安装通常覆盖旧版，不是并存。
2. 验证冷启动、设置、SOUL、旧会话/配置、Shell 两个入口，`head -n 6 /proc/ish/jit` 应为 AOT images only。确认 `/var/minis/shared/MMTest/check.txt` 与原环境一致；新容器本来没有该文件。
3. 选取 TXT、PDF、PNG、多选与取消；检查附件实际内容。创建测试备份并仅查看恢复预览。挂载测试文件夹，分别在系统文件和 Shell 写入、相互读取，冷启动不重新授权再读。不要对生产数据做恢复演练。
4. 验证 iCloud 设置不可启用、未注册 FileProvider 域，目录权限拒绝后不会误写其他位置。异常先保留现场与 .ips，不自动卸载或重置 Rootfs。若需要回退，先确认数据格式和签名身份，再考虑同身份重签 V2；回退不能保证无损。

回归：`python3 scripts/test_sideload.py`、`bash scripts/test_sideload_storage.sh`、`python3 scripts/bundle_identity_check.py`。模拟包与本地 Swift 不能替代 iOS SDK 编译、P12 验签和真机测试。
