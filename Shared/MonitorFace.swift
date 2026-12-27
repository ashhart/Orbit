import SwiftUI
import WidgetKit
import AppIntents

struct RefreshFleet: AppIntent {
    static var title: LocalizedStringResource = "Refresh status"
    static var isDiscoverable: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    func perform() async throws -> some IntentResult {
        _ = await WidgetFeed.shared.latest(force: true)
        WidgetCenter.shared.reloadTimelines(ofKind: "OrbitStatus")
        return .result()
    }
}

extension Presence {
    var tint: Color {
        switch self {
        case .online: .green
        case .offline: .red
        case .stale: .orange
        case .unknown: .secondary
        }
    }
}

struct MonitorBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
            Image("Horizon").resizable().scaledToFill().opacity(scheme == .dark ? 0.45 : 0.72)
            LinearGradient(colors: [Color(uiColor: .systemBackground).opacity(0.22), .clear],
                           startPoint: .top, endPoint: .bottomTrailing)
        }
    }
}

struct MetricTrack: View {
    let value: Double?
    let tint: Color
    var body: some View {
        GeometryReader { bounds in
            Capsule().fill(Color.primary.opacity(0.09))
                .overlay(alignment: .leading) {
                    if let value {
                        Capsule().fill(tint.gradient)
                            .frame(width: bounds.size.width * CGFloat(max(0, min(100, value))) / 100)
                    }
                }
        }.frame(height: 5).accessibilityHidden(true)
    }
}

struct MonitorFace: View {
    let summary: StatusSummary
    let size: WidgetFamily?
    var refreshAvailable = false
    @Environment(\.widgetFamily) private var widgetSize
    private var family: WidgetFamily { size ?? widgetSize }
    private var small: Bool { family == .systemSmall }
    private var wide: Bool { family == .systemExtraLarge }
    private var large: Bool { family == .systemLarge || wide }
    private var rowCount: Int { wide ? 10 : large ? 5 : 3 }
    private var folder: Bool { summary.target.folder }
    private var first: StatusRow? { summary.rows.first }
    private var state: Presence { first?.presence ?? .unknown }
    private var latest: Date? { summary.rows.compactMap { $0.reading?.checked }.max() }

