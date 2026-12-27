import SwiftUI

struct ActivityBoard: View {
    let macs: [Mac]
    let folders: [DeviceFolder]
    let activeIDs: Set<UUID>
    let monitor: Bool
    let open: (Mac) -> Void
    let configure: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width
    @State private var folderID: UUID?
    @State private var search = ""
    private var group: DeviceFolder? { folders.first { $0.id == folderID } }
    private var selected: [Mac] {
        let membership = group?.members
        let query = search.trim
        return macs.filter {
            (membership?.contains($0.id) ?? true) &&
                (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        let devices = selected
        TimelineView(.periodic(from: .now, by: 15)) { _ in
            let now = Date()
            let readings = devices.map { ActivityItem(mac: $0, connected: activeIDs.contains($0.id), now: now) }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if width == .compact {
                        Text("Activity").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    }
                    Overview(readings: readings)
                    if let warning = StatusCenter.shared.warning {
                        Label(warning, systemImage: "exclamationmark.triangle").font(.subheadline)
                    }
                    if devices.isEmpty {
                        ContentUnavailableView("No computers", systemImage: "desktopcomputer",
                                               description: Text(search.isEmpty ? "Add a connection to get started." : "Try another name."))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 450 : 294),
                                                 spacing: 16)], spacing: 16) {
                        ForEach(readings) { item in
                            Button { open(item.mac) } label: { ActivityTile(item: item) }
                                .buttonStyle(OrbitPress())
                                .accessibilityIdentifier("activity." + item.mac.name)
                                .task(id: monitor && !item.connected) {
                                    if monitor && !item.connected { await StatusCenter.shared.monitor(item.mac) }
                                }
                        }
                    }
                }.padding(.horizontal, 20).padding(.vertical, 14)
            }
        }
        .modifier(GalleryHeading(title: "Activity"))
        .background { OrbitBackdrop() }
        .searchable(text: $search, prompt: "Find a computer")
        .onChange(of: folders) { if group == nil { folderID = nil } }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Folder", selection: $folderID) {
                        Text("All devices").tag(UUID?.none)
                        ForEach(folders) { folder in
                            Label(folder.name, systemImage: folder.emblem.rawValue).tag(Optional(folder.id))
                        }
                    }
                } label: {
                    Label(group?.name ?? "All devices", systemImage: "folder")
                        .labelStyle(.titleAndIcon).lineLimit(1)
                }.accessibilityIdentifier("activityFolder").disabled(folders.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Status settings", systemImage: "slider.horizontal.3", action: configure)
            }
        }
    }
}

private struct ActivityItem: Identifiable {
    let mac: Mac
    let connected: Bool
    let state: Presence
    let metrics: MachineMetrics?
    let date: Date?
    var id: UUID { mac.id }

    @MainActor init(mac: Mac, connected: Bool, now: Date) {
        self.mac = mac
        self.connected = connected
        let sample = StatusCenter.shared.reading(mac.id, at: now)
        state = connected ? .online : sample?.presence(at: now) ?? .unknown
        metrics = sample?.current(at: now)
        date = metrics == nil ? sample?.checked : sample?.sampled
    }
}

private struct Overview: View {
    let readings: [ActivityItem]

    var body: some View {
        let online = readings.filter { $0.state == .online }.count
        let offline = readings.filter { $0.state == .offline }.count
        HStack(spacing: 12) {
            tally("Online", online, .green)
            Divider()
            tally("Offline", offline, .red)
            Divider()
            tally("Unknown", readings.count - online - offline, .secondary)
        }
        .padding(.vertical, 14).padding(.horizontal, 10)
        .orbitGlass(RoundedRectangle(cornerRadius: 24))
    }

    private func tally(_ title: String, _ count: Int, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(count, format: .number).font(.system(.title, design: .rounded).bold())
                .monospacedDigit().contentTransition(.numericText())
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(title).font(.subheadline).lineLimit(1).minimumScaleFactor(0.65)
            }
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

private struct ActivityTile: View {
    let item: ActivityItem

    var body: some View {
        let stats = item.metrics
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                DeviceIcon(model: item.mac.hardware, wallpaper: item.mac.cover)
                    .frame(width: 73, height: 49).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.mac.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 6) {
                        Circle().fill(item.state.tint).frame(width: 7, height: 7)
                        Text(item.connected ? "Connected" : item.state.rawValue)
                    }.font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                usage("CPU", stats?.cpu, .cyan)
                usage("Memory", stats?.ramPercent, .indigo)
                usage("Disk", stats?.diskPercent, .mint)
            }
            HStack {
                if let stats, stats.power != "Unavailable" {
                    Label(stats.power, systemImage: "bolt.fill")
                } else if stats == nil { Text("Open for live activity") }
                Spacer(minLength: 4)
                if let date = item.date { Text(date, style: .time) }
            }.font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(18).orbitGlass(RoundedRectangle(cornerRadius: 26), interactive: true)
        .contentShape(RoundedRectangle(cornerRadius: 26))
    }

    private func usage(_ label: String, _ value: Double?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(MonitorFace.percent(value)).font(.system(.title2, design: .rounded).weight(.semibold))
            MetricTrack(value: value, tint: color)
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
    }
}
