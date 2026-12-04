//
//  SettingsSheet.swift
//  Minis - home screen (session list, navigation, settings entry)
//
//  The settings screen presented from the home toolbar: its navigation
//  destinations and the top-level list linking to every settings page.
//
//  Map of the ContentView files: ContentView/ContentView.swift.
//

import SwiftUI

// MARK: - Settings Sheet
// [MOD ios16-nagram-sheet] 设置主界面已切换为 Nagram 风格 `NagramSheetScrollView` + `NagramGlassSection`
// （26pt 分组卡片、30×30pt 渐变图标徽章、52pt 行高、双缩进分割线、38pt 面板顶部圆角）。
// 公共卡片/圆角/顶栏雾幕参数统一定义在 `ContentView/Support/LiquidGlassSurface.swift`；
// 导航栈上的 `LiquidGlassSheetListBackground()` 负责让二级设置页继续透出磨砂玻璃底板。

enum SettingsDestination: Hashable {
    case providers
    case providerDetail(instanceId: String)
    case modelGroups
    case modelGroupDetail(groupId: String)
    case usage
    case skills
    // [T-ios-assistant-header-open-soul]
    case soul
    // [T-tools-master-switch]
    case tools
    case memory
    case storage
    case mountedFolders
    case sharedFolders
    case logs
    case appearance
    case appearanceAppIcon
    case appearanceLanguage
    case background
    case about
    case permissions
    case environments
    // [T-mcp-oauth-deeplink]
    case mcpIntegrations
    case mcpServerDetail(serverId: String)
}

struct SettingsSheet: View {
    @Binding var showTerminal: Bool
    @AppStorage("appearanceMode") private var appearanceMode: Int = 0
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var deepLink = DeepLinkCoordinator.shared
    @State private var navPath = NavigationPath()
    @State private var showFeedbackDialog = false

