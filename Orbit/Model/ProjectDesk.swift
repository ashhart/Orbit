import Foundation
import Observation
import HarborBridge

enum ProjectTab: String, CaseIterable, Codable, Identifiable {
    case terminal = "Tern", files = "Files", activity = "Activity"
    var id: Self { self }
    var icon: String {
        switch self {
        case .terminal: "terminal"
        case .files: "folder"
        case .activity: "waveform.path.ecg"
        }
    }
}

@MainActor @Observable final class ProjectDesk {
    private(set) var tab: ProjectTab?
    private(set) var terminal: Session?
    private(set) var files: Session?
    var draft: AgentDraft?
    var capturing = false
    var showNewShell = false
    var showTests = false
    private var desired: ProjectTab?
    private var resume: ProjectReference?
    @ObservationIgnored private var pausedDrafts: Workspaces.PausedDrafts?
    private var initialized = false
    @ObservationIgnored private weak var host: Session?

    func restore(in session: Session) {
        host = session
        if !initialized {
            desired = session.request.panel
            resume = session.request.continuation?.workspace
            initialized = true
        }
        if let desired { select(desired, in: session) }
    }

    func select(_ page: ProjectTab, in session: Session) {
        guard session.phase == .connected, !session.observing, !session.suspended, !session.requiresUnlock,
              session.desktop != nil, session.tunneled, let secured = session.ssh else {
            session.notice = "Use Screen over SSH in Control mode to open a workspace."
            return
        }
        do {
            host = session
            if page != .terminal { terminal?.console?.hideKeyboard() }
            if page == .files && files == nil { files = try child(.files, session, secured) }
            if page == .terminal && terminal == nil {
                terminal = try child(.workspaces, session, secured)
                resume = nil
            }
            desired = page
            tab = page
        } catch { session.notice = error.localizedDescription }
    }

    private func child(_ service: Service, _ session: Session, _ secured: SSHConnection) throws -> Session {
        let (channel, parent) = try secured.workspaceChannel()
        let child = Session(Launch(mac: session.mac, service: service, only: session.route))
        child.inheritConnection(session, ssh: channel)
        child.panelAction = { [weak self, weak session] page in
            guard let self, let session else { return }
            if let page { self.select(page, in: session) } else { self.hide() }
        }
        child.onClose = { [weak self] in self?.hide() }
        channel.receive = { [weak child, weak channel] event in
            guard let child, let channel, !child.closed else { return }
            child.handle(event, from: channel, host: "")
        }
        if service == .files { child.files = RemoteBrowser(parent: parent) }
        if let board = child.workspaces {
            if let resume { board.requestResume(resume) }
            board.connect(channel, username: session.account, restoring: pausedDrafts)
            pausedDrafts = nil
        }
        return child
    }

    func switchProject(_ item: Workspace) {
        guard let terminal, let board = terminal.workspaces, board.busy == nil, let host,
              board.isRunning(item), board.records.contains(item) else { return }
        select(.terminal, in: host)
        if board.selection != item {
            terminal.console?.end()
            terminal.console = nil
            board.open(item)
        }
    }

    func hide() {
        terminal?.console?.hideKeyboard()
        tab = nil
        desired = nil
    }

    func setActive(_ value: Bool) {
        for child in [terminal, files].compactMap({ $0 }) {
            child.requiresUnlock = !value
            child.workspaces?.interactive = value
            if !value { child.console?.hideKeyboard(); child.files?.conceal() }
        }
        if !value { draft = nil; showNewShell = false; showTests = false }
    }

    func stop() {
        if let item = terminal?.workspaces?.selection { resume = ProjectReference(item) }
        if host?.closed == true {
            pausedDrafts = nil
        } else if host?.phase == .paused, let board = terminal?.workspaces {
            pausedDrafts = board.takeDraftsForPause()
        }
        terminal?.close()
        files?.close()
        terminal = nil
        files = nil
        draft = nil
        tab = nil
        capturing = false
    }
}
