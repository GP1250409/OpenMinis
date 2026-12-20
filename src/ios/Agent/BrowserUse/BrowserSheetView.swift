import SwiftUI
import UIKit
import WebKit

/// Sheet view for observing the browser's live WKWebView(s) via a tab pool.
///
/// [UI-261020-03] Laid out like a modern multi-tab browser: tab strip, a
/// Safari-style address field, the page, and a bottom bar with back /
/// forward / share / tab overview / fullscreen. While an agent operates the
/// browser the page glows along its edges and a card in the middle names the
/// action in flight, with Take Over; once the user has taken over, a control
/// beside the address field offers Hand Back and leaves the page uncovered.
struct BrowserSheetView: View {
    @ObservedObject var pool: BrowserTabPool
    /// The user asked to take over from the agent driving this pool.
    var isTakeoverActive: Bool = false
    /// Asks the agent to pause after its current action. nil = no takeover
    /// from this presentation (the card then only shows the activity).
    var onTakeover: (() -> Void)? = nil
    /// Gives control back to the agent. nil = Hand Back is not offered.
    var onHandBack: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.browserReaderPanelLayout) private var panelLayout
    @State private var addressText: String = ""
    @State private var showHistory = false
    @State private var showTabOverview = false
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

    private var readerBusy: Bool { agentDriving }
    private var isEditingReaderAddress: Bool { readerAddressTabID != nil }
    private var observesReaderScroll: Bool {
        usesFloatingChrome && !readerBusy && !isFullscreen && !isEditingReaderAddress && readerPanel == nil
    }
    /// An action is executing right now.
    private var actionInFlight: Bool { !pool.agentActivities.isEmpty }

    /// The agent has the browser: an action is running, or it is between
    /// actions of its run (`isAgentBrowsing` lingers through a short grace).
    /// After a takeover only the action already in flight still counts.
    private var agentDriving: Bool {
        isTakeoverActive ? actionInFlight : (actionInFlight || pool.isAgentBrowsing)
    }

    private var userInControl: Bool { isTakeoverActive && !actionInFlight }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if usesFloatingChrome {
                    ZStack {
                        if isFullscreen {
                            appTheme.pageBg
                        } else {
                            readerPage
                            if let manager { BrowserLoadErrorOverlay(manager: manager) }
                            if readerBusy {
                                ZStack {
                                    Color.clear.contentShape(Rectangle())
                                    BrowserAgentGlow()
                                    BrowserAgentActivityCard(activity: pool.currentAgentActivity,
                                        takeoverPending: isTakeoverActive || readerTakeoverRequested,
                                        onTakeover: onTakeover == nil ? nil : requestReaderTakeover)
                                        .padding(24)
                                }
                                .transition(.opacity)
                            }
                        }
                    }
                    .animation(.easeInOut(duration: 0.3), value: readerBusy)
                    .overlay {
                        if panelLayout == nil && !isEditingReaderAddress {
                            AnyView(readerControls)
                        }
                    }
                } else {
                VStack(spacing: 6) {
                    BrowserTabStrip(pool: pool, enabled: !agentDriving, onNewTab: openNewTab)
                    HStack(spacing: 8) {
                        if let manager {
                            BrowserAddressField(manager: manager,
                                                text: $addressText,
                                                focused: $addressFocused,
                                                enabled: !agentDriving,
                                                onSubmit: { url in
                                                    pool.touchActivity()
                                                    manager.loadURL(url)
                                                    addressFocused = false
                                                },
                                                onReload: {
                                                    pool.touchActivity()
                                                    manager.reload()
                                                })
                        }
                        if userInControl, let onHandBack {
                            BrowserTakeoverControl(onHandBack: onHandBack)
                                .transition(.scale(scale: 0.8, anchor: .trailing).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 12)
                    .animation(.easeInOut(duration: 0.3), value: userInControl)
                }
                .padding(.bottom, 8)
                .background(Color(UIColor.secondarySystemBackground))

                // Live webview + agent overlay. [FIX-261104-05] While the
                // fullscreen cover is up it hosts the one WKWebView, so the
                // sheet steps aside instead of fighting it for the view.
                if isFullscreen {
                    Color(UIColor.systemBackground)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    BrowserPageStage(pool: pool,
                                     agentDriving: agentDriving,
                                     takeoverPending: isTakeoverActive,
                                     onTakeover: onTakeover)
                }

                // Download progress banner. The fullscreen cover shows its
                // own, so an in-flight download is never silent.
                }
                if let manager {
                    BrowserDownloadBanner(manager: manager, bottomClearance: panelLayout.map {
                        $0.bottomGap + (isFullscreen ? BrowserReaderChrome.controlSize : BrowserReaderChrome.toolbarHeight) + 8
                    } ?? 0)
                }

                if !usesFloatingChrome { bottomBar }
                if usesFloatingChrome, userInControl, let onHandBack, !isFullscreen {
                    BrowserTakeoverControl(onHandBack: onHandBack)
                        .padding(.bottom, 8)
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
                    .disabled(agentDriving)
                    .accessibilityLabel(Text("History"))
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
                    guard !readerBusy else { return }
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
            .sheet(isPresented: $showTabOverview) {
                BrowserTabOverview(pool: pool, canEdit: !agentDriving, onNewTab: openNewTab)
            }
            // [FIX-261104-05] Full screen used to hide the bars inside the
            // sheet, which on iPad is a form sheet in the middle of the
            // screen: the page never got bigger. It now covers the screen.
            .fullScreenCover(isPresented: $isFullscreen) {
                BrowserFullscreenPage(pool: pool,
                                      isTakeoverActive: isTakeoverActive,
                                      onTakeover: onTakeover,
                                      onHandBack: onHandBack.map { handBack -> () -> Void in
                                          {
                                              // Close the cover first, so the
                                              // host never dismisses a sheet
                                              // with a cover still on it.
                                              isFullscreen = false
                                              DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { handBack() }
                                          }
                                      },
                                      onExit: { isFullscreen = false })
            }
            .readerLifetime(pool)
            .onAppear {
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
                // [FIX-261104-05] A page on screen in the fullscreen cover is
                // left alone; the cover restores it when it closes.
                // [FEAT-261108-05] "On screen" = in a visible slot: every
                // tab now has a window (the hidden anchor) when not shown.
                for tab in pool.tabs where !WebViewPlacement.shared.isShownInSlot(tab.manager.webView) {
                    tab.manager.restoreViewportFrame()
                }
            }
            .onChange(of: manager?.currentURL) { newURL in
                if !isEditingReaderAddress && !addressFocused {
                    addressText = newURL ?? ""
                }
            }
            .onChange(of: addressFocused) { focused in
                if !focused { addressText = manager?.currentURL ?? "" }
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
                Button { showTabOverview = true } label: { Label("Tab Overview", systemImage: "square.grid.2x2") }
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
                LiquidGlassMenuItem(title: AppLocalized("Tab Overview"), systemImage: "square.grid.2x2", action: { showTabOverview = true })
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
        let created = pool.newTabForUI()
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

    private func openNewTab() {
        newReaderTab()
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 0) {
            Button { pool.touchActivity(); manager?.goBack() } label: {
                Image(systemName: "chevron.backward")
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .disabled(!(manager?.canGoBack ?? false))
            .accessibilityLabel(Text("Back"))

            Button { pool.touchActivity(); manager?.goForward() } label: {
                Image(systemName: "chevron.forward")
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .disabled(!(manager?.canGoForward ?? false))
            .accessibilityLabel(Text("Forward"))

            Group {
                if let url = manager.flatMap({ URL(string: $0.currentURL) }), url.scheme?.hasPrefix("http") == true {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                } else {
                    Image(systemName: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .foregroundStyle(.tertiary)
                }
            }

            Button { showTabOverview = true } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(lineWidth: 1.6)
                        .frame(width: 22, height: 22)
                    Text(verbatim: "\(pool.tabs.count)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                }
                .frame(maxWidth: .infinity, minHeight: 32)
            }
            .accessibilityLabel(Text("Tabs"))

            Button {
                addressFocused = false
                isFullscreen = true
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .accessibilityLabel(Text("Full Screen"))
        }
        .font(.system(size: 18))
        .padding(.vertical, 6)
        .background(Color(UIColor.secondarySystemBackground))
        .overlay(alignment: .top) { Divider() }
        .disabled(agentDriving)
    }

    private func tabLabel(for tab: BrowserTabPool.Tab) -> String {
        let title = tab.manager.pageTitle
        if !title.isEmpty { return String(title.prefix(20)) }
        let url = tab.manager.currentURL
        if !url.isEmpty { return String(url.prefix(20)) }
        return "Tab \(tab.id)"
    }
}

// MARK: - Page stage

/// The live page with the agent overlay on it, shared by the sheet and the
/// fullscreen cover. Only one of them shows it at a time: they host the same
/// WKWebView.
private struct BrowserPageStage: View {
    @ObservedObject var pool: BrowserTabPool
    let agentDriving: Bool
    let takeoverPending: Bool
    let onTakeover: (() -> Void)?

    var body: some View {
        ZStack {
            if let manager = pool.activeManager {
                BrowserWebView(manager: manager)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(ObjectIdentifier(manager.webView))
                // [T-ios-webview-error-ui] Safari-style error overlay for
                // agent/manual navigation failures (blank page otherwise).
                BrowserLoadErrorOverlay(manager: manager)
            } else {
                Color(UIColor.systemBackground)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if agentDriving {
                ZStack {
                    // Blocks touches on the page without dimming it, so
                    // the user can watch what the agent does.
                    Color.clear
                        .contentShape(Rectangle())
                    BrowserAgentGlow()
                    BrowserAgentActivityCard(activity: pool.currentAgentActivity,
                                             takeoverPending: takeoverPending,
                                             onTakeover: onTakeover)
                        .padding(24)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: agentDriving)
    }
}

// MARK: - Fullscreen

/// [FIX-261104-05] The browser page covering the whole screen, like a page
/// opened from a minis:// link. Pull the handle at the top down, or tap the
/// button at the bottom right, to go back to the sheet. Same tabs, same page: the
/// WKWebView moves here and back, nothing reloads.
private struct BrowserFullscreenPage: View {
    @ObservedObject var pool: BrowserTabPool
    let isTakeoverActive: Bool
    let onTakeover: (() -> Void)?
    let onHandBack: (() -> Void)?
    let onExit: () -> Void

    @State private var pullOffset: CGFloat = 0
    @State private var leaving = false

    /// How far the handle has to travel, or be flung, to close.
    private static let exitDistance: CGFloat = 120
    private static let exitFling: CGFloat = 320

    private var actionInFlight: Bool { !pool.agentActivities.isEmpty }
    private var agentDriving: Bool {
        isTakeoverActive ? actionInFlight : (actionInFlight || pool.isAgentBrowsing)
    }
    private var userInControl: Bool { isTakeoverActive && !actionInFlight }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: 0) {
                    BrowserPageStage(pool: pool,
                                     agentDriving: agentDriving,
                                     takeoverPending: isTakeoverActive,
                                     onTakeover: onTakeover)
                        .ignoresSafeArea(.container, edges: [.top, .bottom, .horizontal])
                    if let manager = pool.activeManager {
                        BrowserDownloadBanner(manager: manager)
                    }
                }
                .background(Color(UIColor.systemBackground).ignoresSafeArea())
                .overlay(alignment: .top) {
                    // Just under a notch or Dynamic Island, mostly in the
                    // band the page leaves free there: touches on the island
                    // itself go to the system. With no band (iPad) at the top.
                    pullHandle(screenHeight: proxy.size.height)
                        .padding(.top, max(0, proxy.safeAreaInsets.top - Self.handleIntoBand))
                        .ignoresSafeArea(.container, edges: .top)
                }
                .overlay(alignment: .bottomTrailing) { exitControls }
                .offset(y: pullOffset)
            }
        }
        .readerLifetime(pool)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onDisappear {
            // The sheet is gone too (closed under the cover): the page is
            // offscreen again, so it gets its agent viewport back, as the
            // sheet does when it closes. Back in the sheet it has a window.
            for tab in pool.tabs where !WebViewPlacement.shared.isShownInSlot(tab.manager.webView) {
                tab.manager.restoreViewportFrame()
            }
        }
    }

    private static let handleHeight: CGFloat = 30
    /// How far the handle reaches up into the top safe-area band.
    private static let handleIntoBand: CGFloat = 10

    /// Bottom right, where minis:// pages keep their menu: the top corners
    /// are where pages put their own buttons.
    private var exitControls: some View {
        HStack(spacing: 8) {
            // The address field is not here, and Hand Back must stay
            // reachable.
            if userInControl, let onHandBack {
                BrowserTakeoverControl(onHandBack: onHandBack, overPage: true)
            }
            Button(action: onExit) {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(
                        width: LiquidGlassChromeSizeSettings.controlDiameter,
                        height: LiquidGlassChromeSizeSettings.controlDiameter
                    )
                    .background(Circle().fill(.ultraThinMaterial))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.28), radius: 12, y: 4)
            }
            .accessibilityLabel(Text("Exit Fullscreen"))
        }
        .padding(.trailing, 18)
        .padding(.bottom, 18)
        .animation(.easeInOut(duration: 0.3), value: userInControl)
    }

    /// A small strip at the top centre: dragging it down carries the page
    /// with it and closes past the threshold. Only this strip listens, so
    /// every other drag stays the page's, scrolls and inner scrollers too.
    private func pullHandle(screenHeight: CGFloat) -> some View {
        Capsule()
            .fill(Color.white.opacity(0.85))
            .frame(width: 40, height: 5)
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            .frame(width: 160, height: Self.handleHeight)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { value in
                        guard !leaving else { return }
                        pullOffset = max(0, value.translation.height)
                    }
                    .onEnded { value in
                        guard !leaving else { return }
                        if value.translation.height > Self.exitDistance
                            || value.predictedEndTranslation.height > Self.exitFling {
                            leave(screenHeight: screenHeight)
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { pullOffset = 0 }
                        }
                    }
            )
            .onTapGesture(perform: onExit)
            .accessibilityElement()
            .accessibilityLabel(Text("Exit Fullscreen"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onExit() }
    }

    /// Finish the pull: the page slides off the bottom, then the cover goes
    /// without its own slide, which would start again from the top.
    private func leave(screenHeight: CGFloat) {
        leaving = true
        withAnimation(.easeOut(duration: 0.2)) { pullOffset = screenHeight }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { onExit() }
        }
    }
}

// [UI-261020-03] Building blocks of the browser sheet: a modern tab strip,
// a Safari-style address field, the tab overview grid, and the "Minis is
// operating" glow + centred action card shown while an agent drives the page.

// MARK: - Action labels

extension BrowserAction {
    /// User-facing verb for the action card.
    var activityLabel: LocalizedStringKey {
        switch self {
        case .navigate: return "Opening page"
        case .screenshot: return "Taking a screenshot"
        case .click: return "Clicking"
        case .type: return "Typing"
        case .getText: return "Reading text"
        case .scroll: return "Scrolling"
        case .getPageInfo: return "Reading page info"
        case .executeJS: return "Running a script"
        case .findElements: return "Finding elements"
        case .hover: return "Hovering"
        case .getReadable: return "Reading the page"
        case .setUserAgent: return "Switching user agent"
        case .setViewport: return "Resizing the page"
        case .getBackbone: return "Reading page structure"
        case .fetch: return "Fetching"
        case .newTab: return "Opening a tab"
        case .closeTab: return "Closing a tab"
        case .listTabs: return "Listing tabs"
        case .getCookies: return "Reading cookies"
        case .setCookies: return "Setting cookies"
        case .scrollAndCollect: return "Scrolling and collecting"
        case .waitForDomStable: return "Waiting for the page"
        }
    }

    var activitySymbol: String {
        switch self {
        case .navigate, .newTab: return "safari"
        case .screenshot: return "camera.viewfinder"
        case .click: return "cursorarrow.click"
        case .type: return "keyboard"
        case .scroll, .scrollAndCollect: return "arrow.up.and.down"
        case .hover: return "cursorarrow"
        case .executeJS: return "chevron.left.forwardslash.chevron.right"
        case .findElements: return "viewfinder"
        case .fetch: return "arrow.down.doc"
        case .closeTab: return "xmark.square"
        case .listTabs: return "square.on.square"
        case .getCookies, .setCookies: return "key"
        case .setUserAgent, .setViewport: return "rectangle.and.pencil.and.ellipsis"
        case .waitForDomStable: return "hourglass"
        case .getText, .getPageInfo, .getReadable, .getBackbone: return "doc.text.magnifyingglass"
        }
    }
}

// MARK: - Agent glow

/// Animated gradient glow along the edges of the web content while an agent
/// operates it. Driven by a TimelineView, so it only animates while on
/// screen; static under Reduce Motion.
struct BrowserAgentGlow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let colors: [Color] = [
        Color(red: 0.55, green: 0.36, blue: 1.0),
        Color(red: 0.20, green: 0.55, blue: 1.0),
        Color(red: 0.18, green: 0.85, blue: 0.95),
        Color(red: 1.0, green: 0.45, blue: 0.70),
        Color(red: 1.0, green: 0.62, blue: 0.28),
        Color(red: 0.55, green: 0.36, blue: 1.0),
    ]

    var body: some View {
        if reduceMotion {
            glow(angle: .degrees(0), breath: 0.5)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                glow(angle: .degrees((t * 90).truncatingRemainder(dividingBy: 360)),
                     breath: 0.5 + 0.5 * sin(t * 2.2))
            }
        }
    }

    private func glow(angle: Angle, breath: Double) -> some View {
        let gradient = AngularGradient(colors: Self.colors, center: .center, angle: angle)
        return ZStack {
            Rectangle()
                .strokeBorder(gradient, lineWidth: 14)
                .blur(radius: 16)
                .opacity(0.55 + 0.35 * breath)
            Rectangle()
                .strokeBorder(gradient, lineWidth: 2.5)
                .opacity(0.9)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Agent activity card

/// The card in the middle of the page while an agent operates it: what it
/// is doing (verb, raw action name, target) and the way to take over.
struct BrowserAgentActivityCard: View {
    let activity: BrowserTabPool.AgentActivity?
    /// Takeover requested; the agent stops after the action in flight.
    let takeoverPending: Bool
    let onTakeover: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: activity?.action.activitySymbol ?? "sparkles")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.tint)
                    .frame(width: 30, height: 30)
                    .modifier(PulseIfAvailable())
                VStack(alignment: .leading, spacing: 2) {
                    if let activity {
                        Text(activity.action.activityLabel)
                            .font(.system(size: 15, weight: .semibold))
                        Text(verbatim: activity.detail.map { "\(activity.action.rawValue) · \($0)" }
                             ?? activity.action.rawValue)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text("Minis is browsing")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
            }
            .id(activity?.id)
            .transition(.opacity)

            if takeoverPending {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Taking over after this step…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            } else if let onTakeover {
                Button(action: onTakeover) {
                    Label("Take Over", systemImage: "hand.raised.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(minWidth: 200, maxWidth: 300)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.18), radius: 18, y: 6)
        .animation(.easeInOut(duration: 0.2), value: activity?.id)
        .animation(.easeInOut(duration: 0.2), value: takeoverPending)
    }
}

private struct PulseIfAvailable: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17, *) {
            content.symbolEffect(.pulse, options: .repeating)
        } else {
            content
        }
    }
}

/// Shown beside the address field while the user has taken over, so the page
/// stays uncovered. "You're in control" opens for a few seconds, then the
/// control folds to its two icons: the hand opens the hint again, the arrow
/// hands back.
struct BrowserTakeoverControl: View {
    let onHandBack: () -> Void
    /// Sits on the page (fullscreen) rather than in the address row. It stays
    /// folded on arrival there, because the hint would cover the page.
    let overPage: Bool

    @State private var showsHint: Bool
    /// Bumped per hint opening, so a reopened hint gets its full time.
    @State private var hintOpenings = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let hintSeconds: UInt64 = 3

    init(onHandBack: @escaping () -> Void, overPage: Bool = false) {
        self.onHandBack = onHandBack
        self.overPage = overPage
        _showsHint = State(initialValue: !overPage)
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: toggleHint) {
                HStack(spacing: 6) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.orange)
                    if showsHint {
                        Text("You're in control")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(overPage ? Color.white : Color.primary)
                            .lineLimit(1)
                            .fixedSize()
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 11)
                .frame(height: 38)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("You're in control"))
            .accessibilityValue(Text("Minis is paused"))

            Button(action: onHandBack) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 38, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Hand Back"))
        }
        .background(overPage ? AnyShapeStyle(Color.black.opacity(0.5))
                             : AnyShapeStyle(Color(UIColor.tertiarySystemFill)),
                    in: Capsule())
        .layoutPriority(1)
        .onAppear {
            AccessibilityAnnouncer.announce(NSLocalizedString("You're in control", comment: ""))
        }
        .task(id: hintOpenings) {
            guard showsHint else { return }
            try? await Task.sleep(nanoseconds: Self.hintSeconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            setHint(false)
        }
    }

    private func toggleHint() {
        setHint(!showsHint)
        hintOpenings += 1
    }

    private func setHint(_ shown: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { showsHint = shown }
    }
}

