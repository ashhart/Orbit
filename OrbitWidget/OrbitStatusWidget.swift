import AppIntents
import WidgetKit
import SwiftUI

struct MonitoredItem: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Computer or folder"
    static var defaultQuery = MonitorQuery()
    let id: UUID
    let name: String
    let symbol: String
    let folder: Bool

    init(_ target: StatusTarget) {
        id = target.id
        name = target.title
        symbol = target.symbol
        folder = target.folder
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: folder ? "Folder" : "Computer", image: .init(systemName: symbol))
    }
}

struct MonitorQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [MonitoredItem] {
        let all = try await suggestedEntities()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    func entities(matching string: String) async throws -> [MonitoredItem] {
        try await suggestedEntities().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [MonitoredItem] {
        let directory = StatusStorage.load(.directory, as: StatusCatalog.self)
        return directory?.targets.map(MonitoredItem.init) ?? []
    }
}

struct StatusConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Device Status"
    static var description = IntentDescription("Choose a computer or folder from Orbit.")
    @Parameter(title: "Computer or folder") var target: MonitoredItem?
}

struct StatusEntry: TimelineEntry {
    let date: Date
    let summary: StatusSummary?
    var unavailable = false
    var refreshAvailable = false
}

struct StatusProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> StatusEntry {
        StatusEntry(date: .now, summary: .example(folder: context.family != .systemSmall))
    }

    func snapshot(for configuration: StatusConfiguration, in context: Context) async -> StatusEntry {
        if context.isPreview && configuration.target == nil { return placeholder(in: context) }
        return entries(configuration, refresh: false).first!
    }

    func timeline(for configuration: StatusConfiguration, in context: Context) async -> Timeline<StatusEntry> {
        var feed: FleetSnapshot?
        if let id = configuration.target?.id,
           StatusStorage.load(.directory, as: StatusCatalog.self)?.targets.contains(where: { $0.id == id }) == true {
            feed = await WidgetFeed.shared.latest()
        }
        let items = entries(configuration, refresh: true, feed: feed)
        let when = Date.now.addingTimeInterval(feed == nil ? 1800 : 900)
        return Timeline(entries: items, policy: .after(when))
    }

    private func entries(_ configuration: StatusConfiguration, refresh: Bool, feed: FleetSnapshot? = nil) -> [StatusEntry] {
        guard let id = configuration.target?.id, let catalog = StatusStorage.load(.directory, as: StatusCatalog.self),
              let item = catalog.targets.first(where: { $0.id == id }) else {
            return [StatusEntry(date: .now, summary: nil, unavailable: configuration.target != nil)]
        }
        var snapshot = feed
        if !refresh, let collector = StatusStorage.load(.collector, as: Collector.self),
           let last = StatusStorage.load(.feed, as: FleetSnapshot.self), last.collector == collector.id {
            snapshot = last
        }
        let now = Date()
        let summary = StatusSummary(target: item, catalog: catalog, feed: snapshot, date: now)
        let dates = summary.rows.flatMap { [$0.reading?.checked, $0.reading?.sampled] }
            .compactMap { $0?.addingTimeInterval(StatusReading.lifetime) }.filter { $0 > now }
        var changes = [now]
        if let first = dates.min() { changes.append(first) }
        if let last = dates.max(), last.timeIntervalSince(changes.last!) > 1 { changes.append(last) }
        let canRefresh = StatusStorage.load(.collector, as: Collector.self) != nil
        return changes.map { StatusEntry(date: $0, summary: StatusSummary(target: item, catalog: catalog, feed: snapshot, date: $0),
                                         refreshAvailable: canRefresh) }
    }
}

struct OrbitStatusWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "OrbitStatus", intent: StatusConfiguration.self, provider: StatusProvider()) { entry in
            Group {
                if let summary = entry.summary {
                    MonitorFace(summary: summary, size: nil, refreshAvailable: entry.refreshAvailable)
                        .widgetURL(summary.target.link)
                        .privacySensitive()
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "waveform.path.ecg").font(.title2).foregroundStyle(.cyan)
                        Text(entry.unavailable ? "Open Orbit" : "Choose a device").font(.headline)
                        Text(entry.unavailable ? "Unlock Orbit or choose a saved item." : "Touch and hold, then edit this widget.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .widgetURL(URL(string: "orbit://status/settings"))
                }
            }
            .containerBackground(for: .widget) { MonitorBackdrop() }
        }
        .configurationDisplayName("Device Status")
        .description("See which computers are online and how much CPU, memory and disk space they use.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}
