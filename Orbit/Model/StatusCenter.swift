import Foundation
import Observation
import WidgetKit

@MainActor @Observable
final class StatusCenter {
    static let shared = StatusCenter()
    private(set) var catalog = StatusCatalog()
    private(set) var feed: FleetSnapshot?
    private(set) var collector: Collector?
    private(set) var warning: String?
    private(set) var storageWarning: String?
    private(set) var enabled = true
    @ObservationIgnored private var profiles = [UUID: Mac]()
    @ObservationIgnored private var publishing: Task<Void, Never>?
    @ObservationIgnored private var lastPublication = Date.distantPast
    @ObservationIgnored private var querying = Set<UUID>()
    @ObservationIgnored private var probes = 0
    @ObservationIgnored private var nextProbe = Date.distantPast
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var follower: Task<Void, Never>?
    @ObservationIgnored private var subscribers = Set<UUID>()
    @ObservationIgnored private var followingID: UUID?
    @ObservationIgnored private let persistent: Bool

    init(persistent: Bool = true) {
        self.persistent = persistent && !ProcessInfo.processInfo.arguments.contains("-orbit-ui-test")
    }

    func update(macs: [Mac], folders: [DeviceFolder], enabled: Bool) {
        if !loaded && persistent {
            catalog = StatusStorage.load(.directory, as: StatusCatalog.self) ?? StatusCatalog()
            collector = StatusStorage.load(.collector, as: Collector.self)
            loaded = true
        }
        if persistent, let current = collector,
           let cache = StatusStorage.load(.feed, as: FleetSnapshot.self), cache.collector == current.id,
           cache.received > (feed?.received ?? .distantPast) { feed = cache }
        self.enabled = enabled
        let previous = profiles
        profiles = Dictionary(macs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        catalog.readings = catalog.readings.filter { key, _ in
            guard let id = UUID(uuidString: key), let mac = profiles[id] else { return false }
            return previous[id]?.sameLoginSettings(as: mac) ?? true
        }
        let devices = macs.map { mac in
            let address = mac.routes().contains { mac.address($0).caseInsensitiveCompare(mac.name) == .orderedSame }
            let title = address || mac.name.isEmpty ? mac.hardware.title : String(mac.name.prefix(80))
            return StatusTarget(id: mac.id, title: title, symbol: mac.hardware.symbol)
        }
        let groups = folders.map {
            StatusTarget(id: $0.id, title: $0.name, symbol: "folder.fill", members: $0.members.sorted { $0.uuidString < $1.uuidString })
        }
        catalog.targets = groups + devices
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-orbit-board-fixture") {
            let demo = WatchSnapshot.fixture.devices
            for (index, mac) in macs.enumerated() {
                let device = demo.first { $0.name == mac.name } ?? demo[index % demo.count]
                var reading = device.reading
                if !mac.hardware.isSpark { reading?.metrics?.gpu = nil }
                if mac.hardware != .macBookPro && mac.hardware != .macBookAir {
                    reading?.metrics?.battery = nil
                    reading?.metrics?.source = "AC"
                }
                catalog.readings[mac.id.uuidString] = reading
            }
            WatchBridge.shared.publish()
        }
        #endif
        if !enabled {
            publishing?.cancel()
            publishing = nil
            if persistent {
                do {
                    try StatusStorage.remove(.directory)
                    try forgetCollector()
                    storageWarning = nil
                } catch { storageWarning = error.localizedDescription }
                WidgetCenter.shared.reloadTimelines(ofKind: "OrbitStatus")
                WatchBridge.shared.publish()
            }
        } else { publish(immediately: true) }
    }

    func reading(_ id: UUID, at date: Date = .now) -> StatusReading? {
        catalog.reading(id, feed: feed, at: date)
    }

    func record(_ values: MachineMetrics, for mac: Mac, date: Date = .now) {
        guard profiles[mac.id]?.sameLoginSettings(as: mac) == true, values.valid else { return }
        let key = mac.id.uuidString
        let first = catalog.readings[key]?.metrics == nil
        catalog.readings[key] = StatusReading(checked: date, responds: true, sampled: date, metrics: values)
        publish(immediately: first)
    }

