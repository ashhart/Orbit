import Foundation
import LocalAuthentication
import Observation
import NIOCore
import NIOSSH
import rootshellVNC

@MainActor @Observable
final class Session: Identifiable {
    enum Phase: Equatable {
        case unlocking, login, dialing, verify(String), connected, failed(String), ended
    }
    let request: Launch
    nonisolated let id = UUID()
    var options: ScreenOptions
    let remoteKeys = RemoteKeys()
    let project = ProjectDesk()
    var diagnostics = ConnectionReport()
    var panelAction: ((ProjectTab?) -> Void)?
    var embedded: Bool { panelAction != nil }
    var account: String { tunneled ? tunnelLogin?.username ?? "" : username }
    var observing: Bool
    var suspended = false
    var requiresUnlock = false {
        didSet { if requiresUnlock { unlockingMac?.cancel() } }
    }
    var unlockingMac: Task<Void, Never>?
    var onMinimize: () -> Void = {}
    var onSwitch: (Service) -> Void = { _ in }
    private struct Companion {
        weak var session: Session?
    }
    private var companions: [Companion] = []
    func updateOtherSessions(_ sessions: [Session]) {
        companions = sessions.filter { $0 !== self }.map { Companion(session: $0) }
    }
    func openSessions() -> [Session] {
        companions.reversed().compactMap(\.session).filter { $0.phase == .connected && !$0.closed }
    }
    @ObservationIgnored var selectSession: (UUID) -> Bool = { _ in false }

    func switchSession(to id: UUID) {
        guard !closed, !closing, !suspended, !requiresUnlock, phase == .connected, id != self.id,
              selectSession(id) else { return }
        minimize()
    }
    let workspaces: Workspaces?
    // Consume the launch request once, even across reconnects.
    private(set) var pendingOMP: Bool

    var pendingWorkspace = false
    func consumeOMPRequest() -> Bool {
        guard readyForOMP else { return false }
        pendingOMP = false
        return true
    }

    var saveOptions: (ScreenOptions) -> Void = { _ in }
    var saveKeyMode: (String) throws -> Void = { _ in throw WorkspaceError.unavailable }
    private(set) var keyEnabled = false
    func enableVerifiedKey(_ verified: NIOSSHPrivateKey) throws {
        guard !closed, !requiresUnlock, !suspended, phase == .connected else { throw WorkspaceError.unavailable }
        try saveKeyMode(username)
        key = verified
        keyEnabled = true
        login.password = ""
    }
    private(set) var askingForSSH = false
    var canTryDirectScreen = false
    private var pendingTern = false
    var offerTernInstall = false
    var installingTern = false
    @ObservationIgnored var openingTern: Task<Void, Never>?
    var tunneled: Bool { service.showsDesktop && options.tunnel }
    private var needsSSHKey: Bool { (tunneled || !service.showsDesktop) && (mac.useSSHKey || keyEnabled) }
    @ObservationIgnored private var tunnelLogin: Login?
    @ObservationIgnored private var saveTunnel: Bool?
    @ObservationIgnored private var prepared = false
    var mac: Mac { request.mac }
    var service: Service { request.service == .tern && mac.usesWorkspaceTern ? .workspaces : request.service }
    var needsUser: Bool { askingForSSH || !service.showsDesktop || mac.screenLogin != .vnc }
    var usesKey: Bool { (askingForSSH || !service.showsDesktop) && (mac.useSSHKey || keyEnabled) }
    var phase = Phase.unlocking
    private(set) var route: Route?
    private(set) var attempts: [Route] = []
    var routeFailures = [Route: String]()
    private(set) var only: Route?
    var desktop: VNCSession?
    var clipboard: VNCClipboardSynchronizer?
    var files: RemoteBrowser?
    var tools: DeviceTools?
    var directoryResponse: (([TailnetDevice]) throws -> Void)?
    var savePrivateDesktop: (String) throws -> Void = { _ in throw WorkspaceError.unavailable }
    @ObservationIgnored var directoryTask: Task<Void, Never>?
    var console: Console?
    private(set) var reconnecting = false
    private(set) var username = ""
    var notice: String?
    var onClose: () -> Void = {}

