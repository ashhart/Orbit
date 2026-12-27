import Foundation
import Network
import NIOCore
import NIOSSH
import NIOTransportServices
import HarborBridge
import Observation

/// Reject the host-key challenge before authentication.
@MainActor @Observable
final class SSHCheck {
    private(set) var running = false
    private(set) var result: String?
    @ObservationIgnored private var client: SSHConnection?
    @ObservationIgnored private var timeout: Task<Void, Never>?

    func check(_ mac: Mac, route: Route) {
        cancel()
        let host = mac.address(route)
        guard !host.isEmpty else { return }
        let endpoint = "\(host) · SSH \(mac.sshPort)"
        let test = SSHConnection()
        running = true
        client = test
        test.receive = { [weak self, weak test] event in
            guard let self, let test, client === test else {
                if case .verify(_, let response) = event { response.fail(CancellationError()) }
                return
            }
            switch event {
            case .progress: break
            case .verify(let fingerprint, let response):
                response.fail(CancellationError())
                do {
                    if let pinned = try Vault.read(mac.pinID), pinned != fingerprint {
                        finish("SSH host key changed. Verify this Mac before connecting.")
                    } else {
                        finish("\(endpoint) is reachable. The Mac returned its SSH host key. No password was sent.")
                    }
                } catch { finish(error.localizedDescription) }
            case .failed(let message), .authenticationFailed(let message): finish(message)
            default: finish("The Mac didn’t complete the SSH connection check.")
            }
        }
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { self?.finish("No SSH response from \(endpoint). Check Wi-Fi, Local Network permission and Remote Login.") }
        }
        test.connect(host: host, port: mac.sshPort, login: Login(username: "", password: ""), key: nil)
    }

    func cancel() {
        timeout?.cancel()
        timeout = nil
        client?.close()
        client = nil
        running = false
        result = nil
    }

    private func finish(_ message: String) {
        cancel()
        result = message
    }
}

/// Verify the device key on a separate pinned connection without opening a shell.
@MainActor @Observable
final class DeviceKeyVerifier {
    private var client: SSHConnection?
    private var timeout: Task<Void, Never>?
    private(set) var busy = false
    private(set) var issue: String?

    func verify(mac: Mac, route: Route, username: String, key: NIOSSHPrivateKey,
                enable: @escaping @MainActor () throws -> Void) {
        guard !busy else { return }
        guard let pin = try? Vault.read(mac.pinID) else {
            issue = "Verify this Mac’s SSH fingerprint in a password session first."
            return
        }
        issue = nil
        busy = true
        let check = SSHConnection()
        client = check
        check.receive = { [weak self, weak check] event in
            guard let self, let check, client === check else {
                if case .verify(_, let response) = event { response.fail(CancellationError()) }
                return
            }
            switch event {
            case .progress: break
            case .verify(let fingerprint, let response):
                if fingerprint == pin { response.succeed(()) }
                else {
                    response.fail(CancellationError())
                    finish("The SSH host key changed. The login method was left unchanged.")
                }
            case .workspaceReady:
                do {
                    guard try Vault.read(mac.pinID) == pin else { throw WorkspaceError.unavailable }
                    try enable()
                    finish(nil)
                } catch { finish(error.localizedDescription) }
            case .failed(let message), .authenticationFailed(let message): finish(message)
            default: finish("Couldn’t verify the key. Password login is still available.")
            }
        }
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { self?.finish("Verification timed out. Check the public key on the host.") }
        }
        check.connect(host: mac.address(route), port: mac.sshPort,
                      login: Login(username: username, password: ""), key: key, workspaces: true)
    }

    func cancel() { finish(nil) }

    private func finish(_ error: String?) {
        timeout?.cancel()
        timeout = nil
        client?.close()
        client = nil
        busy = false
        issue = error
    }
}
