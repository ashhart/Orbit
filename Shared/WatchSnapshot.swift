import Foundation
import Compression

// This is the entire watch payload. It has no account, connection or collector configuration.
struct WatchDevice: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let symbol: String
    let folder: String?
    let reading: StatusReading?
    var job: JobEvent?
}

struct WatchSnapshot: Codable, Equatable, Sendable {
    static let contextLimit = 48 * 1024
    private static let maximumBytes = 4 * 1024 * 1024
    let created: Date
    let enabled: Bool
    let devices: [WatchDevice]

    enum Failure: Error { case invalid }

    func encoded() throws -> Data {
        let raw = try JSONEncoder().encode(self)
        guard raw.count <= Self.maximumBytes else { throw Failure.invalid }
        var destination = [UInt8](repeating: 0, count: raw.count + 8192)
        let count = raw.withUnsafeBytes { bytes in
            compression_encode_buffer(&destination, raw.count + 8192, bytes.bindMemory(to: UInt8.self).baseAddress!,
                                      raw.count, nil, COMPRESSION_ZLIB)
        }
        guard count > 0 else { throw Failure.invalid }
        var packet = Data([1])
        var size = UInt32(raw.count).bigEndian
        withUnsafeBytes(of: &size) { packet.append(contentsOf: $0) }
        packet.append(contentsOf: destination.prefix(count))
        return packet
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count > 5, data.count <= maximumBytes + 8197, data.first == 1 else { throw Failure.invalid }
        let length = data.dropFirst().prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard length > 0, length <= UInt32(maximumBytes) else { throw Failure.invalid }
        let size = Int(length)
        var bytes = [UInt8](repeating: 0, count: size + 1)
        let count = data.withUnsafeBytes { source in
            compression_decode_buffer(&bytes, size + 1, source.bindMemory(to: UInt8.self).baseAddress!.advanced(by: 5),
                                      data.count - 5, nil, COMPRESSION_ZLIB)
        }
        guard count == size else { throw Failure.invalid }
        let result = try JSONDecoder().decode(Self.self, from: Data(bytes.prefix(count)))
        guard result.enabled || result.devices.isEmpty,
              Set(result.devices.map(\.id)).count == result.devices.count,
              result.devices.allSatisfy({ $0.reading?.metrics?.valid != false }) else { throw Failure.invalid }
        return result
    }
}
