#!/usr/bin/env python3
"""
Nagram Optics, Edge Feathering & Pure UIKit Context Menu Regression Gate.
Runs on Linux & macOS (Tier 1 static parse + Tier 2 executable Swift logic & wiring contracts).
"""
from pathlib import Path
import os
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / 'src/ios'


def read(rel: str) -> str:
    return (IOS / rel).read_text(encoding='utf-8')


def slice_between(text: str, start: str, end: str, label: str) -> str:
    i = text.find(start)
    assert i >= 0, f'missing start marker for {label}: {start}'
    j = text.find(end, i + len(start))
    assert j >= 0, f'missing end marker for {label}: {end}'
    return text[i + len(start):j]


def check_wiring_contracts():
    optics = read('Views/ContentView/Support/NagramOptics.swift')
    wallpaper = read('Views/Chat/AIChatView/Support/ChatWallpaper.swift')
    popover = read('Views/ContentView/Support/LiquidGlassPopoverMenu.swift')
    surface = read('Views/ContentView/Support/LiquidGlassSurface.swift')
    nav_mod = read('Views/Chat/AIChatView/Toolbar/NavBarModifiers.swift')
    input_bar = read('Views/Chat/AIChatView/AIChatView+InputBar.swift')
    input_popups = read('Views/Chat/AIChatView/AIChatView+InputPopups.swift')
    ai_chat = read('Views/Chat/AIChatView/AIChatView.swift')
    link_drop = read('Views/Chat/AIChatView/AIChatView+LinkAndDrop.swift')
    minis_app = read('MinisApp.swift')
    browser_mgr = read('Agent/BrowserUse/BrowserUseManager.swift')
    sidebar_chrome = read('Views/ContentView/Sidebar/SidebarNavigationChrome.swift')
    floating_surface = read('Views/ContentView/Sidebar/FloatingSidebarSurface.swift')
    native_accordion = read('Views/ContentView/ContentView+NativeAccordion.swift')
    accordion = read('Views/ContentView/Sidebar/NativeAccordionList.swift')
    accordion_layout = read('Views/ContentView/Sidebar/AccordionCollectionLayout.swift')
    rows = read('Views/ContentView/Sidebar/SessionListRows.swift')
    fab = read('Views/ContentView/ContentView+FAB.swift')
    infra = read('Agent/MessageList/MessageListInfrastructure.swift')
    grouped_list = read('Views/ContentView/Support/NagramGroupedListStyle.swift')
    settings_chrome = read('Views/ContentView/Support/NagramSettingsChrome.swift')
    content_view = read('Views/ContentView/ContentView.swift')
    settings_sheet = read('Views/Settings/SettingsSheet.swift')
    backup_icon = read('Views/Settings/BackupCategoryIcon.swift')
    shared_folders = read('Views/Settings/SharedFoldersSettingsView.swift')
    storage_mgmt = read('Views/Settings/StorageManagementView.swift')
    mount_detail = read('Views/Settings/MountDetailView.swift')
    backup_settings = read('Views/Settings/BackupSettingsView.swift')
    backup_restore_container = read('Views/Settings/BackupAndRestoreView.swift')
    cloud_sync = read('Views/Settings/CloudSyncSettingsView.swift')
    env_vars = read('Views/Settings/EnvironmentVariablesView.swift')
    helper_settings = read('Views/Settings/HelperSettingsView.swift')
    provider_instances = read('Views/Providers/ProviderInstancesView.swift')
    provider_row_cache = read('Providers/ProviderRowCredentialCache.swift')
    delete_sheet = read('Views/ContentView/Sheets/DeleteConfirmSheet.swift')
    export_sheet = read('Views/ContentView/Sheets/ExportPreviewSheet.swift')
    selection_toolbar = read('Views/ContentView/ContentView+SelectionToolbar.swift')
    file_browser = read('Views/Rootfs/FileBrowserView.swift')
    chat_share = read('Views/Chat/ChatShareSelectionView.swift')
    compact_sheet = read('Views/Chat/AIChatView/Sheets/CompactSummarySheet.swift')
    session_memory = read('Views/Chat/SessionMemoryView.swift')
    unified_model_picker = read('Views/Providers/UnifiedModelPicker.swift')
    browser_sheet = read('Agent/BrowserUse/BrowserSheetView.swift')
    model_groups = read('Views/Providers/ModelGroupsView.swift')
    mounted_folders = read('Views/Settings/MountedFoldersSettingsView.swift')
    offload_perms = read('Views/Settings/OffloadPermissionSettingsView.swift')
    log_mgmt = read('Views/Settings/LogManagementView.swift')
    session_list = read('Views/ContentView/ContentView+SessionList.swift')
    chat_colors = read('Views/Chat/AIChatView/Support/ChatColors.swift')
    chat_input_bar = read('Views/Chat/ChatInputBar.swift')
    assistant_block = read('Views/Chat/AssistantBlockView.swift')
    footer_v3 = read('Agent/MessageList/CollectionViewMessageListV3/Cells/BridgedAssistantFooterV3.swift')
    user_ask = read('Views/Chat/UserAskCardView.swift')
    helper_block = read('Views/Chat/HelperBlockView.swift')
    tool_live = read('Views/Chat/ToolLiveSheet.swift')
    chat_export = read('Views/Chat/ChatExportRenderer.swift')
    minis_media = read('Views/Chat/MinisMediaViews.swift')
    web_preview = read('Views/Chat/WebPreviewSheet.swift')
    table_att = read('Views/Chat/Markdown/Attachments/Table/TableAttachment.swift')
    minis_toast = read('Shared/Platform/MinisToast.swift')
    nav_title = read('Views/Chat/AIChatView/AIChatView+NavigationTitle.swift')
    composer_surface = read('Views/Chat/AIChatView/Composer/ComposerSurface.swift')
    toolbar_host = read('Views/Chat/AIChatView/Toolbar/ChatToolbarHost.swift')
    offload_dialog = read('Views/Chat/OffloadPermissionDialog.swift')
    sidebar_surfaces = read('Views/ContentView/Sidebar/SidebarSurfaces.swift')
    session_row = read('Views/ContentView/Sidebar/SessionRow.swift')
    markdown_bridge = read('Views/Chat/Markdown/Bridge/SelectableMarkdownView.swift')
    markdown_coord = read('Views/Chat/Markdown/Bridge/SelectableMarkdownView+Coordinator.swift')
    mcp_view = read('Views/MCP/MCPIntegrationsView.swift')
    icloud_backup = read('Views/Backup/ICloudBackupView.swift')
    minis_ui_view = read('Views/Chat/AIChatView/MinisUI/MinisUIView.swift')
    minis_ui_map = read('Views/Chat/AIChatView/MinisUI/MinisUIMapView.swift')
    markdown_theme = read('Views/Chat/Markdown/Support/MarkdownTheme.swift')
    code_block_att = read('Views/Chat/Markdown/Attachments/CodeBlockAttachment.swift')
    layout_mgr = read('Views/Chat/Markdown/TextKit/MinisLayoutManager.swift')
    table_cell_views = read('Views/Chat/Markdown/Attachments/Table/TableCellViews.swift')
    v3_bindings = read('Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Bindings.swift')
    v3_sheets = read('Agent/MessageList/CollectionViewMessageListV3/Sheets/MessageListV3SheetPresenters.swift')
    ai_chat_messages = read('Views/Chat/AIChatView/AIChatView+MessagesArea.swift')
    move_sheet = read('Views/Chat/AIChatView/Sheets/MoveToSessionSheet.swift')
    skills_mgmt = read('Views/Skills/SkillsManagementView.swift')
    session_skills = read('Views/Chat/SessionSkillsView.swift')
    skill_store = read('Agent/Session/SkillStore.swift')
    chat_search_bar = read('Views/Chat/AIChatView/Overlays/ChatSearchBar.swift')
    ish_terminal = read('Views/Rootfs/ISHTerminalView.swift')
    mcp_integrations = read('Views/MCP/MCPIntegrationsView.swift')
    usage_stats = read('Views/Chat/UsageStatsView.swift')
    thinking_rules = read('Views/Providers/ThinkingRulesSection.swift')
    model_group_detail = read('Views/Providers/ModelGroupDetailView.swift')
    appearance_settings = read('Views/Settings/AppearanceSettingsView.swift')
    chat_msg_views = read('Views/Chat/ChatMessageViews.swift')
    composer_controls = read('Views/Chat/AIChatView/AIChatView+ComposerControls.swift')
    mic_button = read('Views/Chat/AIChatView/Composer/MicButton.swift')
    send_button = read('Views/Chat/AIChatView/Composer/ChatSendButton.swift')
    inline_voice = read('Views/Chat/Voice/InlineVoiceInputView.swift')
    soul_settings = read('Views/Settings/SoulSettingsView.swift')
    memory_mgmt = read('Views/Settings/MemoryManagementView.swift')
    content_layout = read('Views/ContentView/ContentView+Layout.swift')
    sidebar_toolbar = read('Views/ContentView/ContentView+SidebarToolbar.swift')
    audio_playback = read('Views/Chat/Media/AudioPlayback.swift')
    chat_models = read('Agent/Chat/ChatModels.swift')
    chat_store_models = read('Agent/Chat/ChatStoreModels.swift')
    raw_conv = read('Agent/Chat/RawMessage+Conversion.swift')
    agent_loop = read('Agent/Chat/AIChatViewModel+AgentLoop.swift')
    vm_persist = read('Agent/Chat/AIChatViewModel+Persistence.swift')
    provider_factory = read('Agent/Chat/AIChatViewModel+ProviderFactory.swift')
    thinking_level = read('Agent/Chat/AIChatViewModel+ThinkingLevel.swift')
    whole_msg_v3 = read('Agent/MessageList/CollectionViewMessageListV3/Cells/BridgedWholeMessageV3.swift')
    footer_height_v3 = read('Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+FooterHeight.swift')
    msg_layout = read('Agent/MessageList/MessageListLayout.swift')
    v3_snapshot = read('Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Snapshot.swift')

    session_list = read('Views/ContentView/ContentView+SessionList.swift')
    stack_container = slice_between(session_list, 'private var stackList: some View',
                                    'private func stackListBody', 'home list renderer boundary')
    top_search = slice_between(session_list, '.overlay(alignment: .top) {\n            if !isSelecting',
                               '// Hardware', 'stable top search owner')
    checks = [
        ('stackListRenderer' in stack_container
         and '.overlay(alignment: .bottom)' in stack_container
         and 'stackBottomControls' in stack_container
         and 'homeSearchRow' not in native_accordion and 'fabRow' not in native_accordion
         and 'homeSearchRow' not in slice_between(session_list, 'private func stackListBody',
                                                  'private var splitList', 'search results list'),
         'Bottom search keeps one field across empty/nonempty query renderer swaps'),
        ('SidebarTopSearchBar(' in top_search and 'searchFocused: $searchFocused' in top_search
         and 'isSearching' not in top_search,
         'Top search keeps its existing query-independent overlay and focus binding'),
        # 1. Nagram Optics runtime & parameters
        ('CABackdropLayer' in optics and 'gaussianBlur' in optics and 'colorMatrix' in optics and 'variableBlur' in optics,
         'NagramOptics declares CABackdropLayer + gaussianBlur + colorMatrix + variableBlur'),
        ('2.6705' in optics or '2.67' in optics, 'NagramOptics uses Nagram saturation colorMatrix'),
        ('NagramOpticsThemeBridge' in optics, 'NagramOptics stays zero-dependency via NagramOpticsThemeBridge'),
        ('NagramOpticsBridgeInstaller.installIfNeeded()' in minis_app,
         'MinisApp installs NagramOpticsThemeBridge on launch'),
        # 2. Seamless wallpaper & edge feathering (Option A Nagram proportions)
        ('ChatWallpaperBackdropView()' in ai_chat, 'AIChatView mounts ChatWallpaperBackdropView'),
        ('NagramChatEdgeEffect' in nav_mod and 'edge: .top' in nav_mod and 'chatCapsuleHeight + 40' in nav_mod
         and 'trimsBlurFeather: false' in nav_mod and 'topChromeHeight' in nav_mod and 'max(100.0,' in nav_mod,
         'NavBarModifiers uses NagramChatEdgeEffect(.top) with full 80pt blur feather, dynamic topChromeHeight banner extension, and 36pt base extension below capsule row'),
        ('b.height - 24.0' in optics and 'maxBlurRadius: CGFloat = 1.0' in optics and 'vb.maxBlurRadius = 1.0' in optics
         and 'trimsBlurFeather' in optics,
         'NagramEdgeEffectUIView uses Option A blurHeight (height - 24), maxBlurRadius = 1.0, and supports full 80pt chat blur feather'),
        ('isCustomImageWallpaper()' in optics and '0.70 : 0.75' in optics and '(edge == .top) ? 0.85 : 0.94' in optics
         and 'isCustomImageWallpaper' in wallpaper,
         'NagramEdgeEffectUIView uses Nagram top alphas (0.70 image / 0.75 preset wallpaper / 0.85 solid)'),
        ('NagramChatEdgeEffect' in input_bar and 'edge: .bottom' in input_bar,
         'AIChatView+InputBar uses NagramChatEdgeEffect(.bottom)'),
        ('NagramEdgeEffectUIView' in sidebar_chrome and 'fallbackPageBackground()' in optics and 'band + 24' in sidebar_chrome,
         'SidebarNavigationChrome shares the theme-aware Nagram top veil with the native list'),
        ('if !nativeFeather { topChromeFade }' in sidebar_chrome
         and 'ownsLegacyTopFeather: usesIdleNativeSidebar' in native_accordion
         and 'view.insertSubview(feather, aboveSubview: collection)' in accordion
         and 'updateNativeTopFeatherBaseFrame(navTop: navTop)' in accordion
         and 'if #available(iOS 26.0, *) { return false }' in accordion,
         'Legacy Home paints its feather above its moving native list, using the list inset instead of the SwiftUI overlay'),
        ('SidebarTopSearchPageAnchor(' in read('Views/ContentView/ContentView+SessionList.swift')
         and 'homeBarBottom - overlayTop' in sidebar_chrome
         and 'nav.transitionCoordinator == nil' in accordion
         and 'rememberHomeBarBottom(lastKnownNavBarBottom)' in accordion,
         'Idle compact Home search keeps its measured Home bar anchor despite transient overlay geometry'),
        ('[.top, .bottom]' in floating_surface and 'LiquidGlassLegacySettings.defaultsKey' in floating_surface,
         'FloatingSidebarSurface extends native session list behind top navigation chrome when Liquid Glass is active'),
        ('resolvedTopInset()' in accordion and 'viewSafeAreaInsetsDidChange()' in accordion and 'lastKnownNavBarBottom' in accordion,
         'NativeAccordionController resolves nav-bar top inset safely without push/pop jump'),
        ('.ultraThinMaterial' not in native_accordion and 'Color.clear' in native_accordion and 'fallbackPageBackground()' in native_accordion,
         'StickySectionLabelBackdrop uses transparent Color.clear under Liquid Glass without gray strip'),
        ('min(max(y, top), ends[indexPath.section] + translation - s.labelHeight)' in accordion_layout,
         'AccordionCollectionLayout keeps section labels sticky below the navigation bar'),
        # 3. Pure UIKit window-hosted context menu (no modal VC stealing keyboard)
        ('NagramContextMenuOverlayView' in popover and 'sourceWindow' in popover,
         'LiquidGlassPopoverMenu hosts overlay directly in UIWindow'),
        ('present(vc' not in popover and '.present(controller' not in popover,
         'LiquidGlassPopoverMenu never presents a modal VC that drops the keyboard'),
        ('NagramGlassUIView' in popover, 'LiquidGlassPopoverMenu uses real NagramGlassUIView'),
        ('NagramGlassSwiftUIBackdrop' in surface, 'LiquidGlassSurface routes to NagramGlassSwiftUIBackdrop'),
        ('NagramKeyboardTracker.shared.start()' in popover and 'UIResponder.keyboardWillChangeFrameNotification' in popover,
         'NagramKeyboardTracker observes keyboard frame notifications globally'),
        ('expandedItemID' in popover and 'toggleSubmenu' in popover and 'pageStack' not in popover,
         'NagramMenuPageView uses inline submenu expansion without page-push jump'),
        ('maxWidth - 26' not in popover and 'reserveLeadingGutter' in popover,
         'Leading disclosure chevron sits in left gutter aligned with sibling titles'),
        ('showsVerticalScrollIndicator = scrollable' in popover and 'alwaysBounceVertical = scrollable' in popover,
         'Overflowing menus enable vertical bounce and scroll indicators'),
        ('composerAnchorProbe' in ai_chat and 'LiquidGlassAnchorProbeView(probe: composerAnchorProbe)' in input_bar,
         'Composer card exposes live LiquidGlassAnchorProbe for + attachment menu'),
        ('CADisplayLink' in popover and 'liveWindowFrame' in popover,
         'Anchored popovers track live anchor view frames smoothly across keyboard animations'),
        # 4. Input popups live backdrop (no compositingGroup flattening)
        (re.search(r'^\s*\.compositingGroup\(\)', input_popups, re.M) is None,
         'AIChatView+InputPopups does not flatten CABackdropLayer'),
        # 5. Chat links open primary BrowserSheetView + Browser KVO for back/forward
        ('openChatLinkInPrimaryBrowser' in link_drop, 'Chat links open primary BrowserSheetView'),
        (r'\.canGoBack' in browser_mgr and r'\.canGoForward' in browser_mgr,
         'BrowserUseManager observes WKWebView.canGoBack and .canGoForward via KVO'),
        # 6. Home sidebar theme consistency + synchronous Search FAB
        ('ThemedSidebarPageBackground' in rows, 'SessionListRows uses ThemedSidebarPageBackground'),
        ('applyThemeBackground()' in accordion, 'NativeAccordionList syncs background with active ChatTheme'),
        ('if !sessions.isEmpty' not in fab, 'Search FAB renders synchronously alongside New Chat FAB'),
        # 7. Send flight cell reuse hygiene
        ('"nagramSendTransform"' in infra and '"nagramSendOpacity"' in infra,
         'SelfSizingCell.prepareForReuse clears send-flight animations'),
        # 8. Unified 20pt insetGrouped card geometry + 56pt row height for iOS 16–25 Liquid Glass
        ('cornerRadius: CGFloat = 20.0' in grouped_list and 'minRowHeight: CGFloat = 56.0' in grouped_list
         and 'horizontalInset: CGFloat = 16.0' in grouped_list and 'sectionSpacing: CGFloat = 24.0' in grouped_list,
         'NagramGroupedListMetrics defines exact 20pt corner, 56pt min row height, 16pt side inset, 24pt section spacing'),
        ('if #available(iOS 26.0, *) { return }' in grouped_list and 'LiquidGlassLegacySettings.isEnabledNow' in grouped_list,
         'NagramGroupedListStyler is strictly iOS 16–25 Liquid Glass gated and no-op on iOS 26+'),
        ('shouldPreserveCustomCornerRadius' in grouped_list and 'className.contains("Hosting")' in grouped_list
         and 'resolveCellBackgroundViews' in grouped_list
         and 'SystemBackgroundView' in grouped_list
         and 'nagramGrouped_systemBgSetConfiguration' in grouped_list
         and 'cell.backgroundView === backgroundView' not in grouped_list,
         'NagramGroupedListStyler discovers _UISystemBackgroundView from cell.subviews (since cell.backgroundView is nil under backgroundConfiguration), hooks setConfiguration:, and preserves custom corners'),
        ('NagramGroupedListStyler.installIfNeeded()' in minis_app
         and '.modifier(NagramGroupedListEnvironmentModifier())' in minis_app,
         'MinisApp installs NagramGroupedListStyler on launch and attaches NagramGroupedListEnvironmentModifier at root'),
        (file_browser.count('.environment(\\.defaultMinListRowHeight, 44)') >= 2
         and '.environment(\\.defaultMinListRowHeight, 44)' in browser_sheet
         and session_list.count('.environment(\\.defaultMinListRowHeight, 44)') >= 2,
         'All non-debug .listStyle(.plain) lists explicitly keep default 44pt min row height'),
        # 9. Modal sheet Settings presentation with Nagram Settings chrome & 29×29pt System-scale icons
        ('isFullScreen: { $0 == .settings }' not in content_view
         and '.browserAwareSheet(item: $activeToolSheet, isBrowser: { $0 == .browser })' in content_view
         and browser_sheet.count('.fullScreenCover(item:') == 1
         and 'usesHorizontalFullScreen(for:' in browser_sheet,
         'SettingsSheet presents via modal sheet without conflicting with browser raised fullScreenCover'),
        ('.modifier(NagramSettingsChrome())' in settings_sheet
         and 'LiquidGlassSheetChrome()' not in settings_sheet
         and 'frame(width: 21, height: 21)' not in settings_sheet
         and settings_sheet.count('NagramSettingsIconBadge(') >= 20,
         'SettingsSheet uses NagramSettingsChrome and 29pt NagramSettingsIconBadge for all rows'),
        ('badgeSize: CGFloat = 29.0' in settings_chrome
         and 'badgeCornerRadius: CGFloat = 7.5' in settings_chrome
         and 'backCapsuleDiameter: CGFloat { LiquidGlassNavBarMetrics.toolbarCapsuleDiameter }' in settings_chrome
         and 'NagramSettingsBackCapsuleButton' in settings_chrome
         and 'NagramSettingsPopGestureDelegate' in settings_chrome
         and 'NagramEdgeEffectUIView' in settings_chrome
         and 'findDescendantNavigationController' in settings_chrome
         and 'compactScrollEdgeAppearance' in settings_chrome
         and 'UICollectionViewListCell' not in settings_chrome,
         'NagramSettingsChrome defines 29pt icon badges, unified 44pt/40pt < glass back capsule, swipe-back preservation, and descendant-safe feathered top nav bar'),
        ('ToolbarItem(placement: .topBarLeading)' not in provider_instances
         and 'EditButton()' not in provider_instances
         and '.environment(\\.editMode, $editMode)' in provider_instances
         and 'LiquidGlassNavBarPillChrome()' in provider_instances
         and 'LiquidGlassNavBarIconChrome()' in provider_instances,
         'ProviderInstancesView keeps leading edge exclusively for < back capsule and places Edit pill beside trailing + circle'),
        # 10. Unified capsule sizing (default 44pt / compact 40pt), modal sheet 38pt/36pt concentric corner radius, 50pt CTA pills & 48pt floating action circles
        ('enum LiquidGlassChromeSizeSettings' in surface
         and 'defaultsKey = "compact40ptChromeEnabled"' in surface
         and 'var diameter: CGFloat? = nil' in surface
         and '.frame(height: LiquidGlassNavBarMetrics.toolbarCapsuleDiameter)' in surface
         and 'enum LiquidGlassSheetMetrics' in surface
         and 'static var cornerRadius: CGFloat { LiquidGlassChromeSizeSettings.sheetCornerRadius }' in surface
         and 'static let ctaHeight: CGFloat = 50.0' in surface
         and 'static let actionCircleDiameter: CGFloat = 48.0' in surface,
         'LiquidGlassSurface aligns nav bar icon/text capsules to 44pt/40pt and defines 38pt/36pt concentric sheet corner, 50pt CTA pill, and 48pt action circle metrics'),
        ('.presentationCornerRadius(LiquidGlassSheetMetrics.cornerRadius)' in surface
         and 'sheet.preferredCornerRadius = LiquidGlassSheetMetrics.cornerRadius' in surface
         and 'styleSheetPresentationIfNeeded' in grouped_list
         and 'nagramGrouped_presentationTransitionWillBegin' in grouped_list,
         'LiquidGlassSheetChrome and NagramGroupedListStyler enforce 36pt concentric corner radius across modal sheets'),
        ('LiquidGlassProminentPillButtonStyle(tint: .red)' in delete_sheet
         and 'LiquidGlassSecondaryPillButtonStyle()' in delete_sheet
         and 'LiquidGlassFloatingActionCircle(' in selection_toolbar
         and 'LiquidGlassFloatingActionCircle(' in export_sheet,
         'DeleteConfirmSheet uses 50pt Nagram CTA pills and selection/export toolbars use independent 48pt floating glass circles'),
        # 11. Chat "..." secondary modal sheets: unified 38pt sheet corners, 44pt < back capsule & toolbar buttons, 50pt CTAs
        ('enablesTrailingHost: false' in surface
         and 'NagramSettingsChrome(' in surface
         and 'var installsTopFeather: Bool = false' in surface
         and 'var usesPageBackgroundFeather: Bool = false' in surface
         and 'var installsTopFeather: Bool = true' in settings_chrome
         and 'var enablesTrailingHost: Bool = true' in settings_chrome
         and 'var usesPageBackgroundFeather: Bool = false' in settings_chrome
         and 'if vc.presentingViewController != nil' in settings_chrome,
         'LiquidGlassSheetChrome installs modal-safe NagramSettingsChrome (enablesTrailingHost: false, optional top feather & page-bg veil) for unified 44pt < back capsules across all modal sheet stacks'),
        (re.search(r'\.sheet\(isPresented:\s*\$showFileBrowser\)[\s\S]{0,400}\.modifier\(LiquidGlassSheetChrome\(', ai_chat) is not None
         and file_browser.count('LiquidGlassNavBarPillChrome()') >= 4
         and file_browser.count('LiquidGlassNavBarIconChrome()') >= 2
         and file_browser.count('LiquidGlassSheetChrome(') >= 2,
         'FileBrowserView and its preview/directory sub-sheets use LiquidGlassSheetChrome and 44pt Nagram toolbar capsules'),
        (chat_share.count('LiquidGlassSheetChrome()') >= 2
         and chat_share.count('LiquidGlassNavBarPillChrome()') >= 3
         and 'LiquidGlassProminentPillButtonStyle(tint: ChatColors.tint, foreground: ChatColors.onTint)' in chat_share
         and 'RoundedRectangle(cornerRadius: 26, style: .continuous)' in chat_share,
         'ChatShareSelectionView and ChatSharePreviewSheet use 38pt glass sheets, 44pt toolbar pills, 50pt onTint-contrasted Share CTA, and floating 26pt control strip'),
        ('LiquidGlassProminentPillButtonStyle(tint: ChatColors.danger)' in compact_sheet
         and session_memory.count('LiquidGlassNavBarPillChrome()') >= 3
         and session_memory.count('LiquidGlassNavBarIconChrome()') >= 3
         and unified_model_picker.count('LiquidGlassSheetChrome(') >= 3,
         'CompactSummarySheet, SessionMemoryView subpages, and UnifiedModelPicker sheets align to Nagram capsules and sheet chrome'),
        (all('NagramSettingsIconBadge(' in src for src in (backup_icon, shared_folders, storage_mgmt, mount_detail, backup_settings, cloud_sync, env_vars))
         and 'NagramSettingsAssetIconBadge(' in helper_settings
         and all('frame(width: 21, height: 21)' not in src for src in (backup_icon, shared_folders, storage_mgmt, mount_detail, backup_settings, cloud_sync, env_vars, helper_settings)),
         'Secondary settings pages upgrade legacy 21pt circles to unified 29pt NagramSettingsIconBadge'),
        # 12. Chat theme color sync & hardcoded-color anti-regression contracts
        (all('ChatColors' not in src and 'ChatThemeStore' not in src for src in (optics, surface, popover))
         and 'themeDidChangeNotification = Notification.Name("minis.chatThemeChanged")' in optics
         and 'UserDefaults.didChangeNotification' not in optics
         and optics.count('NagramOpticsThemeBridge.themeDidChangeNotification') >= 2
         and '@AppStorage(ChatThemeStore.key)' in wallpaper,
         'NagramOptics/LiquidGlassSurface/LiquidGlassPopoverMenu remain zero-dependency via NagramOpticsThemeBridge, subscribe cleanly to chatThemeChanged (glass + edge feather), and NagramChatEdgeEffect observes chatThemeId'),
        ('NagramOpticsThemeBridge.primaryTextColor =' in wallpaper
         and 'NagramOpticsThemeBridge.secondaryTextColor =' in wallpaper
         and 'NagramOpticsThemeBridge.tertiaryTextColor =' in wallpaper
         and 'NagramOpticsThemeBridge.dangerColor =' in wallpaper
         and 'NagramOpticsThemeBridge.borderColor =' in wallpaper
         and 'NagramOpticsThemeBridge.customThemeBubbleSurfaceColor =' in wallpaper
         and 'NagramOpticsThemeBridge.primaryTextColor()' in surface
         and 'NagramOpticsThemeBridge.primaryTextColor()' in popover
         and 'NagramOpticsThemeBridge.dangerColor()' in popover,
         'NagramOpticsBridgeInstaller wires full semantic text/danger/border/bubble tokens into LiquidGlassSurface and LiquidGlassPopoverMenu'),
        ('static var toolPillBg: Color' in chat_colors
         and 'static var toolCardBg: Color' in chat_colors
         and 'static var toolCardHeaderBg: Color' in chat_colors
         and 'static var toolCardBorder: Color' in chat_colors
         and 'static var placeholderTextUIColor: UIColor' in chat_colors,
         'ChatColors defines themed toolPillBg/toolCard*/divider/UIKit text tokens with pixel-identical Default Theme fallbacks'),
        ('Color(UIColor.systemGray6)' not in assistant_block
         and 'ChatColors.toolPillBg' in assistant_block
         and 'Color(.systemGray6)' not in minis_media
         and 'Color.secondary.opacity' not in nav_title
         and 'Color(.systemBackground)' not in composer_surface,
         'Chat main-screen tool pills, media tiles, nav thinking badge, and composer surface use ChatColors instead of hardcoded system grays/backgrounds'),
        ('Color.red' not in footer_v3
         and 'Color.orange' not in footer_v3
         and 'ChatColors.danger' in footer_v3
         and 'ChatColors.warning' in footer_v3
         and 'var primaryForeground: Color = ChatColors.onTint' in user_ask
         and 'Color.gray.opacity' not in user_ask,
         'Assistant footer banners use ChatColors.danger/warning and UserAskCardView primary buttons use ChatColors.onTint for ChatGPT dark contrast'),
        ('tv.textColor = ChatColors.primaryTextUIColor' in chat_input_bar
         and 'tv.tintColor = ChatColors.tintUIColor' in chat_input_bar
         and 'ChatColors.placeholderTextUIColor' in chat_input_bar
         and 'ChatColors.backgroundUIColor.resolvedColor' in chat_export
         and 'ChatColors.secondaryTextUIColor.resolvedColor' in chat_export
         and 'ChatColors.primaryTextUIColor' in minis_toast,
         'ChatInputBar UITextView, ChatExportRenderer image/PDF canvas, and MinisToast sync with active ChatTheme'),
        ('ChatColors.toolCardBg' in helper_block
         and 'ChatColors.toolCardHeaderBg' in helper_block
         and 'ChatColors.toolCardBorder' in helper_block
         and 'ChatColors.toolCardBg' in tool_live
         and 'ChatColors.toolCardHeaderBg' in tool_live
         and 'ChatColors.toolCardBorder' in tool_live
         and 'UIColor(white: 0.13' not in tool_live
         and 'UIColor(white: 0.10' not in tool_live,
         'AgentDetailCard (HelperBlockView) and ToolLiveSheet card containers use ChatColors.toolCard* tokens'),
        ('NagramOpticsThemeBridge.primaryTextColor()' in settings_chrome
         and 'NagramOpticsThemeBridge.themeDidChangeNotification' in settings_chrome
         and 'ChatColors' not in settings_chrome
         and 'ChatColors.primaryTextUIColor' in toolbar_host
         and 'UIColor(ChatColors.primaryText)' not in toolbar_host
         and '.chatThemeChanged' in toolbar_host
         and 'ChatColors.groupedSheetBg' in offload_dialog
         and 'ChatColors.onTint' in offload_dialog
         and 'ChatColors.primaryText' in move_sheet,
         'Back capsule chevron, ChatToolbarHost menu buttons, OffloadPermissionDialog, and MoveToSessionSheet stay in sync with active ChatTheme'),
        # 13. Concentric 36pt modal sheets, clipped-shadow fix, double-back guard, unified nav chrome & browser progress bar
        ('concentricTopInset(forNavBarHeight' in surface
         and 'additionalSafeAreaInsets.top' in grouped_list
         and 'didApplyConcentricTopInset' in grouped_list,
         'Modal sheets compute and apply concentric 36pt top inset (36 - 20 = 16pt) with clean glass-OFF restoration'),
        ('nagramSuppressesLightModeGlassShadow' in optics
         and 'unclipNavigationBarAncestorsIfNeeded' in optics
         and 'suppressesShadowInLightMode' in optics
         and 'nagramSuppressesLightModeGlassShadow' in settings_chrome
         and 'nagramSuppressesLightModeGlassShadow' in grouped_list
         and 'var shadowPolicy: LiquidGlassNavBarShadowPolicy = .noneInLightMode' in surface,
         'Nav-bar glass capsules unclip intermediate UIKit bar containers and suppress light-mode drop shadow on Settings & modal sheet nav bars'),
        ('observe(\\.hidesBackButton' in settings_chrome
         and 'observe(\\.leftItemsSupplementBackButton' in settings_chrome
         and 'navItem.leftItemsSupplementBackButton = false' in settings_chrome
         and 'navItem.setHidesBackButton(true, animated: false)' in settings_chrome,
         'NagramSettingsChrome guards hidesBackButton and leftItemsSupplementBackButton via KVO to prevent double < Settings + [<] back buttons'),
        ('.scrollContentBackground(.hidden)' in file_browser
         and 'Color(UIColor.systemBackground).ignoresSafeArea(edges: .bottom)' in file_browser,
         'FileBrowserView and DirectoryPickerView fill bottom list background cleanly without translucent gap'),
        ('EditButton()' not in model_groups
         and 'LiquidGlassNavBarPillChrome()' in model_groups
         and 'EditButton()' not in helper_settings
         and 'LiquidGlassNavBarPillChrome()' in helper_settings
         and 'LiquidGlassNavBarIconChrome()' in env_vars
         and 'LiquidGlassNavBarIconChrome()' in mounted_folders
         and 'LiquidGlassNavBarPillChrome()' in offload_perms
         and 'LiquidGlassNavBarIconChrome()' in log_mgmt,
         'ModelGroupsView, HelperSettingsView, EnvironmentVariablesView, MountedFolders, Permissions, and Logs use unified Liquid Glass top nav bar capsules'),
        ('header: { Text("LLM Providers") }' not in settings_sheet
         and 'Section("Appearance")' not in settings_sheet
         and 'Section("Permissions")' not in settings_sheet,
         'SettingsSheet home screen omits external section headers and footers for clean grouped cards'),
        ('@Published var pageLoadProgress: Double = 0.0' in browser_mgr
         and 'estimatedProgress' in browser_mgr
         and 'BrowserReaderLoadingProgressBar' in browser_sheet
         and 'estimatedProgress' not in browser_sheet,
         'BrowserUseManager exposes KVO pageLoadProgress and BrowserSheetView renders Nagram-style address bar loading progress line'),
        # 14. Zero-flash back-button interception, global capsule .searchable styling, search-bar veil, and dark terminal nav capsules
        ('nagramSettings_setHidesBackButton' in settings_chrome
         and 'nagramSettings_setLeftItemsSupplementBackButton' in settings_chrome
         and 'nagramSettings_setLeftBarButtonItems' in settings_chrome
         and 'prepareBeforePush' in settings_chrome
         and 'prepareBeforeSetViewControllers' in settings_chrome
         and 'emptyBackIndicatorImage' in settings_chrome
         and 'appearance.backButtonAppearance = backAppearance' in settings_chrome,
         'NagramSettingsChrome synchronously intercepts UINavigationItem back-button resets, prepares back capsules pre-push, and blanks native back indicator'),
        ('nagramGrouped_searchBarLayoutSubviews' in grouped_list
         and 'nagramGrouped_setShowsCancelButton' in grouped_list
         and 'nagramGrouped_searchBarPointInside' in grouped_list
         and 'nagramGrouped_searchContainerLayoutSubviews' in grouped_list
         and '_UISearchBarSearchContainerView' in grouped_list
         and 'nagramGrouped_searchBarSizeThatFits' in grouped_list
         and 'nagramGrouped_searchBarIntrinsicContentSize' in grouped_list
         and 'nagramGrouped_searchTextFieldLayoutSubviews' in grouped_list
         and 'styleSearchBarIfNeeded' in grouped_list
         and 'styleSearchTextFieldIfNeeded' in grouped_list
         and 'restoreSearchBarIfNeeded' in grouped_list
         and 'searchFieldTargetHeight: CGFloat { LiquidGlassChromeSizeSettings.controlDiameter }' in grouped_list
         and 'searchFieldCornerRadius: CGFloat { searchFieldTargetHeight * 0.5 }' in grouped_list
         and 'searchBarTopCapsuleGap: CGFloat = 14.0' in grouped_list
         and 'searchBarExpandedHeight: CGFloat = 60.0' in grouped_list
         and 'searchIconHorizontalOffset: CGFloat = 6.0' in grouped_list
         and 'NagramSearchCancelGlassOverlay' in grouped_list
         and 'NagramSettingsChromeBridge' in grouped_list
         and 'NagramSettingsChromeBridge' in settings_chrome
         and 'isSearchActive(' in settings_chrome
         and 'setSearchFieldBackgroundImage' in grouped_list
         and 'navContentRowHeight' in grouped_list
         and 'visibleSearchBar' in settings_chrome
         and 'solidTopAlphaOverride' in optics
         and 'reloadAsync()' in skill_store
         and '.task { await store.reloadAsync() }' in skills_mgmt
         and '.task { await store.reloadAsync() }' in session_skills
         and 'Image(systemName: "xmark")' in chat_search_bar
         and 'usesLegacyGlassChrome' in chat_search_bar
         and 'solidTopAlphaOverride' in settings_chrome
         and '.navigationBarTitleDisplayMode(.inline)' in skills_mgmt,
         'UISearchBar / UISearchTextField enforce Nagram 44pt/22pt capsule, +6pt icon inset, 44pt circular xmark cancel pill, collapse anti-flash, active-search back-capsule hiding, and tight non-clipping search veil'),
        ('persistentBackButton' in settings_chrome
         and 'NagramSettingsBackSpacerView' in settings_chrome
         and 'layoutPersistentBackButton' in settings_chrome
         and 'handleStackTransition' in settings_chrome
         and 'nagramSettings_popViewController' in settings_chrome
         and 'nagramSettings_layoutSubviews' in settings_chrome
         and 'previousCount >= 2 && newCount >= 2' in settings_chrome,
         'NagramSettingsChrome mounts one persistent zero-flicker < back capsule on UINavigationBar with transparent spacer items on pushed controllers'),
        ('struct LiquidGlassSegmentedControl' in surface
         and 'LiquidGlassSegmentedControl(' in backup_restore_container
         and 'LiquidGlassSegmentedControl(' in log_mgmt
         and 'LiquidGlassSegmentedControl(' in model_group_detail
         and 'LiquidGlassSegmentedControl(' in helper_settings
         and 'LiquidGlassSegmentedControl(' in skills_mgmt
         and usage_stats.count('LiquidGlassSegmentedControl(') >= 2
         and '.pickerStyle(.segmented)' in backup_restore_container
         and '.pickerStyle(.segmented)' in log_mgmt
         and usage_stats.count('.pickerStyle(.segmented)') >= 2
         and 'case .pageHeader: return 40' in surface
         and 'UIColor(white: 1.0, alpha: 0.24)' in surface
         and 'UIColor(white: 1.0, alpha: 0.94)' in surface
         and 'if vm.showLoadingBar && vm.report != nil' in usage_stats,
         'All segmented controls (Backup & Restore, Logs, ModelGroupDetail, HelperSettings, ImportSkillSheet, UsageStatsView) share unified 40pt LiquidGlassSegmentedControl with crisp dark/light non-default theme contrast, native fallback, and debounced Usage loading bar'),
        ('enum NagramSystemMenuInterceptor' in popover
         and 'nagramMenu_controlContextMenuInteraction' in popover
         and 'nagramMenu_buttonContextMenuInteraction' in popover
         and 'performWithSender(' in popover
         and 'LiquidGlassAnchorMenuButton(' in mcp_integrations
         and 'LiquidGlassAnchorMenuButton(' in skills_mgmt
         and 'enum NagramGlassActionSheetInterceptor' in popover
         and 'NagramGlassActionSheetHostView' in popover
         and 'swizzleSubclassInstanceMethod' in popover
         and 'NagramSystemMenuInterceptor.installIfNeeded()' in grouped_list
         and 'NagramGlassActionSheetInterceptor.installIfNeeded()' in grouped_list,
         'Global UIMenu (Picker/Menu) & UIAlertController(.actionSheet / .confirmationDialog) Liquid Glass interceptors + direct MCP/Skills glass toolbar menus are wired cleanly'),
        ('.tint(.primary)' in usage_stats and '.tint(.primary)' in thinking_rules,
         'UsageStatsView and ThinkingRulesSection DisclosureGroup chevrons use adaptive .primary tint instead of system blue'),
        ('struct LiquidGlassChatCardSurface' in surface
         and 'customThemeInputBorderColor' in optics
         and 'customThemeInputBorderColor' in wallpaper
         and 'LiquidGlassChatCardSurface(' in assistant_block
         and 'LiquidGlassChatCardSurface(' in user_ask
         and 'LiquidGlassChatCardSurface(' in helper_block,
         'Deep Thinking, Tool Call pills, UserAsk cards, and Helper cards share composer-matched translucent LiquidGlassChatCardSurface with live theme background and border sync'),
        ('.toolbarColorScheme(.dark, for: .navigationBar)' in ish_terminal
         and '.preferredColorScheme(.dark)' in ish_terminal
         and 'LiquidGlassNavBarIconChrome(foregroundTint: .white)' in ish_terminal
         and 'overrideUserInterfaceStyle' in optics
         and re.search(r'ISHTerminalView\(showCloseButton:\s*true\)[\s\S]{0,120}\.preferredColorScheme\(\.dark\)', content_view) is not None
         and re.search(r'ISHTerminalView\(sessionId:\s*vm\.sessionId[\s\S]{0,650}\.preferredColorScheme\(\.dark\)', ai_chat) is not None
         and re.search(r'ISHTerminalView\([\s\S]{0,200}initCommand:\s*terminalPrefillCommand[\s\S]{0,120}\.preferredColorScheme\(\.dark\)', tool_live) is not None,
         'ISHTerminalView and all 3 terminal fullScreenCovers enforce dark color scheme and dark obsidian glass nav capsules'),
        # 15. Global AppTheme hierarchy, Nagram presets, root tint & glass-independent grouped list theming
        ('struct AppTheme:' in optics
         and 'final class AppThemeStore:' in optics
         and 'var appTheme: AppTheme' in optics
         and 'groupedPageBackground' in optics
         and 'groupedCardBackground' in optics
         and 'controlTintColor' in optics
         and 'syncAppThemeStore()' in wallpaper
         and '.environment(\\.appTheme, themeStore.current)' in minis_app
         and 'AppThemeGroupedSurfaceStyler.installIfNeeded()' in minis_app
         and 'themeStore.syncWindowTint()' in minis_app,
         'Global AppTheme, AppThemeStore, @Environment(\\.appTheme), root controlTint, and AppThemeGroupedSurfaceStyler are wired cleanly without coupling Support/ to ChatColors'),
        ('static let nagramDay = ChatTheme(' in chat_colors
         and 'static let nagramNightTinted = ChatTheme(' in chat_colors
         and 'static let nagramNightPureBlack = ChatTheme(' in chat_colors
         and 'let groupedPageBg, groupedCardBg, controlTint: ChatThemePair' in chat_colors
         and 'enum AppThemeGroupedSurfaceStyler' in grouped_list
         and 'isDataRowListCell(' in grouped_list
         and 'isThemeableGroupedDataCell(' in grouped_list
         and 'layoutAttributes.representedElementCategory == .cell' in grouped_list
         and 'NagramOpticsThemeBridge.groupedPageBackground()' in settings_chrome
         and 'NagramOpticsThemeBridge.groupedPageBackground()' in surface
         and '.environment(\\.appTheme, theme)' in settings_chrome
         and '.environment(\\.appTheme, theme)' in surface
         and 'NagramOpticsThemeBridge.themeDidChangeNotification' in accordion
         and 'UserDefaults.didChangeNotification' not in accordion,
         'ChatTheme provides Apple HIG grouped surfaces + safe controlTint + 3 Nagram presets, and Settings/Sheets/GroupedLists/NativeAccordionList react live via AppTheme & themeDidChangeNotification while strictly excluding Header/Footer supplementary views'),
        ('appTheme.controlTint' in appearance_settings
         and 'appTheme.groupedPageBg' in backup_restore_container
         and 'appTheme.groupedPageBg' in log_mgmt
         and '.foregroundStyle(.blue)' not in appearance_settings,
         'AppearanceSettingsView, BackupAndRestoreView, and LogManagementView follow AppTheme without hardcoded .blue or systemGroupedBackground'),
        # 16. Plan 1: Chat wallpaper-adaptive glass tinting + seamless Settings inter-section canvas
        ('activeWallpaperTintColor' in optics
         and 'activeWallpaperCardColor' in optics
         and 'activeWallpaperBubbleColor' in optics
         and 'isChatWallpaperVisibleInWindow' in optics
         and 'var chatWallpaperTintEnabled: Bool' in optics
         and 'var usesWallpaperTint: Bool = false' in optics
         and '!isClearStyle && !hasWallpaperTint' in optics
         and 'representativeTintColor(isDark:' in wallpaper
         and 'harmonizedChromeSurfaceColor(isDark:' in wallpaper
         and 'harmonizedCardSurfaceColor(isDark:' in wallpaper
         and 'harmonizedBubbleColor(isDark:' in wallpaper
         and 'isVisibleWallpaperActive(in window:' in wallpaper
         and 'NagramOpticsThemeBridge.activeWallpaperTintColor =' in wallpaper
         and 'NagramOpticsThemeBridge.activeWallpaperCardColor =' in wallpaper
         and 'NagramOpticsThemeBridge.activeWallpaperBubbleColor =' in wallpaper
         and 'NagramOpticsThemeBridge.isChatWallpaperVisibleInWindow =' in wallpaper
         and 'usesWallpaperTint: chatWallpaperTintEnabled' in surface
         and 'NagramOpticsThemeBridge.activeWallpaperCardColor(' in surface
         and 'glassView.usesWallpaperTint = NagramOpticsThemeBridge.isChatWallpaperVisibleInWindow(hostWindow)' in popover
         and '.environment(\\.chatWallpaperTintEnabled, true)' in ai_chat
         and 'disc.usesWallpaperTint = true' in toolbar_host
         and 'harmonizedBubbleColor(isDark:' in chat_msg_views,
         'Chat chrome, tool/thinking pills, user bubbles, and chat-hosted popovers use 3-tier wallpaper tonal harmony without white-clipping colorMatrix while scoping Home/Settings untouched'),
        ('iOS16InterSectionSpacingDelta: CGFloat = 0.0' in grouped_list
         and 'isSectionBackgroundDecorationView(' in grouped_list
         and 'SectionBackground' in grouped_list
         and 'InteractivePopGestureDisabler' not in appearance_settings
         and 'hit is UISlider' in settings_chrome,
         'NagramGroupedListStyle keeps iOS 16 interSectionSpacing flush (0.0), themes per-section background decoration views, and AppearanceSettingsView allows edge swipe-back while yielding to UISlider drags'),
        # 17. Composer/voice inner buttons wallpaper harmony, smooth glass toggle, and iOS 16 ChatTheme picker sync
        ('enum ChatWallpaperControlColors' in wallpaper
         and 'harmonizedControlSurfaceColor(isDark:' in wallpaper
         and 'harmonizedMicFocalColor(isDark:' in wallpaper
         and 'harmonizedSendDisabledColor(isDark:' in wallpaper
         and 'ChatWallpaperControlColors.iconBg(' in composer_controls
         and 'ChatWallpaperControlColors.iconBg(' in mic_button
         and 'ChatWallpaperControlColors.sendDisabled(' in send_button
         and 'ChatWallpaperControlColors.micFocalFill(' in inline_voice,
         'Inner composer & inline voice controls (+, /, keyboard, mic, collapse, globe, disabled send) harmonize with active chat wallpaper hue'),
        ('nagramGlassCornerTransition' in grouped_list
         and 'isAnimatingToggleTransition' in grouped_list
         and 'syncSwitchTint(' in grouped_list
         and 'UIView.transition(' in settings_chrome
         and 'Text("ChatGPT").tag(ChatTheme.chatgpt.id)' in appearance_settings
         and 'ForEach(ChatTheme.custom)' not in appearance_settings
         and '.transaction { $0.animation = nil }' in appearance_settings
         and 'if Thread.isMainThread' in chat_colors,
         'Liquid Glass toggle animates corners/nav smoothly, ChatTheme Picker uses homogeneous static tags + atomic synchronous select without iOS 16 ChatGPT label desync or jitter, and UISwitch syncs controlTint'),
        # 18. Continuous squircle glass borders, full-bleed bottom safe-area wallpaper, stable EnvVars search bar, and Nagram-snappy settings nav capsule push
        ('private let innerRimLayer = CALayer()' in optics
         and 'private let outerHairlineLayer = CALayer()' in optics
         and 'innerRimLayer.cornerCurve = curve' in optics
         and 'outerHairlineLayer.cornerCurve = curve' in optics
         and 'ChatWallpaperBackdropView()' in ai_chat
         and re.search(r'ChatWallpaperBackdropView\(\)\s*\.ignoresSafeArea\(\)', ai_chat) is not None
         and 'placement: .navigationBarDrawer(displayMode: .automatic)' in env_vars
         and 'placement: .navigationBarDrawer(displayMode: .automatic)' in skills_mgmt
         and 'usingSpringWithDamping: 0.88' in settings_chrome
         and 'syncNavBarGlassCapsulesIfEnabled(' in settings_chrome,
         'NagramGlassUIView uses continuous CALayer borders (no circular corner arcs), ChatWallpaperBackdropView extends into bottom safe area (no bottom white band), EnvironmentVariablesView pins search bar without push flash, and Settings nav capsules bloom cleanly on push'),
        # 19. Unified 20pt continuous chat capsules/cards, synchronized trailing nav capsule transitions, zero Default-Theme corner bounce, and zero Liquid Glass bottom slide
        ('shape: RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)' in assistant_block
         and 'shape: RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)' in user_ask
         and 'shape: RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)' in helper_block
         and 'RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)' in chat_msg_views
         and 'return .fixed(LiquidGlassPopupMetrics.cornerRadius)' in surface
         and 'accelerateTrailingBarTransition(' in settings_chrome
         and 'snapshotTrailingButtonsBeforeTransition(' in settings_chrome
         and 'restoreNeedsConfigUpdate(' in grouped_list
         and '.animation(.easeInOut(duration: 0.26), value: isLegacyGlassActive)' not in grouped_list
         and 'window.layoutIfNeeded()' not in grouped_list,
         'Chat tool/thinking/user_ask/helper/user-bubble capsules share unified 20pt continuous radius, Settings trailing capsules sync with < on push/pop, Default Theme switch keeps 26pt corners locked, and Liquid Glass toggle animates in-place without bottom slide'),
        # 20. Plan A: Nagram trailing bar host (0ms push/pop, bypassing iOS 16 ToolbarBridge) + window snapshot cross-dissolve on Liquid Glass toggle
        ('func nagramSettingsTrailingBar<' in settings_chrome
         and 'final class NagramSettingsTrailingHostView: UIView' in settings_chrome
         and 'shouldPassThroughNavBarHit(' in settings_chrome
         and 'nagramSettings_hitTest(_:with:)' in settings_chrome
         and 'edgeEffectView: NagramEdgeEffectUIView?' in settings_chrome
         and 'let erased = AnyView(content)' not in slice_between(settings_chrome, 'struct NagramSettingsTrailingBarModifier', 'private final class NagramPlatterContentSliceView', 'NagramSettingsTrailingBarModifier')
         and '.nagramSettingsTrailingBar {' in settings_sheet
         and '.nagramSettingsTrailingBar {' in skills_mgmt
         and '.nagramSettingsTrailingBar {' in env_vars
         and '.nagramSettingsTrailingBar {' in provider_instances
         and '.nagramSettingsTrailingBar {' in model_groups
         and '.nagramSettingsTrailingBar {' in helper_settings
         and '.nagramSettingsTrailingBar {' in mcp_integrations
         and '.nagramSettingsTrailingBar {' in mounted_folders
         and '.nagramSettingsTrailingBar {' in offload_perms
         and '.nagramSettingsTrailingBar {' in log_mgmt
         and 'performLiquidGlassCrossDissolve' in appearance_settings
         and 'snapshotView(afterScreenUpdates: false)' in appearance_settings,
         'NagramSettingsTrailingHostView + stationary edgeEffectView + AnyView-free trailing modifier eliminate iOS 16 ToolbarBridge delay & root Done/title loss across Settings, and Liquid Glass toggle uses smooth window snapshot cross-dissolve'),
        # 21. Full 1:1 NextAlone/Nagram-iOS TouchEffect press expansion & floating platter nav-bar transition
        ('struct NagramNavigationSpring:' in optics
         and 'enum NagramNavigationGlassSettings' in optics
         and 'duration: 0.416, bounce: 0.25' in optics
         and 'pulseDownHeightDelay: Double = 0.113' in optics
         and 'pulseDownWidthDelay: Double = 0.142' in optics
         and 'kickFactor: CGFloat = 6.0' in optics
         and 'pressRelease = NagramNavigationSpring(dampingRatio: 0.375, response: 0.4)' in optics
         and 'defaultSizeIncrease: CGFloat = 20.0' in optics
         and 'updateRadialTouchHighlight(' in optics
         and 'NagramHitScopedTouchRecognizer' in optics
         and 'normalizeEdges: false' in optics
         and 'struct NagramSpringCurve:' in optics
         and 'struct NagramGlassPulseCurve:' in optics
         and 'struct NagramKickCurve:' in optics
         and 'func animateShape(' in optics
         and 'var nagramSuppressGlassSurface: Bool' in optics
         and 'final class NagramSettingsGlassHold' in settings_chrome
         and 'final class NagramSettingsPlatterTransitionView: UIView' in settings_chrome
         and 'func beginTransition(isInteractive: Bool, toTop: Bool)' in settings_chrome
         and 'func endInteraction(towardTop: Bool)' in settings_chrome
         and 'func updateSide(isTop: Bool, side newSide: Side, immediateCenterHandoff: Bool = false)' in settings_chrome
         and 'func extractCapsuleSlots(' in settings_chrome
         and 'notifyWhenInteractionChanges' in settings_chrome
         and 'isHeldByTransition' in settings_chrome
         and 'isSettledLingering' in settings_chrome,
         'Settings nav bar and all interactive glass capsules implement 1:1 NextAlone/Nagram-iOS TouchEffect (20pt swell, radial sheen, rubber stretch, pressRelease handoff) and detached floating platter transitions'),
        # 22. Unified 20pt popover/action-sheet cards + global UIAlertController(.alert) Liquid Glass & wallpaper/theme host
        ('glassView.cornerMode = .fixed(20)' in popover
         and 'pageClipView.layer.cornerRadius = 20' in popover
         and 'alert.preferredStyle == .actionSheet || alert.preferredStyle == .alert' in popover
         and 'final class NagramGlassAlertHostView: UIView' in popover
         and 'glassCard.usesWallpaperTint = NagramOpticsThemeBridge.isChatWallpaperVisibleInWindow(window)' in popover
         and 'NagramOpticsThemeBridge.controlTintColor()' in popover,
         'Popover menus, action sheets, and centered UIAlertController(.alert) confirmation dialogs share unified 20pt Liquid Glass surfaces with wallpaper & AppTheme color harmony'),
        # 23. Phase 3: Home sidebar, BrowserSheet, UnifiedModelPicker, residual .tint(.blue) cleanup, and Markdown theme revision unification
        ('NagramOpticsThemeBridge.sidebarCardEdgeColor()' in accordion
         and 'refreshVisible()' in accordion
         and '@Environment(\\.appTheme) private var appTheme' in sidebar_surfaces
         and 'if appTheme.isDefault { return folderEdgeHighlight }' in sidebar_surfaces
         and 'SidebarFolderPalette.outerEdge(appTheme.cardEdgeUIColor,' in sidebar_surfaces
         and '@Environment(\\.appTheme) private var appTheme' in session_row
         and 'FolderLoadingBorderCoreAnimationArc(' in session_row
         and 'gradientLayer.type = .conic' in session_row
         and 'CABasicAnimation(keyPath: "transform.rotation.z")' in session_row
         and '@Environment(\\.appTheme) private var appTheme' in browser_sheet
         and '@Environment(\\.appTheme) private var appTheme' in unified_model_picker
         and '.foregroundStyle(.blue)' not in unified_model_picker
         and '.tint(.blue)' not in provider_instances
         and '.tint(.blue)' not in model_groups
         and '.tint(.blue)' not in mcp_view
         and '.tint(.blue)' not in icloud_backup
         and '.tint(.blue)' not in backup_settings
         and 'NagramOpticsThemeBridge.themeRevision()' in markdown_bridge
         and 'NagramOpticsThemeBridge.themeRevision()' in markdown_coord,
         'Phase 3 home sidebar, BrowserSheet, UnifiedModelPicker, swipe actions, and Markdown cache invalidation consume AppTheme / themeRevision uniformly'),
        # 24. Wallpaper representative color & chat visual linkage (ShowUI MUCard, code block, inline code, table border, V3 live refresh) with zero-dep isolation
        ('func representativeColor(isDark: Bool) -> UIColor?' in wallpaper
         and 'CIAreaAverage' in wallpaper
         and 'ChatColors.wallpaperRepresentativeColor =' in wallpaper
         and 'static var wallpaperRepresentativeColor:' in chat_colors
         and 'ChatWallpaperStore' not in chat_colors
         and 'NagramOptics' not in chat_colors
         and 'ChatWallpaperStore' not in minis_ui_view
         and 'NagramOptics' not in minis_ui_view
         and 'ChatWallpaperStore' not in minis_ui_map
         and 'NagramOptics' not in minis_ui_map
         and 'ChatColors.showUICardSurfaceUIColor' in minis_ui_view
         and 'ChatMarkdownColors.resolvedCodeBackground' in markdown_theme
         and 'ChatMarkdownColors.resolvedInlineCodeBackground' in markdown_theme
         and 'ChatMarkdownColors.resolvedTableBorder' in markdown_theme
         and 'ChatMarkdownColors.resolvedInlineCodeBackground' in layout_mgr
         and 'ChatMarkdownColors.resolvedInlineCodeBackground' in table_cell_views
         and 'container.backgroundColor = theme.codeBlockBackground' in code_block_att
         and 'NagramOpticsThemeBridge.wallpaperDidChangeNotification' in v3_bindings
         and 'lastWallpaperColorRevision' in v3_bindings,
         'Wallpaper representative color drives ShowUI MUCard, code blocks, inline code (3 sites unified), theme-tinted table borders, and V3 live refresh without breaking standalone isolation'),
        # 25. iOS 16 UIViewControllerHierarchyInconsistency guard for NagramSettingsTrailingHostView mounted on nav.view
        ('func detachFromParentControllerIfNeeded()' in settings_chrome
         and 'let hostedOnNavigationView = (vc.navigationController != nil)' in settings_chrome
         and 'trailingHost.detachFromParentControllerIfNeeded()' in settings_chrome
         and '.nagramSettingsTrailingBar {' in (ROOT / 'scripts/accordion-tests/GroupedListCornerTests.swift').read_text(encoding='utf-8'),
         'NagramSettingsTrailingHostView detaches hostingController before mounting on nav.view to prevent iOS 16 UIViewControllerHierarchyInconsistency crash, covered by GroupedListCornerTests'),
        # 26. Settings enters from the left and dismisses back to it
        ('final class NagramHorizontalSlideAnimator:' in settings_chrome
         and 'final class NagramHorizontalSlideTransitionDelegate:' in settings_chrome
         and 'func nagramHorizontalSlideCover<' in settings_chrome
         and 'NagramSettingsDismissInteraction: ChatSwipeBackDriver' in settings_chrome
         and 'class ChatSwipeBackDriver: UIPercentDrivenInteractiveTransition' in read('Views/Chat/AIChatView/Support/ChatSwipeBackGesture.swift')
         and 'static func canBeginRootDismiss(in viewController: UIViewController) -> Bool' in settings_chrome
         and 'let enterOffsetX: CGFloat = fromTrailing ? width : -width' in settings_chrome
         and 'toView.transform = CGAffineTransform(translationX: enterOffsetX, y: 0)' in settings_chrome
         and 'fromView.transform = CGAffineTransform(translationX: dismissOffsetX, y: 0)' in settings_chrome
         and ': -NagramSettingsDismissDirection.offset(width) * Self.parallaxFraction' in settings_chrome
         and 'toView.transform = CGAffineTransform(translationX: parallaxStartX, y: 0)' in settings_chrome
         and 'content.followsLeftwardIntent = true' in settings_chrome
         and '.nagramHorizontalSlideCover(item: routeHorizontalFullScreen()' in browser_sheet
         and 'NagramHorizontalSlideTransitionDelegate.canBeginRootDismiss' in (ROOT / 'scripts/accordion-tests/GroupedListCornerTests.swift').read_text(encoding='utf-8'),
         'Settings full-screen cover enters rightward and dismisses leftward without conflicting with sub-page pop'),
        # 27. Searchable model picker & modal sheets install top feather veil matching EnvironmentVariablesView
        ('guard installsTopFeather || activeSearchBar != nil else {' in settings_chrome
         and '.modifier(LiquidGlassSheetChrome(installsTopFeather: true))' in ai_chat
         and '.modifier(LiquidGlassSheetChrome(installsTopFeather: true))' in unified_model_picker,
         'SessionModelPicker, UnifiedModelPicker, and searchable glass sheets mount NagramEdgeEffectUIView top feather veil to cleanly separate title/search bar from scrolling cards'),
        # 28. Immediate Dark/Light -> System switch (AppAppearanceSync), unified 20pt continuous code-block/table corners + hairline borders, and translucent feathered top bar on in-chat file/markdown/web previews
        ('enum AppAppearanceSync' in chat_colors
         and 'UIWindow.didBecomeVisibleNotification' in chat_colors
         and 'AlwaysOnWindow' in chat_colors
         and 'AppAppearanceSync.installIfNeeded()' in minis_app
         and 'AppAppearanceSync.apply(mode: appearanceMode)' in minis_app
         and 'AppAppearanceSync.apply(mode: newMode)' in minis_app
         and 'AppAppearanceSync.apply(mode: newMode)' in appearance_settings
         and '.preferredColorScheme(' not in minis_app
         and '.preferredColorScheme(' not in settings_sheet
         and '.preferredColorScheme(' not in minis_media
         and '.preferredColorScheme(' not in web_preview,
         'AppAppearanceSync drives appearanceMode via UIWindow.overrideUserInterfaceStyle without sticky SwiftUI .preferredColorScheme(nil) overrides so Dark/Light -> System switches immediately'),
        ('minBri: 0.14, maxBri: 0.14' not in chat_colors
         and 'minBri: 0.20, maxBri: 0.72' in chat_colors
         and 'static let resolvedCodeBorder: UIColor' in chat_colors
         and 'let codeBlockCornerRadius: CGFloat = LiquidGlassPopupMetrics.cornerRadius' in markdown_theme
         and 'let tableCornerRadius: CGFloat = 14' in markdown_theme
         and 'private final class CodeBlockContainerView: UIView' in code_block_att
         and 'container.layer.cornerCurve = .continuous' in code_block_att
         and 'container.layer.borderWidth = 0.5' in code_block_att
         and 'scrollView.layer.cornerRadius = min(theme.tableCornerRadius, stackHeight / 2)' in table_att
         and 'scrollView.layer.cornerCurve = .continuous' in table_att
         and '.padding(.leading, 22)' in native_accordion,
         'Code blocks avoid Default-light double-darkening and use 20pt continuous capsule corners + dynamic 0.5pt hairline borders, Markdown tables use 14pt continuous corners, and home section labels align to the 16pt leading column grid'),
        (minis_media.count('LiquidGlassSheetChrome(installsTopFeather: true, usesPageBackgroundFeather: true)') >= 3
         and 'private final class MinisPreviewTextView: UITextView' in minis_media
         and 'MinisTextView(text: text)\n                        .ignoresSafeArea(.container, edges: [.top, .bottom])' in minis_media
         and 'LiquidGlassSheetChrome(installsTopFeather: true, usesPageBackgroundFeather: true)' in web_preview
         and 'LiquidGlassSheetChrome(installsTopFeather: true, usesPageBackgroundFeather: true)' in file_browser
         and ai_chat.count('LiquidGlassSheetChrome(installsTopFeather: true, usesPageBackgroundFeather: true)') >= 3,
         'In-chat Markdown/Text/HTML/Link preview sheets and FileBrowserView sheets mount translucent page-background feathered top veil matching browser chrome'),
        ('.toolbar(hidesNavigationBar ? .hidden : .visible, for: .navigationBar)' in v3_sheets
         and 'usesCustomLegacyGlassBar: true' in ai_chat_messages
         and 'enforceHiddenNavBarIfRestingTop()' in surface,
         'SheetOverlayView and LiquidGlassInteractivePopRestorer keep system UINavigationBar hidden on custom-glass AIChatView so dismissed sheets cannot resurface a transparent bar blocking < and ... taps'),
        # 29. Nagram home top search bar toggle (default OFF, placed after Liquid Glass) & scroll-driven collapse
        ('@AppStorage("sidebarTopSearchBarEnabled") private var sidebarTopSearchBarEnabled: Bool = false' in appearance_settings
         and appearance_settings.index('sidebarTopSearchBarEnabled') > appearance_settings.index('liquidGlassLegacyEnabled')
         and 'enum SidebarTopSearchMetrics' in sidebar_chrome
         and 'struct SidebarTopSearchBar: View' in sidebar_chrome
         and 'final class SidebarTopSearchScrollBridge' in sidebar_chrome
         and 'innerContentAlpha(for expansionProgress:' in sidebar_chrome
         and 'outerBackgroundAlpha(for expansionProgress:' in sidebar_chrome
         and 'var stickyTopOffset: CGFloat = 0' in accordion_layout
         and 'updateTopSearchBarProgress()' in accordion
         and 'scrollViewWillEndDragging(' in accordion
         and 'if !sidebarTopSearchBarEnabled {' in fab
         and 'SidebarTopSearchBar(' in session_list
         and 'ZStack {\n            if useNavigationLinks {' in session_list,
         'AppearanceSettingsView exposes default-OFF Home Top Search Bar toggle right after Liquid Glass, and Home renders Nagram scroll-collapsing top search bar on an identity-stable ZStack while hiding the bottom search FAB'),
        # 30. Full Nagram TouchEffect (unclipped light-mode nav bar & UIControl host resolution) + all Settings push subpages on .nagramSettingsTrailingBar
        ('guard showsShadow else { return }' not in optics
         and 'className.contains("ButtonBarButton")' in optics
         and 'nagramTouchEffect(sizeIncrease: 14' in surface
         and '.nagramSettingsTrailingBar {' in soul_settings
         and '.nagramSettingsTrailingBar {' in storage_mgmt
         and skills_mgmt.count('.nagramSettingsTrailingBar {') >= 3
         and '.nagramTouchEffect()' in accordion
         and '.nagramTouchEffect()' in input_bar
         and '.nagramTouchEffect()' in audio_playback
         and '.nagramTouchEffect()' in chat_share,
         'All Settings push subpages use .nagramSettingsTrailingBar for PlatterTransition, nav-bar capsules stay unclipped in Light Mode, and floating glass pills enable Nagram TouchEffect'),
        # 31. Home <-> Chat main NavigationStack PlatterTransition (⚙️ <-> <, >_ <-> ..., center title materialize/dematerialize)
        ('case center' in settings_chrome
         and 'final class NagramMainNavPlatterCoordinator' in settings_chrome
         and 'struct NagramMainNavPlatterInstaller: UIViewRepresentable' in settings_chrome
         and 'struct NagramChatLegacyBarProbe: UIViewRepresentable' in settings_chrome
         and 'final class NagramChatLegacyBarHoldState: ObservableObject' in settings_chrome
         and 'NagramChatLegacyBarProbe(' in toolbar_host
         and 'NagramMainNavPlatterInstaller(openHomeSettings:' in content_layout
         and 'openSidebarSettings()' in content_layout
         and 'SidebarSettingsCapsuleButton(onTap: openSidebarSettings)' in sidebar_toolbar
         and '.accessibilityIdentifier("home.nav.settings")' in sidebar_toolbar
         and '.accessibilityIdentifier("home.nav.tools")' in sidebar_toolbar,
         'Home <-> Chat NavigationStack runs NagramSettingsPlatterTransitionView for leading/trailing morphing and center title materialize/dematerialize without altering hidden nav bar invariants'),
        # 32. Tap-to-reveal user message timestamp (1A, restored from RawMessage.createdAt) + end-to-end assistant response duration in usage capsule (Plan B)
        ('timestamp: Date = Date()' in chat_models
         and 'var responseDurationSeconds: Double? = nil' in chat_models
         and 'var responseDurationSeconds: Double? = nil' in chat_store_models
         and 'timestamp: createdAt' in raw_conv
         and 'responseDurationSeconds: usage.responseDurationSeconds' in raw_conv
         and 'responseDurationSeconds: ($0.responseDurationSeconds ?? 0) >= 0.05' in vm_persist
         and 'let stampTurnDuration: () -> Void =' in agent_loop
         and 'externalShowUserTimestamp:' in whole_msg_v3
         and 'toggleUserTimestamp()' in whole_msg_v3
         and 'CompletionStampParts(message.timestamp).singleLine' in chat_msg_views
         and 'case .wholeMessage(let mid):' in footer_height_v3
         and 'self.reconfigureUserTimestampCell(messageId: targetMsgId)' in v3_bindings
         and 'snap.reconfigureItems([wholeItem])' in footer_height_v3
         and 'fmtResponseDuration(' in footer_v3
         and 'parts.append(durText)' in footer_v3,
         'User bubbles restore persisted createdAt and toggle matching CompletionStampParts timestamp on tap with V3 cell height reconfigure, and assistant turns measure/persist end-to-end responseDurationSeconds shown in the left usage capsule (Plan B)'),
        # 33. Zero-jitter tap-to-reveal timestamp/usage toggle (clamp layout contentOffsetAdjustment + top-anchor in-place & inserted footers/user rows)
        ('let clampedDelta = min(max(viewportTop + delta, minOff), maxOff) - viewportTop' in msg_layout
         and 'ctx.contentOffsetAdjustment = CGPoint(x: 0, y: clampedDelta)' in msg_layout
         and 'func reconfigureUserTimestampCell(messageId: UUID) -> Bool' in footer_height_v3
         and 'func reconfigureInPlaceUsageFooters()' in footer_height_v3
         and 'func anchorInsertedUsageFooterIfNeeded(' in footer_height_v3
         and 'layout.beginTopAnchor(index:' in footer_height_v3
         and 'reconfigureInPlaceUsageFooters()' in v3_snapshot
         and 'anchorInsertedUsageFooterIfNeeded(inserted: inserted, newItems: newItems)' in v3_snapshot,
         'Timestamp/usage toggle clamps MessageListLayout contentOffsetAdjustment to legal scroll bounds and top-anchors in-place/inserted footers and user timestamp rows to prevent viewport jump'),
        # 34. Default-hidden pull-down home search bar (Nagram ChatListController model) + direct CoreAnimation NagramHighlightGestureRecognizer on Chat < and UINavigationBar capsules (⚙️ / >_ / pills)
        ('var expansionProgress: CGFloat = 0.0' in sidebar_chrome
         and 'func resetCollapsed()' in sidebar_chrome
         and 'var searchClearanceMinHeight: CGFloat = 0' in accordion_layout
         and 'func defaultRestOffsetY() -> CGFloat' in accordion
         and 'updateSearchClearanceMinHeight(navTop:' in accordion
         and 'struct NagramChatBackCapsuleButton: UIViewRepresentable' in toolbar_host
         and 'NagramChatBackCapsuleButton(' in toolbar_host
         and 'private var directHighlightRecognizer: NagramHighlightGestureRecognizer?' in optics
         and 'if let navBar = foundNavBar {' in optics
         and '.buttonStyle(.plain)' in sidebar_toolbar,
         'Home top search bar defaults hidden and reveals on pull-down (even on short lists), Chat < uses pure UIKit NagramChatBackCapsuleButton, and nav-bar capsules unclip ancestors and drive CoreAnimation NagramHighlightGestureRecognizer directly'),
        # 35. Uniform fast Settings push latency (snapshot-cropped trailing platter slices, off-main Provider Keychain prewarm, cached/lazy wallpaper tiles, off-main Settings disk I/O)
        ('private var cachedContentOnlySnapshot: (size: CGSize, image: UIImage)?' in settings_chrome
         and 'snapshotContainsVisiblePixels(' in settings_chrome
         and 'func cachedValue(for instanceId: String, revision: UInt) -> Display?' in provider_row_cache
         and 'func prewarmAsync(instances: [ProviderInstance], revision: UInt)' in provider_row_cache
         and 'ProviderRowCredentialCache.shared.prewarmAsync(' in settings_sheet
         and 'ProviderRowCredentialCache.shared.prewarmAsync(' in provider_instances
         and 'credentialCache.cachedValue(for: instance.id, revision: store.authRevision)' in provider_instances
         and 'guard batch == generation else { return false }' in provider_row_cache
         and 'in results where inFlight[id] == revision' in provider_row_cache
         and 'ProviderKeychainHelper.loadAPIKey(' not in provider_instances
         and r'ForEach(shadowVoiceRows, id: \.voiceRowID)' in provider_instances
         and 'tileCache: NSCache<NSString, UIImage>' in wallpaper
         and 'LazyHStack(spacing: 10)' in appearance_settings
         and 'private func loadFilesAsync() async' in memory_mgmt
         and 'private func reloadAsync() async' in soul_settings
         and 'func loadAsync() async' in log_mgmt
         and '.task {\n            // rclone\'s config is in-memory only' in backup_settings,
         'Settings push latency is uniformly fast: NagramSettingsTrailingHostView slices a single cached snapshot, ProviderInstancesView uses non-blocking async-prewarmed Keychain cache, Appearance caches & lazy-loads wallpaper tiles, and Memory/Soul/Logs/Backup move disk/rclone prep off-main'),
        # 36. Real-device follow-ups: guaranteed default-hidden Home search bar across async receive()/early layout passes, symmetric Chat title platter transitions, pure UIKit NagramNavBarIconCapsuleButton for Home ⚙️ / >_ / alarm
        ('private func restoreInitialOffsetIfNeeded()' in accordion
         and 'private var userHasInteractedWithScroll = false' in accordion
         and 'let hasOldInset = oldTop > 1.0' in accordion
         and 'var isCenterHeld: Bool { visibility.center }' in settings_chrome
         and 'includeCenter: true' in settings_chrome
         and '.opacity(barHoldState.isCenterHeld ? 0.0 : 1.0)' in toolbar_host
         and 'struct NagramNavBarIconCapsuleButton: UIViewRepresentable' in surface
         and 'SidebarSettingsCapsuleButton(' in sidebar_toolbar
         and 'NagramNavBarIconCapsuleButton(' in sidebar_toolbar,
         'Home search bar stays collapsed across async session loads & cold launch, Chat title participates symmetrically in Home<->Chat platter transitions, and Home ⚙️ / >_ / alarm use pure UIKit NagramNavBarIconCapsuleButton for unified CoreAnimation press swell'),
        # 37. Deep root-cause Settings push latency fix: eliminate 3x synchronous full-VC layoutIfNeeded() in NagramSettingsChrome, remove per-row sortedByReleaseRank() in ProviderInstancesView, pre-index entryById in ModelGroupsView, and async-render + prewarm TelegramWallpaperPreviewTile
        ('viewController.view.layoutIfNeeded()' not in settings_chrome
         and 'toVC.view.layoutIfNeeded()' not in settings_chrome
         and 'store.visibleEntries(for: instance.id).count' not in provider_instances
         and 'store.visibleEntryCountsByInstance()' in provider_instances
         and 'func visibleEntryCountsByInstance() -> [String: Int]' in read('Providers/ProviderConfigStore.swift')
         and 'let entryById = Dictionary(' in model_groups
         and 'nonisolated static func drawPresetMeshAndPattern(' in wallpaper
         and 'static func prewarmVisiblePresets(' in wallpaper
         and 'TelegramWallpaperPreviewTile.prewarmVisiblePresets(' in settings_sheet,
         'Settings push eliminates 2 redundant synchronous full-VC layoutIfNeeded() passes, removes per-row sortedByReleaseRank() and O(N^2) entry lookups, and async-renders/prewarms wallpaper preview tiles off-main'),
        # 38. TextField glass alerts + stutter-free segmented intensity picker + Liquid Glass chat message long-press menu (zero white corners) + 120Hz critically-damped QX accordion spring
        ('private final class AlertGlassTextField: UITextField' in popover
         and 'syncAllTextFieldsToSource()' in popover
         and 'if let cell = r as? UICollectionViewCell' in popover
         and 'private final class JSONWriteCoalescer' in read('Providers/ProviderConfigStore.swift')
         and 'jsonWriteQueue.async' in read('Providers/ProviderConfigStore.swift')
         and '.matchedGeometryEffect(' not in surface
         and 'CASpringAnimation(keyPath: "position")' in surface
         and '@State private var localThinkingLevel: ThinkingLevel?' in model_group_detail
         and 'private struct UserMessageContextMenuModifier: ViewModifier' in chat_msg_views
         and 'private struct ToolCapsuleContextMenuModifier: ViewModifier' in assistant_block
         and 'private struct FooterErrorContextMenuModifier: ViewModifier' in footer_v3
         and 'CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)' in accordion
         and 'private func retargetMotion(to target: [CGFloat])' in accordion
         and 'static func rowRevealAlpha(_ frac: CGFloat) -> CGFloat' in accordion_layout,
         'TextField alerts use NagramGlassAlertHostView, reasoning intensity picker avoids main-thread JSON writes and List animation glitches, chat message long-press uses LiquidGlassLongPressMenuModifier without white corner residue, and home accordion runs a 120Hz critically-damped spring with live retargeting'),
        # 39. Default-hidden pull-down search bar on Skills & EnvVars + zero-delay pre-push Settings title seeding + cached zero-jank LogManagementView tab switch
        ('enum NagramSettingsTitlePreseed' in settings_chrome
         and 'func nagramPreseedNavTitle(_ title: String)' in settings_chrome
         and 'NagramSettingsTitlePreseed.consumeIfFresh()' in settings_chrome
         and '.nagramPreseedNavTitle(' in settings_sheet
         and '.nagramPreseedNavTitle(group.name)' in model_groups
         and '.nagramPreseedNavTitle(instance.label)' in provider_instances
         and '@State private var hasMountedAuditTab: Bool = false' in log_mgmt
         and 'try? await Task.sleep(nanoseconds: 50_000_000)' in read('Views/Settings/ConfigAuditView.swift'),
         'Skills & EnvironmentVariables hide search bar by default (pull-down reveal), Settings rows passively pre-seed UINavigationItem.title on touch-down for frame-0 title slide-in without layoutIfNeeded, and LogManagementView caches ConfigAuditView + defers SQLite load off tap frame'),
        # 40. Nagram-parity interactive swipe-back & push/pop capsule platter transitions (stationary pinned capsules during drag, post-release 1.6s linger cap, synchronous endInteraction, direct UIKit edge hold, horizontalSizeClass forwarding for title slice)
        ('func armSafetyCapIfNeeded()' in settings_chrome
         and 'func syncDuringTransition(in nav: UINavigationController)' in settings_chrome
         and 'func syncNavBarDuringTransition(_ bar: UINavigationBar)' in settings_chrome
         and 'private func scheduleSafetyCap(token: Int)' in settings_chrome
         and 'applyDirectBarChromeHold(held: held, centerHeld: effectiveCenter)' in settings_chrome
         and 'static func ensureInstalled(on nav: UINavigationController) -> NagramMainNavPlatterCoordinator' in settings_chrome
         and 'var suppressesShadowInLightMode: Bool = true' in settings_chrome
         and '.environment(\\.horizontalSizeClass, horizontalSizeClass)' in toolbar_host
         and '@Environment(\\.nagramSuppressGlassSurface) private var suppressGlassSurface' in surface,
         'Interactive Home<->Chat and Settings swipe-back keep all top glass capsules pinned stationary above sliding pages without premature 1.6s teardown, morph/dematerialize synchronously on release, forward horizontalSizeClass to title slices, and use direct 0ms UIKit edge button holds without mid-layout @Published writes'),
        # 41. Pure-UIKit 120Hz GPU CASpringAnimation segmented thumb (zero stutter on Logs & Reasoning Intensity) + single-pass zero-bounce user timestamp toggle
        ('private final class LiquidGlassSegmentedThumbUIView: UIView' in surface
         and 'CASpringAnimation(keyPath: "position")' in surface
         and 'func animateAndDeferCommit(index: Int, commit: @escaping () -> Void)' in surface
         and 'deadline: .now() + 0.32' in model_group_detail
         and 'deadline: .now() + 0.26' in log_mgmt
         and 'var onToggleUserTimestamp: (() -> Void)?' in read('Agent/MessageList/MessageListInfrastructure.swift')
         and 'func toggleUserTimestampInPlace(messageId: UUID)' in footer_height_v3
         and 'ToggleAnchorMath.cardAnchorPlan(' in footer_height_v3
         and 'bridge.onToggleUserTimestamp = (message.role == .user && !message.isQueued)' in read('Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+BridgeUpdates.swift'),
         'LiquidGlassSegmentedControl runs its sliding thumb via a 120Hz GPU render-server CASpringAnimation with post-glide store/tab deferral, and user message timestamp toggle executes in a single synchronous zero-bounce layout pass'),
        # 42. Plan A Home<->Chat & Settings platter transitions (edge pre-hold, center ownership, pure-UIKit Home capsule suppression) + symmetric 14pt search bar top/bottom spacing
        ('private(set) static var shouldStartNewChatBarHeld: Bool = false' in settings_chrome
         and 'private func applyDirectBarChromeHold(held: Bool, centerHeld: Bool)' in settings_chrome
         and 'private func isHomeBarCapsuleChrome(_ view: UIView, in bar: UINavigationBar) -> Bool' in settings_chrome
         and 'private var keepHomeNavBarSuppressed: Bool = false' in settings_chrome
         and 'private func fadeHomeNavBarTitleOutForPush(in nav: UINavigationController)' in settings_chrome
         and 'if let platterView = activePlatterView, nav.view.subviews.last !== platterView' in settings_chrome
         and 'static let topPadding: CGFloat = 14.0' in sidebar_chrome
         and 'static let bottomPadding: CGFloat = 0.0' in sidebar_chrome
         and 'static let activeTopPadding: CGFloat = 5.0' in sidebar_chrome
         and 'static let sectionLabelHeight: CGFloat = 36' in read('Views/ContentView/Sidebar/SidebarSurfaces.swift')
         and 'static let sectionLabelBottomPadding: CGFloat = 7' in read('Views/ContentView/Sidebar/SidebarSurfaces.swift')
         and 'static let listTopPadding: CGFloat = 4' in read('Views/ContentView/Sidebar/SidebarSurfaces.swift')
         and 'var topContentPadding: CGFloat = 0' in accordion_layout
         and 'static let searchBarDrawerBottomCompensation: CGFloat = 14.0' in grouped_list
         and 'static let searchBarActiveBottomCompensation: CGFloat = 3.0' in grouped_list
         and 'static func syncSearchBarBottomSpacingIfNeeded(' in grouped_list,
         'Plan A platter transitions pre-hold edge capsules and hide the real Chat title only when the overlay owns its slot; search bars keep symmetric 14pt spacing'),
        # 43. Complete elimination of segmented picker stutter in ModelGroupDetailView & LogManagementView (isolated subviews, off-main WAL ConfigAuditLog snapshot, non-interrupting GPU spring relayout)
        ('let isSliding = hadPriorLayout && thumbLayer.animation(forKey: "nagramSegmentSlide") != nil' in surface
         and '.transaction { $0.animation = nil }' in surface
         and 'private struct GroupThinkingIntensityControl: View' in model_group_detail
         and 'private struct LogFilesListView: View' in log_mgmt
         and '@Published private(set) var runningFiles: [LogFile] = []' in log_mgmt
         and 'func loadSnapshotAsync(' in read('Shared/Config/Audit/ConfigAuditLog.swift')
         and 'SQLITE_OPEN_READONLY' in read('Shared/Config/Audit/ConfigAuditLog.swift')
         and 'await ConfigAuditLog.shared.loadSnapshotAsync(limit: 200)' in read('Views/Settings/ConfigAuditView.swift'),
         'ModelGroupDetailView and LogManagementView isolate segmented switching from parent Lists, ConfigAuditView reads WAL SQLite off-main, and LiquidGlassSegmentedThumbUIView preserves in-flight GPU springs across layoutSubviews jitter'),
        # 44. Custom Liquid Glass & 0%-100% Tint Strength (iOS 16-25 only, iridescent glow removed)
        ('static let glassTransparencyModeStorageKey = "nagramGlassTransparencyMode"' in optics
         and 'static let glassTintStrengthPercentStorageKey = "nagramGlassTransparencyPercent"' in optics
         and 'static let glassTintDidChangeNotification = Notification.Name("NagramGlassTintStrengthDidChange")' in optics
         and 'static func glassTintStrength(mode: String, percent: Int) -> CGFloat' in optics
         and 'static var currentGlassTintStrength: CGFloat' in optics
         and 'static func makeNagramColorMatrixFilter(strength: CGFloat = 1.0)' in optics
         and 'iridescentCapsuleGlow' not in optics
         and 'applyIridescentColors' not in optics
         and '@AppStorage("nagramGlassTransparencyMode") private var glassTransparencyMode: String = "system"' in appearance_settings
         and '@AppStorage("nagramGlassTransparencyPercent") private var glassTintStrengthPercent: Int = 100' in appearance_settings
         and 'NagramOpticsThemeBridge.glassTintDidChangeNotification' in appearance_settings
         and 'iridescentCapsuleGlow' not in appearance_settings
         and 'isIridescentCapsuleFallbackActive' not in surface
         and 'private var glassTintStrength: Double' in surface,
         'AppearanceSettingsView exposes Custom Liquid Glass mode & 0%-100% Tint Strength slider under iOS < 26 (iridescent glow removed), wired live to NagramGlassUIView and LiquidGlassSurface'),
        # 45. Title timing has two independent inputs: known title and usable overlay geometry.
        ('_titlePillSession = State(initialValue: initialSession ?? sessionId.flatMap { ViewModelCache.sessionSeeds[$0] })' in ai_chat
         and 'initialSession: initialSession,' in content_layout
         and 'NagramChatTitleLayoutProbe()' in toolbar_host
         and 'private(set) static var shouldStartNewChatBarHeld' in settings_chrome
         and 'self.isCenterHeld = startHeld' not in settings_chrome
         and 'ownsChatCenter = chatSide.slots[.center] != nil' in settings_chrome
         and 'centerHeld: true)' not in settings_chrome
         and 'immediateCenterHandoff: takingOverVisibleTitle' in settings_chrome
         and 'guard let self, self.holdGeneration == generation' in settings_chrome,
         'A known history title is seeded on entry and stays visible unless a usable center overlay slot takes over'),
        # 46. Identical capsule payloads retain one glyph but get the same spring pulse.
        (re.search(r'if other\.slots\[role\]\?\.signature == slot\.signature[\s\S]*?\n                        }\n                        platter\.pulse = currentMotion\.pulseCurve', settings_chrome) is not None
         and 'reduce ? nil : NagramGlassPulseCurve' in settings_chrome,
         'Matching glyphs skip the cross-blur, not the in-place pulse; Reduce Motion still suppresses the pulse'),
        # 47. 120Hz ProMotion frame-rate opt-in in Info.plist and custom DisplayLink/CoreAnimation drivers (and no iridescent opt-in on ComposerSurface).
        ('<key>CADisableMinimumFrameDurationOnPhone</key>\n\t<true/>' in read('Info.plist')
         and 'allowsIridescentGlow' not in composer_surface
         and 'allowsIridescentGlow' not in surface
         and 'allowsIridescentGlow' not in optics
         and 'anim.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)' in optics
         and 'link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)' in read('Views/Chat/AIChatView/Support/ChatSwipeBackGesture.swift')
         and 'spring.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)' in read('Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift')
         and 'link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)' in settings_chrome
         and 'l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)' in read('Agent/MessageList/CollectionViewMessageListV3/Support/ToolGroupAccordionFlight.swift')
         and 'link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)' in popover,
         'Info.plist enables CADisableMinimumFrameDurationOnPhone for 120Hz ProMotion, custom animations/DisplayLinks request 60-120Hz, and iridescent glow is completely removed'),
        # 48. UIKit completion releases real controls; hit-testing is read-only.
        ('releaseHomeHoldForTouch' not in settings_chrome
         and 'didCompleteHomePop' not in settings_chrome
         and re.search(r'coordinator\.animate\(alongsideTransition: nil\) \{ \[weak self, weak platterView\] _ in[\s\S]*?self\.activePlatterView === platterView[\s\S]*?self\.finishHandover\(\)', settings_chrome) is not None
         and re.search(r'private func finishHandover\(\) \{[\s\S]*?activePlatterView = nil[\s\S]*?platterView\.isHidden = true[\s\S]*?restoreHomeBarButtons\(\)[\s\S]*?DispatchQueue\.main\.async \{\s*platterView\.stopAndClear\(\)', settings_chrome) is not None,
         'UIKit completion, not hit-testing or cosmetic spring, restores live controls; hosted content detaches later'),
        # 49. Settings back and trailing hosts restore the real controls without relayout in hitTest.
        (settings_chrome.count('if event?.type == .touches, isHeldByTransition, !isHidden,') == 2
         and settings_chrome.count('self?.interrupt(fromHitTest: true)') == 2
         and 'guard isHeld, !fromHitTest || isSettledLingering else { return }' in settings_chrome
         and 'self?.finishPlatterHandover(fromHitTest: fromHitTest)' in settings_chrome
         and re.search(r'func finishPlatterHandover\(fromHitTest:[\s\S]*?platterView\.isHidden = true\n                DispatchQueue\.main\.async[\s\S]*?if !fromHitTest \{\n            persistentBackButton\?\.transform = \.identity\n            layoutBackdrop\(\)', settings_chrome) is not None
         and 'let shouldShow = hasBack && !barHidden && !searchActive' in settings_chrome
         and 'button.isUserInteractionEnabled = shouldShow && contentAlpha' not in settings_chrome,
         'Settings controls stay hittable independently of title alpha; hit-testing does not relayout or remove the overlay synchronously'),
        # 50. One queued back tap, bound to the intended destination and dropped on cancellation.
        ('self.requestBack(on: nav)' in settings_chrome
         and 'pendingBackRequest == nil' in settings_chrome
         and 'guard !coordinator.isInteractive,' in settings_chrome
         and 'coordinator.viewController(forKey: .to) === target else { return }' in settings_chrome
         and 'self?.completeBackRequest(request, on: nav, target: target, cancelled: cancelled, deadline: deadline)' in settings_chrome
         and 'CACurrentMediaTime() < deadline' in settings_chrome
         and 'if let transition = nav.transitionCoordinator {' in settings_chrome
         and 'guard pendingBackRequest == request else { return }' in settings_chrome
         and 'guard !cancelled, enabled, let nav, self.nav === nav, let target,' in settings_chrome
         and 'nav.topViewController === target, nav.viewControllers.count > 1' in settings_chrome,
         'An overlapping back tap is consumed once only if UIKit commits the exact destination and the destination remains in the foreground'),
        # 51. Suppression owns only captured alpha, and one owner at a time.
        (re.search(r'syncNavBarDuringTransition\(nav\.navigationBar\)\s*\n\s*enforceChatBarSuppression\(in: nav\)', settings_chrome) is not None
         and 'if current is NagramChatLegacyEdgeCapsule {' in settings_chrome
         and toolbar_host.count('UIButton, NagramChatLegacyEdgeCapsule {') == 2
         and 'fallbackHeldChatViews.append(WeakAlphaBox(current, originalAlpha: current.alpha))' in settings_chrome
         and 'heldHomeButtons.append(WeakAlphaBox(current, originalAlpha: current.alpha))' in settings_chrome
         and 'restoreFallbackChatChrome()\n            heldChatProbe = probe' in settings_chrome
         and 'probe.setHeldByTransition(true, centerHeld: ownsChatCenter)' in settings_chrome,
         'Layout reasserts single visible chrome and transfers typed fallback alphas to the probe before capture'),
        # 52. Only the deferred flush mutates published visibility.
        ('@Published private var visibility: Visibility' in settings_chrome
         and '@Published var isCenterHeld' not in settings_chrome
         and 'holdState?.requestVisibility(held: held, centerHeld: effectiveCenter, from: self)' in settings_chrome
         and re.search(r'func requestVisibility\([\s\S]*?DispatchQueue\.main\.async \{[\s\S]*?withTransaction\(tx\) \{ self\.visibility = next \}', settings_chrome) is not None,
         'Layout, navigation callbacks and probe disposal cannot publish synchronously into the SwiftUI graph'),
        # 53. Section Header Liquid Glass buttons + unclipped folder bottom border & dark context-menu preview border + 120Hz Nagram smooth fold animations
        ('struct LiquidGlassSectionHeaderPillChrome: ViewModifier' in surface
         and 'struct LiquidGlassSectionHeaderIconChrome: ViewModifier' in surface
         and 'enum NagramMotion' in surface
         and 'static let smoothFold: Animation = .spring(response: 0.36, dampingFraction: 0.94)' in surface
         and unified_model_picker.count('LiquidGlassSectionHeaderPillChrome()') >= 2
         and unified_model_picker.count('LiquidGlassSectionHeaderIconChrome(') >= 2
         and 'LiquidGlassSectionHeaderPillChrome()' in model_group_detail
         and 'EditButton()' not in read('Views/Providers/ThinkingRulesSection.swift')
         and 'LiquidGlassSectionHeaderPillChrome()' in read('Views/Providers/ThinkingRulesSection.swift')
         and 'LiquidGlassSectionHeaderPillChrome()' in read('Views/Providers/ProviderInstanceDetailView.swift')
         and 'LiquidGlassSectionHeaderIconChrome(diameter: 28)' in read('Views/Settings/BackupDestinationDetailView.swift')
         and 'LiquidGlassSectionHeaderIconChrome(diameter: 28)' in read('Views/Settings/RcloneAddServerView.swift')
         and 'let bottomY = rect.maxY - CompactSidebarRowMetrics.folderEdgeWidth * 0.5' in sidebar_surfaces
         and 'let bottomY = cardRect.maxY - CompactSidebarRowMetrics.folderEdgeWidth * 0.5' in accordion
         and 'let isDark = hostWindow.traitCollection.userInterfaceStyle == .dark' in popover
         and 'enum NagramToolGroupMotion' in read('Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift')
         and 'NagramToolGroupMotion.capture(' in read('Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+ToolFolding.swift')
         and 'NagramToolGroupMotion.animate(' in read('Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+ToolFolding.swift')
         and '"nagramToolFoldTransform"' in read('Agent/MessageList/MessageListInfrastructure.swift'),
         'Section header buttons use LiquidGlassSectionHeaderPill/IconChrome, folder bottom borders and dark long-press preview borders avoid clipping/light-trait bugs, and chat tool-group & view folds run 120Hz critically-damped NagramMotion springs'),
        # 54. Presentation-layer 120Hz Nagram card fold motion for thinking blocks & user_ask cards
        ('enum NagramCardFoldMotion' in read('Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift')
         and 'NagramCardFoldMotion.clearTransientOverlays(in: collectionView)' in read('Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift')
         and 'NagramCardFoldMotion.capture(' in v3_snapshot
         and 'NagramCardFoldMotion.animate(' in v3_snapshot
         and '"nagramCardFoldTranslateY"' in read('Agent/MessageList/MessageListInfrastructure.swift')
         and '"nagramCardFoldMask"' in read('Agent/MessageList/MessageListInfrastructure.swift'),
         'Chat thinking blocks and user_ask cards wrap atomic layout/anchor transactions with presentation-layer 120Hz NagramCardFoldMotion and clean up animation keys/masks on reuse'),
        # 55. Dark-canvas media preview button legibility, Apply Wallpaper to Home toggle, and Scheduled Task Liquid Glass card & sheet
        ('.environment(\\.colorScheme, .dark)' in read('Views/Chat/Media/ImagePreview.swift')
         and '.environment(\\.colorScheme, .dark)' in read('Views/Chat/Media/MessageImageGallery.swift')
         and '.environment(\\.colorScheme, .dark)' in read('Views/Chat/Media/VideoPlayer.swift')
         and '.environment(\\.colorScheme, .dark)' in read('Views/Chat/MinisMediaViews.swift')
         and 'applyToHomeDefaultsKey = "nagramHomeWallpaperEnabled"' in wallpaper
         and 'NagramOpticsThemeBridge.hasActiveHomeWallpaper =' in wallpaper
         and 'hasActiveHomeWallpaper' in optics
         and 'usesChatWallpaperProvider' in optics
         and '壁纸同时应用于首页' in appearance_settings
         and 'HomeWallpaperBackdrop()' in session_list
         and 'usesChatWallpaperProvider = { NagramOpticsThemeBridge.hasActiveHomeWallpaper() }' in sidebar_chrome
         and 'LiquidGlassChatCardSurface(' in read('Views/Chat/AgentCallbackCellView.swift')
         and 'LiquidGlassLongPressMenuModifier(' in read('Views/Chat/AgentCallbackCellView.swift')
         and 'LiquidGlassSheetChrome(installsTopFeather: true)' in read('Views/Chat/ScheduledTaskDetailView.swift')
         and 'LiquidGlassNavBarIconChrome()' in read('Views/Chat/ScheduledTaskDetailView.swift'),
         'Dark-canvas media previews enforce dark glass + white chrome icons, Appearance exposes Apply Wallpaper to Home with full Home glass/feather wiring, and Scheduled Task card & detail sheet adopt Liquid Glass'),
        # 56. Bounded streaming log redaction, single-flight cancellable share coordinator, on-demand LogDetailView sharing, and pure-UIKit UIControl segmented touch handling
        ('static func sanitizeLogFile(' in read('Shared/LogRedaction.swift')
         and 'Data(contentsOf: url)' not in read('Shared/LogRedaction.swift')
         and 'static func cleanupStaleShareDirectories(' in read('Shared/LogRedaction.swift')
         and 'private final class LogShareCoordinator' in log_mgmt
         and 'source: "list_share"' in log_mgmt
         and 'source: "detail_share"' in log_mgmt
         and 'LogRedaction.sanitizedCopies(of: [fileURL])' not in log_mgmt
         and 'reason: "tab_switch"' in log_mgmt
         and 'reason: "detail_disappear"' in log_mgmt
         and '[LogUI] tab_switch' in log_mgmt
         and '[LogUI] detail_open' in log_mgmt
         and '[LogShare] start' in log_mgmt
         and 'private final class LiquidGlassSegmentedTouchControl: UIControl' in surface
         and 'guard !thumbDriver.hasPendingCommit else { return }' in surface
         and 'let shareVisible = (displayedTab == "logs")' in log_mgmt
         and 'if loadedRevision == requested { return }' in read('Views/Settings/ConfigAuditView.swift'),
         'LogRedaction streams files with bounded RAM, LogManagementView/LogDetailView serialize on-demand shares without trailing-bar teardown churn, ConfigAuditView skips unchanged-revision reloads, and LiquidGlassSegmentedControl handles taps via pure-UIKit UIControl immune to iOS 16 SwiftUI Button wedging'),
        # 57. ToolLiveSheet Liquid Glass sheet chrome, 44/40pt top & bottom buttons, and sibling chat detail sheets
        ('LiquidGlassSheetChrome(installsTopFeather: true)' in tool_live
         and 'LiquidGlassNavBarIconChrome(' in tool_live
         and 'LiquidGlassNavBarIconChrome()' in tool_live
         and 'LiquidGlassChromeSizeSettings.controlDiameter' in tool_live
         and 'ToolLiveBottomEdgeEffect(' in tool_live
         and 'frame(width: 32, height: 32)' not in tool_live
         and 'LiquidGlassSheetChrome(installsTopFeather: true)' in read('Views/Chat/AIChatView/Sheets/ThinkingFullSheet.swift')
         and 'LiquidGlassSheetChrome(installsTopFeather: true)' in read('Agent/MessageList/CollectionViewMessageListV3/Sheets/RetryLogSheet.swift'),
         'ToolLiveSheet uses LiquidGlassSheetChrome(installsTopFeather: true), 44/40pt LiquidGlassNavBarIconChrome & bottom glass controls with ToolLiveBottomEdgeEffect, drops legacy 32pt nav circles, and aligns ThinkingFullSheet & RetryLogSheet'),
        # 58. Chat -> Home reserves the principal capsule for the release morph; plain titles use the live Soul name bridge
        ('guard !cachedHomeHasPrincipalCapsule else { return }' not in settings_chrome
         and 'private struct HomePrincipalCapsuleSnapshot' in settings_chrome
         and 'buildHomeSide(in: nav, includePrincipalCapsule: true)' in settings_chrome
         and 'fixedChromeReleaseMorphHasHomeCenter' in settings_chrome
         and 'init(capsuleImage: UIImage, rectInNav: CGRect)' in read('Views/Chat/AIChatView/Toolbar/ChatFixedChromeHost.swift')
         and 'homePlainTitleProvider: () -> String?' in optics
         and 'NagramOpticsThemeBridge.homePlainTitleProvider =' in minis_app
         and 'SoulDiag' not in wallpaper
         and 'NagramOpticsThemeBridge.homePlainTitleProvider()' in settings_chrome
         and 'SoulStore' not in settings_chrome,
         'Chat -> Home pop keeps Chat capsules pinned during drag, morphs Home principal capsule in place on commit, and resolves live Soul app name via NagramOpticsThemeBridge without flashing Minis'),
        # 59. Unified 120Hz Nagram critically-damped spring for usage/timestamp row shifts and remaining fold/panel transitions
        ('struct RowShiftSnapshot' in read('Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift')
         and 'static func captureVisibleRowPositions(' in read('Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift')
         and 'static func animateRowShift(' in read('Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift')
         and read('Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift').count('spring.fillMode = .backwards') >= 3
         and 'let beginMediaTime = CACurrentMediaTime()' in read('Views/Chat/AIChatView/Support/NagramSendFlightAnimator.swift')
         and 'NagramCardFoldMotion.captureVisibleRowPositions(' in v3_snapshot
         and 'NagramCardFoldMotion.animateRowShift(' in v3_snapshot
         and 'let wrapsUsageMotionTxn = usageMotionSnapshot != nil' in v3_snapshot
         and 'NagramCardFoldMotion.captureVisibleRowPositions(' in footer_height_v3
         and 'NagramCardFoldMotion.animateRowShift(' in footer_height_v3
         and 'withAnimation(NagramMotion.smoothFold) { expanded.toggle() }' in read('Agent/MessageList/CollectionViewMessageListV3/Cells/UsageStampRow.swift')
         and '.animation(NagramMotion.smoothFold, value: expanded)' in inline_voice
         and '.animation(.easeInOut(duration: 0.28), value: expanded)' not in inline_voice
         and '.animation(NagramMotion.smoothFold, value: collapsed)' in read('Views/Chat/AIChatView/Composer/ComposerRoom.swift')
         and 'withAnimation(NagramMotion.smoothFold) { voiceInputActive = false }' in read('Views/Chat/AIChatView/AIChatView+ComposerControls.swift')
         and 'withAnimation(NagramMotion.smoothFold) { voiceInputActive = true }' in read('Views/Chat/AIChatView/AIChatView+ComposerControls.swift')
         and 'withAnimation(NagramMotion.smoothFold) { shift = new }' in read('Views/ContentView/Support/FoldAvoidance.swift')
         and 'withAnimation(NagramMotion.smoothFold) {\n                    _ = offscreenFolderHeaderIds.remove(folder.id)' in read('Views/ContentView/ContentView+SidebarGrouping.swift')
         and 'DisclosureGroup(isExpanded: expansionBinding)' in usage_stats
         and '.animation(NagramMotion.smoothFold, value: isExpanded)' in usage_stats
         and 'withAnimation(NagramMotion.smoothFold) { showCustomViewportEditor = false }' in read('Agent/BrowserUse/BrowserManagementView.swift')
         and '$encryptBackup.animation(NagramMotion.smoothFold)' in backup_settings
         and '$clearSecret.animation(NagramMotion.smoothFold)' in read('Views/Settings/BackupDestinationDetailView.swift')
         and 'withAnimation(NagramMotion.smoothFold) {\n                userTimestampContentVisible = false' in chat_msg_views,
         'Usage/timestamp row shifts use presentation-layer 120Hz NagramCardFoldMotion.animateRowShift and remaining fold/panel transitions share NagramMotion.smoothFold'),
        # 60. ToolLiveSheet drops bottom status/page capsules, non-glass Home gear matches trailing terminal icon, and NagramHorizontalSlideAnimator uses transform-only slides to avoid iOS 16 SwiftUI layout SIGSEGV
        ('shape: RoundedRectangle(cornerRadius: 22, style: .continuous)' not in tool_live
         and 'style: .pill,\n                        interactiveOnModernOS: false' not in tool_live
         and 'style: .navBarButton,\n                                interactiveOnModernOS: canGoBack' in tool_live
         and 'style: .navBarButton,\n                                interactiveOnModernOS: canGoForward' in tool_live
         and 'Image(systemName: "gear")\n                    .font(.system(size: 19.5, weight: .medium))' not in sidebar_toolbar
         and 'finalToFrame.offsetBy(' not in settings_chrome
         and 'initialFromFrame.offsetBy(' not in settings_chrome
         and 'toView.layoutIfNeeded()' not in settings_chrome,
         'ToolLiveSheet removes bottom status/page capsules while keeping pager buttons, non-glass Home Settings gear uses native bar size/tint matching trailing icon, and NagramHorizontalSlideAnimator animates via transform without mid-transition frame/layoutIfNeeded SwiftUI SIGSEGV'),
        # 61. Identity-stable Home navigation bar, toolbar buttons, touch effect, and FAB surfaces across off-window Liquid Glass toggles (fixes iOS 16.6 SIGSEGV during Settings dismiss insertSubview:belowSubview:)
        ('.toolbarBackground(liquidGlassEnabled ? .hidden : .automatic, for: .navigationBar)' in sidebar_chrome
         and 'var showsGlass: Bool = true' in surface
         and 'var nativeMenu: (() -> UIMenu)? = nil' in surface
         and 'guard !hasNativeMenu else { return }' in surface
         and 'showsGlass: liquidGlassEnabled' in sidebar_toolbar
         and 'pointSize: liquidGlassEnabled ? 19.5 : Self.nonGlassGearPointSize' in sidebar_toolbar
         and 'private static let nonGlassGearPointSize: CGFloat = 20.25' in sidebar_toolbar
         and 'makeNativeUIMenu(from: buildSections())' in sidebar_toolbar
         and 'NagramTouchEffectModifier(pressedScale: pressedScale, sizeIncrease: sizeIncrease, enabled: enabled)' in optics
         and 'let showLegacyGlass = !reduceTransparency && liquidGlassEnabled' in read('Views/ContentView/Sidebar/RecentPinnedFloatingCapsule.swift')
         and '.nagramTouchEffect(enabled: liquidGlassEnabled)' in fab,
         'Home navigation chrome, toolbar icon buttons, Recent/Pinned capsule, nagramTouchEffect, and FAB surfaces update in-place without structural if/else view teardown when Liquid Glass is toggled while Home is detached behind full-screen Settings'),
        # 62. Chat-scoped Liquid Glass sheets harmonize their background with the active chat wallpaper (ToolLiveSheet, TokenUsageSheet, and all other chat sheet chrome)
        ('private var usesChatWallpaperTint: Bool' in surface
         and 'usesHomeWallpaperFeather\n            && NagramOpticsThemeBridge.hasActiveWallpaper()' in surface
         and 'usesChatWallpaperTint: chatWallpaperTint' in surface
         and '.scrollContentBackground(chatWallpaperTint ? .hidden : .automatic)' in surface
         and 'backing.backgroundColor = wallpaperTint.withAlphaComponent(isDark ? 0.82 : 0.80)' in surface
         and 'var usesChatWallpaperTint: Bool = false' in settings_chrome
         and 'let tint = NagramOpticsThemeBridge.activeWallpaperTintColor(isDark)' in settings_chrome
         and 'return tint.resolvedColor(with: traits).withAlphaComponent(1.0)' in settings_chrome
         and 'LiquidGlassSheetChrome(installsTopFeather: true)' in tool_live
         and 'LiquidGlassSheetChrome()' in read('Views/Chat/AIChatView/Sheets/TokenUsageSheet.swift')
         and ai_chat.count('.environment(\\.chatWallpaperTintEnabled, true)') >= 2
         and '.environment(\\.chatWallpaperTintEnabled, true)' in read('Agent/MessageList/CollectionViewMessageListV3/Sheets/MessageListV3SheetPresenters.swift')
         and chat_msg_views.count('.environment(\\.chatWallpaperTintEnabled, true)') >= 2
         and footer_v3.count('.environment(\\.chatWallpaperTintEnabled, true)') >= 1
         and '.environment(\\.chatWallpaperTintEnabled, true)' in read('Views/Chat/AIChatView/Sheets/ThinkingFullSheet.swift'),
         'Chat-scoped LiquidGlassSheetChrome surfaces share the active chat wallpaper tone (backdrop, list content, legacy blur fallback, top feather) and manually hosted chat sheets inherit the chat wallpaper environment'),
        # 63. Draft (no session yet) model picks drive resolveCurrentEntry so
        # thinking-level options follow the chosen model/group before the
        # first send (e.g. GPT's Low/Med/High/XHigh/Max), not the default
        # primary group's declared tiers (DeepSeek's Low/High/Max hid Med).
        ('if sessionId == nil, let entry = resolveDraftEntry(store: store) {' in provider_factory
         and 'private func resolveDraftEntry(store: ProviderConfigStore) -> ModelEntry?' in provider_factory
         and 'draftGroupId: sessionId == nil ? (initialGroupId ?? "") : "",' in provider_factory
         and 'draftSource: sessionId == nil ? draftModelSource : nil,' in provider_factory
         and '🔀RESOLVE draft initialGroup=' in provider_factory
         and '🔀RESOLVE draft group=' in provider_factory
         and 'if sessionId == nil, let draft = draftModelSource, case .directEntry = draft { return .off }' in thinking_level
         and 'if sessionId == nil, vm.initialGroupId == nil {\n            vm.initialGroupId = initialGroupId\n        }' in ai_chat,
         'Draft model/group picks (model picker or long-press FAB) resolve through resolveDraftEntry and are part of the resolve cache key, so draft thinking levels follow the chosen model before the session exists; direct-entry drafts start Off and AIChatView seeds initialGroupId before first render'),
        # 64. ToolLiveSheet & AgentDetailCard cards adopt concentric 12pt-inset Liquid Glass corners (38-12=26pt / 36-12=24pt continuous),
        # and secondary sheets, HUDs, banners, and chat media cards align to unified 20pt continuous Liquid Glass radii.
        ('static func concentricCardCornerRadius(inset: CGFloat = 12.0, minimum: CGFloat = 12.0) -> CGFloat' in surface
         and 'LiquidGlassSheetMetrics.concentricCardCornerRadius(inset: 12)' in tool_live
         and 'RoundedRectangle(cornerRadius: 10)' not in tool_live
         and 'LiquidGlassSheetMetrics.concentricCardCornerRadius(inset: 12)' in helper_block
         and 'LiquidGlassSheetMetrics.concentricCardCornerRadius(inset: 24, minimum: 12)' in helper_block
         and 'LiquidGlassSheetMetrics.concentricCardCornerRadius(inset: 24, minimum: 12)' in read('Views/Chat/AIChatView/Sheets/SubAgentRunDetail.swift')
         and '.modifier(LiquidGlassSheetChrome(installsTopFeather: true))' in read('Views/Providers/ModelQuickTestSheet.swift')
         and 'RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)' in read('Views/Providers/ModelQuickTestSheet.swift')
         and '.modifier(LiquidGlassSheetChrome())' in read('Views/Providers/CopilotDeviceLoginSheet.swift')
         and '.modifier(LiquidGlassSheetChrome())' in read('Views/Providers/KimiDeviceLoginSheet.swift')
         and 'RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)' in read('Views/Settings/BackupHUD.swift')
         and 'RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)' in read('Views/Chat/AIChatView/AIChatView+Banners.swift')
         and 'RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)' in read('Views/ContentView/UserAskBanner/UserAskBannerView.swift')
         and 'RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)' in footer_v3
         and 'RoundedRectangle(cornerRadius: LiquidGlassPopupMetrics.cornerRadius, style: .continuous)' in minis_media
         and 'imageView.layer.cornerCurve = .continuous' in read('Views/Chat/Markdown/Attachments/ImageAttachment.swift')
         and 'thumbView.layer.cornerCurve = .continuous' in read('Views/Chat/Markdown/Attachments/VideoAttachment.swift')
         and 'bg.layer.cornerCurve = .continuous' in read('Views/Chat/Markdown/Attachments/AudioAttachment.swift'),
         'ToolLiveSheet & AgentDetailCard use concentric 12pt-inset sheet corners (26/24pt continuous) while secondary sheets, HUDs, banners, and chat media align to unified Liquid Glass continuous corners'),
        # 65. AboutView displays the CI-stamped 8-char git commit hash (MinisBuildCommit) in Version X (sha) while keeping CFBundleVersion numeric for Apple/bundle-id gates.
        ('Bundle.main.infoDictionary?["MinisBuildCommit"] as? String' in read('Views/Settings/AboutView.swift')
         and 'Add :MinisBuildCommit string $SHORT_SHA' in (ROOT / '.github/workflows/build-ios.yml').read_text(encoding='utf-8'),
         'build-ios.yml stamps MinisBuildCommit into packaged MinisMod.app/Info.plist and AboutView displays it inside Version <short> (<commit>) with CFBundleVersion fallback'),
        # 66. Opening a session from Home search forwards initialSearchQuery into AIChatView, opens ChatSearchBar without auto-focusing the keyboard, lands on the first match (with multi-keyword fallback), and skips initial scroll-to-bottom.
        ('initialSearchQuery: (!isNew && isSearching) ? searchQuery : nil' in read('Views/ContentView/ContentView+Layout.swift')
         and 'initialSearchQuery: (!isDraft && isSearching) ? searchQuery : nil' in read('Views/ContentView/ContentView+Layout.swift')
         and 'vm.chatSearch.prepareInitialSearch(query: q)' in ai_chat
         and 'if search.shouldAutoFocusOnAppear {' in read('Views/Chat/AIChatView/Overlays/ChatSearchBar.swift')
         and 'self.apply(result: found.result, query: found.query, landing: .first)' in read('Agent/Chat/ChatSearchController.swift')
         and 'ChatSearchEngine.searchWithFallback(' in read('Agent/Chat/ChatSearchController.swift')
         and 'vm.chatSearch.runPendingInitialSearchIfNeeded()' in read('Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Bindings.swift')
         and 'scrollMode = .autoScrolling' not in read('Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Search.swift'),
         'Home search session open forwards initialSearchQuery to AIChatView, runs first-match search with multi-keyword fallback without keyboard auto-focus, and suppresses initial scroll-to-bottom'),
        # 67. Home search cold-load / push-preview safety & in-cell Markdown table keyword highlight + horizontal auto-scroll.
        ('func deactivateForHostDisappear()' in read('Agent/Chat/ChatSearchController.swift')
         and 'search.deactivateForHostDisappear()' in read('Views/Chat/AIChatView/Overlays/ChatSearchBar.swift')
         and 'if vm?.chatSearch.hasPendingInitialSearch == true || vm?.chatSearch.isActive == true {' in read('Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Snapshot.swift')
         and 'var pendingSearchMatchToScroll: ChatSearchMatch?' in read('Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator.swift')
         and 'func applySearchHighlight(' in read('Views/Chat/Markdown/Attachments/Table/TableScrollView.swift')
         and 'paintSearchHighlights()' in table_cell_views
         and 'scrollView.searchCellViews = cellViews' in table_att
         and 'applyTableSearchHighlights(scrollToCurrent:' in read('Views/Chat/Markdown/TextKit/SelectableMarkdownTextView+SearchHighlight.swift')
         and 'addAttribute' not in read('Views/Chat/Markdown/TextKit/SelectableMarkdownTextView+SearchHighlight.swift'),
         'Home search survives cold-load host teardown and push-preview truncation, and Markdown table matches highlight keywords in-cell with horizontal auto-scroll without mutating attributedText'),
        # 68. In-app Liquid Glass session drag-to-folder on iOS 16–25: long-press transitions smoothly into a floating drag card with edge auto-scroll, cell-recycling survival, FolderDropRouter target resolution, HomeListDragGuard deferral, swipe-pan arbitration, and optimistic folder move.
        ('final class LiquidGlassSessionDragBridge' in popover
         and 'static func dismissForDrag() -> CGRect?' in popover
         and 'func beginLiftPreview(' in popover
         and 'func promoteLiftToDrag(' in popover
         and 'func cancelLiftPreview()' in popover
         and 'func handoffLiftToMenu() -> (frame: CGRect, sourceView: UIView?)?' in popover
         and 'func shouldRoutePresentedLongPressToDrag(' in popover
         and 'func updateExternalGlide(at pointInPage: CGPoint)' in popover
         and 'func commitExternalGlide(at pointInPage: CGPoint)' in popover
         and 'func adoptOrphanedGesture(' in popover
         and 'dragPayload: LiquidGlassLongPressDragPayload(sessionId: key.sid, sourceFolderId: sourceFolderId)' in rows
         and 'func bindInAppSessionDrag()' in read('Views/ContentView/Sidebar/FolderFileDrop.swift')
         and 'func resolveInAppSessionTarget(' in read('Views/ContentView/Sidebar/FolderFileDrop.swift')
         and 'router.bindInAppSessionDrag()' in read('Views/ContentView/ContentView+SectionHeaders.swift')
         and 'LiquidGlassSessionDragBridge.shared.isDragging' in read('Views/ContentView/Sidebar/HomeListDragGuard.swift')
         and 'LiquidGlassSessionDragBridge.shared.isDragging' in accordion
         and 'FolderDropZone(role: .dateHeader(key: Self.dateHeaderDropKey("Recent")))' in native_accordion,
         'In-app Liquid Glass session drag-to-folder bridges long-press rows to FolderDropRouter with Minis-Bot-aligned lift/glide/drag state machine, offscreen-recycling survival, drag guard deferral, swipe arbitration, and Recent drop target support'),
        # 69. BrowserSheetView reader mode keeps WebViewSlotView full-bleed from y=0 with inner WKWebView topViewportOffset, unclipped top bleed, webpage backdrop color sync, and no folded gradient veil.
        ('topViewportOffset: topViewportOffset' in browser_sheet
         and '.padding(.top, topViewportOffset)' not in browser_sheet
         and 'foldedVeilHeight' not in browser_sheet
         and 'slot.topViewportOffset = allowsTopBleed ? topViewportOffset : 0' in read('Agent/BrowserUse/BrowserWebView.swift')
         and 'slot.syncBackdropColor(enabled: allowsTopBleed)' in read('Agent/BrowserUse/BrowserWebView.swift')
         and 'var webViewFrame: CGRect' in read('Views/Chat/AIChatView/Support/WebViewPlacement.swift'),
         'BrowserSheetView keeps full-bleed WebViewSlotView with inner WKWebView sticky clearance, unclipped top bleed, webpage backdrop color, and no folded pageBg veil'),
        # 70. Home top navigation capsules & Home<->Chat platter transitions suppress light-mode ambient shadow (19138b45 reverted).
        ('suppressesShadowInLightMode: false' not in sidebar_toolbar
         and sidebar_toolbar.count('suppressesShadowInLightMode: true') == 3
         and sidebar_toolbar.count('LiquidGlassNavBarPillChrome()') == 2
         and 'showsShadow: colorScheme != .light' in read('Views/ContentView/Sidebar/RecentPinnedFloatingCapsule.swift')
         and 'shadowPolicy: .noneInLightMode' in sidebar_chrome
         and 'showsShadow: colorScheme != .light' in sidebar_chrome
         and 'suppressesShadowInLightMode: false' not in settings_chrome.split('private func buildHomeSide(', 1)[1].split('private func buildChatSide(', 1)[0],
         'Home top navigation capsules, Recent/Pinned capsule, active top search controls, and Home platter transitions keep light-mode ambient shadow suppressed'),
        # 71. Dynamic insetGrouped section shrinkage (e.g. AddProviderView step transitions) bounds-checks currentCounts before indexing.
        ('static func shouldRestyleVisibleCellSection(' in grouped_list
         and 'guard section >= 0, section < currentCounts.count else {' in grouped_list
         and 'NagramGroupedListMetrics.shouldRestyleVisibleCellSection(' in grouped_list
         and 'ip.section >= prev.count || prev[ip.section] != currentCounts[ip.section]' not in grouped_list
         and 'DynamicSectionShrinkFixtureView' in (ROOT / 'scripts/accordion-tests/GroupedListCornerTests.swift').read_text(encoding='utf-8'),
         'NagramGroupedListStyler guards currentCounts upper bound when dynamic insetGrouped Lists shrink sections (preventing AddProviderView crash), covered by GroupedListCornerTests'),
        # 72. Attachment-only drafts support enqueue & swipe-to-send; failover .info card matches 20pt context-menu preview corners; native edge interactive pop fires committed light haptic; Capsule Size & Icon Size are independent.
        ('var hasSendableComposerContent: Bool' in read('Views/Chat/AIChatView/AIChatView+Send.swift')
         and 'hasReadyAttachment || voiceOwesText' in read('Views/Chat/AIChatView/AIChatView+Send.swift')
         and 'let hasSendable = hasSendableComposerContent' in read('Views/Chat/AIChatView/AIChatView+InputBar.swift')
         and 'InfoBlockCopyContextMenuModifier(contentText: block.content)' in read('Views/Chat/AssistantBlockView.swift')
         and '.contentShape(.contextMenuPreview, previewShape)' in read('Views/Chat/AssistantBlockView.swift')
         and 'final class NativeInteractivePopHapticBridge: NSObject' in surface
         and 'NativeInteractivePopHapticBridge.attachIfNeeded(to: nav)' in surface
         and settings_chrome.count('NativeInteractivePopHapticBridge.attachIfNeeded(to: nav)') >= 2
         and 'iconDefaultsKey = "compact40ptIconEnabled"' in surface
         and 'static var iconDiameter: CGFloat' in surface
         and 'static var icon: CGFloat { LiquidGlassChromeSizeSettings.iconDiameter }' in read('Views/ContentView/Sidebar/SidebarSurfaces.swift')
         and '"胶囊尺寸"' in read('Views/Settings/AppearanceSettingsView.swift')
         and '"图标尺寸"' in read('Views/Settings/AppearanceSettingsView.swift'),
         'Image-only enqueue/swipe-send, failover card 20pt preview corners, native edge pop committed haptic, and independent Capsule/Icon sizing are wired'),
        # 73. Non-grouped session rows share FolderLiftedCard & FolderLiftPreviewShape on long-press (matching grouped member rows).
        ('var topInset: CGFloat = CompactSidebarRowMetrics.memberContextPreviewVerticalInset' in rows
         and 'var verticalInset: CGFloat = CompactSidebarRowMetrics.memberContextPreviewVerticalInset' in rows
         and '.contentShape(.contextMenuPreview, FolderLiftPreviewShape(' in rows
         and '} else if inFolder {' not in slice_between(rows, 'struct SessionRowContextMenu', 'struct SessionSplitRow', 'SessionRowContextMenu')
         and '.overlay(Color(.systemFill)' not in slice_between(rows, 'struct SessionRowPressStyle', 'struct ThemedSidebarPageBackground', 'SessionRowPressStyle')
         and slice_between(rows, 'struct SessionRowPressStyle', 'struct ThemedSidebarPageBackground', 'SessionRowPressStyle').count('FolderLiftedCard(') == 2,
         'Ungrouped session rows use FolderLiftedCard and FolderLiftPreviewShape on long-press, matching grouped member rows'),
        # 74. Recent/Pinned capsule stripe clears the glass arc & avatar height, full-list sheet shares SessionRowPressStyle lifted card, and capsule stays mounted during search.
        ('static func leadingInset(showsCapsuleShell: Bool) -> CGFloat' in read('Views/ContentView/Sidebar/RecentPinnedFloatingCapsule.swift')
         and 'static func stripeHeight(showsCapsuleShell: Bool) -> CGFloat' in read('Views/ContentView/Sidebar/RecentPinnedFloatingCapsule.swift')
         and '.buttonStyle(SessionRowPressStyle(inFolder: false, isLast: false, compactSidebar: true))' in read('Views/ContentView/Sidebar/RecentPinnedFloatingCapsule.swift')
         and 'recentPinnedCapsuleEnabled && !isSelecting' in read('Views/ContentView/ContentView+RecentPinnedCapsule.swift')
         and 'guard usesRecentPinnedCapsule && !isSearching else { return groups }' in read('Views/ContentView/ContentView+RecentPinnedCapsule.swift'),
         'Recent/Pinned capsule stripe geometry, full-list sheet lifted card, and search persistence contracts are wired'),
        # 75. Non-glass mode harmonizes Home section headers & mini-bar and Chat capsules, status bar, scroll buttons, composer, popups, and nav bar with active wallpapers.
        ('if NagramOpticsThemeBridge.hasActiveHomeWallpaper() { return true }' in native_accordion
         and 'else if NagramOpticsThemeBridge.hasActiveHomeWallpaper(),' in accordion
         and 'private func nonGlassWallpaperFill(_ wallpaperCard: UIColor) -> Color' in surface
         and 'private var nonGlassWallpaperTint: UIColor?' in composer_surface
         and 'NagramOpticsThemeBridge.activeWallpaperTintColor(dark)' in tool_live
         and 'private var nonGlassNavBarBackground: Color' in nav_mod,
         'Non-glass Home section headers/mini-bar and Chat capsules/status bar/floating buttons/composer/nav bar harmonize with active wallpapers'),
    ]

    for ok, msg in checks:
        assert ok, f'CONTRACT_FAIL: {msg}'
    print(f'NAGRAM_WIRING_CONTRACTS_OK checks={len(checks)}')


