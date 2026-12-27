import SwiftUI
import UserNotifications

final class OrbitDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Task { @MainActor in PushRegistration.shared.resume() }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        let value = token.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in await PushRegistration.shared.register(value) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Task { @MainActor in PushRegistration.shared.fail() }
    }

    nonisolated private func parse(_ info: [AnyHashable: Any]) -> JobEvent? {
        guard let text = info["orbit"] as? String, text.utf8.count < 512,
              let event = try? JSONDecoder().decode(JobEvent.self, from: Data(text.utf8)),
              event.valid(for: event.host) else { return nil }
        return event
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification, withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        guard let event = parse(notification.request.content.userInfo) else { completion([]); return }
        Task { @MainActor in
            JobInbox.shared.receive(event, on: event.host, notify: false)
            completion([.banner, .sound])
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completion: @escaping () -> Void) {
        let event = parse(response.notification.request.content.userInfo)
        Task { @MainActor in
            if let event {
                JobInbox.shared.receive(event, on: event.host, notify: false)
                JobInbox.shared.pending = event
            }
            completion()
        }
    }
}

@MainActor @Observable
final class PushRegistration {
    static let shared = PushRegistration()
    private static let slot = "orbit.job.subscription"
    private(set) var active = false
    private(set) var busy = false
    private(set) var problem: String?
    private(set) var linked = false
    @ObservationIgnored private var subscription: Collector?
    @ObservationIgnored private var timeout: Task<Void, Never>?

    var capable: Bool { Bundle.main.object(forInfoDictionaryKey: "OrbitPush") as? String == "YES" }

    func resume() {
        guard capable else { return }
        guard let value = try? Vault.read(Self.slot), let data = Data(base64Encoded: value),
              let configuration = try? JSONDecoder().decode(Collector.self, from: data) else { return }
        linked = true
        subscription = configuration
        begin()
    }

    func enable(key: String, url: URL) async {
        do {
            let details = try Collector(address: url.absoluteString, key: key)
            guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
                problem = "Allow Orbit notifications in Settings."
                return
            }
            subscription = details
            begin()
        } catch { problem = error.localizedDescription }
    }

    private func begin() {
        busy = true
        problem = nil
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            self?.fail()
        }
        UIApplication.shared.registerForRemoteNotifications()
    }

    func fail() {
        timeout?.cancel()
        busy = false
        active = false
        problem = "Couldn’t enable background delivery. Check the alerts key, private collector and APNs setup."
    }

    func register(_ token: String) async {
        guard let config = subscription, busy else { return }
        do {
            try await config.setSubscriber(token)
            guard subscription == config else { return }
            try Vault.write(JSONEncoder().encode(config).base64EncodedString(), to: Self.slot)
            active = true
            linked = true
            problem = nil
            busy = false
            timeout?.cancel()
        } catch { fail() }
    }

    func unlink() async {
        guard let config = subscription else { return }
        busy = true
        do {
            try await config.setSubscriber(nil)
            try Vault.remove(Self.slot)
            UIApplication.shared.unregisterForRemoteNotifications()
            subscription = nil
            linked = false
            active = false
            problem = nil
            busy = false
        } catch { fail() }
    }
}

struct AgentNotificationSettings: View {
    @State private var key = ""
    private let registration = PushRegistration.shared
    @State private var permission: UNAuthorizationStatus = .notDetermined

    var body: some View {
        Form {
            Section("Agent activity") {
                if permission == .denied, let settings = URL(string: UIApplication.openSettingsURLString) {
                    Link("Allow notifications in Settings", destination: settings)
                } else if permission == .notDetermined {
                    Button("Allow notifications") {
                        Task {
                            let center = UNUserNotificationCenter.current()
                            _ = try? await center.requestAuthorization(options: [.alert, .sound])
                            permission = await center.notificationSettings().authorizationStatus
                        }
                    }
                } else { Label("Notifications allowed", systemImage: "checkmark.circle.fill") }
                Text("Enable Agent alerts when starting an OMP workspace. Orbit monitors reported turns, questions and approval requests while connected. No terminal contents appear in notifications.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                if !registration.capable {
                    Text("This build supports local alerts. Background delivery needs a build signed for Apple Push Notifications.").font(.callout)
                } else if registration.linked {
                    LabeledContent("Delivery", value: registration.active ? "Registered" : "Pending")
                    Button("Disconnect background alerts", role: .destructive) {
                        Task { await registration.unlink() }
                    }
                } else if let url = StatusCenter.shared.collector?.url {
                    Text(url.host ?? "Private collector")
                    SecureField("Alerts pairing key", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Register this device") {
                        Task { await registration.enable(key: key.trim, url: url); key = "" }
                    }.disabled(key.trim.count < 32)
                } else {
                    Text("Connect your private collector in Status Widgets first.")
                }
                if registration.busy { ProgressView() }
                if let issue = registration.problem { Text(issue).font(.footnote).foregroundStyle(.orange) }
            } header: { Text("Background alerts · Optional") } footer: {
                Text("Requires the Orbit reporter with job events and an APNs-enabled collector. Registration shares this device’s push token with that collector. Apple Watch follows your notification mirroring preferences.")
            }.disabled(registration.busy)
        }
        .task { permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
        .navigationTitle("Agent notifications").navigationBarTitleDisplayMode(.inline)
    }
}