    @ObservationIgnored private var login = Login(username: "", password: "")
    @ObservationIgnored private var key: NIOSSHPrivateKey?
    @ObservationIgnored private var saveLogin: Bool?
    @ObservationIgnored var ssh: SSHConnection?
    @ObservationIgnored var remaining: [Route] = []
    @ObservationIgnored var deadline: Task<Void, Never>?
    @ObservationIgnored var dial: Task<Void, Never>?
    @ObservationIgnored var hostDecision: EventLoopPromise<Void>?
    @ObservationIgnored private var unlockContext = LAContext()
    @ObservationIgnored var lastOnline: Date?
    @ObservationIgnored var viewport: (size: CGSize, scale: CGFloat)?
    @ObservationIgnored var closed = false

    init(_ request: Launch) {
        self.request = request
        pendingOMP = request.service == .workspaces && request.openOMP
        let persistent = request.service == .tern && request.mac.usesWorkspaceTern
        pendingWorkspace = persistent
        let launchTern = request.service == .tern && !persistent
        pendingTern = launchTern
        workspaces = request.service == .workspaces || persistent ? Workspaces(book: WorkspaceBook(macID: request.mac.id)) : nil
        var settings = request.mac.options
        if launchTern {
            settings.tunnel = true
            if settings.quality == .high { settings.quality = .standard }
            if settings.layout == .dual { settings.layout = .single }
        }
        options = settings
        observing = request.observe ?? request.mac.options.observe
        only = request.mac.fixedRoute(for: request.service, selected: request.only)
        username = request.mac.username
        workspaces?.showScreen = { [weak self] in self?.switchTo(.desktop) }
    }

    func prepare() async {
        guard !prepared, !closed else { return }
        prepared = true
        do {
            if needsSSHKey {
                key = try await Vault.deviceKey(context: unlockContext)
                if tunneled && !mac.username.isEmpty { tunnelLogin = Login(username: mac.username, password: "") }
            }
            if tunneled && !mac.useSSHKey { tunnelLogin = try await saved(.terminal) }
            if (service.showsDesktop || !usesKey), let saved = try await saved(service) {
                login = saved
            } else {
                login.username = mac.username
            }
            start(only: only)
        } catch is CancellationError {
            if !closed { onClose() }
        } catch {
            prepared = false
            if !closed { phase = .failed(error.localizedDescription) }
        }
    }

    private func saved(_ service: Service) async throws -> Login? {
        guard let data = try await Vault.secret(mac.passwordID(service), context: unlockContext,
            reason: "Unlock the \(service.rawValue) login for \(mac.name)") else { return nil }
        return try JSONDecoder().decode(Login.self, from: data)
    }

    func submit(username: String, password: String, remember: Bool) {
        let entered = Login(username: username.trim, password: password)
        if askingForSSH {
            tunnelLogin = entered
            saveTunnel = usesKey ? nil : remember
            if login.username.isEmpty && mac.screenLogin != .vnc { login.username = entered.username }
            askingForSSH = false
        } else {
            login = entered
            saveLogin = usesKey ? nil : remember
        }
        start(only: only)
    }

    func askForLogin() {
        stopAttempt()
        login.password = ""
        if tunneled && !mac.useSSHKey { tunnelLogin = nil }
        start(only: only)
    }

    // A direct retry requires explicit approval and a fresh screen password.
    func tryDirectScreen() {
        guard canTryDirectScreen, case .failed = phase, let route else { return }
        options.tunnel = false
        tunnelLogin = nil
        saveTunnel = nil
        login = Login(username: login.username, password: "")
        saveLogin = nil
        start(only: route)
    }

    func start(only: Route?, afterLoss: Route? = nil) {
        guard !closed, !embedded else { return }
        canTryDirectScreen = false
        stopAttempt()
        self.only = service == .desktop && !tunneled ? (only ?? mac.routes().first) : only
        if needsSSHKey, key == nil {
            phase = .unlocking
            prepared = false
            Task { await prepare() }
            return
        }
        askingForSSH = tunneled && tunnelLogin == nil
        username = askingForSSH ? mac.username : login.username
        if askingForSSH || (!usesKey && login.password.isEmpty) || (needsUser && username.isEmpty) {
            phase = .login
            return
        }
        reconnecting = afterLoss != nil
        attempts = []
        routeFailures = [:]
        diagnostics = ConnectionReport()
        remaining = mac.routes(only: self.only, afterLoss: afterLoss)
        guard !remaining.isEmpty else {
            phase = .failed("This address is unavailable. Check the connection settings.")
            return
        }
        tryNext()
    }