    func mark(_ mac: Mac, responding: Bool, date: Date = .now) {
        guard profiles[mac.id]?.sameLoginSettings(as: mac) == true else { return }
        let key = mac.id.uuidString
        var result = catalog.readings[key] ?? StatusReading(checked: date, responds: responding)
        result.mark(responding, at: date)
        catalog.readings[key] = result
        publish()
    }

    func monitor(_ mac: Mac) async {
        guard querying.insert(mac.id).inserted else { return }
        defer { querying.remove(mac.id) }
        while !Task.isCancelled {
            let heartbeat = feed?.devices[mac.id.uuidString] != nil && warning == nil
            let recent = reading(mac.id).map { Date().timeIntervalSince($0.checked) < 60 } ?? false
            if !heartbeat && !recent {
                while nextProbe > Date() || probes >= 4 {
                    do { try await Task.sleep(for: .milliseconds(Int.random(in: 230...470))) } catch { return }
                }
                guard !Task.isCancelled else { return }
                nextProbe = Date().addingTimeInterval(0.3)
                let start = Date()
                probes += 1
                let answer = await DeviceReachability.canReach(mac)
                probes -= 1
                guard !Task.isCancelled else { return }
                mark(mac, responding: answer, date: start)
            }
            do { try await Task.sleep(for: .seconds(62)) } catch { return }
        }
    }

    func configure(_ configuration: Collector) async throws {
        let sample = try await configuration.fetch()
        try Task.checkCancellation()
        guard enabled else { throw CancellationError() }
        try StatusStorage.save(configuration, to: .collector)
        collector = configuration
        feed = sample
        warning = nil
        publish(immediately: true)
    }

    func forgetCollector() throws {
        try StatusStorage.remove(.collector)
        collector = nil
        feed = nil
        warning = nil
        try StatusStorage.remove(.feed)
        publish(immediately: true)
    }

    func setWindow(_ id: UUID, active: Bool) {
        if active { subscribers.insert(id) }
        else { subscribers.remove(id) }
        guard !subscribers.isEmpty, enabled, let connection = collector else {
            follower?.cancel()
            follower = nil
            followingID = nil
            return
        }
        if followingID != connection.id {
            follower?.cancel()
            followingID = connection.id
            follower = Task { await self.listen(to: connection) }
        }
    }

    private func listen(to connection: Collector) async {
        var delay = 5
        var last: FleetSnapshot?
        while !Task.isCancelled {
            do {
                let update = try await connection.fetch(after: last)
                guard !Task.isCancelled, collector?.id == connection.id else { return }
                JobInbox.shared.acceptReported(update.events?.filter { profiles[$0.host] != nil } ?? [])
                feed = update
                last = update
                warning = nil
                publish()
                delay = 5
                try await Task.sleep(for: .seconds(5))
            } catch {
                guard !Task.isCancelled, collector?.id == connection.id else { return }
                warning = "Collector unavailable. Showing the last confirmed readings."
                delay = min(120, delay * 2)
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            }
        }
    }

    private func publish(immediately: Bool = false) {
        guard enabled, persistent else { return }
        if immediately { publishing?.cancel(); publishing = nil }
        guard publishing == nil else { return }
        if !immediately {
            let delay = max(1, 30 - Date().timeIntervalSince(lastPublication))
            publishing = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                self?.publishing = nil
                self?.publish(immediately: true)
            }
            return
        }
        do {
            try StatusStorage.save(catalog, to: .directory)
            if let feed { try StatusStorage.save(feed, to: .feed) }
            lastPublication = Date()
            storageWarning = nil
            WidgetCenter.shared.reloadTimelines(ofKind: "OrbitStatus")
            WatchBridge.shared.publish()
        } catch { storageWarning = error.localizedDescription }
    }

    func flush() {
        if publishing != nil { publish(immediately: true) }
    }
}
