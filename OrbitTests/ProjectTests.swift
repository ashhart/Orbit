import XCTest
import UIKit
import HarborBridge
import rootshellVNC
@testable import Orbit

extension LoopbackTests {
    func testSplitWorkspaceReattachesAfterBackground() async throws {
        try fixture()
        let host = mac
        let book = WorkspaceBook(macID: host.id)
        let session = Session(Launch(mac: host, service: .desktop, only: .local, panel: .terminal))
        defer { session.close(); book.clear(); try? Vault.remove(host.pinID) }
        try await beginScreen(session, screenPassword: password)
        try await until("Missing workspace tools") {
            session.desktopChanged()
            return session.project.terminal?.workspaces?.inventory != nil
        }
        let terminal = try XCTUnwrap(session.project.terminal)
        let board = try XCTUnwrap(terminal.workspaces)
        board.create(name: "Example", kind: .agent, plan: try AgentLaunch(surface: .ternPlain))
        try await until("Missing agent") { board.attached && board.chat != nil }
        let record = try XCTUnwrap(board.selection)
        let chat = try XCTUnwrap(board.chat)
        chat.connect(terminal.ssh)
        try await until("No conversation") { chat.online }
        chat.draft = "Unsent work"
        session.lockForBackground()
        XCTAssertNil(session.ssh)
        XCTAssertNil(session.project.terminal)
        XCTAssertTrue(terminal.closed)
        session.requiresUnlock = false
        session.resume()
        try await until("No resumed workspace") {
            session.desktopChanged()
            return session.project.terminal?.workspaces?.attached == true
        }
        let next = try XCTUnwrap(session.project.terminal)
        let nextBoard = try XCTUnwrap(next.workspaces)
        XCTAssertEqual(nextBoard.selection?.id, record.id)
        XCTAssertEqual(try book.all().map(\.id), [record.id])
        let resumed = try XCTUnwrap(nextBoard.chat)
        resumed.connect(next.ssh)
        try await until("Chat did not resume") { resumed.online }
        XCTAssertEqual(resumed.draft, "Unsent work")
    }

    func testProjectTunnelAndContinuation() async throws {
        try fixture()
        let host = mac
        let book = WorkspaceBook(macID: host.id)
        let session = Session(Launch(mac: host, service: .desktop, only: .local, panel: .terminal))
        defer { session.close(); book.clear(); try? Vault.remove(host.pinID); JobInbox.shared.remove(host.id) }
        try await beginScreen(session, screenPassword: password)
        try await until("No desktop") {
            session.desktopChanged()
            return session.project.terminal?.workspaces?.inventory != nil
        }
        let client = try XCTUnwrap(session.desktop)
        let terminal = try XCTUnwrap(session.project.terminal)
        let board = try XCTUnwrap(terminal.workspaces)
        XCTAssertTrue(terminal.embedded)
        XCTAssertEqual(terminal.username, login)
        XCTAssertEqual(session.diagnostics.steps[.local], .ready)
        board.create(name: "Build", kind: .shell, plan: try AgentLaunch())
        try await until("No attached shell") { board.attached && terminal.console != nil }
        let original = try XCTUnwrap(board.selection)
        let bookmark = try XCTUnwrap(session.bookmark(now: Date()))
        let encoded = try JSONEncoder().encode(bookmark)
        XCTAssertEqual(SessionBookmark.read(encoded), bookmark)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains(host.local))
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains(login))
        XCTAssertNil(SessionBookmark.read(encoded, now: .now.addingTimeInterval(650)))
        var different = host
        different.username = "different"
        XCTAssertNil(bookmark.resolve([different]))
        XCTAssertNil(bookmark.resolve([host, host]))
        let launch = try XCTUnwrap(bookmark.resolve([host]))
        XCTAssertEqual(launch.panel, .terminal)
        XCTAssertEqual(launch.continuation?.workspace?.id, original.id)
        session.project.select(.files, in: session)
        try await until("Files unavailable in split view") { session.project.files?.files?.items.contains { $0.name == "Projects" } == true }
        session.project.select(.activity, in: session)
        XCTAssertTrue(board.attached)
        let connection = try XCTUnwrap(session.ssh)
        let sample = try await connection.metrics()
        XCTAssertEqual(sample.cpu, 24.5)
        let profile = try await connection.shortcutProfile()
        XCTAssertEqual(profile, .xcode)
        session.project.select(.terminal, in: session)
        let image = try XCTUnwrap(client.currentImage)
        let jpg = try XCTUnwrap(UIImage(cgImage: image).jpegData(compressionQuality: 0.85))
        let request = AgentInput(image: jpg, instructions: "Summarize this fixture")
        board.create(name: "Review", kind: .agent, plan: try AgentLaunch(surface: .ternPlain), track: true, request: request)
        try await until("Review workspace did not launch") { board.selection?.kind == .agent && board.attached }
        let agent = try XCTUnwrap(board.selection)
        let files = try await XCTUnwrap(terminal.ssh).fileChannel()
        defer { files.close() }
        let folder = try RemoteItem.child(AgentInput.folder(agent.id), of: try await files.resolve("."))
        let names = try await files.list(folder).map(\.name)
        XCTAssertEqual(Set(names), ["request.md", "screen.jpg", "events.mjs"])
        session.project.switchProject(original)
        try await until("Couldn’t switch back") { board.selection?.id == original.id && board.attached }
        session.project.hide()
        XCTAssertNil(session.project.tab)
        session.project.stop()
        let nextImage = client.currentImage
        client.sendPointerEvent(buttonMask: 1, x: 44, y: 32)
        client.sendPointerEvent(buttonMask: 0, x: 44, y: 32)
        try await until("Workspace closed the desktop") { client.currentImage !== nextImage }
        var paired = host
        paired.id = UUID()
        try Vault.write(XCTUnwrap(Vault.read(host.pinID)), to: paired.pinID)
        let destination = WorkspaceBook(macID: paired.id)
        defer { destination.clear(); try? Vault.remove(paired.pinID) }
        let second = Session(try XCTUnwrap(bookmark.resolve([paired])))
        defer { second.close() }
        await second.prepare()
        second.submit(username: login, password: password, remember: false)
        second.submit(username: "", password: password, remember: false)
        try await until("Couldn’t reattach the existing workspace") {
            second.desktopChanged()
            return second.project.terminal?.workspaces?.selection?.id == original.id &&
                second.project.terminal?.workspaces?.attached == true
        }
        XCTAssertEqual(try book.all().count, 2)
        XCTAssertEqual(try destination.all().map(\.id), [original.id])
    }
}

