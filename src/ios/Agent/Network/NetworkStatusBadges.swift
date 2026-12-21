import SwiftUI
import Combine

private let logger = AppLogger(category: "Network")

/// [FEAT-261020-03] Live state behind the small pills under the assistant
/// name on the home screen: whether Tailscale is connected and whether each
/// proxy in use answers. Users who turned Tailscale on or set a proxy long
/// ago may not remember it when connections misbehave; the pills make the
/// routing visible. With nothing configured the pills, and this monitor's
/// work, are absent.
///
/// The monitor owns its own subscriptions and timer instead of the toolbar
/// view: the principal toolbar item is rebuilt constantly, and sinks attached
/// there have been torn down mid-transaction before (see the notes in
/// ContentView+SidebarToolbar.swift).
@MainActor
final class NetworkStatusMonitor: ObservableObject {
    static let shared = NetworkStatusMonitor()
    static let badgeVisibilityDidChangeNotification = Notification.Name("NetworkStatusBadgeVisibilityDidChange")

    enum ProxyHealth: Equatable {
        case checking
        case available
        case unavailable
    }

    /// Latest probe result per proxy id.
    @Published private(set) var proxyHealth: [String: ProxyHealth] = [:]
    /// Whether `NetworkStatusBadges` currently renders at least one pill.
    /// Changes only when routing/Tailscale/routed-proxy settings flip (never on
    /// periodic health polls), so `ContentView` can reserve the below-nav slot
    /// without invalidating on probe ticks.
    @Published private(set) var hasActiveBadges: Bool = false

    /// A proxy is probed again after this long, or at once when its settings change.
    private static let probeInterval: TimeInterval = 180
    /// How often a settling Tailscale node is asked for its state.
    private static let tickInterval: TimeInterval = 10

    private var probedAt: [String: (proxy: ProxyServer, at: Date)] = [:]
    private var inFlight: Set<String> = []
    private var timer: Timer?
    private var subscriptions: Set<AnyCancellable> = []

    private init() {
        let hub = NetworkHub.shared
        hasActiveBadges = Self.hasActiveBadges(hub.settings)
        hub.$settings
            .receive(on: DispatchQueue.main)
            .sink { [weak self] s in self?.settingsChanged(s) }
            .store(in: &subscriptions)
        let nc = NotificationCenter.default
        nc.publisher(for: AppLifecycle.didBecomeActive)
            .sink { [weak self] _ in self?.becameActive() }
            .store(in: &subscriptions)
        nc.publisher(for: AppLifecycle.willResignActive)
            .sink { [weak self] _ in self?.stopTimer() }
            .store(in: &subscriptions)
    }

    /// Proxies that some route actually sends traffic through. A proxy that
    /// is only saved changes nothing, so it gets no pill.
    nonisolated static func proxiesInUse(_ s: NetworkSettings) -> [ProxyServer] {
        guard s.routingEnabled else { return [] }
        let routes = Set([s.defaultRoute] + Array(s.scopes.values) + Array(s.providerRoutes.values))
        return s.proxies.filter { routes.contains("proxy:\($0.id)") }
    }

    nonisolated static func hasActiveBadges(_ s: NetworkSettings) -> Bool {
        guard s.routingEnabled else { return false }
        return s.wantsNode || !proxiesInUse(s).isEmpty
    }

    private func settingsChanged(_ s: NetworkSettings) {
        let nextActive = Self.hasActiveBadges(s)
        if hasActiveBadges != nextActive {
            hasActiveBadges = nextActive
            NotificationCenter.default.post(name: Self.badgeVisibilityDidChangeNotification, object: nil)
        }
        let ids = Set(Self.proxiesInUse(s).map(\.id))
        for id in proxyHealth.keys where !ids.contains(id) { proxyHealth[id] = nil }
        for id in probedAt.keys where !ids.contains(id) { probedAt[id] = nil }
        guard AppLifecycle.isActive else { return }
        probeStale(s)
        updateTimer(s)
    }

    private func becameActive() {
        let s = NetworkHub.shared.settings
        probeStale(s)
        updateTimer(s)
    }

