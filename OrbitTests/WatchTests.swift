import XCTest
@testable import Orbit

@MainActor final class WatchTests: XCTestCase {
    func testWatchExportFiltersProfileData() throws {
        let center = StatusCenter(persistent: false)
        let mac = Mac(name: "Studio", local: "lab.example", tailscale: "studio.ts.example", username: "demo-user")
        let hidden = Mac(name: "desk.example", local: "desk.example")
        let group = DeviceFolder(name: "Workshop", members: [mac.id])
        center.update(macs: [mac, hidden], folders: [group], enabled: true)
        let now = Date()
        let metrics = MachineMetrics(cpu: 56.2, ram: 3000, memory: 7000, disk: 120, capacity: 512,
                                     battery: 85, source: "AC", uptime: 43200)
        center.record(metrics, for: mac, date: now)
        let snapshot = WatchSnapshot(catalog: center.catalog, feed: nil, created: now)
        let serialized = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
        for value in [mac.local, mac.tailscale, mac.username, hidden.local, "collector", "password", "sshPort", "screenPort"] {
            XCTAssertFalse(serialized.contains(value))
        }
        let restored = try WatchSnapshot.decode(snapshot.encoded())
        XCTAssertEqual(restored.devices.map(\.name), ["Studio", "Desktop"])
        XCTAssertEqual(restored.devices.first?.folder, "Workshop")
        XCTAssertEqual(restored.devices.first?.reading?.current(at: now.addingTimeInterval(1)), metrics)
        XCTAssertNil(restored.devices.first?.reading?.current(at: now.addingTimeInterval(181)))
        XCTAssertNil(restored.devices.last?.reading)
    }

    func testHundredsOfDevicesStayInOrder() throws {
        let now = Date()
        var devices = [WatchDevice]()
        for index in 0..<500 {
            let metrics = MachineMetrics(cpu: Double(index % 100), ram: 65_536 * Int64(index), memory: 1 << 36,
                                         disk: 650_000, capacity: 1 << 40, source: "AC", uptime: Int64(6000 + index))
            let reading = StatusReading(checked: now, responds: true, sampled: now, metrics: metrics)
            devices.append(WatchDevice(id: UUID(), name: "Studio \(index)", symbol: "macstudio", folder: "Lab", reading: reading))
        }
        let snapshot = WatchSnapshot(created: now, enabled: true, devices: devices)
        let data = try snapshot.encoded()
        XCTAssertLessThan(data.count, WatchSnapshot.contextLimit)
        XCTAssertEqual(try WatchSnapshot.decode(data).devices.map(\.id), devices.map(\.id))
        XCTAssertThrowsError(try WatchSnapshot.decode(data.dropLast(24)))
        XCTAssertThrowsError(try WatchSnapshot.decode(Data([1, 255, 255, 255, 255, 0])))
        XCTAssertThrowsError(try WatchSnapshot.decode(Data([3, 0, 0, 0, 1, 0])))
        let disabled = WatchSnapshot(created: now, enabled: false, devices: [])
        XCTAssertFalse(try WatchSnapshot.decode(disabled.encoded()).enabled)
        let invalid = WatchSnapshot(created: now, enabled: false, devices: devices)
        XCTAssertThrowsError(try WatchSnapshot.decode(invalid.encoded()))
    }
}
