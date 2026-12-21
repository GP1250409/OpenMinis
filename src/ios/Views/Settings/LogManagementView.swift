import SwiftUI
import Darwin.Mach
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

private let logManagementLogger = AppLogger(category: "LogManagement")

private final class LogShareCancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        let v = cancelled
        lock.unlock()
        return v
    }
}

private final class LogShareWorkerCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() -> Int {
        lock.lock()
        count += 1
        let v = count
        lock.unlock()
        return v
    }

    func decrement() -> Int {
        lock.lock()
        count = max(0, count - 1)
        let v = count
        lock.unlock()
        return v
    }
}

/// Serializes log-share redaction across `LogManagementView` and
/// `LogDetailView` so at most one streaming redaction job runs at a time,
/// leaving or switching cancels immediately, and every lifecycle transition
/// records low-overhead metadata (no log content).
@MainActor
private final class LogShareCoordinator {
    static let shared = LogShareCoordinator()

    private let redactionQueue = DispatchQueue(
        label: "com.minismod.log-share-redaction",
        qos: .userInitiated
    )
    private let workerCounter = LogShareWorkerCounter()

    private var nextTaskId: UInt64 = 0
    private var activeTaskId: UInt64?
    private var activeFlag: LogShareCancelFlag?

    nonisolated static func currentFootprintMB() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? Int(info.phys_footprint / (1024 * 1024)) : -1
    }

    nonisolated static func fileSizeBytes(of url: URL) -> Int64 {
        let vals = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(vals?.fileSize ?? 0)
    }

    func start(
        urls: [URL],
        source: String,
        onComplete: @escaping @MainActor (UInt64, [URL], Bool) -> Void
    ) -> UInt64 {
        if let prevId = activeTaskId {
            cancel(taskId: prevId, reason: "superseded_by_\(source)")
        }
        nextTaskId &+= 1
        let taskId = nextTaskId
        let flag = LogShareCancelFlag()
        let counter = workerCounter
        activeTaskId = taskId
        activeFlag = flag

        redactionQueue.async { [weak self] in
            let startedAt = CFAbsoluteTimeGetCurrent()
            let totalBytes: Int64 = urls.reduce(0) { $0 + Self.fileSizeBytes(of: $1) }
            let startFP = Self.currentFootprintMB()
            let activeAtStart = counter.increment()
            logManagementLogger.info(
                "[LogShare] start id=\(taskId) source=\(source) files=\(urls.count) totalBytes=\(totalBytes) active=\(activeAtStart) fp=\(startFP)MB"
            )
            let copies: [URL]
            if flag.isCancelled {
                copies = []
            } else {
                copies = LogRedaction.sanitizedCopies(of: urls, isCancelled: { flag.isCancelled })
            }
            let wasCancelled = flag.isCancelled
            let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - startedAt) * 1000)
            let endFP = Self.currentFootprintMB()
            let activeAtEnd = counter.decrement()
            logManagementLogger.info(
                "[LogShare] \(wasCancelled ? "cancel" : "done") id=\(taskId) source=\(source) outputs=\(copies.count) elapsedMs=\(elapsedMs) active=\(activeAtEnd) fp=\(endFP)MB"
            )
            Task { @MainActor [weak self] in
                if let self, self.activeTaskId == taskId {
                    self.activeTaskId = nil
                    self.activeFlag = nil
                }
                onComplete(taskId, copies, wasCancelled)
            }
        }
        return taskId
    }

    func cancel(taskId: UInt64, reason: String) {
        guard activeTaskId == taskId, let flag = activeFlag else { return }
        flag.cancel()
        activeTaskId = nil
        activeFlag = nil
        logManagementLogger.info(
            "[LogShare] cancel_requested id=\(taskId) reason=\(reason) fp=\(Self.currentFootprintMB())MB"
        )
    }
}

// MARK: - View Model

class LogManagementViewModel: ObservableObject {
    struct LogFile: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let url: URL
        let date: Date
        let size: Int64
        let type: String  // "running" | "crash" | "other"
    }

    @Published var logFiles: [LogFile] = []
    @Published private(set) var runningFiles: [LogFile] = []
    @Published private(set) var crashFiles: [LogFile] = []
    @Published var totalSize: Int64 = 0

    private let formatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
        f.countStyle = .file
        return f
    }()

    func format(_ bytes: Int64) -> String {
        formatter.string(fromByteCount: bytes)
    }

    private var loadGeneration: UInt = 0

    @MainActor
    func loadAsync() async {
        loadGeneration &+= 1
        let request = loadGeneration
        let result = await Task.detached(priority: .userInitiated) { () -> ([LogFile], [LogFile], [LogFile], Int64) in
            let files = LoggingManager.shared.logFiles()
            var mapped: [LogFile] = []
            var running: [LogFile] = []
            var crash: [LogFile] = []
            var total: Int64 = 0
            mapped.reserveCapacity(files.count)
            for item in files {
                let entry = LogFile(id: item.name, name: item.name, url: item.url, date: item.date, size: item.size, type: item.type)
                mapped.append(entry)
                if entry.type == "crash" {
                    crash.append(entry)
                } else {
                    running.append(entry)
                }
                total += entry.size
            }
            return (mapped, running, crash, total)
        }.value
        guard !Task.isCancelled, request == loadGeneration else { return }
        if logFiles != result.0 { logFiles = result.0 }
        if runningFiles != result.1 { runningFiles = result.1 }
        if crashFiles != result.2 { crashFiles = result.2 }
        if totalSize != result.3 { totalSize = result.3 }
    }

    func load() {
        Task { await loadAsync() }
    }
}

