import SwiftUI

@main struct OrbitWatchApp: App {
    @State private var store = WatchStore()

    var body: some Scene {
        WindowGroup { WatchDashboard(store: store) }
    }
}

struct WatchDashboard: View {
    let store: WatchStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.isLuminanceReduced) private var dimmed
    @State private var selected: UUID?
    @State private var showingList = false
    @State private var detail: WatchDevice?
    private var devices: [WatchDevice] { store.snapshot?.devices ?? [] }
    private var index: Int { devices.firstIndex { $0.id == selected } ?? 0 }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.025, green: 0.08, blue: 0.18), .black, Color.indigo.opacity(0.26)],
                           startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            if let first = devices.first {
                TabView(selection: Binding(get: { selected ?? first.id }, set: { selected = $0 })) {
                    ForEach(devices) { device in
                        WatchCard(device: device, open: { detail = device })
                            .tag(device.id)
                    }
                }.tabViewStyle(.page(indexDisplayMode: .never))
                .overlay(alignment: .topLeading) {
                    Button { showingList = true } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "list.bullet").fontWeight(.semibold)
                            Text("\(index + 1) / \(devices.count)").monospacedDigit()
                        }.font(.caption2.weight(.medium)).foregroundStyle(.cyan)
                            .padding(.horizontal, 11).frame(height: 32).contentShape(Capsule())
                    }.buttonStyle(.plain).accessibilityLabel("All devices").accessibilityIdentifier("allDevices")
                        .padding(.leading, 12).padding(.top, 9)
                }
                .ignoresSafeArea(.container, edges: .vertical)
                .privacySensitive()
            } else {
                empty
            }
        }
        .onChange(of: devices.map(\.id), initial: true) {
            if !devices.contains(where: { $0.id == selected }) { selected = devices.first?.id }
            if !devices.contains(where: { $0.id == detail?.id }) { detail = nil }
            if devices.isEmpty { showingList = false }
        }
        .sheet(isPresented: $showingList) {
            NavigationStack {
                List(devices) { device in
                    Button {
                        selected = device.id
                        showingList = false
                    } label: {
                        HStack {
                            Image(systemName: device.symbol).foregroundStyle(.cyan)
                            VStack(alignment: .leading) {
                                Text(device.name).lineLimit(1)
                                if let folder = device.folder { Text(folder).font(.caption2).foregroundStyle(.secondary) }
                            }
                            Spacer(minLength: 2)
                            Circle().fill((device.reading?.presence(at: .now) ?? .unknown).watchTint).frame(width: 7, height: 7)
                        }
                    }
                }.navigationTitle("Devices")
            }.privacySensitive()
        }
        .sheet(item: $detail) { item in
            if let device = devices.first(where: { $0.id == item.id }) {
                WatchDetails(device: device, store: store).privacySensitive()
            }
        }
        .task(id: phase == .active && !dimmed) {
            guard phase == .active && !dimmed else { return }
            while !Task.isCancelled {
                store.refresh()
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }

    private var empty: some View {
        let disabled = store.snapshot?.enabled == false
        let hint = disabled ? "Turn on Watch sharing in Orbit on iPhone." :
            "Open Orbit on iPhone and unlock your library."
        return VStack(spacing: 6) {
            Label(disabled ? "Sharing off" : "Orbit", systemImage: "desktopcomputer")
                .font(.headline).foregroundStyle(.cyan)
            Text(hint).font(.caption2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            Button(store.loading ? "Syncing…" : "Refresh") { store.refresh(force: true) }
                .font(.footnote).disabled(store.loading).controlSize(.small)
        }.padding(.horizontal, 6).dynamicTypeSize(...DynamicTypeSize.large)
    }
}
