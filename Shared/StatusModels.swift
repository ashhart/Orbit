import Foundation

struct StatusTarget: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let title: String
    let symbol: String
    var members: [UUID]?
    var folder: Bool { members != nil }
    var link: URL { URL(string: "orbit://\(folder ? "folder" : "status")/\(id.uuidString)")! }
}

enum StatusLink: Equatable {
    case device(UUID), folder(UUID), settings

    init?(_ url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.scheme == "orbit",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.query == nil, parts.fragment == nil else { return nil }
        if parts.host == "status" && parts.path == "/settings" { self = .settings; return }
        guard parts.path.hasPrefix("/"), let id = UUID(uuidString: String(parts.path.dropFirst())) else { return nil }
        switch parts.host {
        case "status": self = .device(id)
        case "folder": self = .folder(id)
        default: return nil
        }
    }
}

struct StatusCatalog: Codable, Sendable {
    var targets = [StatusTarget]()
    var readings = [String: StatusReading]()

    func devices(in target: StatusTarget) -> [StatusTarget] {
        guard let members = target.members else { return [target] }
        let ids = Set(members)
        return targets.filter { !$0.folder && ids.contains($0.id) }
    }

    func reading(_ id: UUID, feed: FleetSnapshot?, at date: Date) -> StatusReading? {
        let key = id.uuidString
        guard let remote = feed?.reading(id, at: date) else { return readings[key] }
        guard let local = readings[key] else { return remote }
        var result = local.checked > remote.checked ? local : remote
        if result.responds {
            let sample = (local.sampled ?? .distantPast) > (remote.sampled ?? .distantPast) ? local : remote
            if let values = sample.current(at: date) {
                result.metrics = values
                result.sampled = sample.sampled
            }
        }
        return result
    }
}

struct StatusRow: Identifiable, Sendable {
    let target: StatusTarget
    let reading: StatusReading?
    let date: Date
    var id: UUID { target.id }
    var presence: Presence { reading?.presence(at: date) ?? .unknown }
    var metrics: MachineMetrics? { reading?.current(at: date) }
}

struct StatusSummary: Sendable {
    let target: StatusTarget
    let rows: [StatusRow]
    var online: Int { rows.filter { $0.presence == .online }.count }
    var offline: Int { rows.filter { $0.presence == .offline }.count }
    var pending: Int { rows.count - online - offline }
    var measured: Int { rows.filter { $0.metrics != nil }.count }

    init(target: StatusTarget, catalog: StatusCatalog, feed: FleetSnapshot?, date: Date) {
        self.target = target
        rows = catalog.devices(in: target).map {
            StatusRow(target: $0, reading: catalog.reading($0.id, feed: feed, at: date), date: date)
        }
    }

    func average(_ key: KeyPath<MachineMetrics, Double?>) -> Double? {
        let values = rows.compactMap { $0.metrics?[keyPath: key] }
        return values.isEmpty ? nil : values.reduce(0,+) / Double(values.count)
    }
}
