import SwiftUI

/// [FEAT-261019-10] Settings › Network: whether `minis-bonjour` may find,
/// publish and reach Bonjour services. A row of its own in Settings, not a
/// page: it is one switch, and it does not depend on Network Routing.
struct LocalDiscoveryToggle: View {
    @ObservedObject private var hub = NetworkHub.shared

    var body: some View {
        Toggle(isOn: Binding(
            get: { hub.settings.bonjourEnabled },
            set: { on in hub.update { $0.bonjourEnabled = on } })) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Local Discovery")
                    Text("Lets programs in the shell find and reach Bonjour devices nearby (minis-bonjour). Off: they cannot browse, publish or connect.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                NetworkIcon(symbol: "dot.radiowaves.left.and.right", color: .cyan)
            }
        }
    }
}

/// Unified Settings icon badge used by Settings › Network rows and subpages,
/// matching `settingsRow` in `SettingsSheet` (`29×29pt` continuous rounded square).
struct NetworkIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        NagramSettingsIconBadge(systemName: symbol, color: color)
    }
}