extension OrbitTests {
    func testEventsStayScopedAndOrdered() throws {
        let id = UUID()
        let project = UUID()
        let current = JobEvent(host: id, job: project, id: UUID(), phase: .waiting, time: Date().timeIntervalSince1970)
        let first = JobEvent(host: id, job: project, id: UUID(), phase: .running, time: current.time - 2)
        let inbox = JobInbox.shared
        defer { inbox.remove(id) }
        inbox.receive(current, on: UUID(), notify: false)
        XCTAssertNil(inbox.latest(on: id))
        inbox.receive(current, on: id, notify: false)
        inbox.receive(first, on: id, notify: false)
        XCTAssertEqual(inbox.latest(on: id), current)
        let target = StatusTarget(id: id, title: "Studio", symbol: "macstudio")
        let outgoing = WatchSnapshot(catalog: StatusCatalog(targets: [target]), feed: nil, created: Date())
        let roundTrip = try WatchSnapshot.decode(outgoing.encoded())
        XCTAssertEqual(roundTrip.devices.first?.job, current)
        let data = try JSONEncoder().encode(current)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Studio"))
    }

    func testProjectGeometryAndTrace() {
        for size in [CGSize(width: 375,height: 667), CGSize(width: 951,height: 669), CGSize(width: 1194,height: 834),
                     CGSize(width: 820,height: 354), CGSize(width: 375,height: 268)] {
            let layout = SessionPanes(size: size, division: nil)
            XCTAssertEqual(layout.workspace(false, aspect: 16 / 9), layout)
            let split = layout.workspace(true, aspect: 16 / 9)
            XCTAssertGreaterThan(split.primary.height, 0)
            XCTAssertFalse(split.primary.intersects(split.controls!))
            XCTAssertEqual(split.primary.union(split.controls!), CGRect(origin: .zero, size: size))
        }
        let half = SessionPanes(size: .init(width: 951,height: 669), division: .init(x:455,y:0,width:41,height:669))
        XCTAssertEqual(half.workspace(true, aspect: 1.7), half)
        var report = ConnectionReport()
        report.advance(.login, on: .local)
        report.advance(.network, on: .local)
        report.fail(on: .local)
        report.advance(.ready, on: .tailscale)
        XCTAssertEqual(report.steps[.local], .login)
        XCTAssertEqual(report.failures, [.local])
        XCTAssertEqual(report.steps[.tailscale], .ready)
    }
}
