import Foundation

struct JobEvent: Equatable, Codable, Identifiable, Sendable {
    enum Phase: String, Codable, Sendable {
        case running, waiting, finished, stopped, passed, failed
        var title: String {
            switch self {
            case .running: "Working"
            case .waiting: "Needs input"
            case .finished: "Turn finished"
            case .stopped: "Turn stopped"
            case .passed: "Tests passed"
            case .failed: "Tests failed"
            }
        }
        var symbol: String {
            switch self {
            case .running: "waveform"
            case .waiting: "hand.raised.fill"
            case .finished, .passed: "checkmark.circle.fill"
            case .stopped, .failed: "exclamationmark.circle"
            }
        }
    }
    let host: UUID
    let job: UUID
    let id: UUID
    let phase: Phase
    let time: TimeInterval
    var date: Date { Date(timeIntervalSince1970: time) }

    func valid(for machine: UUID, now: Date = .now) -> Bool {
        host == machine && (-60...86400).contains(now.timeIntervalSince(date))
    }
}
