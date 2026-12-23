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
    // [T-net-ios-phase2]
    case network
    // [T-ios-network-section]
    case tailscale
    case proxies
    case proxyDetail(proxyId: String)
    case containerDns
    // [T-mcp-oauth-deeplink]
    case mcpIntegrations
    case mcpServerDetail(serverId: String)
}

struct SettingsSheet: View {
    @Binding var showTerminal: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var deepLink = DeepLinkCoordinator.shared
    @State private var navPath = NavigationPath()
    @State private var showFeedbackDialog = false
    /// When opened via a specific `minis://settings/<subpage>` link (or home
    /// Tailscale/proxy badge), render that destination directly as the root of
    /// the NavigationStack so there is no Settings-home flash / double push,
    /// and tapping Back or swiping right dismisses straight back to the caller.
    @State private var directDestination: SettingsDestination?
    @State private var directLogsInitialTab: String

    @MainActor
    init(showTerminal: Binding<Bool>) {
        _showTerminal = showTerminal
        _directDestination = State(initialValue: Self.resolveInitialDirectDestination())
        _directLogsInitialTab = State(initialValue: DeepLinkCoordinator.shared.pendingLogsTab ?? "logs")
    }

    @MainActor
    static func hasDirectDeepLinkTarget() -> Bool {
        resolveInitialDirectDestination() != nil
    }

    @MainActor
    private static func resolveInitialDirectDestination() -> SettingsDestination? {
        let coord = DeepLinkCoordinator.shared
        if let pending = coord.pendingSettingsTarget {
            return destination(for: pending)
        }
        if coord.pendingEnvVarCreate != nil || coord.showEnvironmentVariables {
            return .environments
        }
        if coord.showPermissions {
            return .permissions
        }
        return nil
    }

