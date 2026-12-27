import XCTest
import UIKit
import Network
import SwiftUI
import HarborBridge
import LocalAuthentication
import NIOSSH
import rootshellVNC
import CryptoKit
@testable import Orbit

extension LoopbackTests {
    private func fileSession(_ host: Mac) async throws -> Session {
        try fixture()
        let session = Session(Launch(mac: host, service: .files))
        session.submit(username: login, password: password, remember: false)
        try await until("Missing file host verification") {
            if case .verify = session.phase { return true }
            return false
        }
        XCTAssertNil(session.files)
        session.trust()
        try await until("No file browser") { session.files != nil && session.files?.busy == false }
        XCTAssertEqual(session.phase, .connected)
        XCTAssertEqual(session.route, .local)
        XCTAssertNil(session.console)
        XCTAssertNil(session.workspaces)
        XCTAssertNil(session.files?.error)
        return session
    }

    func testVerifiedDirectoryAndTools() async throws {
        try fixture()
        let target = mac
        let directory = Session(Launch(mac:target,service:.tools))
        defer { directory.close(); try? Vault.remove(target.pinID) }
        var rows = [TailnetDevice]()
        directory.directoryResponse = { rows = $0 }
        directory.submit(username:login,password:password,remember:false)
        try await until("Trust required") { if case .verify = directory.phase { return true };return false }
        XCTAssertTrue(rows.isEmpty)
        directory.trust()
        try await until("Directory request") { !rows.isEmpty }
        XCTAssertEqual(rows.count,4)
        let admin = Session(Launch(mac:target,service:.tools))
        defer { admin.close() }
        admin.submit(username:login,password:password,remember:false)
        try await until("Host action availability") { admin.tools?.status != nil }
        let tools = try XCTUnwrap(admin.tools)
        XCTAssertTrue(tools.status?.screen == true)
        XCTAssertFalse(tools.canInstall)
        let connection = try XCTUnwrap(admin.ssh)
        let reading = try await connection.metrics()
        XCTAssertEqual(reading.cpu, 24.5)
        XCTAssertEqual(reading.ramPercent, 37.5)
        XCTAssertEqual(reading.diskPercent, 31.25)
        XCTAssertEqual(reading.power, "AC · 82%")
        XCTAssertTrue(admin.ssh === connection)
        tools.launch(.finder)
        try await until("Launch acknowledgement") { tools.message != nil }
        XCTAssertNil(tools.error)
    }

