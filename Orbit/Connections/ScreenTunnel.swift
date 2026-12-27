import Foundation
import NIOCore
import NIOSSH
import RFBTransport
import RFBProtocol

/// Carry the VNC stream through one SSH forwarding channel.
final class ScreenTunnel: RFBConnection, @unchecked Sendable {
    // Stop reading from SSH while the decoder catches up, so the server's window
    // closes and it slows down. The hard limit is only a safety net.
    private static let pauseThreshold = 4 * 1024 * 1024
    private static let resumeThreshold = 1024 * 1024
    private static let hardLimit = 32 * 1024 * 1024
    private static let log = VNCLogger(category: "ScreenTunnel")

    private let channel: Channel
    private let lock = NSLock()
    private var paused = false
    private var buffer = ByteBuffer()
    private var reader: CheckedContinuation<Void, Error>?
    private var closed = false
    private var disconnected: (@Sendable (VNCProtocolError) -> Void)?

    init(channel: Channel) { self.channel = channel }

    func connect() async throws {
        guard channel.isActive, !lock.withLock({ closed }) else { throw VNCProtocolError.connectionClosed }
    }

    // The channel's event loop calls this synchronously, preserving packet order.
    func append(_ chunk: ByteBuffer) {
        var overflow = false
        var pause = false
        let pending = lock.withLock { () -> CheckedContinuation<Void, Error>? in
            guard !closed else { return nil }
            if chunk.readableBytes > Self.hardLimit - buffer.readableBytes {
                overflow = true
                return nil
            }
            if buffer.readableBytes == 0 { buffer = chunk }
            else {
                if buffer.readerIndex > 512 * 1024 { buffer.discardReadBytes() }
                var bytes = chunk
                buffer.writeBuffer(&bytes)
            }
            if !paused && buffer.readableBytes >= Self.pauseThreshold {
                paused = true
                pause = true
            }
            defer { reader = nil }
            return reader
        }
        if pause {
            Self.log.debug("Pausing SSH reads until the decoder catches up")
            channel.setOption(ChannelOptions.autoRead, value: false).whenFailure { _ in }
        }
        if overflow {
            Self.log.error("Screen buffer overflow; closing the tunnel")
            terminate(remote: true)
        }
        pending?.resume()
    }

    private func resumeReading() {
        channel.eventLoop.execute { [self] in
            // A newer chunk may have paused the channel again.
            guard lock.withLock({ !paused && !closed }) else { return }
            channel.setOption(ChannelOptions.autoRead, value: true).whenFailure { _ in }
            channel.read()
        }
    }

    func read(upTo limit: Int) async throws -> Data {
        if limit == 0 { return Data() }
        guard limit > 0 else { throw VNCProtocolError.protocolViolation("Invalid read size") }
        while true {
            try Task.checkCancellation()
            var resume = false
            let available: Data? = try lock.withLock {
                guard !closed else { throw VNCProtocolError.connectionClosed }
                guard buffer.readableBytes > 0 else { return nil }
                let bytes = buffer.readSlice(length: min(limit, buffer.readableBytes)).map { Data($0.readableBytesView) }
                if paused && buffer.readableBytes <= Self.resumeThreshold {
                    paused = false
                    resume = true
                }
                return bytes
            }
            if resume { resumeReading() }
            if let available { return available }
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (wait: CheckedContinuation<Void, Error>) in
                    lock.withLock {
                        if closed || Task.isCancelled { wait.resume(throwing: VNCProtocolError.connectionClosed) }
                        else if buffer.readableBytes > 0 { wait.resume() }
                        else if reader != nil { wait.resume(throwing: VNCProtocolError.protocolViolation("Overlapping reads")) }
                        else { reader = wait }
                    }
                }
            } onCancel: { self.terminate(remote: false) }
        }
    }

    func read(exactly count: Int) async throws -> Data {
        guard count >= 0 else { throw VNCProtocolError.protocolViolation("Invalid read size") }
        var bytes = Data()
        while bytes.count < count { bytes.append(try await read(upTo: count - bytes.count)) }
        return bytes
    }

    func send(_ data: Data) async throws {
        guard !lock.withLock({ closed }) else { throw VNCProtocolError.connectionClosed }
        guard !data.isEmpty else { return }
        let message = SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer(bytes: data)))
        do { try await channel.writeAndFlush(message).get() }
        catch { throw VNCProtocolError.connectionClosed }
    }

    func setDisconnectHandler(_ handler: (@Sendable (VNCProtocolError) -> Void)?) async {
        lock.withLock { if !closed { disconnected = handler } }
    }

    func close() async { terminate(remote: false) }

    func terminate(remote: Bool) {
        let callbacks = lock.withLock { () -> (CheckedContinuation<Void, Error>?, (@Sendable (VNCProtocolError) -> Void)?)? in
            guard !closed else { return nil }
            closed = true
            defer { reader = nil; disconnected = nil; buffer = ByteBuffer() }
            return (reader, disconnected)
        }
        guard let callbacks else { return }
        callbacks.0?.resume(throwing: VNCProtocolError.connectionClosed)
        if remote { callbacks.1?(.connectionClosed) }
        channel.close(promise: nil)
    }
}

final class ScreenChannel: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData
    private let tunnel: ScreenTunnel
    private let activated: @Sendable (ScreenTunnel) -> Void

    init(channel: Channel, activated: @escaping @Sendable (ScreenTunnel) -> Void) {
        tunnel = ScreenTunnel(channel: channel)
        self.activated = activated
    }

    func channelActive(context: ChannelHandlerContext) { activated(tunnel) }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        if case .byteBuffer(let bytes) = unwrapInboundIn(data).data { tunnel.append(bytes) }
    }
    func channelInactive(context: ChannelHandlerContext) { tunnel.terminate(remote: true) }
    func errorCaught(context: ChannelHandlerContext, error: Error) { tunnel.terminate(remote: true) }
}
