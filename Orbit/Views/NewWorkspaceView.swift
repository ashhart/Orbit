import SwiftUI
import HarborBridge

extension WorkspaceKind: Identifiable { var id: Self { self } }

struct NewWorkspaceView: View {
    let board: Workspaces
    let kind: WorkspaceKind
    let allowNative: Bool
    @State private var useNative = false
    @State private var track = false
    private var nativeAgent: Bool { allowNative && (useNative || board.inventory?.hasTmux != true) }
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var folder = "~"
    @State private var model = ""
    @State private var handoff = ""
    @State private var resume = 0
    @State private var sessionID = ""
    @State private var chooseModel = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if allowNative && board.inventory?.hasTmux == true {
                        Toggle("Tern on Mac", isOn: $useNative).accessibilityIdentifier("nativeAgent")
                    } else if nativeAgent {
                        Label("Tern on Mac", systemImage: "macwindow")
                    }
                    if !nativeAgent {
                        LabeledContent("Name") {
                            TextField("\(kind.rawValue) \(board.records.count + 1)", text: $name)
                                .multilineTextAlignment(.trailing).accessibilityIdentifier("workspaceName")
                        }
                    }
                    LabeledContent("Folder") {
                        TextField("~/Projects", text: $folder).font(.system(.body, design: .monospaced))
                            .multilineTextAlignment(.trailing).accessibilityIdentifier("workspaceFolder")
                    }
                } header: { GroupTitle("Workspace") } footer: {
                    Text("Use ~ for your home folder, or enter a path such as ~/Projects.")
                }
                if kind == .agent {
                    if !nativeAgent {
                        Section {
                            Toggle("Agent alerts", isOn: $track).accessibilityIdentifier("agentAlerts")
                        } footer: {
                            Text("Adds a status-only OMP extension to this workspace. Orbit will tell you when a turn ends or needs input.")
                        }
                    }
                    Section {
                        LabeledContent("Model") {
                            TextField("Host default", text: $model)
                                .multilineTextAlignment(.trailing).accessibilityIdentifier("ompModel")
                        }
                        Button("Browse host models", systemImage: "square.grid.2x2") { chooseModel = true }
                        LabeledContent("Handoff") {
                            TextField("Optional", text: $handoff).multilineTextAlignment(.trailing)
                        }
                    } header: { GroupTitle("Oh My Pi") } footer: {
                        Text("Use provider/model selectors. A handoff switches models when OMP starts editing.")
                    }
                    Section {
                        Picker("Conversation", selection: $resume) {
                            Text("Host default").tag(0)
                            Text("Continue latest").tag(1)
                            Text("Choose in OMP").tag(2)
                            Text("Resume by ID").tag(3)
                        }
                        if resume == 3 { TextField("Conversation ID", text: $sessionID) }
                    }
                }
                Section {
                    if nativeAgent {
                        Text("Start opens a new Oh My Pi tab in Stencil Tern on your Mac, then connects to Screen Sharing.")
                    } else {
                        Label(kind == .agent ? (board.inventory?.hasTern == true ? "Runs tern plain omp" : "Runs omp") : "Starts your login shell",
                              systemImage: "terminal")
                        Text("Start creates a persistent tmux workspace on this host. Disconnect and reopen the workspace to resume it.")
                            .font(.subheadline).foregroundStyle(Color.muted)
                    }
                }
            }
            .scrollContentBackground(.hidden).background { OrbitBackdrop(quiet: true) }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .navigationTitle(kind == .agent ? "Oh My Pi" : "New shell")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start", action: start).disabled(board.busy != nil)
                        .accessibilityIdentifier("startWorkspace")
                }
            }
            .navigationDestination(isPresented: $chooseModel) {
                ModelPicker(board: board, choice: $model)
            }
            .problem($error)
        }.tint(.action)
    }

    private func start() {
        let title = name.trim.isEmpty ? "\(kind.rawValue) \(board.records.count + 1)" : name.trim
        guard title.count <= 80, !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { error = "Use up to 80 characters for the name."; return }
        let continuation: AgentResume = switch resume {
        case 1: .latest
        case 2: .picker
        case 3: .identifier(sessionID.trim)
        default: .useHostDefault
        }
        do {
            let launch = try AgentLaunch(surface: nativeAgent ? .ternDesktop : (board.inventory?.hasTern == true ? .ternPlain : .terminal),
                                         directory: folder.trim, model: model.trim, handoff: handoff.trim, resume: continuation)
            if nativeAgent { board.startInTern(launch) }
            else {
                if track { JobInbox.shared.requestPermission() }
                board.create(name: title, kind: kind, plan: launch, track: track)
            }
            dismiss()
        } catch LaunchError.invalidDirectory { error = WorkspaceError.invalidDirectory.localizedDescription }
        catch LaunchError.invalidIdentifier { error = "Enter a session ID using letters, digits, hyphens or underscores." }
        catch { self.error = "Check the model selectors and try again." }
    }
}

private struct ModelPicker: View {
    let board: Workspaces
    @Binding var choice: String
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        List {
            if board.busy == .loadingModels { ProgressView("Loading models…") }
            else if let problem = board.modelError { Text(problem); Button("Retry") { board.loadModels() } }
            else if board.models.isEmpty { Text("No chat models found. You can enter a model manually.") }
            ForEach(board.models.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.selector.localizedCaseInsensitiveContains(search) }) { entry in
                Button {
                    choice = entry.selector
                    dismiss()
                } label: {
                    VStack(alignment: .leading) {
                        Text(entry.name).foregroundStyle(Color.ink)
                        Text(entry.selector).font(.caption.monospaced()).foregroundStyle(Color.muted)
                    }
                }
            }
        }.navigationTitle("Host models").searchable(text: $search)
            .task { if board.models.isEmpty { board.loadModels() } }
    }
}
