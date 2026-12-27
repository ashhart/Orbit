import Foundation
import Network
import NIOCore
import NIOSSH
import NIOTransportServices
import HarborBridge
import Observation

typealias SendEvent = @Sendable (SSHConnection.Event) -> Void

final class SSHLogin: NIOSSHClientUserAuthenticationDelegate, NIOSSHClientServerAuthenticationDelegate {
    private let send: SendEvent
    private var login: Login
    private let key: NIOSSHPrivateKey?
    var expectsKey: Bool { key != nil }
    private(set) var offered = false
    private(set) var receivedHostKey = false

    init(login: Login, key: NIOSSHPrivateKey?, send: @escaping SendEvent) {
        self.login = login
        self.key = key
        self.send = send
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        receivedHostKey = true
        send(.verify(Vault.fingerprint(hostKey), validationCompletePromise))
    }

    func nextAuthenticationType(availableMethods: NIOSSHAvailableUserAuthenticationMethods,
                                nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>) {
        let method: NIOSSHAvailableUserAuthenticationMethods = key == nil ? .password : .publicKey
        if !offered && !availableMethods.contains(method) {
            send(.authenticationFailed(key == nil
                ? "This Mac doesn’t offer SSH password login. Check Remote Login or set up Orbit’s SSH device key."
                : "This Mac doesn’t offer SSH key login. Check Remote Login or select Password in Edit Mac."))
            nextChallengePromise.succeed(nil)
            return
        }
        guard !offered else {
            send(.authenticationFailed(key == nil
                ? "SSH login was refused. Use your Mac account’s short name and login password. Check that Remote Login allows this user."
                : "SSH key login was refused. Check the username and install your public key on the Mac."))
            nextChallengePromise.succeed(nil)
            return
        }
        offered = true
        let offer: NIOSSHUserAuthenticationOffer.Offer
        if let key { offer = .privateKey(.init(privateKey: key)) }
        else { offer = .password(.init(password: login.password)) }
        login.password = ""
        nextChallengePromise.succeed(.init(username: login.username, serviceName: "ssh-connection", offer: offer))
    }
}

final class SSHEvents: ChannelInboundHandler {
    typealias InboundIn = Any
    private let send: SendEvent
    private let screenPort: UInt16?
    private let workspaces: Bool
    private let auth: SSHLogin
    private let port: UInt16
    private var authenticated = false
    init(send: @escaping SendEvent, screenPort: UInt16?, workspaces: Bool, auth: SSHLogin, port: UInt16) {
        self.port = port
        self.auth = auth
        self.workspaces = workspaces
        self.send = send
        self.screenPort = screenPort
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if event is NIOTSNetworkEvents.WaitingForConnectivity || event is NIOTSNetworkEvents.PathChanged {
            let notify = send
            context.channel.getOption(NIOTSChannelOptions.currentPath).whenSuccess { path in
                if path.unsatisfiedReason == .localNetworkDenied {
                    notify(.failed(SSHFailure.denied))
                }
            }
            return
        }
        guard event is UserAuthSuccessEvent else { return }
        // A server may allow login without ever checking the offered key.
        if auth.expectsKey && !auth.offered {
            send(.authenticationFailed("The server signed in without testing the SSH key. Keep password mode for this address."))
            context.close(promise: nil)
            return
        }
        authenticated = true
        send(.progress(.channel))
        if workspaces { send(.workspaceReady(context.channel)); return }
        do {
            let ssh = try context.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
            let promise = context.eventLoop.makePromise(of: Channel.self)
            let deliver = send
            let rejection = screenPort.map { "SSH signed in, but forwarding to screen port \($0) failed. Check Screen Sharing and SSH forwarding on your Mac." }
                ?? "SSH signed in, but the Mac refused to open a terminal."
            promise.futureResult.whenFailure { _ in deliver(.failed(rejection)) }
            if let screenPort {
                let request = SSHChannelType.DirectTCPIP(
                    targetHost: "127.0.0.1", targetPort: Int(screenPort),
                    originatorAddress: try SocketAddress(ipAddress: "127.0.0.1", port: 0))
                ssh.createChannel(promise, channelType: .directTCPIP(request)) { channel, _ in
                    channel.eventLoop.makeCompletedFuture {
                        try channel.pipeline.syncOperations.addHandler(ScreenChannel(channel: channel) { tunnel in
                            deliver(.screen(tunnel))
                        })
                    }
                }
                return
            }
            ssh.createChannel(promise, channelType: .session) { channel, _ in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(ShellHandler(send: deliver))
                }
            }
        } catch { send(.failed("Couldn’t open the shell.")) }
    }

    func channelInactive(context: ChannelHandlerContext) {
        if auth.offered && !authenticated {
            send(.authenticationFailed("The SSH server closed during login. Check your short username and Remote Login access for this account."))
        } else {
            send(.failed(auth.receivedHostKey ? "The SSH connection closed." : "The Mac closed the connection before host verification. Check Remote Login and the SSH port."))
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        let message = SSHFailure.explain(error, port: port, verifying: auth.receivedHostKey, authenticated: authenticated)
        if auth.offered && !authenticated { send(.authenticationFailed(message)) }
        else { send(.failed(message)) }
        context.close(promise: nil)
    }
}

final class ShellHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData
    private let send: SendEvent
    private var startedShell = false
    private let workspace: AgentWorkspace?
    private let setup: Bool
    init(send: @escaping SendEvent, workspace: AgentWorkspace? = nil, setup: Bool = false) {
        self.setup = setup
        self.send = send
        self.workspace = workspace
    }

    func channelActive(context: ChannelHandlerContext) {
        let request = SSHChannelRequestEvent.PseudoTerminalRequest(
            wantReply: true, term: "xterm-256color",
            terminalCharacterWidth: 80, terminalRowHeight: 24,
            terminalPixelWidth: 0, terminalPixelHeight: 0, terminalModes: .init([:])
        )
        context.triggerUserOutboundEvent(request, promise: nil)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case is ChannelSuccessEvent where !startedShell:
            startedShell = true
            if setup {
                let request = SSHChannelRequestEvent.ExecRequest(command: WorkspaceCommand.desktopSetup, wantReply: true)
                context.triggerUserOutboundEvent(request, promise: nil)
            } else if let workspace {
                let request = SSHChannelRequestEvent.ExecRequest(command: workspace.attach, wantReply: true)
                context.triggerUserOutboundEvent(request, promise: nil)
            } else {
                context.triggerUserOutboundEvent(SSHChannelRequestEvent.ShellRequest(wantReply: true), promise: nil)
            }
        case is ChannelSuccessEvent: send(.ready(context.channel))
        case is ChannelFailureEvent: send(.authenticationFailed("The server denied interactive terminal access."))
        case let exit as SSHChannelRequestEvent.ExitStatus:
            send(setup ? .setupEnded(exit.exitStatus) : .ended)
        case is SSHChannelRequestEvent.ExitSignal: send(.ended)
        default: break
        }
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        if case .byteBuffer(let buffer) = unwrapInboundIn(data).data {
            send(.bytes(Array(buffer.readableBytesView)))
        }
    }

    func channelInactive(context: ChannelHandlerContext) {
        // Report transport loss so the workspace can reattach by UUID.
        if workspace != nil { send(.failed("The workspace connection closed.")) }
        else { send(.ended) }
    }
    func errorCaught(context: ChannelHandlerContext, error: Error) {
        send(.failed("The terminal stream was interrupted."))
        context.close(promise: nil)
    }
}