    func tryNext() {
        guard !closed, !remaining.isEmpty else { return }
        let route = remaining.removeFirst()
        self.route = route
        phase = .dialing
        attempts.append(route)
        diagnostics.advance(service.showsDesktop && !tunneled ? .screen : .network, on: route)
        armTimeout(seconds: remaining.isEmpty ? 14 : 5)
        let host = mac.address(route)
        if service == .desktop && !tunneled { openDesktop(host: host) } else { openSSH(host: host) }
    }

    func armTimeout(seconds: Int) {
        deadline?.cancel()
        deadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, self?.phase == .dialing else { return }
            self?.failed("The connection timed out.")
        }
    }

    func openDesktop(host: String, tunnel: ScreenTunnel? = nil) {
        var configuration = options.configuration(for: mac)
        if let tunnel { configuration.transportProvider = { _, _ in tunnel } }
        let client = VNCSession(configuration: configuration)
        if let viewport {
            client.updateRemoteDisplaySize(viewSize: viewport.size, displayScale: viewport.scale)
        }
        desktop = client
        clipboard = VNCClipboardSynchronizer(session: client)
        clipboard?.sharedClipboardEnabled = false
        clipboard?.setHostFocused(!observing && !requiresUnlock && !suspended)
        client.userDisconnectHandler = { [weak self] in self?.disconnect() }
        let credentials = VNCCredentials(host: host, port: mac.screenPort, password: login.password,
                                         username: needsUser ? login.username : nil)
        dial = Task { [weak self, weak client] in
            guard let client, !Task.isCancelled else { return }
            do {
                try await client.connect(credentials: credentials)
            } catch {
                guard let self, self.desktop === client, !Task.isCancelled else { return }
                if case .authenticationFailed = client.lastError {
                    self.failed("Login refused. Check the account, password and Screen Sharing permissions.", stop: true)
                } else {
                    self.failed(error.localizedDescription)
                }
            }
        }
    }

    private func openSSH(host: String) {
        let connection = SSHConnection()
        ssh = connection
        if service == .terminal { console = Console(connection, viewport: viewport?.size) }
        connection.receive = { [weak self, weak connection] event in
            guard let self, let connection, connection === self.ssh else {
                if case .verify(_, let promise) = event { promise.fail(CancellationError()) }
                return
            }
            self.handle(event, from: connection, host: host)
        }
        if tunneled {
            guard let tunnelLogin else { failed("The SSH login is missing.", stop: true); return }
            connection.connect(host: host, port: mac.sshPort, login: tunnelLogin, key: key, screenPort: mac.screenPort)
        } else {
            connection.connect(host: host, port: mac.sshPort, login: login, key: key, workspaces: service == .workspaces || service == .files || service == .tools)
        }
    }

    func connected() {
        diagnostics.advance(.ready, on: route)
        deadline?.cancel()
        phase = .connected
        lastOnline = Date()
        if pendingTern {
            pendingTern = false
            focusTern()
        }
        if desktop != nil { project.restore(in: self) }
        if let saveTunnel, let tunnelLogin {
            do {
                if saveTunnel { try Vault.saveSecret(JSONEncoder().encode(tunnelLogin), to: mac.passwordID(.terminal)) }
                else { try Vault.remove(mac.passwordID(.terminal)) }
            } catch { notice = "Connected, but the SSH login couldn’t be saved." }
            self.saveTunnel = nil
        }
        if let saveLogin {
            do {
                if saveLogin {
                    try Vault.saveSecret(JSONEncoder().encode(login), to: mac.passwordID(service))
                } else {
                    try Vault.remove(mac.passwordID(service))
                }
            } catch {
                notice = "Connected, but Keychain couldn’t update the login. Check that your device has a passcode."
            }
            self.saveLogin = nil
        }
    }

    var closing = false

    func inheritConnection(_ origin: Session, ssh: SSHConnection) {
        self.ssh = ssh
        route = origin.route
        username = origin.account
        prepared = true
        phase = .connected
    }

    func close() {
        closed = true
        unlockContext.invalidate()
        stopAttempt()
        login.password = ""
        tunnelLogin = nil
        key = nil
        onClose = {}
        onMinimize = {}
        onSwitch = { _ in }
        companions = []
        selectSession = { _ in false }
        saveOptions = { _ in }
        saveKeyMode = { _ in throw WorkspaceError.unavailable }
        savePrivateDesktop = { _ in throw WorkspaceError.unavailable }
        directoryResponse = nil
    }
}