// MARK: - Log Management View

struct LogManagementView: View {
    @StateObject private var vm = LogManagementViewModel()
    @State private var showShareSheet = false
    /// [FIX-261106-07] Sanitised copies for the share sheet (LogRedaction).
    @State private var shareURLs: [URL] = []
    @State private var preparingShare = false
    @State private var activeShareTaskId: UInt64?

    /// Selected top-level tab. Bound to a deep-link query string so
    /// `minis://settings/logs?tab=config-audit` lands users straight on
    /// the audit list. Stored as a String so the Picker can drive it.
    @State var initialTab: String = "logs"
    @State private var tab: String = "logs"
    @State private var displayedTab: String = "logs"
    @State private var hasMountedAuditTab: Bool = false
    @State private var tabSwitchToken: UInt = 0
    @AppStorage(LiquidGlassLegacySettings.defaultsKey) private var liquidGlassLegacyEnabled: Bool = true
    @Environment(\.appTheme) private var appTheme

    static func resolvedTab(_ value: String) -> String {
        value == "config-audit" ? value : "logs"
    }

    private var usesGlassPillSwitcher: Bool {
        if #available(iOS 26.0, *) { return false }
        return liquidGlassLegacyEnabled
    }

    var body: some View {
        let tabBinding = Binding<String>(
            get: { tab },
            set: { next in
                guard tab != next else { return }
                let previous = tab
                tab = next
                tabSwitchToken &+= 1
                let token = tabSwitchToken
                if next != "logs", let shareId = activeShareTaskId {
                    LogShareCoordinator.shared.cancel(taskId: shareId, reason: "tab_switch")
                    activeShareTaskId = nil
                    preparingShare = false
                }
                logManagementLogger.info(
                    "[LogUI] tab_switch from=\(previous) to=\(next) mountedAudit=\(hasMountedAuditTab) fp=\(LogShareCoordinator.currentFootprintMB())MB"
                )
                if next == "config-audit", !hasMountedAuditTab {
                    // Defer initial ConfigAuditView mount until after the 120Hz
                    // GPU segmented thumb glide settles so the first switch
                    // never stalls mid-flight on List + SQLite initialization.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
                        guard tabSwitchToken == token else { return }
                        var tx = Transaction()
                        tx.disablesAnimations = true
                        withTransaction(tx) {
                            hasMountedAuditTab = true
                            displayedTab = next
                        }
                    }
                } else {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        displayedTab = next
                    }
                }
            }
        )
        VStack(spacing: 0) {
            if usesGlassPillSwitcher {
                LiquidGlassSegmentedControl(
                    selection: tabBinding,
                    segments: [
                        .init(option: "logs", title: "Logs"),
                        .init(option: "config-audit", title: "Config Changes"),
                    ],
                    size: .pageHeader
                )
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 6)
                .zIndex(1)
            } else {
                Picker("Tab", selection: tabBinding) {
                    Text("Logs").tag("logs")
                    Text("Config Changes").tag("config-audit")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal)
                .padding(.vertical, 8)
                .zIndex(1)
            }

            // Keep both isolated list children alive once visited so switching
            // tabs only flips layer opacity without re-evaluating either `List`.
            ZStack {
                LogFilesListView(vm: vm)
                    .opacity(displayedTab == "logs" ? 1 : 0)
                    .allowsHitTesting(displayedTab == "logs")
                    .accessibilityHidden(displayedTab != "logs")

                if hasMountedAuditTab {
                    ConfigAuditView(isActive: displayedTab == "config-audit")
                        .opacity(displayedTab == "config-audit" ? 1 : 0)
                        .allowsHitTesting(displayedTab == "config-audit")
                        .accessibilityHidden(displayedTab != "config-audit")
                }
            }
            .clipped()
        }
        .background(appTheme.groupedPageBg)
        .navigationTitle("Logs")
        .navigationBarTitleDisplayMode(.inline)
        .nagramSettingsTrailingBar {
            if !vm.logFiles.isEmpty {
                let shareVisible = (displayedTab == "logs")
                Button {
                    // [FIX-261106-07] Share the same redaction Export
                    // Diagnostics applies, not the raw files.
                    guard shareVisible, !preparingShare else { return }
                    preparingShare = true
                    let urls = vm.logFiles.map(\.url)
                    activeShareTaskId = LogShareCoordinator.shared.start(
                        urls: urls,
                        source: "list_share"
                    ) { completedId, copies, wasCancelled in
                        guard activeShareTaskId == completedId else { return }
                        activeShareTaskId = nil
                        preparingShare = false
                        guard !wasCancelled else { return }
                        shareURLs = copies
                        showShareSheet = !copies.isEmpty
                    }
                } label: {
                    if preparingShare {
                        ProgressView()
                    } else {
                        Image(minisSymbol: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .medium))
                            .modifier(LiquidGlassNavBarIconChrome())
                    }
                }
                .disabled(preparingShare || !shareVisible)
                .opacity(shareVisible ? 1 : 0)
                .allowsHitTesting(shareVisible)
                .accessibilityHidden(!shareVisible)
                .accessibilityLabel(Text("Share Logs (redacted)"))
            }
        }
        .sheet(isPresented: $showShareSheet) {
            LogShareSheet(urls: shareURLs)
        }
        .onAppear {
            // "crashes" is no longer a tab — crash reports now live in a
            // section of the Logs body. Fall back to "logs" for stale deep links.
            tabSwitchToken &+= 1
            let resolved = Self.resolvedTab(initialTab)
            tab = resolved
            displayedTab = resolved
            if resolved == "config-audit" {
                hasMountedAuditTab = true
            }
            Task.detached(priority: .utility) {
                LogRedaction.cleanupStaleShareDirectories()
            }
        }
        .onDisappear {
            if let shareId = activeShareTaskId {
                LogShareCoordinator.shared.cancel(taskId: shareId, reason: "list_disappear")
                activeShareTaskId = nil
                preparingShare = false
            }
        }
        .task(id: displayedTab) {
            guard displayedTab == "logs" else { return }
            await vm.loadAsync()
        }
    }
}

