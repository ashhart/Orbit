import Foundation

struct Collector: Codable, Equatable, Sendable {
    let id: UUID
    let url: URL
    let key: String

    enum Failure: LocalizedError {
        case address, key, response, denied
        var errorDescription: String? {
            switch self {
            case .address: "Enter a private HTTPS base address without a username, password or query."
            case .key: "Enter the read-only key from the collector."
            case .response: "Couldn’t read this collector. Check the address and your network."
            case .denied: "This collector refused the read-only key."
            }
        }
    }

    init(address: String, key: String) throws {
        guard let parts = URLComponents(string: address), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, let url = parts.url else { throw Failure.address }
        guard (32...128).contains(key.utf8.count),
              key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { throw Failure.key }
        id = UUID()
        self.url = url
        self.key = key
    }

    func setSubscriber(_ token: String?) async throws {
        var request = URLRequest(url: url.appendingPathComponent("v1/subscription"), timeoutInterval: 10)
        request.httpMethod = token == nil ? "DELETE" : "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        if let token { request.httpBody = Data(token.utf8) }
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (_, reply) = try await session.bytes(for: request)
        guard (reply as? HTTPURLResponse)?.statusCode == 204 else { throw Failure.response }
    }

    func fetch(after previous: FleetSnapshot? = nil) async throws -> FleetSnapshot {
        let last = previous?.collector == id ? previous : nil
        var endpoint = url.appendingPathComponent("v1/status")
        if let last { endpoint.append(queryItems: [URLQueryItem(name: "cursor", value: last.cursor)]) }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: last == nil ? 8 : 30)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 403 { throw Failure.denied }
        let limit = 2 * 1024 * 1024
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.expectedContentLength <= limit else {
            throw Failure.response
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.response }
            data.append(byte)
        }
        return try FleetSnapshot.decode(data, id: id, previous: last, date: .now)
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct FleetSnapshot: Codable, Sendable {
    private struct Reply: Decodable {
        struct Report: Decodable { let age: Int; let values: MachineMetrics; let events: [JobEvent]? }
        let complete: Bool
        let cursor: String
        let reports: [String: Report]
    }

    let collector: UUID
    let received: Date
    let cursor: String
    let devices: [String: StatusReading]
    var events: [JobEvent]?

    static func decode(_ data: Data, id: UUID, previous: FleetSnapshot?, date: Date) throws -> FleetSnapshot {
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        guard reply.complete || previous?.collector == id, (1...96).contains(reply.cursor.utf8.count),
              reply.reports.count <= 5000 else { throw Collector.Failure.response }
        var jobs = [JobEvent]()
        var records = reply.complete ? [:] : previous?.devices ?? [:]
        for (raw, report) in reply.reports {
            guard let uuid = UUID(uuidString: raw), report.values.valid, report.age >= 0 else {
                throw Collector.Failure.response
            }
            if let events = report.events {
                jobs.append(contentsOf: events.prefix(32).filter { $0.valid(for: uuid, now: date) })
            }
            let stamp = date.addingTimeInterval(-Double(min(report.age, 315_576_000)))
            records[uuid.uuidString] = StatusReading(checked: stamp, responds: true, sampled: stamp, metrics: report.values)
        }
        guard records.count <= 5000 else { throw Collector.Failure.response }
        return FleetSnapshot(collector: id, received: date, cursor: reply.cursor, devices: records, events: jobs)
    }

    func reading(_ id: UUID, at now: Date) -> StatusReading? {
        guard let sample = devices[id.uuidString] else { return nil }
        // Only declare a missed heartbeat when a fresh collector response confirms it.
        if received.timeIntervalSince(sample.checked) >= StatusReading.lifetime {
            return StatusReading(checked: received, responds: false)
        }
        return sample
    }
}

actor WidgetFeed {
    static let shared = WidgetFeed()
    private var ongoing: (id: UUID, task: Task<FleetSnapshot?, Never>)?
    private var lastAttempt: (id: UUID, date: Date)?

    func latest(force: Bool = false) async -> FleetSnapshot? {
        guard let config = StatusStorage.load(.collector, as: Collector.self) else { return nil }
        let stored = StatusStorage.load(.feed, as: FleetSnapshot.self)
        let last = stored?.collector == config.id ? stored : nil
        if !force, let last, (0..<60).contains(Date().timeIntervalSince(last.received)) { return last }
        if let ongoing, ongoing.id == config.id { return await ongoing.task.value }
        if !force, let lastAttempt, lastAttempt.id == config.id,
           (0..<60).contains(Date().timeIntervalSince(lastAttempt.date)) { return last }
        lastAttempt = (config.id, Date())
        let task = Task<FleetSnapshot?, Never> {
            guard let result = try? await config.fetch() else { return last }
            guard StatusStorage.load(.collector, as: Collector.self)?.id == config.id else { return nil }
            try? StatusStorage.save(result, to: .feed)
            return result
        }
        ongoing = (config.id, task)
        let result = await task.value
        if ongoing?.id == config.id { ongoing = nil }
        return result
    }
}
