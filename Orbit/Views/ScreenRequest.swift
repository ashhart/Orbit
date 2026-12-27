import SwiftUI
import HarborBridge
import PhotosUI
import ImageIO

struct AgentDraft: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct ScreenRequest: View {
    let draft: AgentDraft
    let board: Workspaces
    let host: String
    @Environment(\.dismiss) private var dismiss
    @State private var instructions = ""
    @FocusState private var composing: Bool
    @State private var directory = "~"
    @State private var confirm = false
    @State private var error: String?
    @State private var notify = true
    @State private var photo: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var importing = false
    private var image: UIImage { selectedImage ?? draft.image }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("Screen capture to send")
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("Choose a screenshot from Photos", systemImage: "photo.on.rectangle")
                    }
                    if selectedImage != nil {
                        Button("Use remote desktop") { photo = nil; selectedImage = nil }
                    }
                    TextField("What should OMP investigate?", text: $instructions, axis: .vertical)
                        .lineLimit(3...8).focused($composing).accessibilityIdentifier("ompNote")
                    LabeledContent("Project") {
                        TextField("Folder on computer", text: $directory)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().multilineTextAlignment(.trailing)
                    }
                    Toggle("Agent alerts", isOn: $notify).accessibilityIdentifier("reviewAlerts")
                } footer: {
                    Text("Review the entire screen for sensitive content. Orbit uploads this image, note and a status extension to \(host) over SFTP. OMP may send them to its configured model provider. The extension removes the staged image and note when a turn starts. OMP history can retain copies.")
                }
                if let info = board.inventory, !info.hasOMP || !info.hasTmux {
                    Section { Text("Install OMP and tmux in SSH workspaces before sending a screenshot.") }
                }
                if let message = board.message { Text(message).foregroundStyle(.orange) }
                if board.busy != nil { ProgressView("Preparing workspace…") }
            }
            .task(id: photo) {
                guard let photo else { importing = false; return }
                importing = true
                defer { if !Task.isCancelled { importing = false } }
                do {
                    guard let data = try await photo.loadTransferable(type: Data.self),
                          data.count <= 40_000_000, let source = CGImageSourceCreateWithData(data as CFData, nil),
                          let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                            kCGImageSourceThumbnailMaxPixelSize: 3840
                          ] as CFDictionary) else { throw WorkspaceError.tooLarge }
                    try Task.checkCancellation()
                    selectedImage = UIImage(cgImage: decoded)
                } catch { if !Task.isCancelled { self.error = "Couldn’t load that picture. Try a smaller screenshot." } }
            }
            .onAppear {
                directory = board.selection?.directory ?? board.records.first?.directory ?? "~"
                if let current = board.selection, JobInbox.shared.events[current.id.uuidString]?.phase == .failed {
                    instructions = "Investigate the failed " + current.name + " run in this folder and explain what failed."
                }
            }
            .navigationTitle("Ask Oh My Pi").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Review") { composing = false; confirm = true }.accessibilityIdentifier("reviewOMP")
                        .disabled(importing || instructions.trim.isEmpty || board.inventory?.hasOMP != true ||
                                  board.inventory?.hasTmux != true || board.busy != nil)
                }
            }
            .confirmationDialog("Send this screen and request to a new OMP workspace on \(host)?",
                                isPresented: $confirm, titleVisibility: .visible) {
                Button("Send to OMP") { submit() }
                Button("Cancel", role: .cancel) {}
            }
            .problem($error)
        }
    }

    private func submit() {
        do {
            let surface: AgentSurface = board.inventory?.hasTern == true ? .ternPlain : .terminal
            let plan = try AgentLaunch(surface: surface, directory: directory.trim)
            guard let image = self.image.jpegData(compressionQuality: 0.88), image.count <= 12_000_000,
                  instructions.utf8.count <= 12000 else { error = "The image or note is too large."; return }
            if notify { JobInbox.shared.requestPermission() }
            let title = "Screen review · " + Date.now.formatted(date: .omitted, time: .shortened)
            board.create(name: title, kind: .agent, plan: plan, track: notify,
                         request: AgentInput(image: image, instructions: instructions))
            dismiss()
        } catch { self.error = "Choose an absolute folder or a path starting with ~/." }
    }
}