    private func updateTimer(_ s: NetworkSettings) {
        let wanted = s.wantsNode || !Self.proxiesInUse(s).isEmpty
        guard wanted else { stopTimer(); return }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Self.tickInterval, repeats: true) { _ in
            Task { @MainActor in NetworkStatusMonitor.shared.tick() }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let hub = NetworkHub.shared
        let s = hub.settings
        // Running and NeedsLogin stay put until the user acts; the entry
        // health check refreshes them every 30 s anyway. Anything else is on
        // its way somewhere, so look more often.
        if s.wantsNode, !hub.tailscale.isLoggedIn, !hub.tailscale.needsLogin {
            hub.refreshStatus()
        }
        probeStale(s)
        updateTimer(s)
    }

    private func probeStale(_ s: NetworkSettings) {
        let now = Date()
        for proxy in Self.proxiesInUse(s) where !inFlight.contains(proxy.id) {
            if let last = probedAt[proxy.id], last.proxy == proxy,
               now.timeIntervalSince(last.at) < Self.probeInterval { continue }
            probe(proxy)
        }
    }

    private func probe(_ proxy: ProxyServer) {
        inFlight.insert(proxy.id)
        probedAt[proxy.id] = (proxy, Date())
        if proxyHealth[proxy.id] == nil { proxyHealth[proxy.id] = .checking }
        let hub = NetworkHub.shared
        Task {
            let password = await Task.detached { NetworkKeychain.password(for: proxy.id) }.value
            let health: ProxyHealth
            do {
                let ms = try await hub.testProxy(proxy, password: password)
                health = .available
                logger.info("[Net][Badge] proxy \(proxy.id.prefix(8)) answers (\(ms) ms)")
            } catch {
                health = .unavailable
                logger.warning("[Net][Badge] proxy \(proxy.id.prefix(8)) probe failed: \(error.localizedDescription)")
            }
            inFlight.remove(proxy.id)
            // Dropped or edited while the probe ran: its result describes
            // settings that no longer exist.
            guard Self.proxiesInUse(hub.settings).contains(proxy) else { return }
            proxyHealth[proxy.id] = health
        }
    }
}

/// The pills themselves, shown under the assistant name. Renders nothing
/// unless network routing is on and Tailscale or a proxy is in use. A tap
/// opens the matching page in Settings > Network.
struct NetworkStatusBadges: View {
    /// Reserved vertical strip directly below the Home navigation bar when the
    /// Recent/Pinned capsule occupies `.principal` and hides the inline title
    /// pills. Keeps the pills clickable while the list, top feather, pull-search
    /// bar, and expanded-folder mini-bar all yield cleanly below.
    static let belowNavSlotHeight: CGFloat = 26

    var usesFrostedBackdrop: Bool = false

    @ObservedObject private var hub = NetworkHub.shared
    @ObservedObject private var alerts = NetworkAlertCenter.shared
    @ObservedObject private var monitor = NetworkStatusMonitor.shared
    @Environment(\.colorScheme) private var colorScheme

    /// A long proxy name is cut here rather than widening the pill row.
    private static let maxNameWidth: CGFloat = 80

    fileprivate struct Pill: Identifiable {
        let id: String
        let name: String
        let symbol: String
        let state: LocalizedStringKey
        let color: Color
        let target: SettingsDeepLinkTarget
    }

    var body: some View {
        let pills = Self.activePills(hub: hub, alerts: alerts, monitor: monitor)
        if !pills.isEmpty {
            // The iPad sidebar column (340 pt) leaves the title only the
            // space between the gear and the trailing buttons, too little for
            // two named pills; there the names give way to their symbols.
            ViewThatFits(in: .horizontal) {
                row(pills, compact: false)
                row(pills, compact: true)
            }
        }
    }

    private func row(_ pills: [Pill], compact: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(pills) { pill in
                Button {
                    DeepLinkCoordinator.shared.pendingSettingsTarget = pill.target
                } label: {
                    label(for: pill, compact: compact)
                }
                .buttonStyle(.plain)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func label(for pill: Pill, compact: Bool) -> some View {
        HStack(spacing: 3) {
            Image(minisSymbol: pill.symbol)
                .font(.system(size: 8, weight: .semibold))
            if !compact {
                Text(verbatim: pill.name)
                    .truncationMode(.tail)
                    .frame(maxWidth: Self.maxNameWidth)
                Text(verbatim: "·")
            }
            Text(pill.state)
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(pill.color)
        .padding(.horizontal, usesFrostedBackdrop ? 7 : 6)
        .padding(.vertical, usesFrostedBackdrop ? 2.5 : 2)
        .background {
            if usesFrostedBackdrop {
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(pill.color.opacity(colorScheme == .dark ? 0.22 : 0.14))
                }
            } else {
                Capsule().fill(pill.color.opacity(0.14))
            }
        }
        .overlay {
            if usesFrostedBackdrop {
                Capsule().strokeBorder(
                    pill.color.opacity(colorScheme == .dark ? 0.32 : 0.24),
                    lineWidth: 0.5
                )
            }
        }
        .contentShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: pill.name + ", ") + Text(pill.state))
    }