// MARK: - Site icon

/// Letter tile standing in for a favicon: first letter of the host on a
/// colour derived from it, so each site keeps the same tile.
struct BrowserSiteIcon: View {
    let urlString: String
    var size: CGFloat = 16

    var body: some View {
        let host = Self.host(urlString)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(host.isEmpty ? Color.secondary.opacity(0.25) : Self.color(for: host))
            if host.isEmpty {
                Image(systemName: "globe")
                    .font(.system(size: size * 0.6, weight: .semibold))
                    .foregroundStyle(.secondary)
            } else {
                Text(verbatim: String(host.prefix(1)).uppercased())
                    .font(.system(size: size * 0.6, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }

    static func host(_ urlString: String) -> String {
        guard let host = URL(string: urlString)?.host?.lowercased() else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private static func color(for host: String) -> Color {
        let hue = Double(host.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value } % 360) / 360
        return Color(hue: hue, saturation: 0.55, brightness: 0.78)
    }
}

// MARK: - Tab strip

/// Horizontally scrolling tabs: site tile, title, close; the selected tab is
/// a raised card. New Tab sits at the end.
struct BrowserTabStrip: View {
    @ObservedObject var pool: BrowserTabPool
    let enabled: Bool
    let onNewTab: () -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(pool.tabs) { tab in
                        BrowserTabChip(manager: tab.manager,
                                       fallbackTitle: tabFallbackTitle(tab.id),
                                       isSelected: tab.id == pool.selectedTabId,
                                       canClose: enabled,
                                       onSelect: { pool.selectedTabId = tab.id },
                                       onClose: { _ = pool.closeTab(id: tab.id) })
                            .id(tab.id)
                    }
                    Button(action: onNewTab) {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 30, height: 30)
                            .background(Color(UIColor.tertiarySystemFill), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled || pool.tabs.count >= BrowserTabPool.maxTabs)
                    .accessibilityLabel(Text("New Tab"))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
            .onChange(of: pool.selectedTabId) { id in
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .allowsHitTesting(enabled)
    }

    private func tabFallbackTitle(_ id: Int) -> String {
        String(format: AppLocalized("Tab %d"), id + 1)
    }
}

/// One tab. Observes its own manager so title / URL changes refresh it.
private struct BrowserTabChip: View {
    @ObservedObject var manager: BrowserUseManager
    let fallbackTitle: String
    let isSelected: Bool
    let canClose: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            BrowserSiteIcon(urlString: manager.currentURL, size: 16)
            Text(verbatim: title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .lineLimit(1)
                .frame(maxWidth: 130, alignment: .leading)
            if manager.isLoading {
                ProgressView().controlSize(.mini)
            }
            if canClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close Tab"))
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, canClose ? 4 : 10)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? Color(UIColor.systemBackground) : Color(UIColor.tertiarySystemFill))
                .shadow(color: .black.opacity(isSelected ? 0.10 : 0), radius: 3, y: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onTapGesture(perform: onSelect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var title: String {
        if !manager.pageTitle.isEmpty { return manager.pageTitle }
        let host = BrowserSiteIcon.host(manager.currentURL)
        return host.isEmpty ? fallbackTitle : host
    }
}

// MARK: - Address field

/// Safari-style field: shows the lock + host while idle, the full URL while
/// editing, reload / stop inside, and a thin load-progress line underneath.
struct BrowserAddressField: View {
    @ObservedObject var manager: BrowserUseManager
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let enabled: Bool
    let onSubmit: (String) -> Void
    let onReload: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            if !focused.wrappedValue {
                Image(systemName: isSecure ? "lock.fill" : "globe")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            ZStack(alignment: .leading) {
                TextField("Search or enter URL", text: $text)
                    .font(.system(size: 14))
                    .foregroundStyle(focused.wrappedValue ? Color.primary : Color.clear)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .focused(focused)
                    .onSubmit {
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        onSubmit(trimmed)
                    }
                if !focused.wrappedValue {
                    Text(verbatim: displayHost.isEmpty ? " " : displayHost)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .allowsHitTesting(false)
                    if displayHost.isEmpty {
                        Text("Search or enter URL")
                            .font(.system(size: 14))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .allowsHitTesting(false)
                    }
                }
            }
            if focused.wrappedValue {
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Button {
                    if manager.isLoading { manager.stopLoading() } else { onReload() }
                } label: {
                    Image(systemName: manager.isLoading ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(manager.isLoading ? "Stop" : "Reload"))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(Color(UIColor.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .bottom) {
            BrowserReaderLoadingProgressBar(progress: CGFloat(manager.pageLoadProgress), isLoading: manager.isLoading)
                .frame(height: 2)
                .padding(.horizontal, 10)
        }
        .disabled(!enabled)
    }

    private var isSecure: Bool { manager.currentURL.lowercased().hasPrefix("https://") }

    private var displayHost: String {
        BrowserSiteIcon.host(manager.currentURL).isEmpty
            ? manager.currentURL
            : (URL(string: manager.currentURL)?.host ?? manager.currentURL)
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
        isSlideFromTrailing: @escaping @MainActor (Item) -> Bool = { _ in false },
        interactiveCover: NagramCoverSwipeRequest? = nil,
        interactiveCoverItem: Item? = nil,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> SheetContent
    ) -> some View {
        modifier(BrowserReaderPresentation(item: item, isBrowser: isBrowser,
                                           isFullScreen: isFullScreen,
                                           isSlideFromTrailing: isSlideFromTrailing,
                                           interactiveCover: interactiveCover,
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
    let isSlideFromTrailing: @MainActor (Item) -> Bool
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
            .nagramHorizontalSlideCover(item: routeHorizontalFullScreen(), isSlideFromTrailing: isSlideFromTrailing,
                                         interactiveCover: interactiveCover,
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

// MARK: - Tab overview

struct BrowserTabOverview: View {
    @ObservedObject var pool: BrowserTabPool
    let canEdit: Bool
    let onNewTab: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var appTheme

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(pool.tabs) { tab in
                        BrowserTabCard(manager: tab.manager,
                                       isSelected: tab.id == pool.selectedTabId,
                                       canClose: canEdit,
                                       onSelect: {
                                           pool.selectedTabId = tab.id
                                           dismiss()
                                       },
                                       onClose: { _ = pool.closeTab(id: tab.id) })
                    }
                }
                .padding(16)
            }
            .background(appTheme.isDefault ? Color(UIColor.systemGroupedBackground) : appTheme.pageBg)
            .navigationTitle(Text("Tabs"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        onNewTab()
                        dismiss()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .medium))
                            .modifier(LiquidGlassNavBarIconChrome())
                    }
                    .disabled(!canEdit || pool.tabs.count >= BrowserTabPool.maxTabs)
                    .accessibilityLabel(Text("New Tab"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Text("Done")
                            .modifier(LiquidGlassNavBarPillChrome())
                    }
                }
            }
        }
        .modifier(LiquidGlassSheetChrome(installsTopFeather: true))
    }
}

private struct BrowserTabCard: View {
    @ObservedObject var manager: BrowserUseManager
    let isSelected: Bool
    let canClose: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    @Environment(\.appTheme) private var appTheme

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let shot = manager.lastScreenshot {
                        Image(uiImage: shot)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            appTheme.isDefault ? Color(UIColor.secondarySystemGroupedBackground) : appTheme.secondaryBg
                            BrowserSiteIcon(urlString: manager.currentURL, size: 44)
                        }
                    }
                }
                .frame(height: 190)
                .frame(maxWidth: .infinity)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)
                        .strokeBorder(isSelected ? appTheme.controlTint : Color.primary.opacity(0.08),
                                      lineWidth: isSelected ? 3 : 0.5)
                )
                if canClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.black.opacity(0.55), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(6)
                    .accessibilityLabel(Text("Close Tab"))
                }
            }
            HStack(spacing: 5) {
                BrowserSiteIcon(urlString: manager.currentURL, size: 14)
                Text(verbatim: manager.pageTitle.isEmpty ? BrowserSiteIcon.host(manager.currentURL) : manager.pageTitle)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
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
            shape: RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous),
            style: .popup,
            fallbackMaterial: .regularMaterial,
            shadowCornerRadius: LiquidGlassPopupMetrics.cornerRadius,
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

// Independent tokens keep an overlapping fullscreen/sheet transition balanced.
private struct BrowserReaderLifetime: ViewModifier {
    @ObservedObject var pool: BrowserTabPool
    @State private var token = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear {
                pool.beginReader(token)
                if pool.tabs.isEmpty { pool.ensureTabForUI() }
            }
            .onChange(of: pool.tabs.isEmpty) { empty in
                if empty { pool.restoreReclaimedReader() }
            }
            .onDisappear { pool.endReader(token) }
    }
}

private extension View {
    func readerLifetime(_ pool: BrowserTabPool) -> some View {
        modifier(BrowserReaderLifetime(pool: pool))
    }
}
