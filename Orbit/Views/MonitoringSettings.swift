import SwiftUI
import WidgetKit

struct MonitoringSettings: View {
    @AppStorage("statusWidgets") private var enabled = true
    @AppStorage("shareWatchStatus") private var shareWatch = true
    @State private var selected: UUID?
    @State private var endpoint = ""
    @State private var token = ""
    @State private var connecting = false
    @State private var error: String?
    @State private var changing = false
    @State private var confirmDisable = false
    @State private var connection: Task<Void, Never>?
    @Environment(\.scenePhase) private var phase
    private let center = StatusCenter.shared

    private var selectedTarget: StatusTarget? {
        center.catalog.targets.first(where: { $0.id == selected }) ?? center.catalog.targets.first
    }

    var body: some View {
        Form {
            Section {
                Toggle("Status widgets", isOn: Binding(get: { enabled }, set: { new in
                    if !new && center.collector != nil { confirmDisable = true }
                    else { enabled = new }
                }))
                if enabled && UIDevice.current.userInterfaceIdiom == .phone {
                    Toggle("Show on Apple Watch", isOn: $shareWatch)
                        .onChange(of: shareWatch) { WatchBridge.shared.publish() }
                }
                if let warning = center.storageWarning { Text(warning).foregroundStyle(.orange) }
            } footer: {
                Text("Shares names, folder membership and recent readings with your widgets and, when enabled, your paired Apple Watch. SSH logins and connection addresses stay in Orbit.")
            }
            if enabled {
                if let target = selectedTarget {
                    Section {
                        Picker("Preview", selection: Binding(get: { target.id }, set: { selected = $0 })) {
                            ForEach(center.catalog.targets) { option in
                                Label(option.title, systemImage: option.symbol).tag(option.id)
                            }
                        }.pickerStyle(.navigationLink)
                        TimelineView(.periodic(from: .now, by: 15)) { _ in
                            MonitorFace(summary: StatusSummary(target: target, catalog: center.catalog, feed: center.feed, date: Date()),
                                        size: .systemMedium)
                                .padding(16).frame(maxWidth: 380).frame(height: 170)
                                .background { MonitorBackdrop() }.clipShape(RoundedRectangle(cornerRadius: 26))
                                .frame(maxWidth: .infinity).accessibilityIdentifier("statusPreview")
                        }.listRowBackground(Color.clear).listRowInsets(.init(top: 12, leading: 0, bottom: 4, trailing: 0))
                    } footer: {
                        Text("Add Orbit’s Device Status widget on the Home Screen. Touch and hold it, choose Edit Widget, then select a computer or folder. Add another copy for each group.")
                    }
                } else {
                    Section { Text("Save a computer or create a folder to choose it in a widget.") }
                }
                Section {
                    Label("Live over SSH", systemImage: "waveform.path.ecg")
                        .font(.headline)
                    Text("Open a computer, tap Activity and choose Live activity over SSH. Readings refresh while Device Tools is open. No installation is needed.")
                    Text("After three minutes without a fresh reading, usage clears. Offline means a connection check failed or the collector confirmed a missed heartbeat.")
                }.font(.subheadline)
                NavigationLink("Agent notifications") { AgentNotificationSettings() }
                collectorSection
            }
        }
        .navigationTitle("Status Widgets").navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden).background { OrbitBackdrop(quiet: true) }
        .onAppear { endpoint = center.collector?.url.absoluteString ?? "" }
        .onDisappear { stop() }
        .onChange(of: phase) { if phase == .background { stop() } }
        .onChange(of: enabled) { if !enabled { stop() } }
        .confirmationDialog("Disable widgets and remove the collector from this phone?", isPresented: $confirmDisable) {
            Button("Disable and remove", role: .destructive) { enabled = false }
        }
        .problem($error)
    }

    private var collectorSection: some View {
        Section {
            if let server = center.collector, !changing {
                Label(server.url.host ?? "Collector", systemImage: "lock.fill")
                if let feed = center.feed {
                    LabeledContent("Reporting devices", value: String(feed.devices.count))
                    LabeledContent("Last contact") { Text(feed.received, style: .relative) }
                }
                if let warning = center.warning { Text(warning).foregroundStyle(.orange).font(.footnote) }
                Button("Change collector") { changing = true }
                Button("Disconnect collector", role: .destructive) {
                    do { try center.forgetCollector(); endpoint = "" } catch { self.error = error.localizedDescription }
                }
            } else {
                TextField("https://collector.example", text: $endpoint)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .accessibilityLabel("Collector URL")
                SecureField("Read-only key", text: $token)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button { attach() } label: {
                    if connecting { ProgressView() } else { Text("Verify and connect") }
                }.disabled(connecting || token.isEmpty || endpoint.isEmpty)
                if changing { Button("Cancel") { stop(); changing = false } }
            }
        } header: {
            Text("Private collector · Optional")
        } footer: {
            Text("For background updates, run the Orbit collector on one always-on computer. Pair reporters using Activity → Copy monitoring ID. Only use an HTTPS endpoint you control. Widgets share a separate read-only key and refresh when iOS permits.")
        }
    }

    private func stop() {
        connection?.cancel()
        connection = nil
        connecting = false
        token = ""
    }

    private func attach() {
        connecting = true
        connection = Task {
            defer { connecting = false; token = "" }
            do {
                let config = try Collector(address: endpoint.trim, key: token.trim)
                try await center.configure(config)
                changing = false
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}
