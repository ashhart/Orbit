import SwiftUI
import CryptoKit

struct ProjectReference: Codable, Equatable {
    let id: UUID
    let kind: WorkspaceKind
    init(_ workspace: Workspace) { id = workspace.id; kind = workspace.kind }
}

struct SessionBookmark: Codable, Equatable {
    static let activity = "app.orbit.macremote.continue"
    enum Mode: String, Codable { case screen, terminal, projects, files }
    let issued: Date
    let identity: Data
    let mode: Mode
    let workspace: ProjectReference?
    let tab: ProjectTab?
    let observe: Bool

    static func identity(_ fingerprint: String, _ username: String) -> Data {
        Data(SHA256.hash(data: Data((fingerprint + "\0" + username).utf8)))
    }

    static func read(_ data: Data, now: Date = .now) -> Self? {
        guard data.count <= 1536, let value = try? JSONDecoder().decode(Self.self, from: data),
              value.identity.count == 32, (-30...600).contains(now.timeIntervalSince(value.issued)),
              !value.observe || (value.mode == .screen && value.tab == nil),
              value.tab == nil || value.mode == .screen,
              value.workspace == nil || value.mode == .projects || value.tab == .terminal else { return nil }
        return value
    }

    func matches(_ mac: Mac) -> Bool {
        guard !mac.username.isEmpty, let pin = try? Vault.read(mac.pinID) else { return false }
        return identity == Self.identity(pin, mac.username)
    }

    @MainActor func isSameSession(_ model: Session, request: Launch) -> Bool {
        guard mode != .terminal, model.phase == .connected, model.mac.sameLoginSettings(as: request.mac),
              model.service == request.service, model.observing == observe, model.project.tab == tab else { return false }
        let selected = model.project.terminal?.workspaces?.selection ?? model.workspaces?.selection
        return workspace?.id == selected?.id
    }

    func resolve(_ macs: [Mac]) -> Launch? {
        let matching = macs.filter(matches)
        guard matching.count == 1, let computer = matching.first,
              Date().timeIntervalSince(issued) <= 600 else { return nil }
        let service: Service
        switch mode {
        case .screen:
            guard computer.offersScreen, computer.options.tunnel else { return nil }
            service = .desktop
        case .projects: service = .workspaces
        case .terminal: service = .terminal
        case .files: service = .files
        }
        return Launch(mac: computer, service: service, observe: observe, panel: tab, continuation: self)
    }
}

extension Session {
    func bookmark(now: Date) -> SessionBookmark? {
        guard phase == .connected, !suspended, !requiresUnlock, !closed, !account.isEmpty,
              let pin = try? Vault.read(mac.pinID), ssh != nil, !embedded else { return nil }
        let mode: SessionBookmark.Mode
        switch service {
        case .desktop, .tern:
            guard tunneled else { return nil }
            mode = .screen
        case .terminal: mode = .terminal
        case .files: mode = .files
        case .workspaces: mode = .projects
        case .tools: return nil
        }
        let record = project.tab == .terminal ? project.terminal?.workspaces?.selection : workspaces?.selection
        return SessionBookmark(issued: now, identity: SessionBookmark.identity(pin, account),
                               mode: mode, workspace: record.map(ProjectReference.init), tab: project.tab,
                               observe: mode == .screen && observing)
    }
}

private struct SessionContinuity: ViewModifier {
    let model: Session
    @AppStorage("orbitHandoff") private var enabled = true
    @Environment(\.scenePhase) private var scene
    @State private var issued = Date()

    func body(content: Content) -> some View {
        content.userActivity(SessionBookmark.activity, element: enabled && scene == .active ? model.bookmark(now: issued) : nil) { entry, activity in
            activity.title = "Continue in Orbit"
            activity.isEligibleForHandoff = true
            activity.isEligibleForSearch = false
            activity.isEligibleForPublicIndexing = false
            activity.expirationDate = entry.issued.addingTimeInterval(600)
            if let data = try? JSONEncoder().encode(entry) { activity.userInfo = ["resume": data] }
        }
        .task(id: scene == .active && enabled) {
            guard enabled, scene == .active else { return }
            while !Task.isCancelled {
                issued = Date()
                do { try await Task.sleep(for: .seconds(180)) } catch { return }
            }
        }
    }
}

extension View {
    func sessionContinuity(_ session: Session) -> some View {
        modifier(SessionContinuity(model: session))
    }
}
