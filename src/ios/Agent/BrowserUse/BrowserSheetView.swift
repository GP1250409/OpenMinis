import SwiftUI
import WebKit

/// Sheet view for observing the browser's live WKWebView(s) via a tab pool.
struct BrowserSheetView: View {
    @ObservedObject var pool: BrowserTabPool
    var isAgentBusy: Bool = false
    var onTakeover: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var addressText: String = ""
    @State private var showHistory = false
    @State private var isFullscreen = false
    @State private var isEditingReaderAddress = false
    @State private var readerPanel: ReaderPanel?
    @State private var invalidReaderAddress = false
    @FocusState private var addressFocused: Bool
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var legacyGlassEnabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var manager: BrowserUseManager? { pool.activeManager }

    private var usesFloatingChrome: Bool {
        if #available(iOS 26.0, *) { return true }
        return legacyGlassEnabled
    }

    private var readerBusy: Bool { isAgentBusy || pool.isAgentBrowsing }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !usesFloatingChrome && !isFullscreen {
                    // Tab bar
                    tabBar
                        .allowsHitTesting(!isAgentBusy)

                    // URL bar
                    HStack(spacing: 8) {
                        BrowserAddressBarIcon(isLoading: manager?.isLoading ?? false)

                        TextField("Search or enter URL", text: $addressText)
                            .font(.system(size: 13, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .submitLabel(.go)
                            .focused($addressFocused)
                            .disabled(isAgentBusy)
                            .onSubmit {
                                let trimmed = addressText.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !trimmed.isEmpty else { return }
                                pool.touchActivity()
                                manager?.loadURL(trimmed)
                            }

                        if manager?.isLoading ?? false {
                            Button { manager?.webView.stopLoading() } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            .transition(.identity)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(UIColor.secondarySystemBackground))
                    .allowsHitTesting(!isAgentBusy)
                }

                // Live webview + agent overlay
                ZStack {
                    if let manager {
                        BrowserWebView(manager: manager, usesReaderPadding: usesFloatingChrome && !readerBusy)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .id(ObjectIdentifier(manager.webView))
                        // [T-ios-webview-error-ui] Safari-style error overlay for
                        // agent/manual navigation failures (blank page otherwise).
                        BrowserLoadErrorOverlay(manager: manager)
                    } else {
                        Color(UIColor.systemBackground)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if usesFloatingChrome ? readerBusy : isAgentBusy {
                        AgentBrowsingOverlay(onTakeover: onTakeover)
                            .transition(.opacity)
                    }

                    // Keep the original full-screen exit for the glass-off layout.
                    if !usesFloatingChrome && isFullscreen {
                        VStack {
                            HStack {
                                Spacer()
                                Button {
                                    withAnimation(.easeInOut(duration: 0.25)) { isFullscreen = false }
                                } label: {
                                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(.white)
                                        .padding(8)
                                        .background(Circle().fill(Color.black.opacity(0.5)))
                                }
                                .padding(.trailing, 12)
                                .padding(.top, 8)
                            }
                            Spacer()
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: isAgentBusy)
                .overlay {
                    if usesFloatingChrome {
                        AnyView(readerControls)
                    }
                }

                // Download progress banner — visible in both normal and
                // fullscreen modes so an in-flight download is never silent.
                if let manager {
                    BrowserDownloadBanner(manager: manager)
                }

                if !usesFloatingChrome && !isFullscreen {
                    // Separator
                    Divider()

                    // Bottom navigation toolbar
                    HStack(spacing: 0) {
                        Button { pool.touchActivity(); manager?.goBack() } label: {
                            Image(systemName: "chevron.left")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(isAgentBusy || !(manager?.canGoBack ?? false))

                        Button { pool.touchActivity(); manager?.goForward() } label: {
                            Image(systemName: "chevron.right")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(isAgentBusy || !(manager?.canGoForward ?? false))

                        if manager?.isLoading ?? false {
                            Button { pool.touchActivity(); manager?.stopLoading() } label: {
                                Image(systemName: "xmark")
                                    .frame(maxWidth: .infinity)
                            }
                            .disabled(isAgentBusy)
                            .transition(.identity)
                        } else {
                            Button { pool.touchActivity(); manager?.reload() } label: {
                                Image(systemName: "arrow.clockwise")
                                    .frame(maxWidth: .infinity)
                            }
                            .transition(.identity)
                            .disabled(isAgentBusy)
                        }

                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) { isFullscreen = true }
                        } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(isAgentBusy)
                    }
                    .font(.system(size: 18))
                    .padding(.vertical, 10)
                    .background(Color(UIColor.secondarySystemBackground))
                    .allowsHitTesting(!isAgentBusy)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 5) {
                        // The selected tab's own profile - what the page on
                        // screen was loaded with - not the global default,
                        // which only says what the NEXT tab will get.
                        Image(systemName: UserAgentProfile.panelProfile(
                            activeTab: pool.activeManager?.currentProfile,
                            globalDefault: pool.userAgentProfile).icon)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Text(navigationTitle)
                            .font(.headline)
                            .lineLimit(1)
                    }
                }
            }
            .toolbar(usesFloatingChrome || isFullscreen ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 8) {
                        Button {
                            _ = pool.newTab()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .medium))
                                .modifier(LiquidGlassNavBarIconChrome())
                        }
                        .disabled(isAgentBusy || pool.tabs.count >= BrowserTabPool.maxTabs)

                        Button {
                            showHistory = true
                        } label: {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 15, weight: .medium))
                                .modifier(LiquidGlassNavBarIconChrome())
                        }
                        .disabled(isAgentBusy)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Text("Done")
                            .modifier(LiquidGlassNavBarPillChrome())
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button { addressFocused = false } label: {
                        Image(systemName: "keyboard.chevron.compact.down")
                    }
                }
            }
            .sheet(isPresented: $showHistory) {
                BrowserHistoryView(historyStore: BrowserHistoryStore.shared) { url in
                    guard !usesFloatingChrome || !readerBusy else { return }
                    // Ensure a tab exists, then navigate
                    if pool.tabs.isEmpty {
                        pool.ensureTabForUI()
                    }
                    manager?.loadURL(url)
                }
            }
            .sheet(item: $readerPanel) { panel in
                switch panel {
                case .tabs:
                    readerTabsSheet
                case .share(let url):
                    MinisShareSheet(url: url)
                }
            }
            .onChange(of: readerBusy) { busy in
                if busy { dismissReaderAddress() }
            }
            .onChange(of: usesFloatingChrome) { _ in
                dismissReaderAddress()
                isFullscreen = false
            }
            .onAppear {
                // Ensure at least one tab exists when opened manually
                if pool.tabs.isEmpty {
                    pool.ensureTabForUI()
                }
                addressText = manager?.currentURL ?? ""
            }
            .onDisappear {
                // The sheet stretched each tab's offscreen WKWebView to the
                // sheet width (~620pt), reflowing the page's CSS viewport away
                // from the configured size. Restore every tab's frame + force
                // a reflow so subsequent agent screenshots capture the page at
                // its intended viewport (e.g. 390) instead of a 620-wide
                // layout squeezed into a 390 rect.
                // (T-ios-browser-sheet-viewport-pollution)
                for tab in pool.tabs {
                    tab.manager.restoreViewportFrame()
                }
            }
            .onChange(of: manager?.currentURL) { newURL in
                if !addressFocused {
                    addressText = newURL ?? ""
                }
            }
            .onChange(of: pool.selectedTabId) { _ in
                addressText = manager?.currentURL ?? ""
            }
        }
    }

    private var readerControls: some View {
        VStack(spacing: 0) {
            if !isFullscreen {
                if let manager {
                    BrowserReaderObservedHeader(manager: manager) { activeManager in
                        readerHeader(url: activeManager.currentURL)
                    }
                } else {
                    readerHeader(url: nil)
                }
                if isEditingReaderAddress {
                    readerAddressEditor
                }
            }
            Spacer(minLength: 0)
            if isFullscreen {
                Button {
                    setReaderFullscreen(false)
                } label: {
                    Label("Exit Fullscreen", systemImage: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 16)
                        .frame(height: BrowserReaderChrome.controlSize)
                        .contentShape(Rectangle())
                        .modifier(LiquidGlassFloatingSurface(shape: Capsule(), fallbackMaterial: .regularMaterial))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("readerExitFullscreen")
            } else if !isEditingReaderAddress, let manager {
                BrowserReaderBottomBar(manager: manager, disabled: readerBusy, touchActivity: pool.touchActivity) { url in
                    guard !readerBusy else { return }
                    readerPanel = .share(url)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, BrowserReaderChrome.topPadding)
        .padding(.bottom, BrowserReaderChrome.bottomPadding)
    }

    private func readerHeader(url: String?) -> some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                BrowserReaderCircleIcon(symbol: "xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close"))

            Button {
                guard !readerBusy, let manager else { return }
                if isEditingReaderAddress {
                    dismissReaderAddress()
                } else {
                    addressText = manager.currentURL
                    invalidReaderAddress = false
                    isEditingReaderAddress = true
                }
            } label: {
                Text(verbatim: BrowserReaderChrome.domain(for: url) ?? AppLocalized("Browser"))
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: BrowserReaderChrome.controlSize)
                    .contentShape(Rectangle())
                    .modifier(LiquidGlassFloatingSurface(shape: Capsule(), fallbackMaterial: .regularMaterial))
            }
            .buttonStyle(.plain)
            .disabled(readerBusy || manager == nil)
            .accessibilityHint(Text("Search or enter URL"))
            .accessibilityIdentifier("readerAddressCapsule")

            readerMoreMenu
        }
        .foregroundStyle(.primary)
    }

    @ViewBuilder
    private var readerMoreMenu: some View {
        if #available(iOS 26.0, *) {
            Menu {
                Button { newReaderTab() } label: { Label("New Tab", systemImage: "plus") }
                    .disabled(pool.tabs.count >= BrowserTabPool.maxTabs)
                Button { showReaderTabs() } label: { Label("Tabs", systemImage: "square.on.square") }
                Button { openReaderHistory() } label: { Label("History", systemImage: "clock.arrow.circlepath") }
                Divider()
                Button { enterReaderFullscreen() } label: {
                    Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
                }
            } label: {
                BrowserReaderCircleIcon(symbol: "ellipsis")
                    .accessibilityLabel(Text("More options"))
            }
            .buttonStyle(.plain)
            .disabled(readerBusy)
        } else {
            LiquidGlassAnchorMenuButton(buildSections: readerMenuSections) {
                BrowserReaderCircleIcon(symbol: "ellipsis")
            }
            .buttonStyle(.plain)
            .disabled(readerBusy)
            .accessibilityLabel(Text("More options"))
        }
    }

    private func readerMenuSections() -> [LiquidGlassMenuSection] {
        [
            LiquidGlassMenuSection(items: [
                LiquidGlassMenuItem(title: AppLocalized("New Tab"), systemImage: "plus",
                                    isDisabled: pool.tabs.count >= BrowserTabPool.maxTabs, action: newReaderTab),
                LiquidGlassMenuItem(title: AppLocalized("Tabs"), systemImage: "square.on.square", action: showReaderTabs),
                LiquidGlassMenuItem(title: AppLocalized("History"), systemImage: "clock.arrow.circlepath", action: openReaderHistory)
            ]),
            LiquidGlassMenuSection(items: [
                LiquidGlassMenuItem(title: AppLocalized("Fullscreen"), systemImage: "arrow.up.left.and.arrow.down.right",
                                    action: enterReaderFullscreen)
            ])
        ]
    }

    private var readerAddressEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                BrowserAddressBarIcon(isLoading: pool.isBrowserLoading)
                TextField("Search or enter URL", text: $addressText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .focused($addressFocused)
                    .onSubmit(submitReaderAddress)
                    .onChange(of: addressText) { _ in invalidReaderAddress = false }
                Button("Cancel", action: dismissReaderAddress)
                    .font(.system(size: 14, weight: .medium))
                    .frame(minHeight: BrowserReaderChrome.controlSize)
            }
            if invalidReaderAddress {
                Text("Enter a valid web address")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .modifier(LiquidGlassFloatingSurface(shape: RoundedRectangle(cornerRadius: 20), fallbackMaterial: .regularMaterial,
                                             interactiveOnModernOS: false))
        .padding(.top, 8)
        .task { @MainActor in
            await Task.yield()
            if !Task.isCancelled, isEditingReaderAddress, !readerBusy { addressFocused = true }
        }
    }

    private var readerTabsSheet: some View {
        NavigationStack {
            List {
                ForEach(pool.tabs) { tab in
                    HStack(spacing: 12) {
                        Button {
                            guard !readerBusy, pool.tabs.contains(where: { $0.id == tab.id }) else { return }
                            pool.selectedTabId = tab.id
                            pool.touchActivity()
                            readerPanel = nil
                        } label: {
                            HStack {
                                Text(verbatim: tabLabel(for: tab)).lineLimit(1)
                                Spacer(minLength: 8)
                                if tab.id == pool.selectedTabId {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .frame(minHeight: BrowserReaderChrome.controlSize)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(tab.id == pool.selectedTabId ? .isSelected : [])
                        Button {
                            guard !readerBusy else { return }
                            _ = pool.closeTab(id: tab.id)
                        } label: {
                            Image(systemName: "xmark")
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Close Tab"))
                    }
                    .disabled(readerBusy)
                }
            }
            .modifier(LiquidGlassSheetListBackground())
            .navigationTitle("Tabs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { readerPanel = nil } label: {
                        Text("Done").modifier(LiquidGlassNavBarPillChrome())
                    }
                }
            }
        }
        .modifier(LiquidGlassSheetChrome())
        .presentationDetents([.medium, .large])
    }

    private func dismissReaderAddress() {
        guard isEditingReaderAddress else { return }
        addressFocused = false
        isEditingReaderAddress = false
        invalidReaderAddress = false
        addressText = manager?.currentURL ?? ""
    }

    private func submitReaderAddress() {
        guard !readerBusy, let manager else { return }
        guard !addressText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard let url = BrowserReaderChrome.destination(for: addressText) else {
            invalidReaderAddress = true
            return
        }
        dismissReaderAddress()
        pool.touchActivity()
        manager.loadURL(url.absoluteString)
    }

    private func newReaderTab() {
        guard !readerBusy, pool.tabs.count < BrowserTabPool.maxTabs else { return }
        dismissReaderAddress()
        _ = pool.newTab()
        if let manager = pool.activeManager {
            addressText = manager.currentURL
            isEditingReaderAddress = true
        }
    }

    private func showReaderTabs() {
        guard !readerBusy else { return }
        dismissReaderAddress()
        readerPanel = .tabs
    }

    private func openReaderHistory() {
        guard !readerBusy else { return }
        dismissReaderAddress()
        showHistory = true
    }

    private func enterReaderFullscreen() {
        guard !readerBusy else { return }
        dismissReaderAddress()
        setReaderFullscreen(true)
    }

    private func setReaderFullscreen(_ enabled: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { isFullscreen = enabled }
    }

    private enum ReaderPanel: Identifiable {
        case tabs
        case share(URL)

        var id: String {
            switch self {
            case .tabs: return "tabs"
            case .share(let url): return "share:" + url.absoluteString
            }
        }
    }

    private var navigationTitle: String {
        let title = manager?.pageTitle ?? ""
        return title.isEmpty ? "Browser" : title
    }

    // MARK: - Tab Bar

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(pool.tabs) { tab in
                    tabButton(for: tab)
                }

                // Tab count badge
                Text("\(pool.tabs.count)/\(BrowserTabPool.maxTabs)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(Color(UIColor.tertiarySystemBackground))
    }

    private func tabButton(for tab: BrowserTabPool.Tab) -> some View {
        let isSelected = tab.id == pool.selectedTabId
        return Button {
            pool.selectedTabId = tab.id
        } label: {
            HStack(spacing: 4) {
                Text(tabLabel(for: tab))
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .frame(maxWidth: 120)

                if !isAgentBusy {
                    Button {
                        _ = pool.closeTab(id: tab.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(isSelected ? Color.accentColor.opacity(0.15) : Color(UIColor.systemGray5))
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(isSelected ? Color.accentColor.opacity(0.4) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func tabLabel(for tab: BrowserTabPool.Tab) -> String {
        let title = tab.manager.pageTitle
        if !title.isEmpty { return String(title.prefix(20)) }
        let url = tab.manager.currentURL
        if !url.isEmpty { return String(url.prefix(20)) }
        return "Tab \(tab.id)"
    }
}

// MARK: - Reader chrome

private struct BrowserReaderObservedHeader<Content: View>: View {
    @ObservedObject var manager: BrowserUseManager
    @ViewBuilder let content: (BrowserUseManager) -> Content

    var body: some View { content(manager) }
}

private struct BrowserReaderCircleIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .frame(width: BrowserReaderChrome.controlSize, height: BrowserReaderChrome.controlSize)
            .contentShape(Rectangle())
            .modifier(LiquidGlassFloatingSurface(shape: Circle(), fallbackMaterial: .regularMaterial))
    }
}

private struct BrowserReaderBottomBar: View {
    @ObservedObject var manager: BrowserUseManager
    let disabled: Bool
    let touchActivity: () -> Void
    let onShare: (URL) -> Void

    var body: some View {
        let shareURL = BrowserReaderChrome.webURL(manager.currentURL)
        HStack(spacing: 0) {
            item("chevron.left", "Back", unavailable: !manager.canGoBack) {
                touchActivity()
                manager.goBack()
            }
            item("chevron.right", "Forward", unavailable: !manager.canGoForward) {
                touchActivity()
                manager.goForward()
            }
            item("square.and.arrow.up", "Share", unavailable: shareURL == nil) {
                if let shareURL { onShare(shareURL) }
            }
            item(manager.isLoading ? "xmark" : "arrow.clockwise", manager.isLoading ? "Stop" : "Reload") {
                touchActivity()
                if manager.isLoading { manager.stopLoading() } else { manager.reload() }
            }
        }
        .frame(maxWidth: 360)
        .background {
            Color.clear.modifier(LiquidGlassFloatingSurface(shape: Capsule(), fallbackMaterial: .regularMaterial,
                                                             interactiveOnModernOS: false))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .disabled(disabled)
        .accessibilityIdentifier("readerBottomBar")
    }

    private func item(_ symbol: String, _ label: LocalizedStringKey, unavailable: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button {
            guard !disabled, !unavailable else { return }
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(height: BrowserReaderChrome.toolbarHeight)
                .contentShape(Rectangle())
                .foregroundStyle(disabled || unavailable ? Color.secondary : Color.primary)
        }
        .buttonStyle(.plain)
        .disabled(unavailable)
        .accessibilityLabel(Text(label))
    }
}

// MARK: - Address Bar Loading Icon

/// Globe icon with a spinning arc border when loading.
private struct BrowserAddressBarIcon: View {
    let isLoading: Bool
    @State private var spinning = false

    var body: some View {
        ZStack {
            Image(systemName: "globe")
                .font(.system(size: 14))
                .foregroundStyle(isLoading ? Color.accentColor : .secondary)

            if isLoading {
                Circle()
                    .trim(from: 0, to: 0.3)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .frame(width: 22, height: 22)
                    .rotationEffect(.degrees(spinning ? 360 : 0))
                    .animation(.linear(duration: 1).repeatForever(autoreverses: false), value: spinning)
                    .onAppear { spinning = true }
                    .onDisappear { spinning = false }
                    .transition(.identity)
            }
        }
        .frame(width: 24, height: 24)
    }
}

// MARK: - Agent Browsing Overlay

/// Breathing-light overlay shown when the agent is controlling the browser.
/// Blocks all user interaction on the webview while providing a visual cue.
private struct AgentBrowsingOverlay: View {
    var onTakeover: (() -> Void)?
    @State private var breathing = false

    var body: some View {
        ZStack {
            // Semi-transparent backdrop that blocks touches
            Color.black.opacity(0.35)

            // Centered indicator with breathing glow
            HStack(spacing: 12) {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 8, height: 8)
                    .opacity(breathing ? 1.0 : 0.3)
                    .shadow(color: Color.accentColor.opacity(breathing ? 0.8 : 0), radius: breathing ? 8 : 0)

                Text("Minis is browsing")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))

                if let onTakeover {
                    Divider()
                        .frame(height: 14)
                        .overlay(Color.white.opacity(0.3))

                    Button("Takeover") {
                        onTakeover()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.7))
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle()) // capture all touches
        .onAppear {
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                breathing = true
            }
        }
    }
}

// MARK: - Download Progress Banner

/// Slim banner listing this session's downloads inside the browser sheet.
/// [T-browser-download-ux] Now driven by the session-scoped
/// BrowserDownloadCenter (covers all tabs) and reuses the same card rows as
/// the chat's floating overlay, so the sheet shows live percent/bytes too.
struct BrowserDownloadBanner: View {
    @ObservedObject var manager: BrowserUseManager
    @ObservedObject private var center = BrowserDownloadCenter.shared

    var body: some View {
        let items = center.downloads(for: manager.sessionIdProvider?() ?? "")
        if !items.isEmpty {
            VStack(spacing: 6) {
                ForEach(items) { entry in
                    BrowserDownloadCardRow(entry: entry,
                                           onTap: nil,
                                           onDismiss: { center.dismiss(id: entry.id) })
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(UIColor.secondarySystemBackground))
        }
    }
}

// MARK: - Floating download button (chat overlay)

/// Round 36×36 floating button shown near the scroll-jump buttons while the
/// session has active/unviewed native browser downloads. Shares the scroll
/// buttons' surface (`FloatingCircleButtonSurface`: glass on iOS 26+,
/// system-background circle + stroke + shadow below). Badge = in-flight + unviewed terminal entries;
/// hidden entirely at badge 0. Tapping opens BrowserDownloadPanelSheet.
/// [T-browser-download-ux-v2]
struct BrowserDownloadFloatingButton: View {
    @ObservedObject private var center = BrowserDownloadCenter.shared
    let sessionId: String
    let action: () -> Void

    @State private var legacyPulse = false

    var body: some View {
        let items = center.downloads(for: sessionId)
        // Visible while ANY entries exist (user hasn't cleared them yet) —
        // the button disappears the moment the last record is cleared. The
        // badge itself only renders when there is something "active" to
        // count (in-flight + unviewed terminal entries).
        if !items.isEmpty {
            let badge = center.badgeCount(for: sessionId)
            let downloading = items.contains { $0.state == .downloading }
            Button(action: action) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(FloatingCircleButtonSurface.glyphStyle)
                    .modifier(DownloadPulseModifier(active: downloading, legacyPulse: $legacyPulse))
                    .frame(width: 36, height: 36)
                    .modifier(FloatingCircleButtonSurface(
                        legacyLightOpacity: 0.5,
                        legacyStrokeOpacity: 0.25,
                        legacyShadowOpacity: 0.12,
                        legacyShadowRadius: 4
                    ))
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text("\(badge)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, badge > 9 ? 4 : 0)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(Color.red, in: Capsule())
                                .offset(x: 5, y: -5)
                        }
                    }
            }
            .buttonStyle(.plain)
            .transition(.opacity.combined(with: .scale(scale: 0.8)))
        }
    }
}

/// Pulse on iOS 17+ via symbolEffect; below that, a gentle repeating opacity
/// breath driven by an explicit animation.
private struct DownloadPulseModifier: ViewModifier {
    let active: Bool
    @Binding var legacyPulse: Bool

    func body(content: Content) -> some View {
        if #available(iOS 17, *) {
            content.symbolEffect(.pulse, options: .repeating, isActive: active)
        } else {
            content
                .opacity(active && legacyPulse ? 0.35 : 1.0)
                .animation(active
                           ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true)
                           : .default,
                           value: legacyPulse)
                .onAppear { if active { legacyPulse = true } }
                .onChange(of: active) { nowActive in
                    legacyPulse = nowActive
                }
        }
    }
}

// MARK: - Downloads panel sheet

/// Download manager panel opened from the floating button: all of the
/// session's downloads newest-first — cancel for in-flight rows, jump to the
/// file browser (located at the file) for completed rows, reason + clear for
/// failed rows. [T-browser-download-ux-v2]
struct BrowserDownloadPanelSheet: View {
    @ObservedObject private var center = BrowserDownloadCenter.shared
    @Environment(\.dismiss) private var dismiss
    let sessionId: String
    /// Called with the workspace filename when the user opens a completed row.
    let onLocate: (String) -> Void

    var body: some View {
        NavigationStack {
            Group {
                let items = center.downloads(for: sessionId)
                    .sorted { $0.startedAt > $1.startedAt }
                if items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 42))
                            .foregroundStyle(.secondary)
                        Text("No downloads", comment: "Empty downloads panel")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(items) { entry in
                            BrowserDownloadPanelRow(
                                entry: entry,
                                onCancel: { center.cancel(id: entry.id) },
                                onLocate: { onLocate(entry.filename) },
                                onClear: { center.dismiss(id: entry.id) }
                            )
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(Text("Downloads", comment: "Downloads panel title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    // [T-browser-download-ux-v3] "Clear" wipes every finished
                    // record (completed + failed); in-flight rows stay.
                    let hasFinished = center.downloads(for: sessionId).contains {
                        $0.state != .downloading
                    }
                    if hasFinished {
                        Button {
                            center.clearFinished(for: sessionId)
                        } label: {
                            Text("Clear", comment: "Downloads panel action")
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(AppLocalized("Close")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        // Viewing the panel clears the badge; records themselves persist
        // until the user clears them (rows / Clear Completed) — the floating
        // button hides only when the list is actually empty.
        .onAppear { center.markAllSeen(for: sessionId) }
    }
}

/// One panel row: state icon + filename + progress/summary, with a
/// state-appropriate trailing action (cancel / locate chevron / clear).
private struct BrowserDownloadPanelRow: View {
    let entry: BrowserDownloadCenter.Entry
    let onCancel: () -> Void
    let onLocate: () -> Void
    let onClear: () -> Void
    @StateObject private var progress: DownloadProgressObserver

    init(entry: BrowserDownloadCenter.Entry,
         onCancel: @escaping () -> Void,
         onLocate: @escaping () -> Void,
         onClear: @escaping () -> Void) {
        self.entry = entry
        self.onCancel = onCancel
        self.onLocate = onLocate
        self.onClear = onClear
        _progress = StateObject(wrappedValue: DownloadProgressObserver(progress: entry.progress))
    }

    var body: some View {
        HStack(spacing: 12) {
            stateIcon
                .font(.system(size: 24))
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.filename)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                switch entry.state {
                case .downloading:
                    let done = ByteCountFormatter.string(fromByteCount: progress.completed, countStyle: .file)
                    let pctText = progress.total > 0 ? "\(Int(progress.fraction * 100))% · " : ""
                    let totalText = progress.total > 0
                        ? " / \(ByteCountFormatter.string(fromByteCount: progress.total, countStyle: .file))" : ""
                    Text("\(pctText)\(done)\(totalText)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    ProgressView(value: progress.fraction)
                        .progressViewStyle(.linear)
                        .tint(Color.accentColor)
                case .completed(let sizeText):
                    Text("\(sizeText) · \(AppLocalized("Show in Files", comment: "Completed download row hint"))")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                case .failed(let reason):
                    Text(reason)
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                        .lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            switch entry.state {
            case .downloading:
                Button(action: onCancel) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            case .completed:
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            case .failed:
                Button(action: onClear) {
                    Image(systemName: "trash")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            if case .completed = entry.state { onLocate() }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if entry.state != .downloading {
                Button(role: .destructive, action: onClear) {
                    Label(AppLocalized("Clear"), systemImage: "trash")
                }
            }
        }
    }

    @ViewBuilder private var stateIcon: some View {
        switch entry.state {
        case .downloading:
            Image(systemName: "arrow.down.circle")
                .foregroundStyle(Color.accentColor)
                .symbolEffectPulseIfAvailable()
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        }
    }
}

/// One download card: state icon + filename + live progress (percent and
/// downloaded/total bytes) or completion/failure summary. Completed cards
/// are tappable (open the file preview).
struct BrowserDownloadCardRow: View {
    let entry: BrowserDownloadCenter.Entry
    let onTap: (() -> Void)?
    let onDismiss: (() -> Void)?
    @StateObject private var progress: DownloadProgressObserver

    init(entry: BrowserDownloadCenter.Entry,
         onTap: (() -> Void)?,
         onDismiss: (() -> Void)?) {
        self.entry = entry
        self.onTap = onTap
        self.onDismiss = onDismiss
        _progress = StateObject(wrappedValue: DownloadProgressObserver(progress: entry.progress))
    }

    var body: some View {
        HStack(spacing: 10) {
            stateIcon
                .font(.system(size: 22))
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.filename)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                subtitle
                if case .downloading = entry.state {
                    ProgressView(value: progress.fraction)
                        .progressViewStyle(.linear)
                        .tint(Color.accentColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .modifier(LiquidGlassFloatingSurface(
            shape: RoundedRectangle(cornerRadius: 14, style: .continuous),
            style: .popup,
            fallbackMaterial: .regularMaterial,
            shadowCornerRadius: 14,
            interactiveOnModernOS: false
        ))
        .onTapGesture { onTap?() }
    }

    @ViewBuilder private var stateIcon: some View {
        switch entry.state {
        case .downloading:
            Image(systemName: "arrow.down.circle")
                .foregroundStyle(Color.accentColor)
                .symbolEffectPulseIfAvailable()
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        }
    }

    @ViewBuilder private var subtitle: some View {
        switch entry.state {
        case .downloading:
            let done = ByteCountFormatter.string(fromByteCount: progress.completed, countStyle: .file)
            let pctText = progress.total > 0 ? "\(Int(progress.fraction * 100))% · " : ""
            let totalText = progress.total > 0
                ? " / \(ByteCountFormatter.string(fromByteCount: progress.total, countStyle: .file))" : ""
            Text("\(pctText)\(done)\(totalText)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .completed(let sizeText):
            Text("\(sizeText) · \(AppLocalized("Tap to view", comment: "Completed download card"))")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .failed(let reason):
            Text(reason)
                .font(.system(size: 11))
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }
}

private extension View {
    /// Gentle pulse on the in-progress icon where the OS supports it.
    @ViewBuilder func symbolEffectPulseIfAvailable() -> some View {
        if #available(iOS 17, *) {
            self.symbolEffect(.pulse)
        } else {
            self
        }
    }
}

/// KVO bridge: republishes a WKDownload's NSProgress (fractionCompleted /
/// byte counts) on the main thread so SwiftUI text refreshes live — a bare
/// `Progress` held in a struct is not observed by SwiftUI for Text purposes.
final class DownloadProgressObserver: ObservableObject {
    @Published var fraction: Double
    @Published var completed: Int64
    @Published var total: Int64
    private var observation: NSKeyValueObservation?

    init(progress: Progress) {
        fraction = progress.fractionCompleted
        completed = progress.completedUnitCount
        total = progress.totalUnitCount
        // fractionCompleted changes whenever completed/total unit counts do,
        // so one observation covers all three published values.
        observation = progress.observe(\.fractionCompleted, options: [.new]) { [weak self] p, _ in
            DispatchQueue.main.async {
                self?.fraction = p.fractionCompleted
                self?.completed = p.completedUnitCount
                self?.total = p.totalUnitCount
            }
        }
    }
}

/// [T-ios-webview-error-ui] Observes the manager's `loadError` and renders the
/// shared Safari-style overlay (with Retry) over the agent browser's blank
/// page. Split into its own `@ObservedObject` view so a `loadError` change
/// actually re-renders — the parent reads `manager` via a computed property and
/// wouldn't otherwise observe it.
private struct BrowserLoadErrorOverlay: View {
    @ObservedObject var manager: BrowserUseManager

    var body: some View {
        if let err = manager.loadError {
            WebLoadErrorOverlay(error: err) { manager.retryFailedLoad() }
        }
    }
}
