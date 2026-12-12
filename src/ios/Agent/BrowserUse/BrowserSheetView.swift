import SwiftUI
import UIKit
import WebKit

/// Sheet view for observing the browser's live WKWebView(s) via a tab pool.
struct BrowserSheetView: View {
    @ObservedObject var pool: BrowserTabPool
    var onTakeover: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.browserReaderPanelLayout) private var panelLayout
    @State private var addressText: String = ""
    @State private var showHistory = false
    @State private var isFullscreen = false
    @State private var readerAddressTabID: Int?
    @State private var readerScrollEpoch = 0
    // Keep a stable reference, but only its small chrome subview observes
    // frame-by-frame updates. The WKWebView wrapper is not invalidated by them.
    @State private var readerPresentation = BrowserReaderChromePresentation()
    @State private var readerPanel: ReaderPanel?
    @State private var invalidReaderAddress = false
    @State private var readerTabError: String?
    @State private var readerTakeoverRequested = false
    @FocusState private var addressFocused: Bool
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var legacyGlassEnabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appTheme) private var appTheme

    private var manager: BrowserUseManager? { pool.activeManager }

    private var usesFloatingChrome: Bool {
        if #available(iOS 26.0, *) { return true }
        return legacyGlassEnabled
    }

    private var readerBusy: Bool { pool.isAgentBrowsing }
    private var isEditingReaderAddress: Bool { readerAddressTabID != nil }
    private var observesReaderScroll: Bool {
        usesFloatingChrome && !readerBusy && !isFullscreen && !isEditingReaderAddress && readerPanel == nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !usesFloatingChrome && !isFullscreen {
                    // Tab bar
                    tabBar
                        .allowsHitTesting(!readerBusy)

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
                            .disabled(readerBusy)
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
                    .background(appTheme.secondaryBg)
                    .allowsHitTesting(!readerBusy)
                }

                // Live webview + agent overlay
                ZStack {
                    readerPage

                    // [T-ios-webview-error-ui] Safari-style error overlay for
                    // agent/manual navigation failures (blank page otherwise).
                    if let manager {
                        BrowserLoadErrorOverlay(manager: manager)
                    }

                    if readerBusy {
                        AgentBrowsingOverlay(onTakeover: onTakeover == nil ? nil : requestReaderTakeover,
                                             takeoverRequested: readerTakeoverRequested)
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
                .animation(.easeInOut(duration: 0.3), value: readerBusy)
                .overlay {
                    if usesFloatingChrome && panelLayout == nil && !isEditingReaderAddress {
                        AnyView(readerControls)
                    }
                }

                // Download progress banner — visible in both normal and
                // fullscreen modes so an in-flight download is never silent.
                if let manager {
                    BrowserDownloadBanner(manager: manager, bottomClearance: panelLayout.map {
                        $0.bottomGap + (isFullscreen ? BrowserReaderChrome.controlSize : BrowserReaderChrome.toolbarHeight) + 8
                    } ?? 0)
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
                        .disabled(readerBusy || !(manager?.canGoBack ?? false))

                        Button { pool.touchActivity(); manager?.goForward() } label: {
                            Image(systemName: "chevron.right")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(readerBusy || !(manager?.canGoForward ?? false))

                        if manager?.isLoading ?? false {
                            Button { pool.touchActivity(); manager?.stopLoading() } label: {
                                Image(systemName: "xmark")
                                    .frame(maxWidth: .infinity)
                            }
                            .disabled(readerBusy)
                            .transition(.identity)
                        } else {
                            Button { pool.touchActivity(); manager?.reload() } label: {
                                Image(systemName: "arrow.clockwise")
                                    .frame(maxWidth: .infinity)
                            }
                            .transition(.identity)
                            .disabled(readerBusy)
                        }

                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) { isFullscreen = true }
                        } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(readerBusy)
                    }
                    .font(.system(size: 18))
                    .padding(.vertical, 10)
                    .background(appTheme.secondaryBg)
                    .allowsHitTesting(!readerBusy)
                }
            }
            .ignoresSafeArea(usesFloatingChrome && isEditingReaderAddress ? .keyboard : [], edges: .bottom)
            .allowsHitTesting(!usesFloatingChrome || !isEditingReaderAddress)
            .accessibilityHidden(usesFloatingChrome && isEditingReaderAddress)
            .overlay {
                if usesFloatingChrome && panelLayout != nil && !isEditingReaderAddress {
                    // Anchor to the outer panel, even while download rows are visible.
                    AnyView(readerControls)
                } else if usesFloatingChrome && isEditingReaderAddress {
                    AnyView(readerAddressPage)
                }
            }
            // The raised panel aligns flush with `safeTop` at the top and
            // extends to the physical screen edge at the bottom; clear only
            // NavigationStack's bottom container safe area so the bottom bar
            // isn't double-inset by 34pt while the top stays anchored at `safeTop`.
            .ignoresSafeArea(.container, edges: panelLayout != nil ? .bottom : [])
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
                        Button(action: newReaderTab) {
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .medium))
                                .modifier(LiquidGlassNavBarIconChrome())
                        }
                        .disabled(readerBusy || pool.tabs.count >= BrowserTabPool.maxTabs)

                        Button {
                            showHistory = true
                        } label: {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 15, weight: .medium))
                                .modifier(LiquidGlassNavBarIconChrome())
                        }
                        .disabled(readerBusy)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Text("Done")
                            .modifier(LiquidGlassNavBarPillChrome())
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    if !usesFloatingChrome {
                        Spacer()
                        Button { addressFocused = false } label: {
                            Image(systemName: "keyboard.chevron.compact.down")
                        }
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
            .alert("Could Not Open Tab", isPresented: Binding(
                get: { readerTabError != nil },
                set: { if !$0 { readerTabError = nil } }
            )) {
                Button("OK", role: .cancel) { readerTabError = nil }
            } message: {
                Text(verbatim: readerTabError ?? "")
            }
            .onChange(of: readerBusy) { busy in
                if busy { dismissReaderAddress() } else { readerTakeoverRequested = false }
                resetReaderChrome(clearProgress: busy)
            }
            .onChange(of: usesFloatingChrome) { _ in
                dismissReaderAddress()
                resetReaderChrome(clearProgress: true)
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
                if !isEditingReaderAddress && !addressFocused {
                    addressText = newURL ?? ""
                }
            }
            .onChange(of: pool.selectedTabId) { id in
                if let editingID = readerAddressTabID, editingID != id { dismissReaderAddress() }
                if !isEditingReaderAddress { addressText = manager?.currentURL ?? "" }
                resetReaderChrome(clearProgress: true)
            }
        }
    }

    private var readerPage: some View {
        let extendsUnderBottom = usesFloatingChrome && !readerBusy
        let topViewportOffset: CGFloat = (extendsUnderBottom && !isFullscreen)
            ? (panelLayout?.stickyTopClearance ?? BrowserReaderChrome.compactTopClearance)
            : 0
        return GeometryReader { safeViewport in
            GeometryReader { pageViewport in
                if let manager {
                    BrowserWebView(manager: manager, usesReaderPadding: extendsUnderBottom,
                                   readerBottomOverflow: max(0, pageViewport.size.height - safeViewport.size.height),
                                   readerScrollEpoch: readerScrollEpoch,
                                   raisedPanelLayout: panelLayout,
                                   topViewportOffset: topViewportOffset,
                                   onReaderScroll: observesReaderScroll ? receiveReaderScroll : nil)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.top, topViewportOffset)
                        .id(ObjectIdentifier(manager.webView))
                        .overlay { BrowserReaderEmptyBackdrop(manager: manager) }
                } else {
                    BrowserReaderBlankColor()
                }
            }
            // Extend only the page behind the home indicator, not the reader
            // controls, download banner, or keyboard. The height difference
            // is zero if the download banner already owns the bottom edge.
            .ignoresSafeArea(.container, edges: extendsUnderBottom ? .bottom : [])
        }
        .clipped()
    }

    private var readerControls: some View {
        BrowserReaderChromeHost(presentation: readerPresentation) { fold, progress in
            readerControls(fold: readerBusy ? 0 : fold, progress: readerBusy ? 0 : progress)
        }
    }

    private func readerControls(fold: CGFloat, progress: CGFloat) -> some View {
        VStack(spacing: 0) {
            if !isFullscreen {
                if let manager {
                    BrowserReaderObservedHeader(manager: manager) { activeManager in
                        readerHeader(
                            url: activeManager.currentURL,
                            fold: fold,
                            progress: progress,
                            loadingProgress: activeManager.pageLoadProgress,
                            isLoading: activeManager.isLoading
                        )
                        .onChange(of: activeManager.currentURL) { _ in resetReaderChrome(clearProgress: true) }
                    }
                } else {
                    readerHeader(url: nil, fold: 0, progress: 0, loadingProgress: 0, isLoading: false)
                }
            }
            Spacer(minLength: 0)
            if isFullscreen {
                Button {
                    setReaderFullscreen(false)
                } label: {
                    BrowserReaderCircleIcon(symbol: "arrow.down.right.and.arrow.up.left")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Exit Fullscreen"))
                .accessibilityIdentifier("readerExitFullscreen")
            } else if let manager {
                BrowserReaderBottomBar(manager: manager, disabled: readerBusy, touchActivity: pool.touchActivity,
                                       matchesPanelCorners: panelLayout != nil) { url in
                    guard !readerBusy else { return }
                    readerPanel = .share(url)
                }
                .padding(.horizontal, (panelLayout?.bottomGap ?? BrowserReaderChrome.horizontalPadding) - BrowserReaderChrome.horizontalPadding)
                .offset(y: 22 * fold)
                .opacity(1 - fold)
                .allowsHitTesting(fold < 0.85)
                .accessibilityHidden(fold >= 0.85)
            }
        }
        .padding(.horizontal, BrowserReaderChrome.horizontalPadding)
        .padding(.top, panelLayout?.topGap ?? BrowserReaderChrome.topPadding)
        .padding(.bottom, panelLayout?.bottomGap ?? BrowserReaderChrome.bottomPadding)
        .background(alignment: .top) {
            if !isFullscreen && fold > 0.01 {
                let veilHeight = panelLayout?.foldedVeilHeight ?? BrowserReaderChrome.foldedVeilHeight
                let base = appTheme.pageBg
                LinearGradient(
                    stops: [
                        .init(color: base.opacity(0.84 * fold), location: 0.0),
                        .init(color: base.opacity(0.55 * fold), location: 0.72),
                        .init(color: base.opacity(0.0), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: veilHeight)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    private func readerHeader(
        url: String?,
        fold: CGFloat,
        progress: CGFloat,
        loadingProgress: Double,
        isLoading: Bool
    ) -> some View {
        GeometryReader { proxy in
            let width = BrowserReaderChrome.domainWidth(available: proxy.size.width, fold: fold,
                                                        measuredLabel: readerDomainWidth(for: url))
            ZStack {
                let cornerScale = max(0.01, 1 - 0.85 * fold)
                HStack {
                    Button { dismiss() } label: { BrowserReaderCircleIcon(symbol: "xmark") }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Close"))
                        .scaleEffect(cornerScale, anchor: .topLeading)
                        .offset(x: -6 * fold, y: -4 * fold)
                    Spacer(minLength: 0)
                    readerMoreMenu
                        .scaleEffect(cornerScale, anchor: .topTrailing)
                        .offset(x: 6 * fold, y: -4 * fold)
                }
                .opacity(1 - fold)
                .allowsHitTesting(fold < 0.85)
                .accessibilityHidden(fold >= 0.85)

                readerDomainButton(
                    url: url,
                    width: width,
                    fold: fold,
                    progress: progress,
                    loadingProgress: loadingProgress,
                    isLoading: isLoading
                )
            }
            .frame(width: proxy.size.width, height: BrowserReaderChrome.controlSize)
        }
        .frame(height: BrowserReaderChrome.controlSize)
        .foregroundStyle(.primary)
    }

    private func readerDomainWidth(for url: String?) -> CGFloat {
        let title = BrowserReaderChrome.domain(for: url) ?? AppLocalized("Browser")
        return (title as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 14, weight: .medium)]).width
    }

    private func readerDomainButton(
        url: String?,
        width: CGFloat,
        fold: CGFloat,
        progress: CGFloat,
        loadingProgress: Double,
        isLoading: Bool
    ) -> some View {
        Button {
            guard !readerBusy, manager != nil else { return }
            // As in TG, the small domain first brings back the toolbars;
            // another tap on the expanded bar starts address editing.
            if fold >= 0.5 {
                resetReaderChrome(animated: true)
            } else {
                presentReaderAddress()
            }
        } label: {
            Text(verbatim: BrowserReaderChrome.domain(for: url) ?? AppLocalized("Browser"))
                .font(.system(size: 16 - 2 * fold, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 12)
                .frame(width: width,
                       height: BrowserReaderChrome.controlSize - (BrowserReaderChrome.controlSize - BrowserReaderChrome.compactControlHeight) * fold)
                .background {
                    ZStack(alignment: .bottom) {
                        GeometryReader { proxy in
                            Rectangle().fill(Color.primary.opacity(0.07))
                                .frame(width: proxy.size.width * progress)
                        }
                        BrowserReaderLoadingProgressBar(
                            progress: CGFloat(loadingProgress),
                            isLoading: isLoading
                        )
                        .frame(height: 2)
                        .padding(.horizontal, 12)
                    }
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .modifier(LiquidGlassFloatingSurface(shape: Capsule(), fallbackMaterial: .regularMaterial))
                .frame(height: BrowserReaderChrome.controlSize, alignment: .top)
                .offset(y: -(panelLayout?.compactTopTuck ?? 0) * fold)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(readerBusy || manager == nil)
        .accessibilityHint(Text(fold >= 0.5 ? "Show browser controls" : "Search or enter URL"))
        .accessibilityIdentifier("readerAddressCapsule")
    }

    @ViewBuilder
    private var readerMoreMenu: some View {
        if #available(iOS 26.0, *) {
            Menu {
                Button { newReaderTab() } label: { Label("New Tab", systemImage: "plus") }
                    .disabled(pool.tabs.count >= BrowserTabPool.maxTabs)
                Button { showReaderTabs() } label: { Label("Tabs", systemImage: "square.on.square") }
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
                LiquidGlassMenuItem(title: AppLocalized("Tabs"), systemImage: "square.on.square", action: showReaderTabs)
            ]),
            LiquidGlassMenuSection(items: [
                LiquidGlassMenuItem(title: AppLocalized("Fullscreen"), systemImage: "arrow.up.left.and.arrow.down.right",
                                    action: enterReaderFullscreen)
            ])
        ]
    }

    private var readerAddressPage: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                BrowserReaderAddressField(text: $addressText, onSubmit: submitReaderAddress)
                    .padding(.leading, 14)
                    .padding(.trailing, 6)
                    .frame(maxWidth: .infinity)
                    .frame(height: BrowserReaderChrome.controlSize)
                    .modifier(LiquidGlassFloatingSurface(shape: Capsule(), fallbackMaterial: .regularMaterial,
                                                         interactiveOnModernOS: false))
                Button(action: dismissReaderAddress) {
                    BrowserReaderCircleIcon(symbol: "xmark")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Cancel"))
            }
            .padding(.horizontal, BrowserReaderChrome.horizontalPadding)
            .padding(.top, panelLayout?.topGap ?? BrowserReaderChrome.topPadding)
            .padding(.bottom, 12)

            if invalidReaderAddress {
                Text("Enter a valid web address")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            BrowserReaderRecentHistory(historyStore: BrowserHistoryStore.shared) { url in
                navigateReader(to: url)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { appTheme.pageBg.ignoresSafeArea(.container) }
        .onChange(of: addressText) { _ in invalidReaderAddress = false }
        .accessibilityIdentifier("readerAddressPage")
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
                                        .foregroundStyle(appTheme.controlTint)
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

    private func presentReaderAddress() {
        guard !readerBusy, let manager else { return }
        resetReaderChrome()
        addressText = manager.currentURL == "about:blank" ? "" : manager.currentURL
        invalidReaderAddress = false
        readerAddressTabID = pool.selectedTabId
    }

    private func dismissReaderAddress() {
        guard isEditingReaderAddress else { return }
        readerAddressTabID = nil
        invalidReaderAddress = false
        addressText = manager?.currentURL ?? ""
    }

    private func submitReaderAddress() {
        guard !readerBusy, readerAddressTabID == pool.selectedTabId else { return }
        guard !addressText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard let url = BrowserReaderChrome.destination(for: addressText) else {
            invalidReaderAddress = true
            return
        }
        navigateReader(to: url)
    }

    private func navigateReader(to url: URL) {
        guard !readerBusy, readerAddressTabID == pool.selectedTabId, let manager else { return }
        dismissReaderAddress()
        resetReaderChrome(clearProgress: true)
        pool.touchActivity()
        manager.loadURL(url.absoluteString)
    }

    private func newReaderTab() {
        guard !readerBusy else { return }
        let created = pool.newTab()
        guard created.success, let id = created.tabId, id == pool.selectedTabId else {
            readerTabError = created.text
            return
        }
        dismissReaderAddress()
        if usesFloatingChrome {
            presentReaderAddress()
        } else {
            addressText = ""
            addressFocused = true
        }
    }

    private func requestReaderTakeover() {
        guard !readerTakeoverRequested, let onTakeover else { return }
        readerTakeoverRequested = true
        // Do not clear reservations or serial locks under an action in flight.
        // The VM pauses after that action finishes; live activity then unlocks
        // the page naturally, without waiting for the 15-second routing grace.
        onTakeover()
    }

    private func showReaderTabs() {
        guard !readerBusy else { return }
        dismissReaderAddress()
        readerPanel = .tabs
    }

    private func receiveReaderScroll(_ update: BrowserReaderScrollUpdate) {
        if update.snap && !reduceMotion {
            withAnimation(.easeInOut(duration: 0.2)) { readerPresentation.apply(update) }
        } else {
            readerPresentation.apply(update, prefersDiscreteFold: reduceMotion)
        }
    }

    private func resetReaderChrome(clearProgress: Bool = false, animated: Bool = false) {
        readerScrollEpoch &+= 1
        withAnimation(animated && !reduceMotion ? .easeInOut(duration: 0.2) : nil) {
            readerPresentation.reset(clearProgress: clearProgress)
        }
    }

    private func enterReaderFullscreen() {
        guard !readerBusy else { return }
        dismissReaderAddress()
        setReaderFullscreen(true)
    }

    private func setReaderFullscreen(_ enabled: Bool) {
        resetReaderChrome()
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
        .background(appTheme.isDefault ? Color(UIColor.tertiarySystemBackground) : appTheme.pageBg)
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

                if !readerBusy {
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
            .background(isSelected ? appTheme.controlTint.opacity(0.15) : (appTheme.isDefault ? Color(UIColor.systemGray5) : appTheme.controlFill))
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(isSelected ? appTheme.controlTint.opacity(0.4) : Color.clear, lineWidth: 1)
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

// MARK: - Raised legacy browser panel

// Present the raised panel only on legacy-glass iPhones. A native large
// sheet fixes the top edge and has no controllable lower corner geometry.
// Keep the native presentation and its existing behavior everywhere else.
extension View {
    func browserAwareSheet<Item: Identifiable, SheetContent: View>(
        item: Binding<Item?>,
        isBrowser: @escaping (Item) -> Bool,
        isFullScreen: @escaping (Item) -> Bool = { _ in false },
        interactiveCover: NagramCoverSwipeRequest? = nil,
        interactiveCoverItem: Item? = nil,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> SheetContent
    ) -> some View {
        modifier(BrowserReaderPresentation(item: item, isBrowser: isBrowser,
                                           isFullScreen: isFullScreen, interactiveCover: interactiveCover,
                                           interactiveCoverItem: interactiveCoverItem,
                                           onDismiss: onDismiss, sheetContent: content))
    }

    func browserReaderSheet<SheetContent: View>(isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> SheetContent
    ) -> some View {
        let item = Binding<BrowserReaderPresentationToken?>(
            get: { isPresented.wrappedValue ? BrowserReaderPresentationToken() : nil },
            set: { isPresented.wrappedValue = $0 != nil })
        return browserAwareSheet(item: item, isBrowser: { _ in true }, onDismiss: onDismiss) { _ in
            content()
        }
    }
}

private struct BrowserReaderPresentationToken: Identifiable {
    let id = 0
}

private struct BrowserReaderPresentation<Item: Identifiable, SheetContent: View>: ViewModifier {
    @Binding var item: Item?
    let isBrowser: (Item) -> Bool
    let isFullScreen: (Item) -> Bool
    let interactiveCover: NagramCoverSwipeRequest?
    let interactiveCoverItem: Item?
    let onDismiss: (() -> Void)?
    let sheetContent: (Item) -> SheetContent
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var legacyGlassEnabled = true

    private func usesRaisedPanel(for item: Item) -> Bool {
        if #available(iOS 26.0, *) { return false }
        return legacyGlassEnabled && UIDevice.current.userInterfaceIdiom == .phone && isBrowser(item)
    }

    private func usesHorizontalFullScreen(for item: Item) -> Bool {
        isFullScreen(item) && !usesRaisedPanel(for: item)
    }

    private func route(raised: Bool) -> Binding<Item?> {
        Binding(get: {
            guard let item, !usesHorizontalFullScreen(for: item),
                  usesRaisedPanel(for: item) == raised else { return nil }
            return item
        }, set: { value in
            if let value {
                item = value
            } else if let current = item, !usesHorizontalFullScreen(for: current),
                      usesRaisedPanel(for: current) == raised {
                // A dismissal from another presenter must not clear a new item.
                item = nil
            }
        })
    }

    private func routeHorizontalFullScreen() -> Binding<Item?> {
        Binding(get: {
            guard let item, usesHorizontalFullScreen(for: item) else { return nil }
            return item
        }, set: { value in
            if let value {
                item = value
            } else if let current = item, usesHorizontalFullScreen(for: current) {
                item = nil
            }
        })
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: route(raised: false), onDismiss: onDismiss, content: sheetContent)
            .fullScreenCover(item: route(raised: true), onDismiss: onDismiss) { item in
                BrowserReaderRaisedPanel { metrics in
                    sheetContent(item).environment(\.browserReaderPanelLayout, metrics)
                }
            }
            .nagramHorizontalSlideCover(item: routeHorizontalFullScreen(), interactiveCover: interactiveCover,
                                         interactiveCoverItem: interactiveCoverItem,
                                         canClaimInteractiveCover: { [source = $item] in source.wrappedValue == nil },
                                         onDismiss: onDismiss) { item in
                sheetContent(item)
            }
    }
}

private struct BrowserReaderPanelLayoutKey: EnvironmentKey {
    static let defaultValue: BrowserReaderPanelLayout? = nil
}

private extension EnvironmentValues {
    var browserReaderPanelLayout: BrowserReaderPanelLayout? {
        get { self[BrowserReaderPanelLayoutKey.self] }
        set { self[BrowserReaderPanelLayoutKey.self] = newValue }
    }
}

private struct BrowserReaderRaisedPanel<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var appTheme
    let content: (BrowserReaderPanelLayout) -> Content

    var body: some View {
        GeometryReader { safe in
            let metrics = BrowserReaderPanelLayout(
                safeTop: safe.safeAreaInsets.top, safeBottom: safe.safeAreaInsets.bottom,
                safeLeft: safe.safeAreaInsets.leading, safeRight: safe.safeAreaInsets.trailing,
                displayCornerRadius: ComposerGeometry.deviceDisplayCornerRadius)
            VStack(spacing: 0) {
                Color.clear.frame(height: metrics.topOffset).allowsHitTesting(false)
                let outline = UnevenRoundedRectangle(
                    topLeadingRadius: metrics.topRadius, bottomLeadingRadius: metrics.bottomRadius,
                    bottomTrailingRadius: metrics.bottomRadius, topTrailingRadius: metrics.topRadius,
                    style: .continuous)
                content(metrics)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(appTheme.pageBg)
                    .clipShape(outline)
                    .contentShape(outline)
                    .overlay(alignment: .top) {
                        // Keep pull-to-close in the empty upper margin only; do
                        // not install a competing gesture on WebKit or buttons.
                        Rectangle().fill(.clear)
                            .frame(height: metrics.topGap)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 16).onEnded { value in
                                guard value.translation.height > 44,
                                      value.translation.height > abs(value.translation.width) else { return }
                                dismiss()
                            })
                            .accessibilityHidden(true)
                    }
            }
            .padding(.horizontal, metrics.sideOffset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(.container)
        }
        .background { appTheme.secondaryBg.ignoresSafeArea() }
    }
}

// MARK: - Reader chrome

@MainActor
private final class BrowserReaderChromePresentation: ObservableObject {
    struct State: Equatable {
        var fold: CGFloat = 0
        var progress: CGFloat = 0
    }

    @Published private(set) var state = State()

    func apply(_ update: BrowserReaderScrollUpdate, prefersDiscreteFold: Bool = false) {
        let fold = prefersDiscreteFold ? (update.fold >= 0.5 ? CGFloat(1) : 0) : update.fold
        publish(State(fold: fold, progress: (update.progress * 1000).rounded() / 1000))
    }

    func reset(clearProgress: Bool) {
        publish(State(fold: 0, progress: clearProgress ? 0 : state.progress))
    }

    private func publish(_ newState: State) {
        if newState != state { state = newState }
    }
}

private struct BrowserReaderChromeHost<Content: View>: View {
    @ObservedObject var presentation: BrowserReaderChromePresentation
    @ViewBuilder let content: (CGFloat, CGFloat) -> Content

    var body: some View { content(presentation.state.fold, presentation.state.progress) }
}

/// UIKit gives the same select-all-on-entry interaction on iOS 16 through 26,
/// while preserving marked text for IME input and a native clear button.
private struct BrowserReaderAddressField: UIViewRepresentable {
    @Binding var text: String
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = AddressInput()
        field.text = text
        field.placeholder = AppLocalized("Search or enter URL")
        field.accessibilityLabel = field.placeholder
        field.accessibilityIdentifier = "readerAddressInput"
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.keyboardType = .URL
        field.returnKeyType = .go
        field.enablesReturnKeyAutomatically = true
        field.clearButtonMode = .whileEditing
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        if field.markedTextRange == nil && field.text != text { field.text = text }
    }

    static func dismantleUIView(_ field: UITextField, coordinator: Coordinator) {
        (field as? AddressInput)?.wantsInitialFocus = false
        field.delegate = nil
        field.removeTarget(coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.resignFirstResponder()
    }

    final class AddressInput: UITextField {
        var wantsInitialFocus = true

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, wantsInitialFocus else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, self.wantsInitialFocus else { return }
                self.wantsInitialFocus = false
                if self.becomeFirstResponder(), self.text?.isEmpty == false { self.selectAll(nil) }
            }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: BrowserReaderAddressField
        init(_ parent: BrowserReaderAddressField) { self.parent = parent; super.init() }

        @objc func changed(_ field: UITextField) {
            if field.markedTextRange == nil { parent.text = field.text ?? "" }
        }

        func textFieldShouldClear(_ textField: UITextField) -> Bool {
            parent.text = ""
            return true
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            guard textField.markedTextRange == nil else { return false }
            changed(textField)
            parent.onSubmit()
            return false
        }
    }
}

private struct BrowserReaderEmptyBackdrop: View {
    @ObservedObject var manager: BrowserUseManager
    var body: some View {
        if manager.currentURL.isEmpty || manager.currentURL == "about:blank" {
            BrowserReaderBlankColor()
        }
    }
}

private struct BrowserReaderBlankColor: View {
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        (colorScheme == .dark ? Color(white: 0.09) : Color.white)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct BrowserReaderObservedHeader<Content: View>: View {
    @ObservedObject var manager: BrowserUseManager
    @ViewBuilder let content: (BrowserUseManager) -> Content

    var body: some View { content(manager) }
}

/// Thin 2pt accent bar flush along the bottom edge inside the floating browser
/// address capsule, matching Nagram's `LoadingProgressComponent` (12pt side
/// inset, 1pt corner radius, spring advance, instant reset on new load, 0.3s
/// ease-in-out fade out upon completion or cancellation).
private struct BrowserReaderLoadingProgressBar: UIViewRepresentable {
    let progress: CGFloat
    let isLoading: Bool

    func makeUIView(context: Context) -> ProgressBarUIView {
        ProgressBarUIView()
    }

    func updateUIView(_ uiView: ProgressBarUIView, context: Context) {
        uiView.update(progress: progress, isLoading: isLoading)
    }

    final class ProgressBarUIView: UIView {
        private let lineView = UIView()
        private var currentValue: CGFloat = 0.0
        private var hasInitialized = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
            clipsToBounds = true
            lineView.backgroundColor = .tintColor
            lineView.clipsToBounds = true
            lineView.layer.cornerRadius = 1.0
            lineView.alpha = 0.0
            addSubview(lineView)
        }

        required init?(coder: NSCoder) {
            preconditionFailure("init(coder:) has not been implemented")
        }

        override func tintColorDidChange() {
            super.tintColorDidChange()
            lineView.backgroundColor = tintColor
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let targetWidth = bounds.width * currentValue
            if abs(lineView.frame.height - bounds.height) > 0.25 ||
                (lineView.layer.animationKeys() == nil && abs(lineView.frame.width - targetWidth) > 0.5) {
                lineView.frame = CGRect(x: 0, y: 0, width: targetWidth, height: bounds.height)
            }
        }

        func update(progress rawProgress: CGFloat, isLoading: Bool) {
            let clamped = min(max(rawProgress, 0.0), 1.0)
            let value: CGFloat = (isLoading || clamped >= 0.99) ? clamped : 0.0
            let visible = value >= 0.01 && value <= 0.99

            if !hasInitialized {
                hasInitialized = true
                currentValue = value
                lineView.frame = CGRect(x: 0, y: 0, width: bounds.width * value, height: bounds.height)
                lineView.alpha = visible ? 1.0 : 0.0
                return
            }

            guard abs(value - currentValue) > 0.001 || (lineView.alpha > 0.5) != visible else {
                return
            }

            var animated = true
            if value < currentValue {
                if currentValue >= 0.99 && value > 0.0 {
                    // Starting a fresh navigation right after a finished load:
                    // snap back to 0 synchronously so the bar advances left-to-right.
                    lineView.layer.removeAllAnimations()
                    lineView.frame = CGRect(x: 0, y: 0, width: 0, height: bounds.height)
                } else {
                    animated = false
                }
            }

            currentValue = value
            let targetFrame = CGRect(x: 0, y: 0, width: bounds.width * value, height: bounds.height)
            let targetAlpha: CGFloat = visible ? 1.0 : 0.0

            if animated && value > 0.0 {
                UIView.animate(
                    withDuration: 0.7,
                    delay: 0,
                    usingSpringWithDamping: 1.0,
                    initialSpringVelocity: 0.0,
                    options: [.beginFromCurrentState, .allowUserInteraction]
                ) {
                    self.lineView.frame = targetFrame
                }
            } else if value > 0.0 {
                lineView.frame = targetFrame
            }

            if animated {
                UIView.animate(
                    withDuration: 0.3,
                    delay: 0,
                    options: [.beginFromCurrentState, .curveEaseInOut, .allowUserInteraction]
                ) {
                    self.lineView.alpha = targetAlpha
                } completion: { _ in
                    if self.currentValue < 0.01 {
                        self.lineView.frame = CGRect(x: 0, y: 0, width: 0, height: self.bounds.height)
                    }
                }
            } else if !visible {
                UIView.animate(
                    withDuration: 0.25,
                    delay: 0,
                    options: [.beginFromCurrentState, .curveEaseInOut, .allowUserInteraction]
                ) {
                    self.lineView.alpha = 0.0
                } completion: { _ in
                    if self.currentValue < 0.01 {
                        self.lineView.frame = CGRect(x: 0, y: 0, width: 0, height: self.bounds.height)
                    }
                }
            } else {
                lineView.alpha = targetAlpha
            }
        }
    }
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
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var legacyGlassEnabled = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let disabled: Bool
    let touchActivity: () -> Void
    var matchesPanelCorners = false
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
        .frame(maxWidth: matchesPanelCorners ? .infinity : 360)
        .background {
            Group {
                if #unavailable(iOS 26.0), matchesPanelCorners, legacyGlassEnabled, !reduceTransparency {
                    LiquidGlassReaderBarSurface()
                } else {
                    let silhouette = matchesPanelCorners ? Capsule(style: .circular) : Capsule()
                    Color.clear.modifier(LiquidGlassFloatingSurface(shape: silhouette, fallbackMaterial: .regularMaterial,
                                                                     interactiveOnModernOS: false))
                }
            }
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
    @Environment(\.appTheme) private var appTheme

    var body: some View {
        ZStack {
            Image(systemName: "globe")
                .font(.system(size: 14))
                .foregroundStyle(isLoading ? appTheme.controlTint : .secondary)

            if isLoading {
                Circle()
                    .trim(from: 0, to: 0.3)
                    .stroke(appTheme.controlTint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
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
    var takeoverRequested = false
    @State private var breathing = false
    @Environment(\.appTheme) private var appTheme

    var body: some View {
        ZStack {
            // Semi-transparent backdrop that blocks touches
            Color.black.opacity(0.35)

            // Centered indicator with breathing glow
            HStack(spacing: 12) {
                Circle()
                    .fill(appTheme.controlTint)
                    .frame(width: 8, height: 8)
                    .opacity(breathing ? 1.0 : 0.3)
                    .shadow(color: appTheme.controlTint.opacity(breathing ? 0.8 : 0), radius: breathing ? 8 : 0)

                Text(takeoverRequested ? "Waiting for current browser action" : "Minis is browsing")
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
                    .foregroundStyle(appTheme.controlTint)
                    .disabled(takeoverRequested)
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
    var bottomClearance: CGFloat = 0
    @Environment(\.appTheme) private var appTheme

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
            .background(appTheme.secondaryBg)
            .padding(.bottom, bottomClearance)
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
                    .environment(\.defaultMinListRowHeight, 44)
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
                                .modifier(LiquidGlassNavBarPillChrome())
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Text(AppLocalized("Close"))
                            .modifier(LiquidGlassNavBarPillChrome())
                    }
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
    @Environment(\.appTheme) private var appTheme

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
                        .tint(appTheme.controlTint)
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
                .foregroundStyle(appTheme.controlTint)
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
    @Environment(\.appTheme) private var appTheme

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
                        .tint(appTheme.controlTint)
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
                .foregroundStyle(appTheme.controlTint)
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
