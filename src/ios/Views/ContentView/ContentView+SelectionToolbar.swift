//
//  ContentView+SelectionToolbar.swift
//  Minis - home screen (session list, navigation, settings entry)
//
//  ContentView, multi-select toolbar: bulk actions on the selected sessions
//  (move to group, export, delete, force sync / pull).
//
//  Map of the ContentView files: ContentView/ContentView.swift.
//

import SwiftUI

extension ContentView {
    // MARK: - Selection Toolbar

    @ViewBuilder
    var selectionToolbar: some View {
        let usesNagramFloatingCircles: Bool = {
            if #available(iOS 26.0, *) { return false }
            return LiquidGlassLegacySettings.isEnabledNow
        }()
        HStack(spacing: 0) {
            SelectionExportMenuButton(
                isDisabled: selectedIds.isEmpty,
                usesFloatingCircle: usesNagramFloatingCircles,
                onExportJSON: { exportSessions(ids: selectedIds, format: .json) },
                onExportPlainText: { exportSessions(ids: selectedIds, format: .plainText) }
            )
            .frame(maxWidth: .infinity)

            Button {
                let anyFiled = sessions.contains { selectedIds.contains($0.id) && $0.isFiled }
                folderPickerRequest = FolderPickerRequest(
                    sessionIds: selectedIds, fromMultiSelect: true, anyFiled: anyFiled)
            } label: {
                if usesNagramFloatingCircles {
                    LiquidGlassFloatingActionCircle(
                        systemName: "folder",
                        isDisabled: selectedIds.isEmpty
                    )
                } else {
                    VStack(spacing: 4) {
                        Image(minisSymbol: "folder")
                            .font(.system(size: 20))
                        Text("Move")
                            .font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(AppLocalized("Move"))
            .disabled(selectedIds.isEmpty)

            // Force Sync is gated to iOS 17+ — CloudKit features (queryable
            // record fields, fetchRecordZoneChanges async APIs) used by the
            // v2 sync engine require iOS 17. iOS 16 users see the action bar
            // without this button rather than seeing it hit a no-op.
            // Same gate as the single-session menu — drop the action bar
            // entry entirely when iCloud sync is off.
            if #available(iOS 17.0, *), iCloudSyncEnabled {
                Button {
                    runForceSyncOnSelection()
                } label: {
                    let syncIcon = forceSyncInFlight ? "arrow.triangle.2.circlepath" : "icloud.and.arrow.up"
                    if usesNagramFloatingCircles {
                        LiquidGlassFloatingActionCircle(
                            systemName: syncIcon,
                            isDisabled: selectedIds.isEmpty || forceSyncInFlight
                        )
                    } else {
                        VStack(spacing: 4) {
                            Image(minisSymbol: syncIcon)
                                .font(.system(size: 20))
                            Text("Force Sync")
                                .font(.caption2)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(AppLocalized("Force Sync"))
                .disabled(selectedIds.isEmpty || forceSyncInFlight)
            }

            Button(role: .destructive) {
                deleteInfo = nil
                isComputingDelete = true
                showDeleteConfirm = true
                let ids = selectedIds
                Task { @MainActor in
                    let info = await Self.computeDeleteInfoExpanded(for: ids)
                    deleteInfo = info
                    isComputingDelete = false
                }
            } label: {
                if usesNagramFloatingCircles {
                    LiquidGlassFloatingActionCircle(
                        systemName: "trash",
                        foregroundColor: .red,
                        isDisabled: selectedIds.isEmpty
                    )
                } else {
                    VStack(spacing: 4) {
                        Image(minisSymbol: "trash")
                            .font(.system(size: 20))
                        Text("Delete")
                            .font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(selectedIds.isEmpty ? Color.gray : Color.red)
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(AppLocalized("Delete"))
            .disabled(selectedIds.isEmpty)
        }
        .padding(.vertical, usesNagramFloatingCircles ? 6 : 10)
        .modifier(SelectionToolbarSurface())
    }

    private struct SelectionExportMenuButton: View {
        let isDisabled: Bool
        let usesFloatingCircle: Bool
        let onExportJSON: () -> Void
        let onExportPlainText: () -> Void
        @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true

        @ViewBuilder
        private var buttonLabel: some View {
            if usesFloatingCircle {
                LiquidGlassFloatingActionCircle(
                    systemName: "square.and.arrow.up",
                    isDisabled: isDisabled
                )
            } else {
                VStack(spacing: 4) {
                    Image(minisSymbol: "square.and.arrow.up")
                        .font(.system(size: 20))
                    Text("Export")
                        .font(.caption2)
                }
                .frame(maxWidth: .infinity)
            }
        }

        var body: some View {
            if #available(iOS 26.0, *) {
                nativeMenu
            } else if liquidGlassEnabled {
                LiquidGlassAnchorMenuButton(
                    buildSections: { exportGlassSections() },
                    label: { buttonLabel }
                )
                .accessibilityLabel(AppLocalized("Export"))
                .disabled(isDisabled)
            } else {
                nativeMenu
            }
        }

        private func exportGlassSections() -> [LiquidGlassMenuSection] {
            let jsonItem = LiquidGlassMenuItem(
                title: AppLocalized("JSON"),
                systemImage: "doc.text",
                action: onExportJSON
            )
            let textItem = LiquidGlassMenuItem(
                title: AppLocalized("Plain Text"),
                systemImage: "text.alignleft",
                action: onExportPlainText
            )
            return [LiquidGlassMenuSection(items: [jsonItem, textItem])]
        }

        private var nativeMenu: some View {
            Menu {
                Button(action: onExportJSON) {
                    Label("JSON", minisSymbol: "doc.text")
                }
                Button(action: onExportPlainText) {
                    Label("Plain Text", minisSymbol: "text.alignleft")
                }
            } label: {
                buttonLabel
            }
            .disabled(isDisabled)
        }
    }

    private struct SelectionToolbarSurface: ViewModifier {
        @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassEnabled: Bool = true

        func body(content: Content) -> some View {
            if #available(iOS 26.0, *) {
                content.background(.ultraThinMaterial)
            } else if liquidGlassEnabled {
                // Nagram-style independent floating glass circles: no rectangular
                // backing bar so the underlying list stays visible between buttons.
                content
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            } else {
                content.background(.ultraThinMaterial)
            }
        }
    }

    /// Force-sync the given sessions: bumps each session, its messages,
    /// compact markers, and SessionFiles into the v2 dirty queue, and
    /// tells SyncCore to push immediately. Shows a transient
    /// confirmation toast with the total record count and auto-
    /// dismisses selection mode if engaged.
    ///
    /// Pass `singleSession` for the row-level swipe-action / context-
    /// menu path; falls back to `selectedIds` for the multi-select
    /// toolbar.
    func runForceSyncOnSelection(singleSession: String? = nil) {
        let ids: Set<String> = singleSession.map { Set([$0]) } ?? selectedIds
        guard !ids.isEmpty, !forceSyncInFlight else { return }
        forceSyncInFlight = true
        Task {
            var totalMarked = 0
            for sid in ids {
                let n = await ChatStore.shared.forceSyncSession(sid)
                totalMarked += n
            }
            // Kick the v2 transport so the freshly-marked rows leave
            // local SQLite in this minute rather than waiting for the
            // ambient debounce.
            if #available(iOS 17.0, *) {
                await MainActor.run { SyncCore.shared.scheduleSend(delay: 0.5) }
            }
            await MainActor.run {
                let sessionCount = ids.count
                forceSyncToast = AppLocalized("Marked \(sessionCount) sessions (\(totalMarked) records) for sync. iCloud is syncing now.")
                forceSyncInFlight = false
                if singleSession == nil {
                    // Multi-select path also exits selection mode for the user.
                    isSelecting = false
                    selectedIds.removeAll()
                }
            }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await MainActor.run {
                if forceSyncToast != nil { forceSyncToast = nil }
            }
        }
    }

    /// Force Pull a single session from iCloud: queries cloud for the
    /// session's MessageV2 / CompactMarkerV2 / SessionV2 records, and
    /// only commits the local swap if cloud returned a non-empty set.
    /// Reuses the toast banner from runForceSyncOnSelection.
    func runForcePullOnSession(_ sessionId: String) {
        guard !forceSyncInFlight else { return }
        forceSyncInFlight = true
        forceSyncToast = AppLocalized("Pulling from iCloud…")
        // [T-ios-sessionrow-destroy-crash] Isolate the whole Task to @MainActor.
        // This is the site 6687cf1a (T-ios-state-publish-offmain-crash) MISSED:
        // a bare `Task {}` started from this non-isolated func inherits a
        // background cooperative thread, so the `sessions =` @State write after
        // the `forcePullSession` actor-hop await lands off-main → it concurrently
        // mutates the [ChatSession] AttributeGraph state while the main thread is
        // mid-transaction destroying the old SessionRow value graph (the crash:
        // BodyAccessor.setBody → assignWithCopy for Button → release →
        // `outlined destroy of SessionRow` → freed ChatSession backing). Forcing
        // the Task onto MainActor makes the @State write main-thread, matching
        // every other session-write site fixed in 6687cf1a.
        Task { @MainActor in
            let outcome = await ChatStore.shared.forcePullSession(sessionId: sessionId)
            switch outcome {
            case .applied(let pulled, let deleted):
                forceSyncToast = AppLocalized("Pulled \(pulled) records · removed \(deleted) local")
            case .cloudEmpty:
                forceSyncToast = AppLocalized("iCloud has no records for this chat — local messages preserved")
            case .failed(let msg):
                forceSyncToast = AppLocalized("Force Pull failed: \(msg) — local messages preserved")
            }
            forceSyncInFlight = false
            // Refresh sessions so any title/updatedAt that came down from
            // the SessionV2 record reflects in the list.
            refreshSessionList()
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if forceSyncToast != nil { forceSyncToast = nil }
        }
    }
}