    var body: some View {
        NavigationStack(path: $navPath) {
            NagramSheetScrollView {
                NagramGlassSection(
                    header: "LLM Providers",
                    footer: "Configure which models the agent uses, manage API keys & OAuth for each provider, and create model groups for fallback or load balancing."
                ) {
                    NavigationLink {
                        ProviderInstancesView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Manage Providers", systemIcon: "key.fill", palette: .blue)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    NavigationLink {
                        ModelGroupsView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Model Groups", systemIcon: "square.grid.2x2.fill", palette: .violet)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    NavigationLink {
                        UsageStatsView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Token Usage", systemIcon: "chart.line.uptrend.xyaxis", palette: .purple)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())
                }

                NagramGlassSection(header: "Appearance") {
                    NavigationLink(value: SettingsDestination.appearance) {
                        NagramSettingsRowLabel("Appearance", systemIcon: "paintbrush.fill", palette: .lightBlue)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())
                }

                NagramGlassSection(header: "Agent Runtime") {
                    // [T-tools-granular-switches] First row: per-tool switches.
                    NavigationLink {
                        ToolsSettingsView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel(verbatim: AppLocalized("Agent Tools"), systemIcon: "wrench.and.screwdriver.fill", palette: .violet)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    // [T-sub-agents-v1] Directly under Agent Tools: the two pages
                    // are the tool surface (which tools exist) and the delegation
                    // surface (who runs a delegated task), so they read as a pair.
                    NavigationLink {
                        HelperSettingsView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        // [T-agent-icon] Same violet and glyph the agent block
                        // and tool sheet use in chat, so the settings row reads
                        // as the same feature.
                        NagramSettingsRowLabel(verbatim: AppLocalized("Sub Agents"), systemIcon: HelperAccent.glyph, palette: .custom(HelperAccent.color))
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    NavigationLink {
                        SkillsManagementView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Skills", systemIcon: "puzzlepiece.extension.fill", palette: .blue)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    NavigationLink {
                        SoulSettingsView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Soul", systemIcon: "sparkles", palette: .pink)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    NavigationLink {
                        MemoryManagementView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Memory", systemIcon: "brain.head.profile", palette: .purple)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    NavigationLink {
                        MCPIntegrationsView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("MCP Integrations", systemIcon: "square.stack.3d.up.fill", palette: .teal)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    NavigationLink {
                        EnvironmentVariablesView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Environment Variables", systemIcon: "terminal.fill", palette: .green)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())
                }

                NagramGlassSection(header: "Storage") {
                    NavigationLink {
                        StorageManagementView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Storage", systemIcon: "archivebox.fill", palette: .blue)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    NavigationLink {
                        SharedFoldersSettingsView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Shared Folders", systemIcon: "folder.fill.badge.person.crop", palette: .green)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    NavigationLink {
                        MountedFoldersSettingsView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Mount External Folders", systemIcon: "externaldrive.badge.plus", palette: .orange)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    if #available(iOS 17.0, *) {
                        NagramSettingsDivider()

                        NavigationLink {
                            // v2 is the default sync engine; legacy v1
                            // settings page is unreachable from here.
                            CloudSyncSettingsV2View()
                                .modifier(LiquidGlassNavBackButton())
                        } label: {
                            NagramSettingsRowLabel("iCloud Sync", systemIcon: "icloud.fill", palette: .lightBlue)
                        }
                        .buttonStyle(NagramSettingsRowButtonStyle())
                    }

                    NagramSettingsDivider()

                    NavigationLink {
                        BackupAndRestoreView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        // Not just "Backup": this screen is both halves of
                        // the feature, and on a new device restore is the
                        // only one the user is looking for.
                        NagramSettingsRowLabel("Backup & Restore", systemIcon: "arrow.triangle.2.circlepath", palette: .violet)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())
                }

                NagramGlassSection(header: "Permissions") {
                    NavigationLink {
                        OffloadPermissionSettingsView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Permissions", systemIcon: "lock.shield.fill", palette: .red)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    if BiometricAuth.isAvailable {
                        NagramSettingsDivider()

                        NavigationLink {
                            FaceIDProtectionSettingsView()
                                .modifier(LiquidGlassNavBackButton())
                        } label: {
                            // Match SF Symbol to the device's actual sensor — Touch ID
                            // devices showed a Face ID glyph here before.
                            NagramSettingsRowLabel("\(BiometricAuth.biometryDisplayName) Protection", systemIcon: BiometricAuth.biometryIconName, palette: .teal)
                        }
                        .buttonStyle(NagramSettingsRowButtonStyle())
                    }
                }

                NagramGlassSection(header: "Logs") {
                    NavigationLink {
                        LogManagementView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("Logs", systemIcon: "doc.text.fill", palette: .gray)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())
                }

                NagramGlassSection(header: "About") {
                    NavigationLink {
                        AboutView()
                            .modifier(LiquidGlassNavBackButton())
                    } label: {
                        NagramSettingsRowLabel("About Minis", systemIcon: "info.circle.fill", palette: .violet)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    Button {
                        if let url = URL(string: "https://openminis.github.io/privacy-policy.html") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        NagramSettingsRowLabel("Privacy Policy", systemIcon: "hand.raised.fill", palette: .teal)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())

                    NagramSettingsDivider()

                    Button {
                        showFeedbackDialog = true
                    } label: {
                        NagramSettingsRowLabel("Feedback", systemIcon: "bubble.left.and.bubble.right.fill", palette: .blue)
                    }
                    .buttonStyle(NagramSettingsRowButtonStyle())
                    .confirmationDialog("Feedback", isPresented: $showFeedbackDialog, titleVisibility: .visible) {
                        Button("Report a Bug (GitHub)") {
                            if let url = Self.makeBugReportURL() { UIApplication.shared.open(url) }
                        }
                        Button("Feedback (Telegram)") {
                            if let url = URL(string: "https://t.me/+2NzhOJuzRyI1YmM1") { UIApplication.shared.open(url) }
                        }
                        Button("Feedback (Email)") {
                            if let url = Self.makeFeedbackEmailURL() { UIApplication.shared.open(url) }
                        }
                        Button("Cancel", role: .cancel) {}
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Done")
                            .modifier(LiquidGlassNavBarPillChrome(sheetEdge: .trailing))
                    }
                }
            }
            .navigationDestination(for: SettingsDestination.self) { dest in
                switch dest {
                case .providers:
                    ProviderInstancesView()
                        .modifier(LiquidGlassNavBackButton())
                case .providerDetail(let id):
                    ProviderInstanceDetailView(instanceId: id)
                        .modifier(LiquidGlassNavBackButton())
                case .modelGroups:
                    ModelGroupsView()
                        .modifier(LiquidGlassNavBackButton())
                case .modelGroupDetail(let id):
                    ModelGroupDetailView(groupId: id)
                        .modifier(LiquidGlassNavBackButton())
                case .usage:
                    UsageStatsView()
                        .modifier(LiquidGlassNavBackButton())
                case .skills:
                    SkillsManagementView()
                        .modifier(LiquidGlassNavBackButton())
                case .soul:
                    SoulSettingsView()
                        .modifier(LiquidGlassNavBackButton())
                case .tools:
                    ToolsSettingsView()
                        .modifier(LiquidGlassNavBackButton())
                case .memory:
                    MemoryManagementView()
                        .modifier(LiquidGlassNavBackButton())
                case .storage:
                    StorageManagementView()
                        .modifier(LiquidGlassNavBackButton())
                case .mountedFolders:
                    MountedFoldersSettingsView()
                        .modifier(LiquidGlassNavBackButton())
                case .sharedFolders:
                    SharedFoldersSettingsView()
                        .modifier(LiquidGlassNavBackButton())
                case .logs:
                    // Pull a one-shot tab hint from the deep link router
                    // (e.g. `?tab=config-audit`). LogManagementView clears
                    // its local state independently; the published value
                    // here is consumed once and reset to nil.
                    LogManagementView(initialTab: deepLink.pendingLogsTab ?? "logs")
                        .onAppear { deepLink.pendingLogsTab = nil }
                        .modifier(LiquidGlassNavBackButton())
                case .appearance:
                    // Appearance has horizontal sliders & wallpaper strip guarded by
                    // `InteractivePopGestureDisabler()`, so do not re-enable edge pop here.
                    AppearanceSettingsView()
                        .modifier(LiquidGlassNavBackButton(restoresInteractivePop: false))
                case .appearanceAppIcon:
                    AppIconSettingsView()
                        .modifier(LiquidGlassNavBackButton())
                case .appearanceLanguage:
                    LanguageSettingsView()
                        .modifier(LiquidGlassNavBackButton())
                case .background:
                    EnhancedBackgroundSettingsView()
                        .modifier(LiquidGlassNavBackButton())
                case .about:
                    AboutView()
                        .modifier(LiquidGlassNavBackButton())
                case .environments:
                    EnvironmentVariablesView()
                        .modifier(LiquidGlassNavBackButton())
                case .permissions:
                    OffloadPermissionSettingsView()
                        .modifier(LiquidGlassNavBackButton())
                // [T-mcp-oauth-deeplink] Detail = the list view told to open
                // the server's edit sheet on appear; a deleted/unknown server
                // just lands on the list (no crash, sensible fallback).
                case .mcpIntegrations:
                    MCPIntegrationsView()
                        .modifier(LiquidGlassNavBackButton())
                case .mcpServerDetail(let serverId):
                    MCPIntegrationsView(initialEditServerId: serverId)
                        .modifier(LiquidGlassNavBackButton())
                }
            }
            .onAppear {
                applyPendingDeepLink()
                // Legacy flags — kept so older call sites keep working.
                if deepLink.showEnvironmentVariables {
                    navPath.append(SettingsDestination.environments)
                    deepLink.showEnvironmentVariables = false
                }
                if deepLink.showPermissions {
                    navPath.append(SettingsDestination.permissions)
                    deepLink.showPermissions = false
                }
                // Restore the user's location after a language-change rebuild.
                // AppearanceSettingsView's language picker writes this flag
                // right before flipping `appLanguage`, knowing the root
                // `.id(appLanguage)` will tear the whole tree down. ContentView
                // re-opens the sheet on re-mount; here we push back to the
                // destination so the user lands where they were, now rendered
                // in the new language.
                if let dest = UserDefaults.standard.string(forKey: "pendingSettingsReopen") {
                    UserDefaults.standard.removeObject(forKey: "pendingSettingsReopen")
                    switch dest {
                    case "appearance":
                        navPath.append(SettingsDestination.appearance)
                    case "appearance-language":
                        navPath.append(SettingsDestination.appearance)
                        navPath.append(SettingsDestination.appearanceLanguage)
                    default:
                        break
                    }
                }
            }
            .onChange(of: deepLink.pendingSettingsTarget) { _ in
                applyPendingDeepLink()
            }
        }
        .modifier(LiquidGlassSheetListBackground())
        .modifier(LiquidGlassSheetChrome())
        .preferredColorScheme(appearanceMode == 1 ? .light : appearanceMode == 2 ? .dark : nil)
        .appFontScale()
    }

    /// Translate `DeepLinkCoordinator.pendingSettingsTarget` into a
    /// NavigationStack push and clear the pending value. Called from
    /// `onAppear` (cold-start deep link) and `onChange` (deep link
    /// arriving while the sheet is already open).
    ///
    /// `.environments` keeps its existing prefill semantics — the
    /// environments view consumes `pendingEnvVarCreate` separately on
    /// appear, so we only have to navigate here.
    private func applyPendingDeepLink() {
        guard let target = deepLink.pendingSettingsTarget else { return }
        if target == .environments, deepLink.environmentDestinationVisible {
            // The destination observes request IDs itself. Do not tear down an
            // already visible editor/navigation destination on a repeated link.
            deepLink.pendingSettingsTarget = nil
            return
        }
        // Reset path so deep links are predictable: a deep link always
        // lands on the requested destination as the only stack entry,
        // not on top of whatever the user was browsing earlier.
        navPath = NavigationPath()
        switch target {
        case .home:
            break // already at Settings root
        case .providers:
            navPath.append(SettingsDestination.providers)
        case .providerDetail(let id):
            navPath.append(SettingsDestination.providers)
            navPath.append(SettingsDestination.providerDetail(instanceId: id))
        case .modelGroups:
            navPath.append(SettingsDestination.modelGroups)
        case .modelGroupDetail(let id):
            navPath.append(SettingsDestination.modelGroups)
            navPath.append(SettingsDestination.modelGroupDetail(groupId: id))
        case .usage:
            navPath.append(SettingsDestination.usage)
        case .skills:
            navPath.append(SettingsDestination.skills)
        case .soul:
            navPath.append(SettingsDestination.soul)
        case .tools:
            navPath.append(SettingsDestination.tools)
        case .memory:
            navPath.append(SettingsDestination.memory)
        case .storage:
            navPath.append(SettingsDestination.storage)
        case .mountedFolders:
            navPath.append(SettingsDestination.mountedFolders)
        case .sharedFolders:
            navPath.append(SettingsDestination.sharedFolders)
        case .logs:
            navPath.append(SettingsDestination.logs)
        case .appearance:
            navPath.append(SettingsDestination.appearance)
        case .background:
            navPath.append(SettingsDestination.background)
        case .about:
            navPath.append(SettingsDestination.about)
        case .permissions:
            navPath.append(SettingsDestination.permissions)
        case .environments:
            navPath.append(SettingsDestination.environments)
        case .mcpIntegrations:
            navPath.append(SettingsDestination.mcpIntegrations)
        case .mcpServerDetail(let id):
            navPath.append(SettingsDestination.mcpServerDetail(serverId: id))
        }
        deepLink.pendingSettingsTarget = nil
    }

    /// Compose the feedback mailto URL with a prefilled body that includes
    /// app version, iOS version, and a machine identifier, plus a prompt
    /// asking the user to attach a screenshot manually (mailto:// can't
    /// auto-attach). Using URLComponents so the subject and body go through
    /// proper URL encoding without hand-rolling addingPercentEncoding calls.
    fileprivate static func makeFeedbackEmailURL() -> URL? {
        let bundle = Bundle.main
        let appVersion = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let iosVersion = UIDevice.current.systemVersion
        let device = machineIdentifier()

        let body = """
        Please describe your feedback:


        ---
        App Version: \(appVersion) (\(build))
        iOS Version: \(iosVersion)
        Device: \(device)

        Screenshot (optional): Please attach a screenshot if relevant.
        """

        var components = URLComponents()
        components.scheme = "mailto"
        components.path = "dev@openminis.app"
        components.queryItems = [
            URLQueryItem(name: "subject", value: "Minis Feedback"),
            URLQueryItem(name: "body", value: body),
        ]
        return components.url
    }

    /// Build the GitHub Issue URL with a bilingual bug-report template
    /// pre-filled with platform / OS / app / device info. SwiftUI `Link`
    /// hands the URL to UIApplication.shared.open, which routes to Safari.
    fileprivate static func makeBugReportURL() -> URL? {
        let bundle = Bundle.main
        let appVersion = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let iosVersion = UIDevice.current.systemVersion
        let device = machineIdentifier()

        let body = """
        ## 📝 Problem Summary

        <!-- Briefly describe the issue you encountered -->


        ## 📱 Basic Information

        | Field | Value |
        |-------|-------|
        | Platform | iOS |
        | OS Version | iOS \(iosVersion) |
        | Minis Version | \(appVersion) (build \(build)) |
        | Device Model | \(device) |

        ## 🔁 Steps to Reproduce

        1.
        2.
        3.

        ## ❌ Error Details

        ```
        paste error here
        ```

        ## ✅ Expected Behavior



        ## 🗂️ Additional Information

        """

        var components = URLComponents(string: "https://github.com/OpenMinis/OpenMinis/issues/new")
        components?.queryItems = [
            URLQueryItem(name: "template", value: "bug_report.md"),
            URLQueryItem(name: "title", value: "[Bug] "),
            URLQueryItem(name: "body", value: body),
        ]
        return components?.url
    }

    /// Returns the hardware model identifier, e.g. "iPhone16,2".
    /// `UIDevice.current.model` returns the generic "iPhone" / "iPad" and
    /// isn't useful in a bug report, so we fall back to utsname.
    private static func machineIdentifier() -> String {
        var sys = utsname()
        uname(&sys)
        let id = withUnsafePointer(to: &sys.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) {
                String(cString: $0)
            }
        }
        return id.isEmpty ? UIDevice.current.model : id
    }
}

#Preview {
    ContentView()
}