/// Isolated logs list child so toggling `LogManagementView`'s segmented tab
/// never re-evaluates `List` rows, toggles, or file sections.
private struct LogFilesListView: View {
    @ObservedObject var vm: LogManagementViewModel
    @ObservedObject private var loggingManager = LoggingManager.shared
    @State private var showDeleteAllConfirm = false

    var body: some View {
        List {
            Section {
                Toggle("Enable Logging", isOn: $loggingManager.isEnabled)
                if loggingManager.isEnabled {
                    // [T-ios-log-verbose-tier] Verbose turns on the
                    // high-frequency traces (per-syscall filesystem, per-render
                    // tool lifecycle, per-request context diagnostics). They are
                    // off by default because they are enormous: two measured
                    // days ran to 775 MB and 171 MB, of which 73% and 99% came
                    // from a handful of such traces.
                    Picker("Detail Level", selection: $loggingManager.level) {
                        // Two fixed cases, so the localized keys are literals
                        // (AppLocalized needs a literal, not a runtime String).
                        Text("Info").tag(AppLogger.Level.info)
                        Text("Verbose").tag(AppLogger.Level.verbose)
                    }
                }
            } footer: {
                if loggingManager.isEnabled && loggingManager.level == .verbose {
                    Text("Verbose adds high-frequency traces (filesystem, rendering, context). Useful when reproducing a specific problem — logs grow very quickly, so switch back to Info afterwards.")
                } else {
                    Text("When enabled, all console output is captured to daily log files.")
                }
            }

            Section("Log Files") {
                if vm.runningFiles.isEmpty {
                    Text("No log files")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(vm.runningFiles) { file in
                        NavigationLink {
                            LogDetailView(url: file.url, name: file.name)
                        } label: {
                            HStack {
                                Text(file.name)
                                    .lineLimit(1)
                                Spacer()
                                Text(vm.format(file.size))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { indexSet in
                        let files = vm.runningFiles
                        for index in indexSet {
                            LoggingManager.shared.deleteLog(at: files[index].url)
                        }
                        vm.load()
                    }
                }
            }

            if !vm.crashFiles.isEmpty {
                Section("Crash Reports") {
                    ForEach(vm.crashFiles) { file in
                        NavigationLink {
                            LogDetailView(url: file.url, name: file.name)
                        } label: {
                            HStack {
                                Text("⚠️ \(file.name)")
                                    .lineLimit(1)
                                Spacer()
                                Text(vm.format(file.size))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { indexSet in
                        let files = vm.crashFiles
                        for index in indexSet {
                            LoggingManager.shared.deleteLog(at: files[index].url)
                        }
                        vm.load()
                    }
                }
            }

            // [T-crash-diag-export] Breadcrumbs, crash contexts and MetricKit
            // reports, with a sanitised zip export.
            Section {
                NavigationLink {
                    CrashDiagnosticsView()
                } label: {
                    Label("Crash Diagnostics", minisSymbol: "stethoscope")
                }
            }

            if #available(iOS 17.0, *) {
                Section {
                    NavigationLink {
                        SyncLogView()
                    } label: {
                        HStack {
                            Label("iCloud Sync Logs", minisSymbol: "icloud.fill")
                            Spacer()
                            Text("\(SyncLogStore.shared.entries.count)")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if !vm.logFiles.isEmpty {
                Section {
                    Button(role: .destructive) {
                        showDeleteAllConfirm = true
                    } label: {
                        HStack {
                            Label("Delete All Logs", minisSymbol: "trash")
                            Spacer()
                            Text(vm.format(vm.totalSize))
                                .foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("Total log storage: \(vm.format(vm.totalSize))")
                }
            }
        }
        .alert("Delete All Logs?", isPresented: $showDeleteAllConfirm) {
            Button("Delete All", role: .destructive) {
                LoggingManager.shared.deleteAllLogs()
                vm.load()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will delete \(vm.format(vm.totalSize)) of log files. This action cannot be undone.")
        }
    }
}

// MARK: - Log Detail View

struct LogDetailView: View {
    let url: URL
    let name: String
    @State private var content: String = ""
    @State private var isLoading = true
    /// [FIX-261106-07] Redacted copy prepared strictly on demand when Share is tapped.
    @State private var showShareSheet = false
    @State private var shareURLs: [URL] = []
    @State private var preparingShare = false
    @State private var activeShareTaskId: UInt64?

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else {
                // [FEAT-261105-11] Log output stays left-to-right.
                LogTextView(text: content)
                    .keepsLeftToRight()
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .nagramSettingsTrailingBar {
            Button {
                guard !preparingShare else { return }
                preparingShare = true
                let fileURL = url
                activeShareTaskId = LogShareCoordinator.shared.start(
                    urls: [fileURL],
                    source: "detail_share"
                ) { completedId, copies, wasCancelled in
                    guard activeShareTaskId == completedId else { return }
                    activeShareTaskId = nil
                    preparingShare = false
                    guard !wasCancelled else { return }
                    shareURLs = copies
                    showShareSheet = !copies.isEmpty
                }
            } label: {
                if preparingShare {
                    ProgressView()
                } else {
                    Image(minisSymbol: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .medium))
                        .modifier(LiquidGlassNavBarIconChrome())
                }
            }
            .disabled(preparingShare)
            .accessibilityLabel(Text("Share Log (redacted)"))
        }
        .sheet(isPresented: $showShareSheet) {
            LogShareSheet(urls: shareURLs)
        }
        .task {
            let fileURL = url
            let fileName = name
            let loaded = await Task.detached(priority: .userInitiated) { () -> String in
                let sizeBytes = LogShareCoordinator.fileSizeBytes(of: fileURL)
                let fp = LogShareCoordinator.currentFootprintMB()
                logManagementLogger.info(
                    "[LogUI] detail_open file=\(fileName) sizeBytes=\(sizeBytes) fp=\(fp)MB"
                )
                return LoggingManager.shared.readLog(at: fileURL)
            }.value
            guard !Task.isCancelled else { return }
            content = loaded
            isLoading = false
        }
        .onDisappear {
            if let shareId = activeShareTaskId {
                LogShareCoordinator.shared.cancel(taskId: shareId, reason: "detail_disappear")
                activeShareTaskId = nil
                preparingShare = false
            }
        }
    }
}

// MARK: - UITextView wrapper (TextKit 2 lazy layout)

#if os(iOS)
private struct LogTextView: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView(usingTextLayoutManager: true)
        textView.isEditable = false
        textView.isSelectable = true
        textView.backgroundColor = .clear
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.textColor = .label
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        textView.dataDetectorTypes = []
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        if textView.text != text {
            textView.text = text
        }
    }
}
#else
/// The Mac's read-only log text: a scrollable NSTextView.
private struct LogTextView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        let textView = scrollView.documentView as! NSTextView
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.textColor = .labelColor
        textView.textContainerInset = NSSize(width: 12, height: 12)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        textView.string = text
    }
}
#endif

// MARK: - Share Sheet

#if os(iOS)
private struct LogShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        // [T-share-sheet-uti] See MinisShareSheet.sanitizedShareURL.
        let safe = urls.map { MinisShareSheet.sanitizedShareURL($0) ?? $0 }
        return UIActivityViewController(activityItems: safe, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
#else
/// The Mac's share menu and Show in Finder (src/macos/Settings/Pages/ProviderPageShims.swift).
private typealias LogShareSheet = FilesShareSheet
#endif