    private static func destination(for target: SettingsDeepLinkTarget) -> SettingsDestination? {
        switch target {
        case .home: return nil
        case .providers: return .providers
        case .providerDetail(let id): return .providerDetail(instanceId: id)
        case .modelGroups: return .modelGroups
        case .modelGroupDetail(let id): return .modelGroupDetail(groupId: id)
        case .usage: return .usage
        case .skills: return .skills
        case .soul: return .soul
        case .tools: return .tools
        case .memory: return .memory
        case .storage: return .storage
        case .mountedFolders: return .mountedFolders
        case .sharedFolders: return .sharedFolders
        case .logs: return .logs
        case .appearance: return .appearance
        case .background: return .background
        case .about: return .about
        case .permissions: return .permissions
        case .environments: return .environments
        case .network: return .network
        case .tailscale: return .tailscale
        case .proxies: return .proxies
        case .proxyDetail(let id): return .proxyDetail(proxyId: id)
        case .containerDns: return .containerDns
        case .mcpIntegrations: return .mcpIntegrations
        case .mcpServerDetail(let id): return .mcpServerDetail(serverId: id)
        }
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            Group {
                if let directDestination {
                    directRootContent(for: directDestination)
                        .id(directDestination)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button {
                                    Haptics.impact(.light); dismiss()
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 16, weight: .semibold))
                                        .modifier(LiquidGlassNavBarIconChrome())
                                }
                                .accessibilityLabel(Text("Back"))
                            }
                        }
                } else {
                    settingsHomeList
                }
            }
            .navigationDestination(for: SettingsDestination.self) { dest in
                destinationView(for: dest)
            }
            .onAppear {
                guard directDestination == nil else {
                    consumeInitialDirectDeepLink()
                    return
                }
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
            .task {
                // Prewarm provider Keychain summaries and wallpaper preview tiles
                // off the main thread as soon as Settings opens so tapping
                // "Manage Providers" or "Appearance" pays zero main-thread IPC
                // or PNG pattern decoding on push.
                let store = ProviderConfigStore.shared
                ProviderRowCredentialCache.shared.prewarmAsync(
                    instances: store.instances,
                    revision: store.authRevision
                )
                TelegramWallpaperPreviewTile.prewarmVisiblePresets(isDark: colorScheme == .dark)
            }
        }
        .modifier(NagramSettingsChrome())
        .background {
            if UIDevice.current.userInterfaceIdiom == .phone {
                ChatSwipeBackInstaller(settingsStack: true)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        // [FEAT-261105-11] Mirrored in Arabic / Persian; a no-op otherwise.
        .settingsLayoutDirection()
        .appFontScale()
    }

    @ViewBuilder
    private func directRootContent(for dest: SettingsDestination) -> some View {
        if case .logs = dest {
            LogManagementView(initialTab: directLogsInitialTab)
        } else {
            destinationView(for: dest)
        }
    }

    @ViewBuilder
    private var settingsHomeList: some View {
        List {
                Section {
                    NavigationLink {
                        ProviderInstancesView()
                    } label: {
                        Label {
                            Text("Manage Providers")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "key.fill", color: .blue)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Providers"))

                    NavigationLink {
                        ModelGroupsView()
                    } label: {
                        Label {
                            Text("Model Groups")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "gearshape.fill", color: .blue)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Model Groups"))

                    NavigationLink {
                        UsageStatsView()
                    } label: {
                        Label {
                            Text("Token Usage")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "chart.line.uptrend.xyaxis", color: .blue)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Usage"))
                }

                Section {
                    NavigationLink(value: SettingsDestination.appearance) {
                        Label {
                            Text("Appearance")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "paintbrush.fill", color: .indigo)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Appearance"))
                }

                Section {
                    // [T-tools-granular-switches] First row: per-tool switches.
                    NavigationLink {
                        ToolsSettingsView()
                    } label: {
                        Label {
                            Text(AppLocalized("Agent Tools"))
                        } icon: {
                            NagramSettingsIconBadge(systemName: "wrench.and.screwdriver.fill", color: .indigo)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Agent Tools"))
                    // [T-sub-agents-v1] Directly under Agent Tools: the two pages
                    // are the tool surface (which tools exist) and the delegation
                    // surface (who runs a delegated task), so they read as a pair.
                    NavigationLink {
                        HelperSettingsView()
                    } label: {
                        Label {
                            Text(AppLocalized("Sub Agents"))
                        } icon: {
                            // [T-agent-icon] Same violet and glyph the agent block
                            // and tool sheet use in chat, so the settings row reads
                            // as the same feature.
                            NagramSettingsIconBadge(systemName: HelperAccent.glyph, color: HelperAccent.color, symbolSize: 13.5)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Sub Agents"))
                    NavigationLink {
                        SkillsManagementView()
                    } label: {
                        Label {
                            Text("Skills")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "puzzlepiece.extension.fill", color: .blue)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Skills"))
                    NavigationLink {
                        SoulSettingsView()
                    } label: {
                        Label {
                            Text("Soul")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "sparkles", color: .pink)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Soul"))
                    NavigationLink {
                        MemoryManagementView()
                    } label: {
                        Label {
                            Text("Memory")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "brain.head.profile", color: .purple)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Memory"))
                    NavigationLink {
                        MCPIntegrationsView()
                    } label: {
                        Label {
                            Text("MCP Integrations")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "square.stack.3d.up.fill", color: .teal)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("MCP Integrations"))
                    NavigationLink {
                        EnvironmentVariablesView()
                    } label: {
                        Label {
                            Text("Environment Variables")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "terminal.fill", color: .green)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Environment Variables"))
                }

                Section {
                    NavigationLink {
                        StorageManagementView()
                    } label: {
                        Label {
                            Text("Storage")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "archivebox.fill", color: .blue)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Storage"))
                    NavigationLink {
                        SharedFoldersSettingsView()
                    } label: {
                        Label {
                            Text("Shared Folders")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "folder.fill.badge.person.crop", color: .green)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Shared Folders"))
                    NavigationLink {
                        MountedFoldersSettingsView()
                    } label: {
                        Label {
                            // [FIX-261024-07] Red dot while a mount needs its
                            // folder re-selected (new device / restored backup).
                            HStack {
                                Text("Mount External Folders")
                                Spacer()
                                MountReauthorizationDot()
                            }
                        } icon: {
                            NagramSettingsIconBadge(systemName: "externaldrive.badge.plus", color: .orange)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Mount External Folders"))
                    #if !MINIS_SIDELOAD
                    if #available(iOS 17.0, *) {
                        NavigationLink {
                            // v2 is the default sync engine; legacy v1
                            // settings page is unreachable from here.
                            CloudSyncSettingsV2View()
                        } label: {
                            Label {
                                Text("iCloud Sync")
                            } icon: {
                                NagramSettingsIconBadge(systemName: "icloud.fill", color: .cyan)
                            }
                        }
                        .nagramPreseedNavTitle(AppLocalized("iCloud Sync"))
                    }
                    #endif
                    NavigationLink {
                        BackupAndRestoreView()
                    } label: {
                        Label {
                            // Not just "Backup": this screen is both halves of
                            // the feature, and on a new device restore is the
                            // only one the user is looking for.
                            Text("Backup & Restore")
                        } icon: {
                            // arrow.triangle.2.circlepath reads as a round trip
                            // rather than a one-way export.
                            NagramSettingsIconBadge(systemName: "arrow.triangle.2.circlepath", color: .indigo)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Backup & Restore"))
                }

                // [T-net-ios-phase2] Built-in Tailscale + proxies.
                // [T-ios-network-section] Its own section below Storage (it
                // was one "Network" row in Agent Runtime): routing, proxies,
                // Tailscale, and the Shell Container's DNS, which the Rootfs
                // Management page also keeps.
                Section {
                    NavigationLink(value: SettingsDestination.network) {
                        settingsRow("Network Routing", symbol: "network", color: .indigo)
                    }
                    .nagramPreseedNavTitle(AppLocalized("Network Routing"))
                    NavigationLink(value: SettingsDestination.proxies) {
                        settingsRow("Proxies", symbol: "arrow.triangle.branch", color: .orange)
                    }
                    .nagramPreseedNavTitle(AppLocalized("Proxies"))
                    NavigationLink(value: SettingsDestination.tailscale) {
                        settingsRow("Tailscale", symbol: "point.3.connected.trianglepath.dotted", color: .blue)
                    }
                    .nagramPreseedNavTitle(AppLocalized("Tailscale"))
                    NavigationLink(value: SettingsDestination.containerDns) {
                        settingsRow("Shell Container DNS", symbol: "server.rack", color: .teal)
                    }
                    .nagramPreseedNavTitle(AppLocalized("Shell Container DNS"))
                    // [FEAT-261019-10] minis-bonjour on/off (default on).
                    LocalDiscoveryToggle()
                }

                Section {
                    NavigationLink {
                        OffloadPermissionSettingsView()
                    } label: {
                        Label {
                            Text("Permissions")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "lock.shield.fill", color: .red)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Permissions"))
                    if BiometricAuth.isAvailable {
                        NavigationLink {
                            FaceIDProtectionSettingsView()
                        } label: {
                            Label {
                                Text("\(BiometricAuth.biometryDisplayName) Protection")
                            } icon: {
                                // Match SF Symbol to the device's actual sensor — Touch ID
                                // devices showed a Face ID glyph here before.
                                NagramSettingsIconBadge(systemName: BiometricAuth.biometryIconName, color: .teal, symbolSize: 16)
                            }
                        }
                        .nagramPreseedNavTitle(AppLocalized("\(BiometricAuth.biometryDisplayName) Protection"))
                    }
                }

                Section {
                    NavigationLink {
                        LogManagementView()
                    } label: {
                        Label {
                            Text("Logs")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "doc.text.fill", color: .gray)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("Logs"))
                }

                Section {
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label {
                            Text("About Minis")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "info", color: .indigo)
                        }
                    }
                    .nagramPreseedNavTitle(AppLocalized("About"))
                    Link(destination: URL(string: "https://openminis.github.io/privacy-policy.html")!) {
                        Label {
                            Text("Privacy Policy")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "hand.raised.fill", color: .teal)
                        }
                    }
                    Button {
                        showFeedbackDialog = true
                    } label: {
                        Label {
                            Text("Feedback")
                        } icon: {
                            NagramSettingsIconBadge(systemName: "bubble.left.and.bubble.right.fill", color: .indigo)
                        }
                    }
                    .foregroundStyle(.primary)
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
            .nagramSettingsTrailingBar {
                Button {
                    Haptics.impact(.light); dismiss()
                } label: {
                    Text("Done")
                        .modifier(LiquidGlassNavBarPillChrome())
                }
            }
    }

    @ViewBuilder
    private func destinationView(for dest: SettingsDestination) -> some View {
        switch dest {
                case .providers:
                    ProviderInstancesView()
                case .providerDetail(let id):
                    ProviderInstanceDetailView(instanceId: id)
                case .modelGroups:
                    ModelGroupsView()
                case .modelGroupDetail(let id):
                    ModelGroupDetailView(groupId: id)
                case .usage:
                    UsageStatsView()
                case .skills:
                    SkillsManagementView()
                case .soul:
                    SoulSettingsView()
                case .tools:
                    ToolsSettingsView()
                case .memory:
                    MemoryManagementView()
                case .storage:
                    StorageManagementView()
                case .mountedFolders:
                    MountedFoldersSettingsView()
                case .sharedFolders:
                    SharedFoldersSettingsView()
                case .logs:
                    // Pull a one-shot tab hint from the deep link router
                    // (e.g. `?tab=config-audit`). LogManagementView clears
                    // its local state independently; the published value
                    // here is consumed once and reset to nil.
                    LogManagementView(initialTab: deepLink.pendingLogsTab ?? "logs")
                        .onAppear { deepLink.pendingLogsTab = nil }
                case .appearance:
                    AppearanceSettingsView()
                case .appearanceAppIcon:
                    AppIconSettingsView()
                case .appearanceLanguage:
                    LanguageSettingsView()
                case .background:
                    EnhancedBackgroundSettingsView()
                case .about:
                    AboutView()
                case .environments:
                    EnvironmentVariablesView()
                case .network:
                    NetworkSettingsView(page: .routing)
                case .tailscale:
                    NetworkSettingsView(page: .tailscale)
                case .proxies:
                    NetworkSettingsView(page: .proxies)
                case .proxyDetail(let proxyId):
                    NetworkSettingsView(page: .proxies, initialEditProxyId: proxyId)
                case .containerDns:
                    ContainerDnsSettingsView()
                case .permissions:
                    OffloadPermissionSettingsView()
                // [T-mcp-oauth-deeplink] Detail = the list view told to open
                // the server's edit sheet on appear; a deleted/unknown server
                // just lands on the list (no crash, sensible fallback).
                case .mcpIntegrations:
                    MCPIntegrationsView()
                case .mcpServerDetail(let serverId):
                    MCPIntegrationsView(initialEditServerId: serverId)
        }
    }

    private func consumeInitialDirectDeepLink() {
        deepLink.pendingSettingsTarget = nil
        deepLink.pendingLogsTab = nil
        if deepLink.showEnvironmentVariables {
            deepLink.showEnvironmentVariables = false
        }
        if deepLink.showPermissions {
            deepLink.showPermissions = false
        }
    }

    /// A settings row: a title and a white symbol in a coloured circle, like
    /// every other row on this page.
    private func settingsRow(_ title: LocalizedStringKey, symbol: String, color: Color) -> some View {
        Label {
            Text(title)
        } icon: {
            NagramSettingsIconBadge(systemName: symbol, color: color)
        }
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
        if directDestination != nil {
            navPath = NavigationPath()
            if case .logs = target {
                directLogsInitialTab = deepLink.pendingLogsTab ?? "logs"
                deepLink.pendingLogsTab = nil
            }
            directDestination = Self.destination(for: target)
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
        case .network:
            navPath.append(SettingsDestination.network)
        case .tailscale:
            navPath.append(SettingsDestination.tailscale)
        case .proxies:
            navPath.append(SettingsDestination.proxies)
        case .proxyDetail(let id):
            navPath.append(SettingsDestination.proxyDetail(proxyId: id))
        case .containerDns:
            navPath.append(SettingsDestination.containerDns)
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
