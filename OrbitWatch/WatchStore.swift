import Foundation
import WatchConnectivity
import Observation

@MainActor @Observable
final class WatchStore: NSObject, WCSessionDelegate {
    private(set) var snapshot: WatchSnapshot?
    private(set) var loading = false
    private(set) var notice: String?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var pending = false
    @ObservationIgnored private var lastRequest = Date.distantPast
    private let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("OrbitStatus")

    override init() {
        super.init()
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-orbit-watch-gallery") {
            snapshot = .fixture
            return
        }
        #endif
        if let data = try? Data(contentsOf: file) { snapshot = try? WatchSnapshot.decode(data) }
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func refresh(force: Bool = false) {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-orbit-watch-gallery") { return }
        #endif
        guard !loading, WCSession.isSupported(),
              Date().timeIntervalSince(lastRequest) > (force ? 3 : 45) else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            pending = true
            notice = "iPhone unavailable"
            return
        }
        pending = false
        lastRequest = Date()
        notice = nil
        loading = true
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            self?.failed()
        }
        session.sendMessageData(Data([1])) { data in
            Task { @MainActor in
                if data == Data([1]) { return }
                if data.isEmpty { self.failed("Unlock iPhone") }
                else { self.receive(data) }
            }
        } errorHandler: { _ in Task { @MainActor in self.failed() } }
    }

    private func failed(_ message: String = "Sync unavailable") {
        timeout?.cancel()
        loading = false
        notice = message
    }

    private func receive(_ data: Data) {
        guard let incoming = try? WatchSnapshot.decode(data) else { failed(); return }
        timeout?.cancel()
        loading = false
        notice = nil
        guard incoming.created >= (snapshot?.created ?? .distantPast) else { return }
        snapshot = incoming
        if incoming.enabled && !incoming.devices.isEmpty {
            try? data.write(to: file, options: [.atomic, .completeFileProtection])
        } else { try? FileManager.default.removeItem(at: file) }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        let data = session.receivedApplicationContext["orbitStatus"] as? Data
        Task { @MainActor in
            if let data { self.receive(data) }
            self.refresh()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in if self.pending { self.refresh() } }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext["orbitStatus"] as? Data else { return }
        Task { @MainActor in self.receive(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        Task { @MainActor in self.receive(messageData) }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard file.metadata?["orbitStatus"] != nil, let data = try? Data(contentsOf: file.fileURL) else { return }
        Task { @MainActor in self.receive(data) }
    }
}
