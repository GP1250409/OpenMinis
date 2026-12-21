import SwiftUI

// MARK: - History View

struct BrowserHistoryView: View {
    @ObservedObject var historyStore: BrowserHistoryStore
    var onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            Group {
                if historyStore.entries.isEmpty {
                    emptyState
                } else {
                    historyList
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !historyStore.entries.isEmpty {
                        Button(role: .destructive) {
                            showClearConfirm = true
                        } label: {
                            Text("Clear")
                                .modifier(LiquidGlassNavBarPillChrome(foregroundTint: .red))
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Done")
                            .modifier(LiquidGlassNavBarPillChrome())
                    }
                }
            }
            .confirmationDialog("Clear Browsing History?", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("Clear All History", role: .destructive) {
                    historyStore.clearAll()
                }
            } message: {
                Text("This will remove all browsing history from the past 7 days.")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(minisSymbol: "clock.arrow.circlepath")
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            Text("No History")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text("Pages you visit will appear here for 7 days.")
                .font(.subheadline)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }

    private var historyList: some View {
        List {
            ForEach(historyStore.groupedByDay, id: \.date) { group in
                Section {
                    ForEach(group.entries) { entry in
                        Button {
                            onSelect(entry.url)
                            dismiss()
                        } label: {
                            historyRow(entry)
                        }
                    }
                } header: {
                    Text(dayLabel(group.date))
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func historyRow(_ entry: BrowserHistoryEntry) -> some View {
        HStack(spacing: 10) {
            Image(minisSymbol: "globe")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title.isEmpty ? entry.domain : entry.title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color(UIColor.label))
                    .lineLimit(1)

                Text(entry.url)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Text(timeLabel(entry.timestamp))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    private func dayLabel(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d"
        return formatter.string(from: date)
    }

    private func timeLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - Address launcher recents

struct BrowserReaderRecentHistory: View {
    @ObservedObject var historyStore: BrowserHistoryStore
    var onSelect: (URL) -> Void
    @State private var showsAll = false
    @State private var showClearConfirm = false

    private let previewCount = 3

    var body: some View {
        let recents = BrowserHistoryEntry.readerRecents(historyStore.groupedByDay.flatMap { $0.entries })
        VStack(spacing: 0) {
            HStack {
                Text("Recently Visited").accessibilityAddTraits(.isHeader)
                Spacer()
                if !recents.isEmpty {
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Text("Clear")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Color(UIColor.secondarySystemBackground))

            ScrollView {
                if recents.isEmpty {
                    Text("No History")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(showsAll ? recents[...] : recents.prefix(previewCount)) { entry in
                            Button {
                                if let url = BrowserReaderChrome.webURL(entry.url) { onSelect(url) }
                            } label: {
                                row(entry)
                            }
                            .buttonStyle(.plain)
                            Divider().padding(.leading, 64)
                        }
                        if !showsAll && recents.count > previewCount {
                            Button {
                                showsAll = true
                            } label: {
                                Label("Show more", minisSymbol: "chevron.down")
                                    .font(.subheadline)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .confirmationDialog("Clear Browsing History?", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("Clear All History", role: .destructive) {
                historyStore.clearAll()
                showsAll = false
            }
        } message: {
            Text("This will remove all browsing history from the past 7 days.")
        }
        .accessibilityIdentifier("readerRecentHistory")
    }

    private func row(_ entry: BrowserHistoryEntry) -> some View {
        HStack(spacing: 12) {
            // The address page does not make a favicon request for each URL.
            Text(verbatim: entry.domain.prefix(1).uppercased())
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 38, height: 38)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: entry.title.isEmpty ? entry.domain : entry.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(verbatim: entry.url)
                    .font(.footnote)
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }
}
