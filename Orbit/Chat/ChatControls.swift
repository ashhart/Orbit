import Foundation
import Observation

struct ChatPanel: Decodable, Equatable, Sendable {
    struct Prompt: Decodable, Identifiable, Equatable, Sendable {
        let id: String
        let title: String
    }
    let version: Int
    var session: String?
    var folder: String?
    var project: String?
    var title: String?
    var provider: String?
    var selector: String?
    var effort: String?
    var levels: [String]?
    var tokens: Int?
    var window: Int?
    var planning: Bool?
    var plan: Prompt?
    var question: Prompt?
    var activity: ChatActivity?

    var fraction: Double? {
        guard let tokens, let window, tokens >= 0, window > 0 else { return nil }
        return min(1, Double(tokens) / Double(window))
    }
}

struct ChatActivity: Decodable, Equatable, Sendable {
    let job: UUID
    let id: UUID
    let time: TimeInterval
    let phase: String
    var session: String?
}

struct ChatEntry: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    var detail: String?
    var time: TimeInterval?
    var count: Int?
    var selected: Bool?
    var disabled: Bool?
    var side: String?
    var workspace: UUID?
}

struct ChatField: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let kind: String
    var required: Bool?
    var options: [ChatEntry]?
    var other: Bool?
    var initial: String?
    var placeholder: String?
}

struct ChatForm: Decodable, Equatable, Sendable {
    var text: String?
    let fields: [ChatField]
}

struct ChatAnswer: Encodable, Equatable, Sendable {
    let id: String
    var text = ""
    var options = [String]()
}

struct ChatPage: Decodable, Sendable {
    var entries: [ChatEntry]?
    var total: Int?
    var more: Bool?
    var title: String?
    var text: String?
    var truncated: Bool?
    var changed: Bool?
    var token: String?
    var tiers: [ChatEntry]?
    var form: ChatForm?
}

enum ChatPane: String, Identifiable, CaseIterable {
    case sessions, models, effort, context, changes, files, rename, plan, compact, alerts, help, question, review
    var id: String { rawValue }

    var title: String {
        switch self {
        case .sessions: "Project Conversations"
        case .models: "Model"
        case .effort: "Reasoning Effort"
        case .context: "Context"
        case .changes: "Git Changes"
        case .files: "Mention a File"
        case .rename: "Rename Conversation"
        case .plan: "Plan Mode"
        case .compact: "Compact Context"
        case .alerts: "Notifications"
        case .help: "Chat Commands"
        case .question: "OMP Questions"
        case .review: "OMP Plan"
        }
    }

    var icon: String {
        switch self {
        case .sessions: "clock.arrow.circlepath"
        case .models: "cpu"
        case .effort: "brain.head.profile"
        case .context: "chart.donut"
        case .changes: "plus.forwardslash.minus"
        case .files: "at"
        case .rename: "pencil"
        case .plan, .review: "list.bullet.clipboard"
        case .compact: "arrow.down.right.and.arrow.up.left"
        case .alerts: "bell"
        case .help: "command"
        case .question: "questionmark.bubble"
        }
    }
}

struct ChatProblem: LocalizedError {
    let code: String
    var errorDescription: String? {
        switch code {
        case "busy": "OMP is busy. Wait for it to finish."
        case "stale", "changed": "The data changed. Close this view and open it again."
        case "expired": "This request expired. Check the clocks on both devices."
        case "duplicate": "OMP already processed this request. Check the conversation."
        case "rejected": "OMP declined the request. Check the model and its settings."
        case "git": "Couldn’t read Git changes. Check that the project folder is in a Git repository."
        case "folder": "Open a project folder to select a file."
        case "file": "This file is unavailable."
        case "large": "There’s too much data to display. Open the terminal to continue."
        case "binary": "Open this binary file in Files."
        case "invalid": "Check your selection and try again."
        case "planMissing": "OMP hasn’t saved a plan for this conversation yet."
        case "disabled", "conflict": "Check the active modes and plan settings in OMP."
        case "timeout": "Your Mac didn’t confirm this request. Check the result before trying again."
        case "offline": "The connection to OMP was interrupted."
        case "version": "Run /reload in the OMP terminal to enable the new features."
        default: "This action is unavailable. Check the OMP terminal."
        }
    }
}

@MainActor final class ChatRPC {
    private struct Call {
        let continuation: CheckedContinuation<ChatPage, Error>
        let deadline: Task<Void, Never>
    }
    private var outstanding = [UUID: Call]()

    func send(_ packet: ChatRequest, on link: ChatLink) async throws -> ChatPage {
        try Task.checkCancellation()
        let id = packet.ticket
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { next in
                let timeout = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(packet.command == "compact" ? 150 : 16)) }
                    catch { return }
                    self?.fail(id, ChatProblem(code: "timeout"))
                }
                outstanding[id] = Call(continuation: next, deadline: timeout)
                do { try link.send(packet) }
                catch { fail(id, error) }
            }
        } onCancel: { Task { @MainActor [weak self] in self?.fail(id, CancellationError()) } }
    }

    func receive(_ packet: ChatPacket) {
        guard let ticket = packet.ticket, let call = outstanding.removeValue(forKey: ticket) else { return }
        call.deadline.cancel()
        if packet.code == "ok", let page = packet.payload { call.continuation.resume(returning: page) }
        else { call.continuation.resume(throwing: ChatProblem(code: packet.code ?? "")) }
    }

    func cancel() {
        for id in Array(outstanding.keys) { fail(id, ChatProblem(code: "offline")) }
    }

    private func fail(_ id: UUID, _ issue: Error) {
        guard let call = outstanding.removeValue(forKey: id) else { return }
        call.deadline.cancel()
        call.continuation.resume(throwing: issue)
    }
}