    var body: some View {
        VStack(alignment: .leading, spacing: small ? 6 : 9) {
            HStack(spacing: 6) {
                Image(systemName: summary.target.symbol).font(.callout.weight(.semibold)).foregroundStyle(Color.blue)
                Text(summary.target.title).font(.headline).lineLimit(1).minimumScaleFactor(0.72)
                Spacer(minLength: 0)
                if !small { badge }
            }
            if small { badge }
            if folder && !small {
                if large {
                    HStack(spacing: 14) {
                        number("Avg CPU", summary.average(\.cpu), .blue)
                        number("Avg RAM", summary.average(\.ramPercent), .indigo)
                        number("Avg disk", summary.average(\.diskPercent), .teal)
                    }
                    Divider()
                }
                folderRows
            }
            else if large { machineDetail }
            else if !small && !large {
                HStack(spacing: 14) {
                    number("CPU", summary.average(\.cpu), .blue)
                    number("Memory", summary.average(\.ramPercent), .indigo)
                    number("Disk", summary.average(\.diskPercent), .teal)
                }.frame(maxHeight: .infinity)
            } else {
                VStack(spacing: small ? 6 : 14) {
                    track("CPU", summary.average(\.cpu), .blue)
                    track(small ? "RAM" : "Memory", summary.average(\.ramPercent), .indigo)
                    track("Disk", summary.average(\.diskPercent), .teal)
                }.frame(maxHeight: .infinity)
            }
            footer
        }
        .font(.subheadline).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.68)
    }

    private var machineDetail: some View {
        let metrics = first?.metrics
        return VStack(spacing: 13) {
            HStack(spacing: 18) {
                ForEach([("CPU", metrics?.cpu, Color.blue), ("RAM", metrics?.ramPercent, Color.indigo),
                         ("Disk", metrics?.diskPercent, Color.teal)], id: \.0) { title, value, tint in
                    VStack(spacing: 8) {
                        ZStack {
                            Circle().stroke(Color.primary.opacity(0.09), lineWidth: 7)
                            Circle().trim(from: 0, to: (value ?? 0) / 100)
                                .stroke(tint.gradient, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text(Self.percent(value)).font(.system(.headline, design: .rounded).weight(.bold))
                        }.aspectRatio(1, contentMode: .fit).frame(maxHeight: wide ? 102 : 78)
                        Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity)
                }
            }.frame(maxHeight: .infinity)
            Divider()
            LabeledContent("Memory", value: bytes(metrics?.ram, metrics?.memory, .memory))
            LabeledContent("Storage", value: bytes(metrics?.disk, metrics?.capacity, .file))
            LabeledContent("Power", value: metrics?.power ?? "—")
            LabeledContent("Uptime", value: metrics?.uptime.map(MachineMetrics.duration) ?? "—")
        }.font(.subheadline.weight(.medium)).padding(.vertical, 4)
    }

    private func bytes(_ used: Int64?, _ total: Int64?, _ style: ByteCountFormatter.CountStyle) -> String {
        guard let used, let total else { return "—" }
        return ByteCountFormatter.string(fromByteCount: used, countStyle: style) +
            " of " + ByteCountFormatter.string(fromByteCount: total, countStyle: style)
    }

    private var badge: some View {
        HStack(spacing: 5) {
            Circle().fill(folder ? (summary.online > 0 ? Color.green : .secondary) : state.tint)
                .frame(width: 7, height: 7)
            if folder {
                Text("\(summary.online)/\(summary.rows.count) online")
            } else {
                Text(state.rawValue)
            }
        }.font(.caption.weight(.semibold))
    }

    @ViewBuilder private var folderRows: some View {
        if summary.rows.isEmpty {
            Text("Empty folder").foregroundStyle(.secondary).frame(maxHeight: .infinity)
        } else {
            let count = min(rowCount, summary.rows.count)
            let twoColumns = wide && count > 5
            VStack(spacing: 0) {
                ForEach(0..<(twoColumns ? (count + 1) / 2 : count), id: \.self) { n in
                    if twoColumns {
                        HStack(spacing: 22) {
                            folderEntry(summary.rows[n * 2]).frame(maxWidth: .infinity)
                            if n * 2 + 1 < count {
                                folderEntry(summary.rows[n * 2 + 1]).frame(maxWidth: .infinity)
                            } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 34) }
                        }
                    } else { folderEntry(summary.rows[n]) }
                }
            }.frame(maxHeight: .infinity, alignment: .top)
        }
    }

    @ViewBuilder private func folderEntry(_ row: StatusRow) -> some View {
        if size == nil {
            Link(destination: row.target.link) { folderLine(row) }.buttonStyle(.plain)
        } else { folderLine(row) }
    }

    private func folderLine(_ row: StatusRow) -> some View {
        HStack(spacing: 7) {
            Circle().fill(row.presence.tint).frame(width: 6, height: 6)
            Text(row.target.title).font(.subheadline.weight(.medium))
            Spacer(minLength: 2)
            if let stats = row.metrics {
                Text("CPU " + Self.percent(stats.cpu)).foregroundStyle(.blue)
                Text("RAM " + Self.percent(stats.ramPercent)).foregroundStyle(.indigo)
                if wide && summary.rows.count <= 5 {
                    Text("Disk " + Self.percent(stats.diskPercent)).foregroundStyle(.teal)
                    Text(stats.power == "Unavailable" ? "—" : stats.power)
                        .foregroundStyle(.secondary).frame(width: 122, alignment: .trailing)
                }
            } else { Text(row.presence.rawValue).foregroundStyle(.secondary) }
        }.font(.caption.weight(.medium)).frame(maxHeight: large ? 34 : 26)
            .contentShape(Rectangle())
    }

    private var footer: some View {
        HStack(spacing: 4) {
            if folder && !small {
                Text("\(summary.offline) offline · \(summary.pending) unknown")
                if summary.rows.count > rowCount {
                    Text("· +\(summary.rows.count - rowCount) more")
                }
            } else if folder && summary.measured > 0 {
                Text("Avg · \(summary.measured) reporting")
            } else {
                if !small, !large, let stats = first?.metrics, stats.power != "Unavailable" {
                    Image(systemName: "bolt.fill")
                    Text(stats.power)
                    Spacer(minLength: 3)
                }
                if let date = first?.metrics == nil ? latest : first?.reading?.sampled {
                    Image(systemName: "clock")
                    Text(date, style: .time)
                } else { Text("No readings yet") }
            }
            if refreshAvailable && !small {
                if folder || large { Spacer(minLength: 1) }
                Button(intent: RefreshFleet()) {
                    Image(systemName: "arrow.clockwise").frame(width: 28, height: 20)
                }.buttonStyle(.plain).accessibilityLabel("Refresh status")
            }
        }.foregroundStyle(.secondary).font(.caption2.weight(.medium))
    }

    private func number(_ title: String, _ value: Double?, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(Self.percent(value)).font(.system(.title2, design: .rounded).weight(.semibold))
            MetricTrack(value: value, tint: tint)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func track(_ title: String, _ value: Double?, _ tint: Color) -> some View {
        HStack(spacing: small ? 4 : 10) {
            Text(title).frame(width: small ? 30 : 65, alignment: .leading)
            MetricTrack(value: value, tint: tint)
            Text(Self.percent(value)).frame(width: small ? 32 : 48, alignment: .trailing)
        }.font(small ? .caption2.weight(.medium) : .body.weight(.medium))
    }

    static func percent(_ number: Double?) -> String { number.map { "\(Int($0.rounded()))%" } ?? "—" }
}

extension StatusSummary {
    static func example(folder: Bool) -> Self {
        let devices = ["Mac Studio", "MacBook Pro", "Mac mini"].map {
            StatusTarget(id: UUID(), title: $0, symbol: "desktopcomputer")
        }
        let group = StatusTarget(id: UUID(), title: "Macs", symbol: "folder.fill", members: devices.map(\.id))
        var catalog = StatusCatalog(targets: devices)
        let now = Date()
        for (index, device) in devices.enumerated() {
            let values = MachineMetrics(cpu: index == 0 ? 21 : 58, ram: 24 << 30, memory: 64 << 30,
                                        disk: 375_000_000_000, capacity: 1_000_000_000_000, source: "AC", uptime: 256500)
            catalog.readings[device.id.uuidString] = .init(checked: now, responds: index != 2, sampled: now, metrics: values)
        }
        return .init(target: folder ? group : devices[0], catalog: catalog, feed: nil, date: now)
    }
}