    #if targetEnvironment(simulator)
    func testDisposableLinuxDesktop() async throws {
        // Only used with the explicitly selected disposable loopback test server.
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ORBIT_LINUX_QA"] == "1",
                          "This test requires the disposable Linux desktop fixture.")
        let sshPassword = try XCTUnwrap(ProcessInfo.processInfo.environment["ORBIT_LINUX_SSH_PASSWORD"])
        let screenPassword = try XCTUnwrap(ProcessInfo.processInfo.environment["ORBIT_LINUX_VNC_PASSWORD"])
        let host = Mac(name:"ZGX7",local:"127.0.0.1",username:"tester", screenLogin:.vnc,screenPort:5909,sshPort:12241)
        defer { try? Vault.remove(host.pinID) }
        let toolsSession = Session(Launch(mac:host,service:.tools))
        defer { toolsSession.close() }
        toolsSession.submit(username:"tester",password:sshPassword,remember:false)
        try await until("Linux SSH fingerprint") { if case .verify = toolsSession.phase { return true };return false }
        toolsSession.trust()
        try await until("Linux status") { toolsSession.tools?.status != nil }
        let tools = try XCTUnwrap(toolsSession.tools)
        XCTAssertTrue(tools.status?.linux == true)
        XCTAssertTrue(tools.status?.managed == true)
        XCTAssertTrue(tools.status?.screen == true)
        tools.launch(.editor)
        try await until("Launch request") { !tools.busy }
        XCTAssertNil(tools.error)
        for _ in 0..<2 {
            let screen = Session(Launch(mac:host,service:.desktop))
            defer { screen.close() }
            await screen.prepare()
            screen.submit(username:"tester",password:sshPassword,remember:false)
            screen.submit(username:"",password:screenPassword,remember:false)
            try await until("Real VNC framebuffer") { screen.desktopChanged(); return screen.phase == .connected && screen.desktop?.currentImage != nil }
            XCTAssertEqual(screen.desktop?.framebufferWidth,1920)
            XCTAssertEqual(screen.desktop?.framebufferHeight,1080)
            XCTAssertTrue(screen.tunneled)
        }
    }
    #endif

    func testFilesRoundTripAndConflict() async throws {
        let target = mac
        let session = try await fileSession(target)
        defer { session.close(); try? Vault.remove(target.pinID) }
        let browser = try XCTUnwrap(session.files)
        func idle() async throws {
            try await until("File operation stalled") { !browser.busy }
            XCTAssertNil(browser.error, browser.error ?? "")
        }
        XCTAssertTrue(browser.items.contains { $0.name == "Projects" && $0.folder })
        browser.navigate("/Projects")
        try await idle()
        let rows = browser.items.filter { ["Hello.swift", "Orbit", "Empty.txt"].contains($0.name) }
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(browser.items.first { $0.name == "Link" }?.kind, .link)
        browser.download(rows)
        try await idle()
        let batch = try XCTUnwrap(browser.prepared)
        let swiftURL = batch.directory.appendingPathComponent("Hello.swift")
        let source = try Data(contentsOf: swiftURL)
        XCTAssertTrue(String(decoding: source, as: UTF8.self).contains("Hello, Orbit!"))
        XCTAssertEqual(try Data(contentsOf: batch.directory.appendingPathComponent("Empty.txt")).count, 0)
        XCTAssertEqual(try String(contentsOf: batch.directory.appendingPathComponent("Orbit/.gitignore"), encoding: .utf8), ".build/\n")
        browser.prepared = nil
        let folder = "Phone's folder \(UUID().uuidString)"
        browser.createFolder(folder)
        try await idle()
        browser.navigate("/Projects/" + folder)
        try await idle()
        browser.upload(batch.urls)
        try await idle()
        XCTAssertEqual(browser.items.count, 3)
        let changed = Data("Fresh copy".utf8)
        try changed.write(to: swiftURL)
        browser.upload([swiftURL])
        try await idle()
        XCTAssertEqual(browser.items.filter { $0.name.hasSuffix("swift") }.count, 2)
        browser.download(browser.items)
        try await idle()
        let returned = try XCTUnwrap(browser.prepared)
        XCTAssertEqual(try Data(contentsOf: returned.directory.appendingPathComponent("Hello.swift")),source)
        XCTAssertEqual(try Data(contentsOf: returned.directory.appendingPathComponent("Hello 2.swift")),changed)
        XCTAssertEqual(try Data(contentsOf: returned.directory.appendingPathComponent("Orbit/Main.swift")),Data("import Foundation\n".utf8))
        browser.prepared = nil
        browser.navigate("/does-not-exist")
        try await until("Expected a missing folder error") { !browser.busy }
        XCTAssertNotNil(browser.error)
        XCTAssertEqual(browser.path,"/Projects/" + folder)
    }

    func testFilesBinaryAndCancellation() async throws {
        let target = mac
        let session = try await fileSession(target)
        defer { session.close(); try? Vault.remove(target.pinID) }
        let fileBrowser = try XCTUnwrap(session.files)
        let client = try await SFTP.connect(fileBrowser.parent)
        defer { client.close() }
        let stage = try FileBatch(names: ["Sample.bin","Return.bin"])
        try await client.download("/Downloads/Sample.bin", to: stage.urls[0]) { _,_ in }
        let data = try Data(contentsOf: stage.urls[0])
        XCTAssertEqual(data.count, 8193 * 256)
        XCTAssertEqual(data.suffix(256), Data(0...255))
        let unique = "/Downloads/\(UUID().uuidString).bin"
        let cancelled = Task {
            try await client.upload(stage.urls[0], to: unique) { _,_ in
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do { try await cancelled.value; XCTFail("Expected cancellation") } catch is CancellationError {}
        let afterCancel = try await client.list("/Downloads")
        XCTAssertFalse(afterCancel.contains { $0.name.hasSuffix(".part") || "/" + $0.name == unique })
        try await client.upload(stage.urls[0], to: unique) { _,_ in }
        try await client.download(unique, to: stage.urls[1]) { _,_ in }
        XCTAssertEqual(try Data(contentsOf: stage.urls[1]),data)
    }
}