    /// At most two pills, so both names stay readable in the sidebar column
    /// (340 pt on iPad): Tailscale, and one for proxies. A single proxy is
    /// named; several share a "Proxies ×N" pill showing the worst state.
    @MainActor
    fileprivate static func activePills(
        hub: NetworkHub,
        alerts: NetworkAlertCenter,
        monitor: NetworkStatusMonitor
    ) -> [Pill] {
        let s = hub.settings
        guard s.routingEnabled else { return [] }
        var out: [Pill] = []
        if s.wantsNode {
            let (state, color) = tailscaleState(hub: hub, alerts: alerts)
            out.append(Pill(id: "tailscale", name: "Tailscale", symbol: "point.3.connected.trianglepath.dotted", state: state, color: color, target: .tailscale))
        }
        let proxies = NetworkStatusMonitor.proxiesInUse(s)
        if proxies.count == 1, let proxy = proxies.first {
            let (state, color) = proxyLevel(proxy.id, alerts: alerts, monitor: monitor).display
            out.append(Pill(id: "proxy", name: proxy.displayName, symbol: "arrow.triangle.branch", state: state, color: color,
                            target: .proxyDetail(proxyId: proxy.id)))
        } else if proxies.count > 1 {
            let worst = proxies.map { proxyLevel($0.id, alerts: alerts, monitor: monitor) }.max() ?? .checking
            let (state, color) = worst.display
            out.append(Pill(id: "proxy", name: AppLocalized("Proxies") + " ×\(proxies.count)",
                            symbol: "arrow.triangle.branch", state: state,
                            color: color, target: .proxies))
        }
        return out
    }

    /// Same reading of the node as the status row in Settings > Network.
    @MainActor
    private static func tailscaleState(hub: NetworkHub, alerts: NetworkAlertCenter) -> (LocalizedStringKey, Color) {
        let st = hub.tailscale
        if hub.isApplying && !st.running { return ("Connecting…", .secondary) }
        if st.isLoggedIn {
            // Real connections through the node keep failing: say so even
            // though the node itself reports Running.
            return alerts.failing[.tailscale] == nil ? ("Connected", .green) : ("Unavailable", .orange)
        }
        if st.needsLogin { return ("Not Logged In", .orange) }
        if st.backendState == "NeedsMachineAuth" { return ("Awaiting Approval", .orange) }
        if st.running { return ("Connecting…", .secondary) }
        // Enabled but not running: still waiting for the first unlock, or
        // failed to start (the reason is in Settings > Network).
        return hub.lastError == nil ? ("Connecting…", .secondary) : ("Not Connected", .red)
    }

    /// Ordered by severity, so several proxies show their worst.
    private enum ProxyLevel: Int, Comparable {
        case available, checking, unavailable

        static func < (a: ProxyLevel, b: ProxyLevel) -> Bool { a.rawValue < b.rawValue }

        var display: (LocalizedStringKey, Color) {
            switch self {
            case .available: return ("Available", .green)
            case .checking: return ("Checking…", .secondary)
            case .unavailable: return ("Unavailable", .red)
            }
        }
    }

    @MainActor
    private static func proxyLevel(
        _ id: String,
        alerts: NetworkAlertCenter,
        monitor: NetworkStatusMonitor
    ) -> ProxyLevel {
        // Real traffic failing beats an older successful probe; the alert
        // clears itself once the proxy recovers.
        if alerts.failing[.proxy(id: id)] != nil { return .unavailable }
        switch monitor.proxyHealth[id] {
        case .available: return .available
        case .unavailable: return .unavailable
        case .checking, nil: return .checking
        }
    }
}
