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
    func testScreenFallbackAndBidirectionalInput() async throws {
        try fixture()
        let model = Session(Launch(mac: mac, service: .desktop))
        defer { model.close(); try? Vault.remove(model.mac.pinID) }
        try await beginScreen(model, screenPassword: password)
        try await until("No desktop") {
            model.desktopChanged()
            return model.phase == .connected
        }
        let client = try XCTUnwrap(model.desktop)
        XCTAssertEqual(model.route, .local)
        XCTAssertEqual(model.attempts, [.tailscale, .local])
        try await until("Missing screen image") { client.currentImage != nil }
        XCTAssertEqual(client.currentImage?.width, 640)
        let wide = ProcessInfo.processInfo.environment["ORBIT_FIXTURE_WIDE"] == "1"
        XCTAssertEqual(client.currentImage?.height, wide ? 360 : 400)
        let before = client.currentImage
        client.sendPointerEvent(buttonMask: 1, x: 25, y: 27)
        client.sendPointerEvent(buttonMask: 0, x: 25, y: 27)
        try await until("Click not reflected on desktop") { client.currentImage !== before }
        let clicked = client.currentImage
        client.sendKeyEvent(downFlag: true, key: 65)
        client.sendKeyEvent(downFlag: false, key: 65)
        try await until("Key not reflected on desktop") { client.currentImage !== clicked }
        client.sendKeyEvent(downFlag: true, key: 0xff1b)
        try await until("Connection did not recover after a dropped socket") {
            model.desktopChanged()
            return model.desktop !== client && model.phase == .connected
        }
    }

    func testKeychainOnlySavesAcceptedLogin() async throws {
        try fixture()
        let host = mac
        let id = host.passwordID(.desktop)
        defer { try? Vault.remove(id) }
        func status() -> OSStatus {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: id,
                kSecReturnAttributes as String: true
            ]
            var result: CFTypeRef?
            return SecItemCopyMatching(query as CFDictionary, &result)
        }
        let model = Session(Launch(mac: host, service: .desktop, only: .local))
        defer { model.close(); try? Vault.remove(host.pinID) }
        try await beginScreen(model, screenPassword: "wrong", save: true)
        try await until("Bad login should be refused") {
            model.desktopChanged()
            if case .failed = model.phase { return true }
            return false
        }
        XCTAssertEqual(status(), errSecItemNotFound)
        XCTAssertEqual(model.diagnostics.steps[.local], .screen)
        XCTAssertTrue(model.diagnostics.failures.contains(.local))
        model.submit(username: "", password: password, remember: true)
        try await until("Valid login should connect") {
            model.desktopChanged()
            return model.phase == .connected
        }
        XCTAssertNil(model.notice)
        XCTAssertEqual(status(), errSecSuccess)
        try host.erasePasswords()
        XCTAssertEqual(status(), errSecItemNotFound)
    }

    func testFailedLoginStopsFallback() async throws {
        try fixture()
        var host = mac
        host.preferred = .local
        let model = Session(Launch(mac: host, service: .desktop))
        defer { model.close(); try? Vault.remove(host.pinID) }
        try await beginScreen(model, screenPassword: "wrong")
        try await until("Missing failure") {
            model.desktopChanged()
            if case .failed = model.phase { return true }
            return false
        }
        XCTAssertEqual(model.attempts, [.local])
    }
}

final class MacScreenLockTests: XCTestCase {
    @MainActor func testPressesReturnOnlyWhenTheSameSessionIsStillLocked() async {
        let id = UUID()
        let password: [UInt32] = [0x61, 0x62]
        for current in [id, UUID(), nil] {
            var sent: [UInt32] = []
            let submitted = await MacScreenLock.submit(password, session: id, confirm: {
                XCTAssertEqual(sent, password)
                return current
            }, tap: { sent.append($0) })
            XCTAssertEqual(submitted, current == id)
            XCTAssertEqual(sent, password + (current == id
                ? [KeyboardInputHandler.keysymReturn]
                : [KeyboardInputHandler.keysymBackspace, KeyboardInputHandler.keysymBackspace]))
        }
    }

    func testRequiresOneExplicitlyLockedConsoleForTheSameUser() throws {
        let id = UUID()
        let console: [String: Any] = [
            "CGSSessionUniqueSessionUUID": id.uuidString,
            "kCGSSessionUserNameKey": "alex",
            "kCGSSessionOnConsoleKey": true,
            "kCGSessionLoginDoneKey": true,
            "CGSSessionScreenIsLocked": true
        ]
        func check(_ users: [[String: Any]], username: String = "alex") throws -> UUID? {
            MacScreenLock.lockedSession(in: try JSONSerialization.data(withJSONObject: users), username: username)
        }
        XCTAssertEqual(try check([console]), id)
        XCTAssertNil(try check([]))
        XCTAssertNil(try check([console, console]))
        XCTAssertNil(try check([console], username: "sam"))
        XCTAssertNil(MacScreenLock.lockedSession(in: Data("invalid".utf8), username: "alex"))
        for key in console.keys {
            var partial = console
            partial[key] = nil
            XCTAssertNil(try check([partial]), key)
        }
        for key in ["CGSSessionScreenIsLocked", "kCGSSessionOnConsoleKey", "kCGSessionLoginDoneKey"] {
            for value: Any in [false, 1, "true"] as [Any] {
                var uncertain = console
                uncertain[key] = value
                XCTAssertNil(try check([uncertain]), key)
            }
        }
    }
}
