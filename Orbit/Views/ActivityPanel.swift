import SwiftUI

struct ActivityPanel: View {
    let values: MachineMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            gauge("CPU", icon: "cpu", percent: values.cpu, color: .blue)
            gauge("Memory", icon: "memorychip", percent: values.ramPercent, color: .indigo,
                  detail: bytes(values.ram, values.memory, .memory))
            gauge("Disk", icon: "internaldrive", percent: values.diskPercent, color: .teal,
                  detail: bytes(values.disk, values.capacity, .file))
            Divider()
            LabeledContent {
                Text(values.power).multilineTextAlignment(.trailing)
            } label: { Label("Power", systemImage: "bolt.fill") }
            if let up = values.uptime {
                LabeledContent {
                    Text(MachineMetrics.duration(up))
                } label: { Label("Uptime", systemImage: "clock") }
            }
        }.font(.subheadline)
            .monospacedDigit()
            .accessibilityIdentifier("activityPanel")
    }

    private func bytes(_ used: Int64?, _ total: Int64?, _ style: ByteCountFormatter.CountStyle) -> String? {
        guard let used, let total else { return nil }
        return ByteCountFormatter.string(fromByteCount: used, countStyle: style) +
            " of " + ByteCountFormatter.string(fromByteCount: total, countStyle: style)
    }

    private func gauge(_ title: String, icon: String, percent: Double?, color: Color, detail: String? = nil) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: icon).foregroundStyle(color).frame(width: 20)
                Text(title).fontWeight(.medium)
                Spacer(minLength: 0)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).minimumScaleFactor(0.75) }
                Text(MonitorFace.percent(percent)).fontWeight(.semibold)
                    .contentTransition(.numericText())
            }
            MetricTrack(value: percent, tint: color)
        }.accessibilityElement(children: .combine)
    }
}

struct LiveDeviceActivity: View {
    let session: Session
    @Environment(\.scenePhase) private var scene
    @State private var sample: MachineMetrics?
    @State private var unavailable = false
    @State private var timestamp: Date?
    @State private var refreshID = UUID()

    private var live: Bool {
        scene == .active && session.phase == .connected && !session.requiresUnlock && !session.suspended
    }

    var body: some View {
        Section {
            if let sample {
                ActivityPanel(values: sample).padding(.vertical, 6)
            } else if unavailable {
                Button("Try again", systemImage: "arrow.clockwise") { refreshID = UUID() }
            } else {
                ProgressView("Reading activity…")
            }
        } header: {
            HStack {
                Text("Activity")
                Spacer()
                if let timestamp {
                    Text(timestamp, style: .time).font(.caption)
                }
            }
        } footer: {
            Text(unavailable ? "Couldn’t read system counters from this account." :
                 "Updates over this SSH session. Power readings depend on the hardware.")
        }
        .task(id: live ? refreshID : nil) {
            guard live, let client = session.ssh else { return }
            unavailable = false
            while !Task.isCancelled && live {
                do {
                    let metrics = try await client.metrics()
                    guard live, session.ssh === client, !Task.isCancelled else { return }
                    StatusCenter.shared.record(metrics, for: session.mac)
                    timestamp = Date()
                    withAnimation(.easeOut(duration: 0.28)) { sample = metrics }
                    try await Task.sleep(for: .seconds(9))
                } catch {
                    if !Task.isCancelled { unavailable = true; sample = nil }
                    return
                }
            }
        }
    }
}

struct ComputerStatus: View {
    let mac: Mac
    let activeSSH: SSHConnection?
    let launch: () -> Void
    @Environment(\.scenePhase) private var scene
    @AppStorage("checkReachability") private var checkReachability = true
    @State private var expanded = false
    @State private var copied = false
    @State private var live = false
    private let center = StatusCenter.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let now = max(context.date, Date())
            let row = center.reading(mac.id, at: now)
            let state = row?.presence(at: now) ?? .unknown
            let metrics = row?.current(at: now)
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    withAnimation(.smooth(duration: 0.25)) { expanded.toggle() }
                } label: {
                    VStack(spacing: 9) {
                        HStack(spacing: 7) {
                            Image(systemName: "waveform.path.ecg").foregroundStyle(Color.action)
                            Text("Activity").font(.subheadline.weight(.semibold))
                            Spacer()
                            Circle().fill(state.tint).frame(width: 7, height: 7)
                            Text(state.rawValue).font(.caption.weight(.medium))
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                                .rotationEffect(.degrees(expanded ? 90 : 0)).foregroundStyle(.secondary)
                        }
                        if let metrics, !expanded {
                            HStack(spacing: 15) {
                                compact("CPU", value: metrics.cpu, color: .blue)
                                compact("RAM", value: metrics.ramPercent, color: .indigo)
                                compact("Disk", value: metrics.diskPercent, color: .teal)
                            }
                        }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("showActivity")
                if expanded {
                    if let metrics { ActivityPanel(values: metrics) }
                    JobList(computer: mac.id)
                    if let date = metrics != nil ? row?.sampled : row?.checked {
                        HStack(spacing: 4) {
                            Text(metrics == nil ? "Last check" : "Last reading")
                            Text(date, style: .relative)
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                    if !live {
                        Button(action: launch) {
                            Label("Live activity over SSH", systemImage: "chart.xyaxis.line")
                                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 38)
                        }.buttonStyle(.bordered).tint(.action).accessibilityIdentifier("liveActivity")
                    }
                    Button {
                        UIPasteboard.general.setItems([["public.utf8-plain-text": mac.id.uuidString.lowercased()]],
                                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                        copied = true
                    } label: {
                        Label(copied ? "Monitoring ID copied" : "Copy monitoring ID", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.footnote.weight(.medium)).frame(maxWidth: .infinity, minHeight: 28)
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 13).orbitPanel(23)
        }
        .task(id: scene == .active) {
            guard scene == .active else { return }
            if let activeSSH {
                defer { live = false }
                do {
                    while !Task.isCancelled {
                        let values = try await activeSSH.metrics()
                        center.record(values, for: mac)
                        live = true
                        try await Task.sleep(for: .seconds(9))
                    }
                } catch { return }
            } else if checkReachability { await center.monitor(mac) }
        }
    }

    private func compact(_ title: String, value: Double?, color: Color) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                Text(title).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(MonitorFace.percent(value)).fontWeight(.semibold).monospacedDigit()
            }.font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            MetricTrack(value: value, tint: color)
        }
    }
}
