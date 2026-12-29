import SwiftUI
import PhotosUI
import AVFoundation

struct ChatComposer: View {
    @Bindable var chat: ChatStore
    let host: String
    let scroll: () -> Void
    @Environment(\.scenePhase) private var phase
    @FocusState private var focused: Bool
    @State private var selected: PhotosPickerItem?
    @State private var importing = false
    @State private var voice = ChatVoice()
    @State private var confirmStop = false
    @State private var stopTarget: UUID?
    @State private var confirmQueue = false
    @State private var confirmImage = false
    @State private var picking = false
    @State private var pickerEpoch: UUID?
    @State private var review: ChatFileConsent?

    private var listening: Bool { voice.recording || voice.starting || voice.finishing }
    private var shouldStop: Bool { chat.running && chat.run != nil && chat.draft.trim.isEmpty && chat.photo == nil && chat.documents.items.isEmpty }
    private var sendEnabled: Bool { chat.canSend && !listening && !importing && !chat.isShortcut }

    var body: some View {
        VStack(spacing: 6) {
            if let notice = chat.notice {
                HStack {
                    Text(notice).font(.footnote).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { chat.notice = nil } label: {
                        Image(systemName: "xmark").frame(width: 34, height: 34)
                    }.accessibilityLabel("Dismiss message")
                }
                .padding(.horizontal, 8)
            }
            if chat.queued {
                Label("Message queued", systemImage: "clock")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if chat.documents.busy { ChatFileProgress(transfer: chat.documents) }
            if !chat.approvals.isEmpty || chat.waiting {
                if chat.pending != nil { ProgressView() }
            } else {
                if chat.enhanced && !listening { ChatSuggestions(chat: chat) }
                VStack(spacing: 4) {
                    if !chat.documents.items.isEmpty { ChatDocumentTray(chat: chat) }
                    if let bytes = chat.photo, let image = UIImage(data: bytes) {
                        attachment(image)
                    }
                    if listening { recording }
                    if chat.documents.messageBytes(chat.draft) > ChatRequest.textLimit {
                        Text(chat.documents.items.isEmpty ? "Shorten your message or send it in parts." :
                             ChatDocumentIssue.tooLong.localizedDescription)
                            .font(.caption).foregroundStyle(.orange).padding(.horizontal, 12)
                    }
                    TextField("Message Oh My Pi", text: $chat.draft, axis: .vertical)
                        .lineLimit(1...5)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.sentences)
                        .padding(.top, 10).padding(.bottom, 1).padding(.horizontal, 13)
                        .disabled(!chat.canCompose || listening)
                        .accessibilityIdentifier("chatDraft")
                    if !listening {
                        HStack(spacing: 0) {
                            picker
                            actions
                            if chat.enhanced { modelButton }
                            Spacer(minLength: 0)
                            mic
                            sendButton
                        }
                    }
                }
                .padding(5)
                .background(Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(focused ? Color.action.opacity(0.5) : Color.secondary.opacity(0.22), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.045), radius: 8, y: 3)
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $picking) {
            SystemPicker(types: [.data], multiple: true) { urls in
                picking = false
                guard let pickerEpoch, phase != .background else { return }
                chat.attach(urls, in: pickerEpoch)
            }
        }
        .sheet(item: $review) { selection in
            ChatFileReview(chat: chat, host: host, selection: selection, send: deliver)
                .privateWhileInactive()
        }
        .task(id: selected) {
            guard let selected else { return }
            let epoch = chat.epoch
            importing = true
            defer { if !Task.isCancelled { importing = false; self.selected = nil } }
            do {
                guard let data = try await selected.loadTransferable(type: Data.self) else { throw WorkspaceError.tooLarge }
                let photo = try await ChatPhoto.jpeg(data)
                guard !Task.isCancelled, epoch == chat.epoch else { return }
                chat.photo = photo
            } catch {
                if !Task.isCancelled { chat.notice = "Couldn’t prepare this photo. Choose another image." }
            }
        }
        .onChange(of: focused) { if focused { scroll() } }
        .onChange(of: chat.sheet) { _, sheet in
            if sheet != nil { focused = false; voice.stop() }
        }
        .onChange(of: voice.error) {
            guard let issue = voice.error else { return }
            chat.notice = issue
            voice.error = nil
            focused = true
        }
        .onChange(of: phase) {
            if phase == .background || (voice.recording && phase != .active) { voice.stop() }
        }
        .onChange(of: chat.epoch) {
            voice.stop(); selected = nil; importing = false
            review = nil; picking = false; pickerEpoch = nil
        }
        .onChange(of: chat.canCompose) { if !chat.canCompose { voice.stop() } }
        .onDisappear { voice.stop(); importing = false; selected = nil }
        .alert("Stop the response?", isPresented: $confirmStop) {
            Button("Stop", role: .destructive) { chat.stop(stopTarget) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Queue this message?", isPresented: $confirmQueue) {
            Button("Queue") { deliver() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("OMP will receive your message after the current response.")
        }
        .alert("Send this photo to OMP?", isPresented: $confirmImage) {
            Button(chat.running ? "Queue" : "Send") { deliver() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This photo will go to the current session on your Mac. OMP may share it with the model provider and keep it in your history.")
        }
    }

    private func deliver() {
        guard sendEnabled else { return }
        chat.submit()
        scroll()
    }

    private var actions: some View {
        Menu {
            Button("Attach Files", systemImage: "paperclip") {
                focused = false
                pickerEpoch = chat.epoch
                picking = true
            }.accessibilityIdentifier("pickChatDocuments")
            if chat.enhanced {
                Button("Project File", systemImage: "at") { chat.show(.files) }
                Button("Git Changes", systemImage: ChatPane.changes.icon) { chat.show(.changes) }
                Divider()
                Button("Chat Commands", systemImage: "command") { chat.show(.help) }
                Button("New Conversation", systemImage: "square.and.pencil") { chat.show(.sessions, new: true) }
            }
        } label: {
            Image(systemName: "plus.circle").font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color.action).frame(width: 40, height: 44)
        }
        .disabled(!chat.canCompose || importing)
        .accessibilityLabel("Actions").accessibilityIdentifier("chatTools")
    }

    private var modelButton: some View {
        Button { chat.show(.models) } label: {
            HStack(spacing: 4) {
                Text(chat.model.isEmpty ? "Model" : chat.model)
                    .lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            .padding(.horizontal, 9).frame(height: 31)
            .background(Color.secondary.opacity(0.09), in: Capsule())
            .frame(height: 44).contentShape(Rectangle())
        }.accessibilityIdentifier("chatModel").disabled(chat.documents.busy)
    }

    private var picker: some View {
        PhotosPicker(selection: $selected, matching: .images) {
            Group {
                if importing { ProgressView() }
                else { Image(systemName: "photo").font(.system(size: 20, weight: .medium)) }
            }
            .foregroundStyle(Color.action)
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(listening || !chat.canCompose || importing)
        .accessibilityLabel("Attach photo").accessibilityIdentifier("chatPhoto")
    }

    private var mic: some View {
        Button {
            focused = false
            chat.notice = nil
            Task { await voice.start(draft: chat.draft) { chat.draft = $0 } }
        } label: {
            Image(systemName: "mic").font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color.action).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(!chat.canCompose || importing)
        .accessibilityLabel("Dictate message")
    }

    private var sendButton: some View {
        Button {
            if shouldStop { stopTarget = chat.run; confirmStop = true }
            else if !chat.documents.items.isEmpty { focused = false; review = ChatFileConsent(chat) }
            else if chat.photo != nil { confirmImage = true }
            else if chat.running { confirmQueue = true }
            else { deliver() }
        } label: {
            ZStack {
                Circle().fill(shouldStop ? Color.primary : sendEnabled ? Color.orbit : Color.secondary.opacity(0.13))
                    .frame(width: 37, height: 37)
                if chat.pending != nil { ProgressView().controlSize(.small) }
                else if shouldStop {
                    RoundedRectangle(cornerRadius: 2.5).fill(Color(uiColor: .systemBackground)).frame(width: 13, height: 13)
                } else {
                    Image(systemName: chat.running ? "text.badge.plus" : "arrow.up")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(sendEnabled ? .white : Color.secondary.opacity(0.68))
                }
            }.frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(shouldStop ? "Stop response" : chat.running ? "Queue" : "Send")
        .accessibilityIdentifier(shouldStop ? "chatStop" : "chatSend")
        .disabled(shouldStop ? !chat.canCompose : !sendEnabled)
    }

    private var recording: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: voice.recording)
                .foregroundStyle(.red)
            Text(voice.starting ? "Starting microphone…" : voice.finishing ? "Transcribing…" : "Dictating").font(.subheadline)
            if voice.recording { Text(String(format: "0:%02d", voice.seconds)).font(.caption.monospacedDigit()) }
            Spacer()
            Button(voice.recording ? "Done" : "Cancel") {
                if voice.recording { voice.finish() } else { voice.stop() }
            }
                .font(.subheadline.bold()).foregroundStyle(Color.action).frame(minHeight: 44)
        }.padding(.horizontal, 14)
    }

    private func attachment(_ image: UIImage) -> some View {
        HStack {
            Image(uiImage: image).resizable().scaledToFill().frame(width: 62, height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text("Photo").font(.subheadline)
            Spacer()
            Button { chat.photo = nil } label: {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
            }.accessibilityLabel("Remove photo").disabled(!chat.canCompose)
        }.padding(.top, 5).padding(.leading, 5)
    }
}
