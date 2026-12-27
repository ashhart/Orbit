import SwiftUI
import HarborBridge

struct TestRunSheet: View {
    let board: Workspaces
    let host: String
    @State private var selection = ProjectTest.swift
    @State private var directory = "~"
    @State private var alerts = true
    @State private var confirm = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Command", selection: $selection) {
                        ForEach(ProjectTest.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    TextField("Project folder", text: $directory)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("testDirectory")
                    Toggle("Notify when finished", isOn: $alerts).accessibilityIdentifier("testAlerts")
                } header: { Text("On \(host)") } footer: {
                    Text("Runs project code in a new persistent terminal. Only run tests for projects you trust. The result uses the command’s exit status.")
                }
            }
            .navigationTitle("Run tests").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Review") { confirm = true }.disabled(directory.trim.isEmpty || board.busy != nil)
                }
            }
            .onAppear { directory = board.selection?.directory ?? board.records.first?.directory ?? "~" }
            .confirmationDialog("Run \(selection.rawValue) in \(directory.trim) on \(host)?",
                                isPresented: $confirm, titleVisibility: .visible) {
                Button("Run tests") {
                    do {
                        let plan = try AgentLaunch(directory: directory.trim)
                        if alerts { JobInbox.shared.requestPermission() }
                        board.create(name: selection.rawValue, kind: .shell, plan: plan, track: alerts, test: selection)
                        dismiss()
                    } catch { self.error = WorkspaceError.invalidDirectory.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            }
            .problem($error)
        }
    }
}
