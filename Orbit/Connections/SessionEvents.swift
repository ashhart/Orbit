import Foundation
import LocalAuthentication
import Observation
import NIOCore
import NIOSSH
import rootshellVNC

extension Session {
    func handle(_ event: SSHConnection.Event, from connection: SSHConnection, host: String) {
        switch event {
        case .progress(let step): diagnostics.advance(step, on: route)
        case .verify(let fingerprint, let promise):
            diagnostics.advance(.identity, on: route)
            do {
                if let transfer = request.continuation,
                   (!transfer.matches(mac) || transfer.identity != SessionBookmark.identity(fingerprint, account)) {
                    promise.fail(CancellationError())
                    failed("This account or host no longer matches the Handoff request.", stop: true)
                    return
                }
                if let pinned = try Vault.read(mac.pinID) {
                    guard pinned == fingerprint else {
                        promise.fail(CancellationError())
                        failed("SSH host key changed. Verify the Mac before resetting trust in Edit Mac.", stop: true)
                        return
                    }
                    diagnostics.advance(.login, on: route)
                    promise.succeed(())
                    if phase == .dialing { armTimeout(seconds: 14) }
                } else {
                    deadline?.cancel()
                    hostDecision = promise
                    phase = .verify(fingerprint)
                }
            } catch {
                promise.fail(error)
                failed(error.localizedDescription, stop: true)
            }
        case .screen(let tunnel):
            diagnostics.advance(.screen, on: route)
            armTimeout(seconds: 16)
            openDesktop(host: host, tunnel: tunnel)
        case .workspaceReady(let parent):
            if service == .files {
                files = RemoteBrowser(parent: parent)
            }
            connected()
            if service == .tools {
                if directoryResponse != nil { readDirectory(connection) }
                else {
                    tools = DeviceTools(connection: connection, port: mac.screenPort)
                    tools?.refresh()
                }
            }
            if let incoming = request.continuation?.workspace, !reconnecting {
                workspaces?.requestResume(incoming)
            }
            workspaces?.connect(connection, username: username)
        case .setupEnded(let code): finishInstallation(code)
        case .ready:
            if tools?.installing == true {
                console = Console(connection, viewport: viewport?.size)
            } else if let board = workspaces {
                console = Console(connection, viewport: viewport?.size, workspace: true)
                board.didAttach()
            } else { connected() }
        case .bytes(let bytes): console?.feed(bytes)
        case .authenticationFailed(let message): failed(message, stop: true)
        case .failed(let message): failed(message)
        case .ended:
            if tools?.installing == true { finishInstallation(nil) }
            else if workspaces != nil {
                leaveWorkspace()
            } else if phase == .connected {
                stopAttempt(keepOutput: true)
                phase = .ended
            } else { failed("The Mac closed the SSH session.") }
        }
    }

    private func readDirectory(_ connection: SSHConnection) {
        directoryTask = Task { [weak self] in
            do {
                let result = try await connection.run(.device(.tailnet))
                let rows = try TailnetDevice.decode(result)
                guard let self, self.ssh === connection, !self.closed, !self.requiresUnlock, !Task.isCancelled else { return }
                try self.directoryResponse?(rows)
                self.disconnect()
            } catch {
                guard let self, self.ssh === connection, !Task.isCancelled else { return }
                let reason = error as? TailnetError ?? .noCLI
                self.failed(reason.localizedDescription, stop: true)
            }
        }
    }

    func trust() {
        guard case .verify(let fingerprint) = phase, let promise = hostDecision else { return }
        do {
            try Vault.write(fingerprint, to: mac.pinID)
            phase = .dialing
            diagnostics.advance(.login, on: route)
            hostDecision = nil
            armTimeout(seconds: 14)
            promise.succeed(())
        } catch { failed(error.localizedDescription, stop: true) }
    }

    func failed(_ reason: String, stop: Bool = false) {
        diagnostics.fail(on: route)
        if let route { routeFailures[route] = reason }
        let wasOnline = phase == .connected
        let wasTunnelSetup = service == .desktop && mac.screenLogin == .mac && tunneled &&
            desktop == nil && !stop && !wasOnline && phase == .dialing
        stopAttempt(keepOutput: wasOnline && service == .terminal)
        if !stop && !closed && !closing {
            if wasOnline, service.showsDesktop || service == .workspaces, !suspended, !requiresUnlock, !closing,
               !reconnecting || Date().timeIntervalSince(lastOnline ?? Date()) > 30 {
                start(only: only, afterLoss: route)
                return
            }
            if !wasOnline && !remaining.isEmpty { tryNext(); return }
        }
        canTryDirectScreen = wasTunnelSetup
        phase = .failed(reason)
    }

    func stopAttempt(keepOutput: Bool = false) {
        project.stop()
        remoteKeys.finish(cancel: true)
        deadline?.cancel()
        dial?.cancel()
        unlockingMac?.cancel()
        openingTern?.cancel()
        openingTern = nil
        offerTernInstall = false
        installingTern = false
        hostDecision?.fail(CancellationError())
        hostDecision = nil
        clipboard?.invalidate()
        clipboard = nil
        desktop?.disconnect()
        desktop = nil
        directoryTask?.cancel()
        directoryTask = nil
        tools?.close()
        tools = nil
        files?.close()
        files = nil
        workspaces?.offline()
        ssh?.close()
        ssh = nil
        if !keepOutput { console?.end(); console = nil }
    }
}