def run_executable_swift_tests():
    optics = read('Views/ContentView/Support/NagramOptics.swift')
    popover = read('Views/ContentView/Support/LiquidGlassPopoverMenu.swift')
    grouped_list = read('Views/ContentView/Support/NagramGroupedListStyle.swift')

    # Extract rawAlphas & locations verbatim from NagramOptics.swift
    lut_block = slice_between(
        optics,
        'enum NagramEdgeGradientLUT {',
        '/// Generates an alpha mask image',
        'NagramEdgeGradientLUT',
    )
    placement_block = slice_between(
        popover,
        '// BEGIN NagramContextMenuPlacement',
        '// END NagramContextMenuPlacement',
        'NagramContextMenuPlacement',
    )
    session_drag_math_block = slice_between(
        popover,
        '// BEGIN LiquidGlassSessionDragMath',
        '// END LiquidGlassSessionDragMath',
        'LiquidGlassSessionDragMath',
    )
    grouped_metrics_block = slice_between(
        grouped_list,
        '// BEGIN NagramGroupedListMetrics',
        '// END NagramGroupedListMetrics',
        'NagramGroupedListMetrics',
    )

    harness = f'''import Foundation

#if canImport(CoreGraphics)
import CoreGraphics
#else
public struct CGPoint: Equatable {{
    public var x: Double
    public var y: Double
    public static let zero = CGPoint(x: 0, y: 0)
    public init(x: Double, y: Double) {{ self.x = x; self.y = y }}
}}
public struct CGSize: Equatable {{
    public var width: Double
    public var height: Double
    public static let zero = CGSize(width: 0, height: 0)
    public init(width: Double, height: Double) {{ self.width = width; self.height = height }}
}}
public struct CGRect: Equatable {{
    public var origin: CGPoint
    public var size: CGSize
    public static let zero = CGRect(x: 0, y: 0, width: 0, height: 0)
    public init(x: Double, y: Double, width: Double, height: Double) {{
        self.origin = CGPoint(x: x, y: y)
        self.size = CGSize(width: width, height: height)
    }}
    public init(origin: CGPoint, size: CGSize) {{
        self.origin = origin
        self.size = size
    }}
    public var minX: Double {{ origin.x }}
    public var midX: Double {{ origin.x + size.width * 0.5 }}
    public var maxX: Double {{ origin.x + size.width }}
    public var minY: Double {{ origin.y }}
    public var midY: Double {{ origin.y + size.height * 0.5 }}
    public var maxY: Double {{ origin.y + size.height }}
    public var width: Double {{ size.width }}
    public var height: Double {{ size.height }}
    public var isEmpty: Bool {{ width <= 0 || height <= 0 }}
    public func insetBy(dx: Double, dy: Double) -> CGRect {{
        CGRect(x: minX + dx, y: minY + dy, width: width - 2 * dx, height: height - 2 * dy)
    }}
    public func contains(_ p: CGPoint) -> Bool {{
        !isEmpty && minX <= p.x && p.x < maxX && minY <= p.y && p.y < maxY
    }}
    public func intersects(_ other: CGRect) -> Bool {{
        return minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY
    }}
}}
public typealias CGFloat = Double
#endif

#if canImport(QuartzCore)
import QuartzCore
#else
public struct CACornerMask: OptionSet, Equatable, Sendable {{
    public let rawValue: UInt
    public init(rawValue: UInt) {{ self.rawValue = rawValue }}
    public static let layerMinXMinYCorner = CACornerMask(rawValue: 1 << 0)
    public static let layerMaxXMinYCorner = CACornerMask(rawValue: 1 << 1)
    public static let layerMinXMaxYCorner = CACornerMask(rawValue: 1 << 2)
    public static let layerMaxXMaxYCorner = CACornerMask(rawValue: 1 << 3)
}}
#endif

#if canImport(UIKit)
import UIKit
#else
public struct UIEdgeInsets: Equatable, Sendable {{
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat
    public static let zero = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
    public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {{
        self.top = top; self.left = left; self.bottom = bottom; self.right = right
    }}
}}
#endif

enum NagramEdgeGradientLUT {{
{lut_block}
}}

{placement_block}

{session_drag_math_block}

{grouped_metrics_block}

var passed = 0
func check(_ cond: Bool, _ name: String) {{
    guard cond else {{
        fputs("FAIL: \\(name)\\n", stderr)
        exit(1)
    }}
    passed += 1
}}

// 1. NagramEdgeGradientLUT invariants
check(NagramEdgeGradientLUT.rawAlphas.count == 90, "LUT has 90 alpha stops")
check(NagramEdgeGradientLUT.locations.count == 90, "LUT has 90 location stops")
check(abs(NagramEdgeGradientLUT.rawAlphas.first! - 0.84705882) < 1e-6, "LUT starts at Nagram peak alpha")
check(NagramEdgeGradientLUT.rawAlphas.last! == 0.0, "LUT ends at 0.0 alpha")
check(NagramEdgeGradientLUT.locations.first! == 0.0, "LUT location starts at 0.0")
check(NagramEdgeGradientLUT.locations.last! == 1.0, "LUT location ends at 1.0")
for i in 1..<90 {{
    check(NagramEdgeGradientLUT.rawAlphas[i] <= NagramEdgeGradientLUT.rawAlphas[i - 1], "LUT alphas monotonic non-increasing at \\(i)")
    check(NagramEdgeGradientLUT.locations[i] > NagramEdgeGradientLUT.locations[i - 1], "LUT locations strictly increasing at \\(i)")
}}

// 2. Collision-free long-press placement sweep across screen sizes, row heights, and menu heights
let screens: [(CGSize, CGFloat, CGFloat)] = [
    (CGSize(width: 375, height: 667), 20, 0),    // iPhone SE
    (CGSize(width: 393, height: 852), 59, 34),   // iPhone 15/16 Pro
    (CGSize(width: 430, height: 932), 59, 34),   // iPhone Pro Max
    (CGSize(width: 320, height: 568), 20, 0),    // Narrow compact
]

for (screen, safeTop, safeBottom) in screens {{
    let minTop = max(safeTop + 8, 52)
    let maxBottom = screen.height - max(safeBottom + 8, 16)
    for rowH in [56.0, 68.0, 120.0, 340.0, 480.0] {{
        for menuH in [180.0, 260.0, 380.0] {{
            for yFrac in [0.05, 0.25, 0.5, 0.72, 0.90] {{
                let y = minTop + (maxBottom - minTop - min(rowH, 100)) * yFrac
                let anchor = CGRect(x: 16, y: y, width: screen.width - 32, height: rowH)
                let res = NagramContextMenuPlacement.solve(
                    containerSize: screen,
                    safeTop: safeTop,
                    safeBottom: safeBottom,
                    naturalMenuSize: CGSize(width: 256, height: menuH),
                    anchorRect: anchor,
                    hasPreview: true,
                    preferAboveAnchor: false,
                    cornerLeadsLeading: false,
                    visibleKeyboardTop: nil
                )
                // NEVER overlap lifted preview and menu
                check(!res.previewRect.intersects(res.menuRect),
                      "no overlap screen=\\(screen) rowH=\\(rowH) menuH=\\(menuH) y=\\(y): preview=\\(res.previewRect) menu=\\(res.menuRect)")
                // Stay within horizontal margins
                check(res.menuRect.minX >= 11.9 && res.menuRect.maxX <= screen.width - 11.9,
                      "menu horizontal bounds screen=\\(screen)")
                // Stay within vertical safe band
                check(res.menuRect.minY >= minTop - 0.5 && res.menuRect.maxY <= maxBottom + 0.5,
                      "menu vertical bounds screen=\\(screen) rowH=\\(rowH) menuH=\\(menuH)")
            }}
        }}
    }}
}}

// 3. Composer `+` menu anchored to full-width composer card aligns with FloatingToolBar
//    leading edge (x=12) and ToolPreviewThumbnail bottom edge (composer.minY - 8),
//    both with keyboard open AND after keyboard dismisses.
let kbTop: CGFloat = 485
let composerCardUp = CGRect(x: 12, y: 382, width: 369, height: 95)
let plusUpRes = NagramContextMenuPlacement.solve(
    containerSize: CGSize(width: 393, height: 852),
    safeTop: 59,
    safeBottom: 34,
    naturalMenuSize: CGSize(width: 248, height: 140),
    anchorRect: composerCardUp,
    hasPreview: false,
    preferAboveAnchor: true,
    cornerLeadsLeading: false,
    visibleKeyboardTop: kbTop,
    horizontalAnchor: .leading
)
check(plusUpRes.opensAbove, "composer + opens above composer card when keyboard is up")
check(abs(plusUpRes.menuRect.minX - 12) < 0.1, "composer + left edge aligns with FloatingToolBar (12pt)")
check(abs(plusUpRes.menuRect.maxY - (composerCardUp.minY - 8)) < 0.1,
      "composer + bottom edge aligns with ToolPreviewThumbnail bottom (composer.minY - 8)")
check(!plusUpRes.alignsTrailing, "composer + aligns leading even for full-width composer card")

let composerCardDown = CGRect(x: 12, y: 745, width: 369, height: 95)
let plusDownRes = NagramContextMenuPlacement.solve(
    containerSize: CGSize(width: 393, height: 852),
    safeTop: 59,
    safeBottom: 34,
    naturalMenuSize: CGSize(width: 248, height: 140),
    anchorRect: composerCardDown,
    hasPreview: false,
    preferAboveAnchor: true,
    cornerLeadsLeading: false,
    visibleKeyboardTop: nil,
    horizontalAnchor: .leading
)
check(plusDownRes.opensAbove, "composer + stays above composer after keyboard dismisses")
check(abs(plusDownRes.menuRect.minX - 12) < 0.1, "composer + keeps leading alignment after keyboard dismisses")
check(abs(plusDownRes.menuRect.maxY - (composerCardDown.minY - 8)) < 0.1,
      "composer + follows composer smoothly down to bottom")

// 4. Top-right `...` corner dropdown (both with keyboard hidden and keyboard open)
let moreRes = NagramContextMenuPlacement.solve(
    containerSize: CGSize(width: 393, height: 852),
    safeTop: 59,
    safeBottom: 34,
    naturalMenuSize: CGSize(width: 252, height: 540),
    anchorRect: nil,
    hasPreview: false,
    preferAboveAnchor: false,
    cornerLeadsLeading: false,
    visibleKeyboardTop: nil
)
check(moreRes.alignsTrailing, "top-right dropdown aligns trailing")
check(!moreRes.opensAbove, "top-right dropdown opens downward")
check(abs(moreRes.menuRect.maxX - (393 - 12)) < 0.5, "top-right dropdown respects 12pt side margin")
check(abs(moreRes.menuRect.minY - (59 + 50)) < 0.5, "top-right dropdown starts below nav bar button")

let moreWithKbRes = NagramContextMenuPlacement.solve(
    containerSize: CGSize(width: 393, height: 852),
    safeTop: 59,
    safeBottom: 34,
    naturalMenuSize: CGSize(width: 252, height: 540),
    anchorRect: nil,
    hasPreview: false,
    preferAboveAnchor: false,
    cornerLeadsLeading: false,
    visibleKeyboardTop: kbTop
)
check(moreWithKbRes.menuRect.maxY <= kbTop - 8 + 0.1, "top-right menu with keyboard stays strictly above keyboard")
check(abs(moreWithKbRes.menuRect.minY - (59 + 50)) < 0.5, "top-right menu with keyboard stays anchored below nav bar")
check(moreWithKbRes.menuRect.height < 540, "tall top-right menu clamps height so scrollView enables scrolling to last item")
check(moreWithKbRes.menuRect.height >= 200, "top-right menu keeps comfortable scrollable viewport above keyboard")

// 5. NagramGroupedListMetrics — 20pt continuous cards, 56pt min row, 16pt side inset, 24pt spacing
check(NagramGroupedListMetrics.cornerRadius == 20.0, "grouped list corner radius matches unified 20pt")
check(NagramGroupedListMetrics.minRowHeight == 56.0, "grouped list min row height matches 56pt")
check(NagramGroupedListMetrics.horizontalInset == 16.0, "grouped list horizontal inset matches Nagram 16pt")
check(NagramGroupedListMetrics.sectionSpacing == 24.0, "grouped list section spacing matches Nagram 24pt")
check(NagramGroupedListMetrics.systemDefaultMinRowHeight == 44.0, "system default row height is 44pt")
check(NagramGroupedListMetrics.legacySystemCornerRadius == 10.0, "legacy iOS grouped corner radius is 10pt")

let allFour: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
let topTwo: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
let bottomTwo: CACornerMask = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]

// Single-row card (56pt -> 20pt exact; 36pt -> 18pt clamped; 88pt -> 20pt)
let single56 = NagramGroupedListMetrics.cornerSpec(row: 0, rowCount: 1, cellHeight: 56.0)
check(single56.radius == 20.0 && single56.maskedCorners == allFour && single56.isSingleRow && single56.clipsToBounds,
      "single-row 56pt card forms unified 20pt continuous card")
let single36 = NagramGroupedListMetrics.cornerSpec(row: 0, rowCount: 1, cellHeight: 36.0)
check(single36.radius == 18.0 && single36.maskedCorners == allFour && single36.isSingleRow,
      "single-row 36pt card clamps cleanly to half height (18pt)")
let single88 = NagramGroupedListMetrics.cornerSpec(row: 0, rowCount: 1, cellHeight: 88.0)
check(single88.radius == 20.0 && single88.maskedCorners == allFour && single88.isSingleRow,
      "tall single-row 88pt card keeps 20pt corners")

// Multi-row sections (2, 3, 5 rows): first top-only, middle square, last bottom-only
for count in [2, 3, 5, 10] {{
    let first = NagramGroupedListMetrics.cornerSpec(row: 0, rowCount: count, cellHeight: 56.0)
    check(first.radius == 20.0 && first.maskedCorners == topTwo && !first.isSingleRow && first.clipsToBounds,
          "multi-row (\\(count)) first row rounds top corners only at 20pt")
    for midIdx in 1..<(count - 1) {{
        let mid = NagramGroupedListMetrics.cornerSpec(row: midIdx, rowCount: count, cellHeight: 56.0)
        check(mid.radius == 0.0 && mid.maskedCorners.isEmpty && !mid.isSingleRow && !mid.clipsToBounds,
              "multi-row (\\(count)) middle row \\(midIdx) stays square (prevents per-row capsule bug)")
    }}
    let last = NagramGroupedListMetrics.cornerSpec(row: count - 1, rowCount: count, cellHeight: 56.0)
    check(last.radius == 20.0 && last.maskedCorners == bottomTwo && !last.isSingleRow && last.clipsToBounds,
          "multi-row (\\(count)) last row rounds bottom corners only at 20pt")
}}

// Native 10pt restoration spec when glass is toggled OFF
let restoreSingle = NagramGroupedListMetrics.cornerSpec(row: 0, rowCount: 1, cellHeight: 44.0, targetRadius: 10.0)
check(restoreSingle.radius == 10.0 && restoreSingle.maskedCorners == allFour, "restore single row to 10pt")
let restoreMid = NagramGroupedListMetrics.cornerSpec(row: 1, rowCount: 3, cellHeight: 44.0, targetRadius: 10.0)
check(restoreMid.radius == 0.0 && restoreMid.maskedCorners.isEmpty, "restore middle row to square")

// Invalid / zero inputs stay safe
check(NagramGroupedListMetrics.cornerSpec(row: -1, rowCount: 2, cellHeight: 52.0).radius == 0.0, "negative row safe")
check(NagramGroupedListMetrics.cornerSpec(row: 2, rowCount: 2, cellHeight: 52.0).radius == 0.0, "out-of-bounds row safe")
check(NagramGroupedListMetrics.cornerSpec(row: 0, rowCount: 1, cellHeight: 0.0).radius == 0.0, "zero height safe")

// InsetGrouped vs Plain geometry detection
check(NagramGroupedListMetrics.isInsetGroupedGeometry(
    cellFrame: CGRect(x: 16, y: 0, width: 358, height: 52),
    collectionBounds: CGRect(x: 0, y: 0, width: 390, height: 844),
    safeAreaInsets: .zero
), "390pt iPhone with 16pt side margins detected as insetGrouped")
check(NagramGroupedListMetrics.isInsetGroupedGeometry(
    cellFrame: CGRect(x: 20, y: 0, width: 390, height: 52),
    collectionBounds: CGRect(x: 0, y: 0, width: 430, height: 932),
    safeAreaInsets: .zero
), "430pt Pro Max with 20pt side margins detected as insetGrouped")
check(NagramGroupedListMetrics.isInsetGroupedGeometry(
    cellFrame: CGRect(x: 75, y: 0, width: 694, height: 52),
    collectionBounds: CGRect(x: 0, y: 0, width: 844, height: 390),
    safeAreaInsets: UIEdgeInsets(top: 0, left: 59, bottom: 21, right: 59)
), "landscape insetGrouped with 59pt safe area + 16pt inset detected correctly")
check(!NagramGroupedListMetrics.isInsetGroupedGeometry(
    cellFrame: CGRect(x: 0, y: 0, width: 390, height: 44),
    collectionBounds: CGRect(x: 0, y: 0, width: 390, height: 844),
    safeAreaInsets: .zero
), "full-bleed plain list row is NOT classified as insetGrouped")
check(!NagramGroupedListMetrics.isInsetGroupedGeometry(
    cellFrame: CGRect(x: 16, y: 0, width: 260, height: 52),
    collectionBounds: CGRect(x: 0, y: 0, width: 390, height: 844),
    safeAreaInsets: .zero
), "asymmetric non-grouped layout is NOT classified as insetGrouped")

// Custom corner preservation (already-customized corners must remain untouched)
for sysR in [0.0, 10.0, 11.0, 12.0, 20.0] {{
    check(!NagramGroupedListMetrics.shouldPreserveCustomCornerRadius(sysR, wasAppliedByStyler: false),
          "system/square/target radius \\(sysR) is eligible for Nagram styling")
}}
for customR in [3.0, 5.0, 6.0, 14.0, 16.0, 18.0, 22.0, 25.0, 26.0, 30.0] {{
    check(NagramGroupedListMetrics.shouldPreserveCustomCornerRadius(customR, wasAppliedByStyler: false),
          "already-customized corner radius \\(customR)pt is preserved untouched")
    check(!NagramGroupedListMetrics.shouldPreserveCustomCornerRadius(customR, wasAppliedByStyler: true),
          "styler-applied radius \\(customR)pt can be dynamically updated on row changes")
}}

// Dynamic section-count snapshot comparison (AddProviderView step shrinkage safety)
let prevSections = [3, 5, 4, 2, 1]
let shrunkSections = [2]
check(NagramGroupedListMetrics.shouldRestyleVisibleCellSection(0, previousCounts: prevSections, currentCounts: shrunkSections),
      "surviving section 0 with changed item count restyles cleanly")
for staleSection in [1, 2, 3, 4, 9] {{
    check(!NagramGroupedListMetrics.shouldRestyleVisibleCellSection(staleSection, previousCounts: prevSections, currentCounts: shrunkSections),
          "departing cell in shrunk section \\(staleSection) is skipped instead of trapping out-of-bounds")
}}
check(!NagramGroupedListMetrics.shouldRestyleVisibleCellSection(-1, previousCounts: prevSections, currentCounts: shrunkSections),
      "negative section index is safely ignored")
check(!NagramGroupedListMetrics.shouldRestyleVisibleCellSection(0, previousCounts: prevSections, currentCounts: []),
      "empty currentCounts safely ignores visible cells")
check(NagramGroupedListMetrics.shouldRestyleVisibleCellSection(1, previousCounts: [2], currentCounts: [2, 3]),
      "newly appended section triggers restyle")
check(!NagramGroupedListMetrics.shouldRestyleVisibleCellSection(1, previousCounts: [3, 2], currentCounts: [1, 2]),
      "unchanged surviving section skips redundant restyle")

// 6. LiquidGlassSessionDragMath — charge-lift threshold, post-menu glide vs drag routing, quadratic edge auto-scroll, and grab offset clamp
check(LiquidGlassSessionDragMath.liftDuration < 0.20
      && abs((LiquidGlassSessionDragMath.liftDuration + LiquidGlassSessionDragMath.menuHoldDelayAfterLift) - 0.36) < 0.02,
      "charge lift starts quickly and total menu trigger matches native ~0.36s")
check(!LiquidGlassSessionDragMath.shouldPromoteLiftToDrag(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 104, y: 204)),
      "sub-8pt tremor during charge stays eligible for context menu")
check(LiquidGlassSessionDragMath.shouldPromoteLiftToDrag(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 100, y: 192)),
      "8pt movement while charging promotes immediately into drag without flashing menu")
check(!LiquidGlassSessionDragMath.shouldEngageDrag(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 108, y: 206)),
      "small 10pt jitter stays in context menu without engaging drag")
check(LiquidGlassSessionDragMath.shouldEngageDrag(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 100, y: 186)),
      "14pt movement engages session drag")
let belowMenu = CGRect(x: 80, y: 230, width: 230, height: 180)
check(!LiquidGlassSessionDragMath.shouldRoutePresentedLongPressToDrag(from: CGPoint(x: 150, y: 200), to: CGPoint(x: 150, y: 260), menuFrame: belowMenu),
      "gliding downward into presented menu selects items instead of hijacking into drag")
check(!LiquidGlassSessionDragMath.shouldRoutePresentedLongPressToDrag(from: CGPoint(x: 150, y: 200), to: CGPoint(x: 150, y: 218), menuFrame: belowMenu),
      "moving straight across the gap toward the menu stays in glide mode")
check(LiquidGlassSessionDragMath.shouldRoutePresentedLongPressToDrag(from: CGPoint(x: 150, y: 200), to: CGPoint(x: 150, y: 175), menuFrame: belowMenu),
      "dragging away from the presented menu hands off into folder drag")
check(LiquidGlassSessionDragMath.edgeScrollVelocity(fingerY: 400, visibleMinY: 100, visibleMaxY: 800) == 0,
      "middle of viewport produces zero auto-scroll")
let topSlow = LiquidGlassSessionDragMath.edgeScrollVelocity(fingerY: 150, visibleMinY: 100, visibleMaxY: 800)
let topFast = LiquidGlassSessionDragMath.edgeScrollVelocity(fingerY: 110, visibleMinY: 100, visibleMaxY: 800)
let topClamped = LiquidGlassSessionDragMath.edgeScrollVelocity(fingerY: 40, visibleMinY: 100, visibleMaxY: 800)
check(topSlow < 0 && topFast < topSlow && topClamped == -LiquidGlassSessionDragMath.maxAutoScrollSpeed,
      "top edge band ramps smoothly upward and clamps at -maxAutoScrollSpeed")
let botSlow = LiquidGlassSessionDragMath.edgeScrollVelocity(fingerY: 750, visibleMinY: 100, visibleMaxY: 800)
let botFast = LiquidGlassSessionDragMath.edgeScrollVelocity(fingerY: 790, visibleMinY: 100, visibleMaxY: 800)
let botClamped = LiquidGlassSessionDragMath.edgeScrollVelocity(fingerY: 850, visibleMinY: 100, visibleMaxY: 800)
check(botSlow > 0 && botFast > botSlow && botClamped == LiquidGlassSessionDragMath.maxAutoScrollSpeed,
      "bottom edge band ramps smoothly downward and clamps at +maxAutoScrollSpeed")
let clampedOffset = LiquidGlassSessionDragMath.clampedGrabOffset(
    previewCenter: CGPoint(x: 195, y: 520),
    fingerPoint: CGPoint(x: 195, y: 740),
    cardSize: CGSize(width: 366, height: 68)
)
check(clampedOffset.x == 0 && clampedOffset.y == -24,
      "bottom-shifted menu preview clamps vertical grab offset so card glides under finger")

print("NAGRAM_OPTICS_MENU_LOGIC_OK checks=\\(passed)")
'''

    with tempfile.TemporaryDirectory() as td:
        src = Path(td) / 'main.swift'
        exe = Path(td) / 'nagram_test'
        src.write_text(harness, encoding='utf-8')
        comp = subprocess.run(
            ['swiftc', '-O', str(src), '-o', str(exe)],
            cwd='/tmp',
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        if comp.returncode != 0:
            print(comp.stdout, file=sys.stderr)
            raise SystemExit(f'swiftc compile failed ({comp.returncode})')
        run = subprocess.run([str(exe)], cwd='/tmp', text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        print(run.stdout, end='')
        if run.returncode != 0:
            raise SystemExit(f'nagram_test failed ({run.returncode})')


def run_handoff_visibility_tests():
    chrome = read('Views/ContentView/Support/NagramSettingsChrome.swift')
    start = '@MainActor\nfinal class NagramChatLegacyBarHoldState'
    state = start + slice_between(chrome, start, '\n/// Marker for real chat bar controls.', 'Chat hold state')
    harness = r'''import Foundation
#if canImport(SwiftUI)
import SwiftUI
#else
protocol ObservableObject {}
@propertyWrapper struct Published<Value> { var wrappedValue: Value }
struct Transaction { var disablesAnimations = false }
func withTransaction(_ tx: Transaction, _ body: () -> Void) { body() }
#endif
@MainActor enum NagramMainNavPlatterCoordinator { static var shouldStartNewChatBarHeld = false }
''' + state + r'''
@MainActor func verify() async {
    func drain() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { c.resume() }
        }
    }
    let current = NSObject(), replacement = NSObject()
    let state = NagramChatLegacyBarHoldState()
    state.requestVisibility(held: true, centerHeld: true, from: current)
    precondition(!state.isHeld && !state.isCenterHeld, "request must not publish inside caller")
    await drain()
    precondition(state.isHeld && state.isCenterHeld, "both slots published at once")
    state.requestVisibility(held: false, centerHeld: true, from: current)
    state.requestVisibility(held: true, centerHeld: false, from: replacement)
    state.requestVisibility(held: false, centerHeld: false, from: current)
    await drain()
    precondition(state.isHeld && !state.isCenterHeld, "new owner survives stale detach")
    state.requestVisibility(held: false, centerHeld: true, from: replacement)
    precondition(state.isHeld, "detach request must also be deferred")
    await drain()
    precondition(!state.isHeld && !state.isCenterHeld, "center cannot outlive edges")
    state.requestVisibility(held: true, centerHeld: true, from: current)
    state.requestVisibility(held: false, centerHeld: false, from: current)
    await drain()
    precondition(!state.isHeld && !state.isCenterHeld, "retired request must not be replayed")
    NagramMainNavPlatterCoordinator.shouldStartNewChatBarHeld = true
    let prearmed = NagramChatLegacyBarHoldState()
    precondition(prearmed.isHeld && !prearmed.isCenterHeld, "first frame only pre-holds edges")
    prearmed.requestVisibility(held: false, centerHeld: false, from: current)
    await drain()
    precondition(!prearmed.isHeld && !prearmed.isCenterHeld, "prearmed probe without an overlay self-heals")
    print("NAGRAM_HANDOFF_VISIBILITY_OK checks=8")
}
await verify()
'''
    with tempfile.TemporaryDirectory() as td:
        src = Path(td) / 'main.swift'
        exe = Path(td) / 'handoff_visibility'
        src.write_text(harness, encoding='utf-8')
        subprocess.run(['swiftc', '-swift-version', '6', str(src), '-o', str(exe)], cwd='/tmp', check=True)
        subprocess.run([str(exe)], cwd='/tmp', check=True)


def check_fixed_chrome_contracts():
    fixed = read('Views/Chat/AIChatView/Toolbar/ChatFixedChromeHost.swift')
    ai_chat = read('Views/Chat/AIChatView/AIChatView.swift')
    settings_chrome = read('Views/ContentView/Support/NagramSettingsChrome.swift')
    checks = [
        # One dedicated, real, interactive row outside the page.
        ('final class NagramChatFixedChromeHost: UIView' in fixed
         and 'enum NagramChatFixedChromeRegistry' in fixed
         and 'struct NagramChatFixedChromeBridge: UIViewRepresentable' in fixed
         and 'let hostingController: UIHostingController<AnyView>' in fixed
         and 'nav.view.addSubview(self)' in fixed
         and 'func fixedChromeDidMount(_ host: NagramChatFixedChromeHost, in nav: UINavigationController)' in settings_chrome,
         'Chat capsules are hosted once, on the navigation container, by a dedicated UIView + independent UIHostingController'),
        # Page keeps layout + banners, and no longer renders the capsules.
        ('NagramChatFixedChromeMetrics.rowHeight' in ai_chat
         and 'NagramChatFixedChromeBridge(' in ai_chat
         and '.allowsHitTesting(false)' in ai_chat
         and 'fixedChromeUnavailable' in ai_chat
         and 'onUnavailable' in ai_chat,
         'AIChatView keeps only a non-interactive layout placeholder (plus banners) while the fixed host owns the row'),
        # Explicit back action: the hosted row never reads dismiss itself.
        ('if let onStackBack { onStackBack() } else { dismiss() }' in ai_chat
         and 'view?.requestBack()' in fixed
         and 'uiView.onBack = onBack' in fixed
         and 'let onBack: () -> Void' in fixed
         and 'NagramChatBackCapsuleButton(' in fixed
         and '@Environment(\\.dismiss)' not in fixed
         and 'dismiss()' not in fixed,
         'The fixed row uses AIChatView\'s explicit back callback, never a dismiss environment read inside the host'),
        # Transactional exclusivity, commit and cancel.
        ('handleFixedChromeTransition(on: nav' in settings_chrome
         and 'takeFixedChromeOwnership' in settings_chrome
         and 'finishFixedChromeHandover' in settings_chrome
         and 'NagramChatFixedChromeDecision.chatRowRemainsVisible' in settings_chrome
         and 'hosted?.isHidden = leavesChat' in settings_chrome
         and 'restoreHomeBarButtons()' in settings_chrome
         and 'DispatchQueue.main.asyncAfter(deadline: .now() + 1.6)' in settings_chrome,
         'Home <-> Chat handover is one transaction on UIKit completion (commit and cancel), with the 1.6s cap as a fallback only'),
        ('private func takeFixedChromeOwnership(_ host: NagramChatFixedChromeHost, in nav: UINavigationController) {\n        fixedChromeHost = host\n        refreshFixedChromeSuppression(in: nav)' in settings_chrome
         and 'guard isFixedChromeTransition else { return }\n        CATransaction.begin()\n        CATransaction.setDisableActions(true)' in settings_chrome
         and 'host.isHidden = fixedChromeReleaseMorphView != nil' in settings_chrome,
         'Home chrome leaves and the fixed Chat row arrives inside a single CATransaction'),
        # No new geometry/alpha scanning for the chat row.
        ('convert(' not in fixed
         and '.subviews' not in fixed
         and 'NagramChatFixedChromeRegistry.host(for: fixedChromeTransitionVC)' in settings_chrome
         and 'guard isFixedChromeTransition else { return }\n        CATransaction.begin()\n        CATransaction.setDisableActions(true)\n        if let host = fixedChromeHost ?? NagramChatFixedChromeRegistry.host(for: fixedChromeTransitionVC)' in settings_chrome,
         'Fixed chat chrome resolves its owner by registry lookup, never by scanning view geometry or alpha'),
        # Terminal fallback can never co-exist with the host.
        ('if !fixedChromeUnavailable { fixedChromeUnavailable = true }' in ai_chat
         and 'self.isAbandoned = true' in fixed
         and 'pageRowIsVisible(fixedHostInstalled: Bool, abandoned: Bool)' in fixed,
         'The in-page legacy row is a terminal fallback: a failed host is abandoned before the page row may render'),
    ]
    for ok, msg in checks:
        assert ok, f'CONTRACT_FAIL: {msg}'
    print(f'FIXED_CHAT_CHROME_CONTRACTS_OK checks={len(checks)}')


def run_fixed_chrome_ownership_tests():
    fixed = read('Views/Chat/AIChatView/Toolbar/ChatFixedChromeHost.swift')
    def extract_enum(name):
        i = fixed.index(f'enum {name} {{')
        depth = 0
        for j in range(i, len(fixed)):
            if fixed[j] == '{':
                depth += 1
            elif fixed[j] == '}':
                depth -= 1
                if depth == 0:
                    return fixed[i:j + 1]
        raise AssertionError(f'unclosed enum: {name}')
    declarations = '\n\n'.join(map(extract_enum, (
        'NagramChatFixedChromeDecision', 'NagramHomePlainTitleRevealGeometry',
    )))
    harness = 'import Foundation\n#if canImport(CoreGraphics)\nimport CoreGraphics\n#endif\n\n' + declarations + r'''
var passed = 0
@MainActor func check(_ condition: Bool, _ message: String) {
    precondition(condition, message)
    passed += 1
}
// Push: Home owns the row until the host mounts, then the fixed row does.
check(NagramChatFixedChromeDecision.owner(isPush: true, fixedHostInstalled: false) == .homeBar,
      "push starts on Home's own row")
check(NagramChatFixedChromeDecision.owner(isPush: true, fixedHostInstalled: true) == .fixedChatRow,
      "push hands over in place once the host mounts")
// Pop always starts from the fixed row (the chat page at rest owns it).
check(NagramChatFixedChromeDecision.owner(isPush: false, fixedHostInstalled: true) == .fixedChatRow,
      "pop starts from the fixed chat row")
check(NagramChatFixedChromeDecision.owner(isPush: false, fixedHostInstalled: false) == .fixedChatRow,
      "a pop without a live host still never shows Home's row under it")
// Completion: push keeps the row, pop commit removes it, pop cancel keeps it.
check(NagramChatFixedChromeDecision.chatRowRemainsVisible(isPush: true, committed: true),
      "push completion keeps the fixed row")
check(!NagramChatFixedChromeDecision.chatRowRemainsVisible(isPush: false, committed: true),
      "pop commit hands back Home")
check(NagramChatFixedChromeDecision.chatRowRemainsVisible(isPush: false, committed: false),
      "pop cancel keeps the fixed row")
// Fallback exclusivity: a page row may only appear when no host was installed.
check(!NagramChatFixedChromeDecision.pageRowIsVisible(fixedHostInstalled: true, abandoned: false),
      "page row hidden while the host is live")
check(!NagramChatFixedChromeDecision.pageRowIsVisible(fixedHostInstalled: true, abandoned: true),
      "a mounted host outranks a stale abandon flag")
check(NagramChatFixedChromeDecision.pageRowIsVisible(fixedHostInstalled: false, abandoned: true),
      "terminal fallback renders the page row only after abandonment")
check(!NagramChatFixedChromeDecision.pageRowIsVisible(fixedHostInstalled: false, abandoned: false),
      "no competing row while the host is still being installed")
typealias Title = NagramHomePlainTitleRevealGeometry
let full = CGRect(x: 0, y: 0, width: 390, height: 70)
let center = CGRect(x: 64, y: 0, width: 262, height: 70)
let left = CGRect(x: 0, y: 0, width: 52, height: 70)
let right = CGRect(x: 338, y: 0, width: 52, height: 70)
check(Title.clipTitle(full, avoiding: center, reveal: 0, towardRight: true).maxX == 64,
      "LTR drag reserves the center without suppressing exposed left title")
check(Title.clipTitle(full, avoiding: center, reveal: 0, towardRight: false).minX == 326,
      "RTL drag reserves the center without suppressing exposed right title")
check(Title.clipTitle(left, avoiding: center, reveal: 0, towardRight: true) == left,
      "a wholly safe exposed pane is unchanged")
check(Title.clipTitle(right, avoiding: center, reveal: 0, towardRight: false) == right,
      "a wholly safe mirrored pane is unchanged")
check(Title.clipTitle(full, avoiding: center, reveal: 0.5, towardRight: true).maxX == 227,
      "uncover the title progressively after old center has gone")
check(Title.clipTitle(full, avoiding: center, reveal: 0.5, towardRight: false).minX == 163,
      "uncover the title progressively in RTL too")
check(Title.clipTitle(full, avoiding: center, reveal: 1, towardRight: false) == full,
      "full reveal has no residual clipping")
for width: CGFloat in [0, 20, 390] {
    let drag = Title.titleHandoff(visibleChatWidth: width, releaseChatWidth: nil)
    check(drag.chat == 1 && drag.home == 0, "uncommitted drag/cancel leaves old center intact")
}
for releasedWidth: CGFloat in [2, 25, 100, 390] {
    let start = Title.titleHandoff(visibleChatWidth: releasedWidth, releaseChatWidth: releasedWidth)
    check(start.chat == 1 && start.home == 0, "release begins without an opacity jump")
    let atRest = Title.titleHandoff(visibleChatWidth: 0, releaseChatWidth: releasedWidth)
    check(atRest.chat == 0 && atRest.home == 1, "Chat never remains once the page exits")
    var previous: (chat: CGFloat, home: CGFloat) = (1, 0)
    for sample in 0...100 {
        let current = Title.titleHandoff(visibleChatWidth: releasedWidth * (1 - CGFloat(sample) / 100),
                                        releaseChatWidth: releasedWidth)
        check(current.chat <= previous.chat && current.home >= previous.home, "monotonic center handoff")
        check(current.chat == 0 || current.home == 0, "both titles must not draw in the reserved center")
        previous = current
    }
}
let atEdge = Title.titleHandoff(visibleChatWidth: 0, releaseChatWidth: 0.5)
check(atEdge.chat == 0 && atEdge.home == 1, "release at the screen edge is already complete")
print("NAGRAM_FIXED_CHROME_OWNERSHIP_OK checks=\(passed)")
'''
    with tempfile.TemporaryDirectory() as td:
        src = Path(td) / 'main.swift'
        exe = Path(td) / 'fixed_chrome_ownership'
        src.write_text(harness, encoding='utf-8')
        comp = subprocess.run(['swiftc', '-swift-version', '6', str(src), '-o', str(exe)], cwd='/tmp', text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if comp.returncode != 0:
            print(comp.stdout, file=sys.stderr)
            raise SystemExit(f'fixed chrome harness compile failed ({comp.returncode})')
        run = subprocess.run([str(exe)], cwd='/tmp', text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        print(run.stdout, end='')
        if run.returncode != 0:
            raise SystemExit(f'fixed chrome harness failed ({run.returncode})')


def main():
    check_wiring_contracts()
    check_fixed_chrome_contracts()
    run_executable_swift_tests()
    run_handoff_visibility_tests()
    run_fixed_chrome_ownership_tests()


if __name__ == '__main__':
    main()
