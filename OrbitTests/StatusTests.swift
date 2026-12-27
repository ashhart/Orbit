import XCTest
import WidgetKit
import SwiftUI
@testable import Orbit

@MainActor final class StatusTests: XCTestCase {
    private let sample = MachineMetrics(cpu: 50, ram: 1000, memory: 2000, disk: 250, capacity: 1000)
    private let clock = Date(timeIntervalSince1970: 1_700_000_000)

    func testCollectorAndExpiredMeasurements() throws {
        let host = UUID()
        let other = UUID()
        let server = UUID()
        let full = Data("""
            {"cursor":"one","complete":true,"reports":{"\(host.uuidString)":{"age":45,"values":{"cpu":26.5,"ram":7,"memory":8}},
            "\(other.uuidString)":{"age":200,"values":{"cpu":89}}}}
            """.utf8)
        let initial = try FleetSnapshot.decode(full, id: server, previous: nil, date: clock)
        let active = try XCTUnwrap(initial.reading(host, at: clock))
        XCTAssertEqual(active.current(at: clock)?.ramPercent, 87.5)
        let probed = StatusReading(checked: clock, responds: true)
        let local = StatusCatalog(readings: [host.uuidString: probed])
        XCTAssertEqual(local.reading(host, feed: initial, at: clock)?.current(at: clock)?.cpu, 26.5)
        XCTAssertEqual(active.presence(at: clock.addingTimeInterval(135)), .stale)
        XCTAssertNil(active.current(at: clock.addingTimeInterval(135)))
        XCTAssertEqual(initial.reading(other, at: clock)?.presence(at: clock), .offline)
        let delta = Data(#"{"cursor":"two","complete":false,"reports":{}}"#.utf8)
        let later = clock.addingTimeInterval(162)
        let next = try FleetSnapshot.decode(delta, id: server, previous: initial, date: later)
        XCTAssertEqual(next.reading(host, at: later)?.presence(at: later), .offline)
        XCTAssertNil(next.reading(host, at: later)?.current(at: later))
        XCTAssertThrowsError(try FleetSnapshot.decode(delta, id: UUID(), previous: initial, date: later))
    }

    func testRejectBadDataAndUnsafeAddresses() throws {
        let key = UUID().uuidString
        for base in ["http://server.example", "https://a@localhost/", "https://server.example/?x=1", "file:///tmp"] {
            XCTAssertThrowsError(try Collector(address: base, key: key))
        }
        XCTAssertNoThrow(try Collector(address: "https://server.example", key: key))
        XCTAssertFalse(MachineMetrics(cpu: 200).valid)
        XCTAssertFalse(MachineMetrics(cpu: -1).valid)
        XCTAssertFalse(MachineMetrics(cpu: .nan).valid)
        XCTAssertFalse(MachineMetrics(ram: 5, memory: 4).valid)
        XCTAssertFalse(MachineMetrics(disk: 0, capacity: 0).valid)
        XCTAssertFalse(MachineMetrics(cpu: 2, source: "not a power source").valid)
        XCTAssertEqual(sample.power, "Unavailable")
    }

    func testTargetLinksAndCatalogPrivacy() throws {
        let center = StatusCenter(persistent: false)
        var device = Mac(name: "Studio", local: "fixture.example", username: "fixture-account")
        let folder = DeviceFolder(name: "Lab", members: [device.id])
        center.update(macs: [device], folders: [folder], enabled: true)
        center.record(sample, for: device, date: clock)
        let group = try XCTUnwrap(center.catalog.targets.first)
        let target = try XCTUnwrap(center.catalog.targets.last)
        XCTAssertEqual(StatusLink(group.link), .folder(folder.id))
        XCTAssertEqual(StatusLink(target.link), .device(device.id))
        XCTAssertNil(QuickConnect(url: target.link))
        XCTAssertNil(StatusLink(URL(string: target.link.absoluteString + "?connect=ssh")!))
        XCTAssertNil(StatusLink(URL(string: "orbit://folder/not-a-uuid")!))
        let json = String(decoding: try JSONEncoder().encode(center.catalog), as: UTF8.self)
        for token in [device.local, device.username, "sshPort", "password", "screenLogin", "tailscale"] {
            XCTAssertFalse(json.contains(token))
        }
        device.name = "Lab Mac"
        center.update(macs: [device], folders: [folder], enabled: true)
        XCTAssertEqual(center.catalog.targets.last?.title, device.name)
        XCTAssertEqual(center.reading(device.id, at: clock)?.metrics, sample)
        center.update(macs: [], folders: [], enabled: true)
        center.record(sample, for: device)
        XCTAssertNil(center.reading(device.id))
        XCTAssertTrue(center.catalog.targets.isEmpty)
        device.name = device.local
        center.update(macs: [device], folders: [], enabled: true)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(center.catalog), as: UTF8.self).contains(device.local))
    }

    func testFreshProbeDoesNotRenewOldUsage() throws {
        var item = StatusReading(checked: clock, responds: true, sampled: clock, metrics: sample)
        let now = clock.addingTimeInterval(190)
        item.mark(true, at: now)
        XCTAssertEqual(item.presence(at: now), .online)
        XCTAssertNil(item.current(at: now))
        item.mark(false, at: clock)
        XCTAssertEqual(item.presence(at: now), .online)
        item.mark(false, at: now)
        XCTAssertNil(item.metrics)
    }

    func testLargeFolderAndSharedStore() throws {
        let hosts = (0..<500).map { Mac(name: "Lab \($0)", local: "fixture-\($0).example") }
        let folder = DeviceFolder(name: "Lab", members: Set(hosts.map(\.id)))
        let center = StatusCenter(persistent: false)
        center.update(macs: hosts, folders: [folder], enabled: true)
        for (index, mac) in hosts.enumerated() {
            if index < 250 { center.record(sample, for: mac, date: clock) }
            else if index < 480 { center.mark(mac, responding: false, date: clock) }
        }
        let catalog = center.catalog
        let result = StatusSummary(target: catalog.targets[0], catalog: catalog, feed: nil, date: clock)
        XCTAssertEqual(result.online, 250)
        XCTAssertEqual(result.offline, 230)
        XCTAssertEqual(result.pending, 20)
        XCTAssertEqual(result.average(\.cpu), 50)
        #if DEBUG
        defer { try? StatusStorage.remove(.testDirectory) }
        try StatusStorage.save(catalog, to: .testDirectory)
        let read = try XCTUnwrap(StatusStorage.load(.testDirectory, as: StatusCatalog.self))
        XCTAssertEqual(read.targets, catalog.targets)
        XCTAssertEqual(read.readings, catalog.readings)
        #endif
    }

    func testWidgetFaces() throws {
        for folder in [false, true] {
            for (size, width, height) in [(WidgetFamily.systemSmall, 158, 158), (.systemMedium, 338, 158),
                                          (.systemLarge, 338, 354), (.systemExtraLarge, 720, 354)] {
                let face = MonitorFace(summary: .example(folder: folder), size: size)
                    .padding(14).frame(width: CGFloat(width), height: CGFloat(height))
                    .background { MonitorBackdrop() }.clipShape(RoundedRectangle(cornerRadius: 24))
                    .environment(\.colorScheme, .dark)
                let renderer = ImageRenderer(content: face)
                renderer.scale = 3
                let image = try XCTUnwrap(renderer.uiImage)
                XCTAssertEqual(image.size.width, CGFloat(width))
                let proof = XCTAttachment(image: image)
                proof.name = (folder ? "Group" : "Device") + String(describing: size)
                proof.lifetime = .keepAlways
                add(proof)
            }
        }
    }
}
