import SwiftUI
import UserNotifications
import Observation

@MainActor @Observable final class JobInbox {
    static let shared = JobInbox()
    private(set) var events: [String: JobEvent] = [:]
    var pending: JobEvent?
    private(set) var permission: UNAuthorizationStatus = .notDetermined
    @ObservationIgnored private var watchers = [UUID: Task<Void, Never>]()
    @ObservationIgnored private var watched = [UUID: Set<UUID>]()
    @ObservationIgnored private var connections = [UUID: Source]()
    private final class Source {
        weak var channel: SSHConnection?
        init(_ channel: SSHConnection) { self.channel = channel }
    }
    private static let storeKey = "recentAgentStates"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storeKey),
           let saved = try? JSONDecoder().decode([String: JobEvent].self, from: data) {
            events = saved.filter { $0.value.valid(for: $0.value.host) }
        }
    }

    func requestPermission() {
        Task {
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            permission = await center.notificationSettings().authorizationStatus
        }
    }

    func follow(_ id: UUID, on host: UUID, via channel: SSHConnection) {
        watched[host, default: []].insert(id)
        if connections[host]?.channel === channel && watchers[host] != nil { return }
        watchers[host]?.cancel()
        let source = Source(channel)
        connections[host] = source
        watchers[host] = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let ids = self.watched[host], !ids.isEmpty, source.channel != nil else { break }
                if UIApplication.shared.applicationState == .active {
                    await self.check(source, host, Array(ids))
                }
                do { try await Task.sleep(for: .seconds(9)) } catch { break }
            }
            if let self, self.connections[host] === source {
                self.watchers[host] = nil
                self.connections[host] = nil
            }
        }
    }

    private func check(_ source: Source, _ host: UUID, _ ids: [UUID]) async {
        for start in stride(from: 0, to: ids.count, by: 64) {
            guard let channel = source.channel, !Task.isCancelled else { return }
            let batch = Array(ids.dropFirst(start).prefix(64))
            guard let data = try? await channel.run(.events(batch)), !Task.isCancelled else { return }
            for line in data.split(separator: 10) where line.count <= 512 {
                guard let event = try? JSONDecoder().decode(JobEvent.self, from: Data(line)),
                      batch.contains(event.job), watched[host]?.contains(event.job) == true else { continue }
                receive(event, on: host)
            }
        }
    }

    func acceptReported(_ reports: [JobEvent]) {
        for (host, group) in Dictionary(grouping: reports, by: \.host) {
            guard let records = try? WorkspaceBook(macID: host).all() else { continue }
            let allowed = Set(records.filter { $0.monitored == true }.map(\.id))
            for event in group where allowed.contains(event.job) { receive(event, on: host) }
        }
    }

    func latest(on host: UUID) -> JobEvent? {
        events.values.filter { $0.valid(for: host) }.max { $0.time < $1.time }
    }

    func receive(_ event: JobEvent, on host: UUID, notify: Bool = true) {
        guard event.valid(for: host) else { return }
        let key = event.job.uuidString
        if let previous = events[key], previous.id == event.id || previous.time > event.time { return }
        events[key] = event
        save()
        WatchBridge.shared.publish()
        guard notify, event.phase != .running, Date().timeIntervalSince(event.date) < 600,
              !PushRegistration.shared.active else { return }
        let content = UNMutableNotificationContent()
        content.title = "Orbit · Workspace"
        content.body = event.phase.title
        content.sound = .default
        content.threadIdentifier = key
        content.userInfo = ["orbit": String(decoding: (try? JSONEncoder().encode(event)) ?? Data(), as: UTF8.self)]
        let request = UNNotificationRequest(identifier: key, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    func stop(_ id: UUID) {
        for host in Array(watched.keys) { watched[host]?.remove(id) }
        events[id.uuidString] = nil
        save()
    }

    func remove(_ host: UUID) {
        watchers.removeValue(forKey: host)?.cancel()
        watched[host] = nil
        connections[host] = nil
        events = events.filter { $0.value.host != host }
        save()
    }

    private func save() {
        events = events.filter { $0.value.valid(for: $0.value.host) }
        UserDefaults.standard.set(try? JSONEncoder().encode(events), forKey: Self.storeKey)
    }
}

struct JobList: View {
    let computer: UUID
    private let inbox = JobInbox.shared
    var body: some View {
        let records = (try? WorkspaceBook(macID: computer).all()) ?? []
        let states = inbox.events.values.filter { $0.valid(for: computer) }.sorted { $0.time > $1.time }
        if !states.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Recent jobs").font(.subheadline.bold())
                ForEach(states.prefix(6)) { event in
                    HStack {
                        Image(systemName: event.phase.symbol)
                            .foregroundStyle(event.phase == .waiting ? Color.orange : Color.action)
                        VStack(alignment: .leading) {
                            Text(records.first { $0.id == event.job }?.name ?? "Oh My Pi").font(.subheadline)
                            Text(event.phase.title).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(event.date, style: .relative).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
