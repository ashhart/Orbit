import Foundation

struct MachineMetrics: Codable, Equatable, Sendable {
    var cpu: Double?
    var ram: Int64?
    var memory: Int64?
    var disk: Int64?
    var capacity: Int64?
    var battery: Int?
    var source: String?
    var watts: Double?
    var gpu: Double?
    var uptime: Int64?

    var valid: Bool {
        guard cpu != nil || ram != nil || disk != nil else { return false }
        if let cpu, !(0...100).contains(cpu) { return false }
        if let battery, !(0...100).contains(battery) { return false }
        if let source, !["Battery", "AC", "UPS"].contains(source) { return false }
        if let uptime, !(0...3_155_760_000).contains(uptime) { return false }
        for w in [watts, gpu].compactMap({ $0 }) where !(0...100_000).contains(w) { return false }
        for (value, limit) in [(ram, memory), (disk, capacity)] {
            if let value {
                guard let limit, limit > 0, (0...limit).contains(value) else { return false }
            }
        }
        return true
    }

    var ramPercent: Double? { fraction(ram, memory) }
    var diskPercent: Double? { fraction(disk, capacity) }

    private func fraction(_ used: Int64?, _ total: Int64?) -> Double? {
        guard let used, let total, total > 0 else { return nil }
        return 100 * Double(used) / Double(total)
    }

    var power: String {
        var parts = [String]()
        if let source { parts.append(source) }
        if let battery { parts.append("\(battery)%") }
        if let watts { parts.append(String(format: "%.1f W draw", watts)) }
        if let gpu { parts.append(String(format: "%.1f W GPU", gpu)) }
        return parts.isEmpty ? "Unavailable" : parts.joined(separator: " · ")
    }
}

enum Presence: String, Sendable {
    case online = "Online", offline = "Offline", stale = "Stale", unknown = "Unknown"
}

struct StatusReading: Codable, Equatable, Sendable {
    static let lifetime: TimeInterval = 180
    var checked: Date
    var responds: Bool
    var sampled: Date?
    var metrics: MachineMetrics?

    func presence(at date: Date) -> Presence {
        guard (0..<Self.lifetime).contains(date.timeIntervalSince(checked)) else { return .stale }
        return responds ? .online : .offline
    }

    func current(at date: Date) -> MachineMetrics? {
        guard presence(at: date) == .online, let sampled,
              (0..<Self.lifetime).contains(date.timeIntervalSince(sampled)) else { return nil }
        return metrics
    }

    mutating func mark(_ reachable: Bool, at date: Date) {
        guard checked <= date else { return }
        checked = date
        responds = reachable
        if !reachable { sampled = nil; metrics = nil }
    }
}

extension MachineMetrics {
    static func duration(_ seconds: Int64) -> String {
        let minutes = seconds / 60
        if minutes < 1 { return "<1 min" }
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 1440 { return "\(minutes / 60)h \(minutes % 60)m" }
        return "\(minutes / 1440)d \(minutes / 60 % 24)h"
    }
}
