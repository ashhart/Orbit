import SwiftUI
import UserNotifications

struct ChatPanelView: View {
    let pane: ChatPane
    let chat: ChatStore
    let session: Session
    @State private var title = ""
    @State private var issue: String?
    @State private var alertsBusy = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(pane.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { chat.sheet = nil }
                            .disabled(chat.changing).accessibilityIdentifier("closeChatSheet")
                    }
                    if chat.changing {
                        ToolbarItem(placement: .confirmationAction) { ProgressView() }
                    }
                }
                .alert("Action Failed", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
                    Button("OK") { issue = nil }
                } message: { Text(issue ?? "") }
        }
        .tint(Color.action)
        .interactiveDismissDisabled(chat.changing)
        .onAppear { title = chat.displayTitle }
        .onChange(of: chat.epoch) { chat.sheet = nil }
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .sessions, .models, .files, .changes:
            ChatCatalog(pane: pane, chat: chat, session: session)
        case .context: ChatUsage(chat: chat)
        case .question: ChatQuestionView(chat: chat)
        case .review: ChatPlanReview(chat: chat)
        case .alerts: alerts
        case .effort: thinking
        case .rename: rename
        case .plan, .compact: mode
        case .help:
            List {
                Section {
                    ForEach(ChatShortcut.all) { action in
                        Button { chat.run(action, fromDraft: false) } label: { ChatShortcutRow(action: action) }
                            .accessibilityIdentifier("help." + action.id)
                    }
                } footer: {
                    Text("Type / for commands or @ to mention a file. Other OMP commands are available in the terminal.")
                }
            }
        }
    }

    private var idle: Bool { chat.canCompose && !chat.running }
    private var thinking: some View {
        List {
            Section {
                LabeledContent("Model", value: chat.model)
                if let current = chat.panel?.effort, !current.isEmpty {
                    LabeledContent("Current", value: current)
                }
            }
            let levels = chat.panel?.levels ?? []
            if levels.isEmpty {
                Text("OMP offers no reasoning levels for this model.")
                    .foregroundStyle(.secondary)
            } else {
                Section {
                    ForEach(levels, id: \.self) { level in
                        Button {
                            apply("effort", target: chat.panel?.selector, value: level)
                        } label: {
                            HStack {
                                Text(verbatim: level).foregroundStyle(.primary)
                                Spacer()
                                if chat.panel?.effort == level { Image(systemName: "checkmark").fontWeight(.bold) }
                            }
                        }.accessibilityIdentifier("effort." + level)
                        .disabled(!idle || chat.panel?.effort == level)
                    }
                } footer: {
                    Text(idle ? "Higher levels may use more tokens and take longer." : "Wait for the current task to finish.")
                }
            }
        }
    }

    private var rename: some View {
        Form {
            Section {
                TextField("Title", text: $title, axis: .vertical).lineLimit(1...3)
                    .accessibilityIdentifier("dialogName")
            } footer: {
                Text("OMP saves this title in your history on the Mac. Use up to 80 characters.")
            }
            Button("Save") { apply("rename", value: title.trim) }
                .disabled(!idle || title.trim.isEmpty || title.utf16.count > 80 || title.contains(where: \.isNewline))
                .accessibilityIdentifier("saveDialogName")
        }
    }

    private var mode: some View {
        let compact = pane == .compact
        let active = chat.panel?.planning == true
        return Form {
            Section {
                Label(chat.displayTitle, systemImage: pane.icon)
                if compact {
                    Text("OMP will summarize part of the conversation to free up context. This uses your configured model and may consume tokens.")
                } else {
                    Text(active ? "Once you leave plan mode, OMP can change the project again." :
                         "OMP will prepare a plan for you to review. You can suggest changes before it starts work.")
                }
            }
            Section {
                if active && !compact {
                    Button("Review Plan") { apply("openPlan") }
                        .disabled(!idle).accessibilityIdentifier("openPlan")
                }
                Button(compact ? "Compact Context" : active ? "Exit Plan Mode" : "Enter Plan Mode") {
                    if compact { apply("compact", choice: "confirm") }
                    else { apply("plan", choice: active ? "exit" : "enter") }
                }.disabled(!idle).accessibilityIdentifier("confirmChatMode")
            } footer: {
                if !idle { Text(chat.changing ? "Running…" : "Wait for the task to finish.") }
            }
        }
    }

    private func apply(_ command: String, target: String? = nil, value: String? = nil, choice: String? = nil) {
        Task {
            do {
                _ = try await chat.request(command, target: target, value: value, choice: choice, change: true)
                chat.sheet = nil
            } catch { issue = error.localizedDescription }
        }
    }

    private func eventTitle(_ phase: JobEvent.Phase) -> String {
        switch phase {
        case .waiting: "Response needed"
        case .running: "OMP is working"
        case .finished, .passed: "Response ready"
        case .stopped: "Stopped"
        case .failed: "Error"
        }
    }

    private var alerts: some View {
        let inbox = JobInbox.shared
        let workspace = chat.workspace
        return Form {
            Section {
                if workspace.monitored == true {
                    Label("Agent alerts were enabled when you created this session", systemImage: "bell.badge")
                } else {
                    Toggle("Questions and completed responses", isOn: Binding(
                        get: { inbox.chatEnabled(workspace.id) },
                        set: { next in
                            alertsBusy = true
                            Task {
                                await inbox.setChatAlerts(next, item: workspace, session: session)
                                alertsBusy = false
                            }
                        }
                    )).disabled(alertsBusy).accessibilityIdentifier("chatAlertsEnabled")
                }
            } header: { Text(chat.displayTitle) }
            footer: {
                Text("Orbit receives alerts over the active SSH connection. When you return, it checks the latest status from the past 24 hours. Notifications hide your chat text.")
            }
            if inbox.permission == .denied || (workspace.monitored == true && inbox.permission == .notDetermined) {
                Button("iOS Notification Settings", systemImage: "gear") {
                    if let address = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(address) }
                }
            } else if alertsBusy { ProgressView() }
            if inbox.chatEnabled(workspace.id), let latest = inbox.events[workspace.id.uuidString] {
                Section("Latest Event") {
                    HStack {
                        Label(eventTitle(latest.phase), systemImage: latest.phase.symbol)
                        Spacer()
                        Text(latest.date, style: .time).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Label("Directly between this device and your Mac", systemImage: "lock.shield")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .task { await inbox.refreshPermission() }
    }
}

struct ChatUsage: View {
    let chat: ChatStore
    @State private var categories = [ChatEntry]()
    private let names = ["messages":"Conversation", "systemContext":"Environment", "instructionFiles":"Project instructions",
                         "skills":"Skills", "systemTools":"Tools", "systemPrompt":"System prompt"]
    private let colors: [Color] = [.action, .orange, .teal, .indigo, .mint, .purple]

    private func boundary(_ end: Int, _ fraction: Double) -> Double {
        let sum = categories.reduce(0.0) { $0 + Double(max(0, $1.count ?? 0)) }
        let segment = categories.prefix(end).reduce(0.0) { $0 + Double(max(0, $1.count ?? 0)) }
        return min(1, fraction * (segment / max(sum, 1)))
    }

    var body: some View {
        List {
            if let panel = chat.panel, let amount = panel.fraction, let used = panel.tokens, let limit = panel.window {
                Section {
                    VStack(spacing: 12) {
                        ZStack {
                            Circle().stroke(Color.secondary.opacity(0.12), lineWidth: 11)
                            if categories.isEmpty {
                                Circle().trim(from: 0, to: amount).stroke(Color.action, lineWidth: 11)
                                    .rotationEffect(.degrees(-90))
                            } else {
                                ForEach(categories.indices, id: \.self) { i in
                                    Circle().trim(from: boundary(i, amount), to: boundary(i + 1, amount))
                                        .stroke(colors[i % colors.count], lineWidth: 11)
                                        .rotationEffect(.degrees(-90))
                                }
                            }
                            VStack(spacing: 4) {
                                Text(amount, format: .percent.precision(.fractionLength(0)))
                                    .font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                                Text("used").font(.caption).foregroundStyle(.secondary)
                            }
                        }.frame(width: 144, height: 144).padding(.vertical, 10)
                        Text("\(used.formatted()) of \(limit.formatted()) tokens").font(.headline)
                        Text(chat.model).font(.footnote.monospaced()).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                if !categories.isEmpty {
                    Section("Token breakdown") {
                        ForEach(Array(categories.enumerated()), id: \.element.id) { index, entry in
                            LabeledContent {
                                Text((entry.count ?? 0).formatted()).monospacedDigit()
                            } label: {
                                HStack {
                                    Circle().fill(colors[index % colors.count]).frame(width: 9, height: 9)
                                    Text(names[entry.id] ?? entry.title)
                                }
                            }
                        }
                    }
                }
            } else { Text("Token estimates are unavailable.") }
            Section {
                Button("Compact context…", systemImage: ChatPane.compact.icon) { chat.show(.compact) }
                    .accessibilityIdentifier("chatCompact")
            } footer: { Text("OMP estimates usage for the current model. Compacting frees up space to continue the conversation.") }
        }
        .task(id: chat.panel?.tokens) {
            if let data = try? await chat.request("context"), !Task.isCancelled { categories = data.entries ?? [] }
        }
    }
}
