import Foundation

struct AgentInput {
    let image: Data
    let instructions: String

    static func folder(_ id: UUID) -> String { ".orbit-job-" + id.uuidString.lowercased() }

    @MainActor static func stage(_ input: Self?, workspace: UUID, computer: UUID, alerts: Bool, over ssh: SSHConnection) async throws {
        guard let script = Bundle.main.url(forResource: "orbit-events", withExtension: "mjs") else {
            throw WorkspaceError.unavailable
        }
        let code = try String(contentsOf: script, encoding: .utf8)
            .replacingOccurrences(of: "ORBIT_COMPUTER_ID", with: computer.uuidString.lowercased())
            .replacingOccurrences(of: "ORBIT_WORKSPACE_ID", with: workspace.uuidString.lowercased())
            .replacingOccurrences(of: "ORBIT_ALERT_MODE", with: alerts ? "alerts" : "cleanup")
        var pending: [(String, Data)] = [("events.mjs", Data(code.utf8))]
        if let input {
            guard !input.instructions.trim.isEmpty, input.instructions.utf8.count <= 12000,
                  input.image.count <= 12_000_000, input.image.starts(with: [0xff, 0xd8]) else {
                throw WorkspaceError.tooLarge
            }
            pending += [("request.md", Data(input.instructions.utf8)), ("screen.jpg", input.image)]
        }
        let service = try await ssh.fileChannel()
        defer { service.close() }
        let directory = try RemoteItem.child(folder(workspace), of: try await service.resolve("."))
        let batch = try FileBatch(names: pending.map(\.0))
        try await service.makeDirectory(directory)
        var uploaded = [String]()
        do {
            for (item, url) in zip(pending, batch.urls) {
                try Task.checkCancellation()
                try item.1.write(to: url, options: [.atomic, .completeFileProtection])
                let path = try RemoteItem.child(item.0, of: directory)
                try await service.upload(url, to: path) { _, _ in }
                uploaded.append(path)
            }
        } catch {
            for file in uploaded { await service.discardStagedInput(file) }
            throw error
        }
    }
}
