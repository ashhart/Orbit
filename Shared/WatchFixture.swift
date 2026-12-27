#if DEBUG && targetEnvironment(simulator)
import Foundation

extension WatchSnapshot {
    static var fixture: Self {
        let now = Date()
        let names = ["Mac Studio", "MacBook Pro", "Mac mini", "DGX Spark"]
        let symbols = ["macstudio", "laptopcomputer", "macmini", "cpu"]
        let results = names.indices.map { i -> WatchDevice in
            let sample = MachineMetrics(cpu: [27, 56, 0, 78][i], ram: Int64([24, 16, 0, 90][i]) << 30,
                                        memory: Int64([64, 32, 32, 128][i]) << 30,
                                        disk: [415, 622, 0, 237][i] * 1_000_000_000, capacity: 1_000_000_000_000,
                                        battery: i == 1 ? 82 : nil, source: i == 1 ? "Battery" : "AC",
                                        gpu: i == 3 ? 49 : nil, uptime: 195076)
            let seen = now.addingTimeInterval(-12)
            let id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, UInt8(i+1)))
            let job = JobEvent(host: id, job: UUID(), id: UUID(), phase: .waiting, time: seen.timeIntervalSince1970)
            return WatchDevice(id: id, name: names[i], symbol: symbols[i], folder: i == 3 ? "Inference" : "Macs",
                               reading: StatusReading(checked: seen, responds: i != 2, sampled: i == 2 ? nil : seen,
                                                      metrics: i == 2 ? nil : sample), job: i == 0 ? job : nil)
        }
        return .init(created: now, enabled: true, devices: results)
    }
}
#endif
