import SwiftUI
import LocalAuthentication
import NIOSSH

struct MacEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Mac
    @State private var desktopPort: String
    @State private var terminalPort: String
    private enum Port { case screen, ssh }
    @FocusState private var editingPort: Port?
    @State private var error: String?
    @State private var clearTrust = false
    @State private var nearby = false
    @State private var tailnet = false
    @State private var passwords = EditorPasswords()
    @State private var storedScreen = false
    @State private var storedSSH = false
    @State private var folderID: UUID?
    private let originalFolder: UUID?
    @Environment(\.scenePhase) private var scene
    private let library: Library
    private let existing: Bool
    private let finish: (() -> Void)?

    init(mac: Mac, library: Library, initialFolder: UUID? = nil, finish: (() -> Void)? = nil) {
        var draft = mac
        if !library.macs.contains(where: { $0.id == mac.id }) {
            draft.wallpaper = library.artwork(for: mac).rawValue
        }
        _draft = State(initialValue: draft)
        _desktopPort = State(initialValue: String(mac.screenPort))
        _terminalPort = State(initialValue: String(mac.sshPort))
        self.library = library
        self.finish = finish
        originalFolder = library.folder(for: mac.id)?.id
        _folderID = State(initialValue: library.macs.contains(where: { $0.id == mac.id }) ? originalFolder : initialFolder)
        self.existing = library.macs.contains { $0.id == mac.id }
        if existing {
            _storedScreen = State(initialValue: Vault.containsSecret(mac.passwordID(.desktop)))
            _storedSSH = State(initialValue: Vault.containsSecret(mac.passwordID(.terminal)))
        }
    }

    private var issue: String? {
        if let issue = draft.cleaned().issue { return issue }
        do { _ = try passwords.logins(for: draft) }
        catch { return error.localizedDescription }
        guard let vnc = UInt16(desktopPort), vnc > 0, let ssh = UInt16(terminalPort), ssh > 0 else {
            return "Use ports between 1 and 65535."
        }
        return nil
    }

    private func selectSystem(linux: Bool) {
        let changed = draft.linux != linux
        draft.platform = linux ? "Linux" : "macOS"
        guard changed else { return }
        draft.screenEnabled = !linux
        draft.screenLogin = linux ? .vnc : .mac
        draft.preferWorkspaceTern = nil
        passwords = EditorPasswords()
    }

    var body: some View {
        Form {
            Section {
                if draft.platform == nil || draft.platform == "macOS" || draft.linux {
                    Picker("System", selection: Binding(get: { draft.linux }, set: selectSystem)) {
                        Text("macOS").tag(false)
                        Text("Linux").tag(true)
                    }.pickerStyle(.segmented)
                }
                LabelField(symbol: "desktopcomputer", label: "Name", hint: "My Computer", value: $draft.name)
                LabelField(symbol: "person", label: "Username", hint: draft.linux ? "SSH username" : "Short name", value: $draft.username)
                if draft.screenLogin == .vnc || !draft.offersScreen {
                    if !draft.useSSHKey { secret("SSH password", $passwords.ssh, saved: storedSSH) }
                    if draft.offersScreen { secret("VNC password", $passwords.vnc, saved: storedScreen) }
                } else {
                    secret("Password", $passwords.mac, saved: storedScreen)
                    if !draft.useSSHKey {
                        Toggle("Use Mac password for SSH", isOn: $passwords.sameForSSH)
                            .accessibilityIdentifier("sharePassword")
                        if !passwords.sameForSSH { secret("SSH password", $passwords.ssh, saved: storedSSH) }
                    }
                }
                NavigationLink {
                    DevicePicker(mac: $draft)
                } label: {
                    HStack(spacing: 9) {
                        DeviceIcon(model: draft.hardware, wallpaper: draft.cover)
                            .frame(width: 42, height: 32).accessibilityHidden(true)
                        Text("Device icon")
                        Spacer()
                        Text(draft.hardware.title).foregroundStyle(.secondary).lineLimit(1)
                    }
                }.accessibilityIdentifier("deviceIcon")
            } footer: {
                Text("Save stores the passwords you enter in this device’s Keychain immediately. Unlock them with Face ID, Touch ID or your passcode.")
                if (storedScreen || storedSSH) && existing {
                    Text("Blank fields keep saved logins unless you change the address, account, login type or port.")
                }
            }

            Section {
                HStack(spacing: 12) {
                    Button("Find Nearby", systemImage: "dot.radiowaves.left.and.right") { nearby = true }
                        .accessibilityIdentifier("browseNearby")
                    Spacer(minLength: 0)
                    Button("Tailscale", systemImage: "point.3.connected.trianglepath.dotted") { tailnet = true }
                        .accessibilityIdentifier("browseTailnet")
                }.buttonStyle(.borderless).font(.subheadline.weight(.medium))
                address(.local, "192.168.1.20 or hostname", $draft.local)
                address(.tailscale, "100.x.x.x or MagicDNS name", $draft.tailscale)
                if draft.cleaned().routes().count == 2 {
                    Picker("Try first", selection: $draft.preferred) {
                        ForEach(Route.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
            } header: { GroupTitle("Addresses") } footer: {
                Text(issue ?? (draft.cleaned().routes().count == 2
                     ? "If the first address is unreachable, Orbit tries the other one. Only use local addresses on trusted networks."
                     : "Add both addresses for automatic fallback."))
                .foregroundStyle(issue == nil || draft.cleaned().routes().isEmpty ? Color.muted : .red)
            }

            Section {
                Toggle("Screen Sharing", isOn: Binding(get: { draft.offersScreen }, set: { value in
                    draft.screenEnabled = value
                    if value && draft.linux { draft.screenLogin = .vnc }
                    passwords = EditorPasswords()
                })).accessibilityIdentifier("enableScreen")
                if draft.offersScreen {
                if draft.linux && draft.screenLogin == .vnc {
                    LabeledContent("Screen login", value: ScreenLogin.vnc.rawValue)
                } else {
                    Picker("Screen login", selection: $draft.screenLogin) {
                        ForEach(ScreenLogin.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                }
                NavigationLink {
                    ProfileScreenSettings(options: $draft.options, login: draft.screenLogin)
                } label: {
                    LabeledContent("Screen options", value: draft.options.tunnel ? "SSH tunnel" : draft.options.resolvedQuality().label)
                }.accessibilityIdentifier("screenOptions")
                NavigationLink {
                    GestureControlsView(input: $draft.options.input, detectedMac: draft.macControls())
                } label: {
                    Label("Gestures & Keyboard", systemImage: "hand.tap")
                }.accessibilityIdentifier("editorGestures")
                } else {
                    Text("SSH and Files work on their own. Choose Set Up Screen after saving to check the host or install a private Linux desktop.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Picker("SSH login", selection: $draft.useSSHKey) {
                    Text("Password").tag(false)
                    Text("Device key").tag(true)
                }
                if draft.useSSHKey { NavigationLink("Set up SSH key") { KeyView() } }
                if !draft.linux || draft.preferWorkspaceTern == false {
                    Picker("Tern", selection: $draft.preferWorkspaceTern) {
                        Text("Automatic").tag(nil as Bool?)
                        Text("Open on Mac").tag(false as Bool?)
                        Text("Persistent SSH").tag(true as Bool?)
                    }
                }
                DisclosureGroup("Ports") {
                    LabelField(symbol: "display", label: "Screen", hint: "5900", value: $desktopPort)
                        .padding(.trailing, editingPort == .screen ? 76 : 0)
                        .keyboardType(.asciiCapableNumberPad).focused($editingPort, equals: .screen)
                    LabelField(symbol: "terminal", label: "SSH", hint: "22", value: $terminalPort)
                        .padding(.trailing, editingPort == .ssh ? 76 : 0)
                        .keyboardType(.asciiCapableNumberPad).focused($editingPort, equals: .ssh)
                }
            } header: { GroupTitle("Connection") } footer: {
                if draft.linux {
                    Text("Use a Linux account with SSH access. To start a private desktop, open Device Tools after saving. VNC always uses the SSH tunnel.")
                } else if draft.options.tunnel {
                    Text("Remote Login must allow connections to Screen Sharing on this Mac. You’ll sign in to SSH first.")
                } else {
                    Text("Direct Mac login skips SSH host verification. Orbit stays on the selected address for Screen Sharing.")
                }
            }
            if !library.folders.isEmpty {
                Section("Dashboard") {
                    Picker("Folder", selection: $folderID) {
                        Text("No Folder").tag(nil as UUID?)
                        ForEach(library.folders) { folder in
                            Label(folder.name, systemImage: folder.emblem.rawValue).tag(Optional(folder.id))
                        }
                    }.accessibilityIdentifier("connectionFolder")
                }
            }
            if existing {
                Section {
                    Button("Forget saved passwords", role: .destructive) {
                        do {
                            try draft.erasePasswords()
                            storedScreen = false
                            storedSSH = false
                            passwords = EditorPasswords()
                            error = "Saved passwords removed."
                        }
                        catch { self.error = error.localizedDescription }
                    }
                    Button("Reset SSH host trust", role: .destructive) { clearTrust = true }
                } footer: { Text("Changing an address, login or port clears saved passwords for this computer.") }
            }
        }
        .onChange(of: draft.screenLogin) { draft.options.tunnel = true; passwords = EditorPasswords() }
        .onChange(of: draft.useSSHKey) { passwords.ssh = "" }
        .onChange(of: scene) { if scene == .background { passwords = EditorPasswords() } }
        .navigationDestination(isPresented: $tailnet) {
            TailnetView(library: library, pickingAddress: true) { match in
                if !existing {
                    if match.linux || match.platform == "macOS" {
                        selectSystem(linux: match.linux)
                    } else {
                        draft.platform = match.platform
                    }
                }
                if draft.name.trim.isEmpty { draft.name = match.name }
                draft.tailscale = match.tailscale
                draft.preferred = .tailscale
                tailnet = false
            }
        }
        .navigationDestination(isPresented: $nearby) {
            NearbyView(active: nearby, saved: library.macs) { match in
                if !match.local.isEmpty {
                    if draft.name.trim.isEmpty { draft.name = match.name }
                    draft.local = match.local
                    desktopPort = String(match.screenPort)
                    terminalPort = String(match.sshPort)
                }
                nearby = false
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden).background { OrbitBackdrop(quiet: true) }
        .navigationTitle(existing ? "Edit Computer" : "Add a Computer")
        .toolbar {
            if editingPort != nil {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editingPort = nil }.accessibilityIdentifier("dismissPortKeyboard")
                }
            }
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var mac = draft.cleaned()
                    guard let screen = UInt16(desktopPort), let ssh = UInt16(terminalPort), issue == nil else { return }
                    mac.screenPort = screen
                    mac.sshPort = ssh
                    do {
                        try library.save(mac, passwords: passwords)
                        if folderID != originalFolder { try library.move(mac.id, to: folderID) }
                        passwords = EditorPasswords()
                        if let finish { finish() } else { dismiss() }
                    } catch { self.error = error.localizedDescription }
                }.disabled(issue != nil).accessibilityIdentifier("save")
            }
        }
        .confirmationDialog("Only reset trust after verifying why the key changed.", isPresented: $clearTrust, titleVisibility: .visible) {
            Button("Reset SSH host trust", role: .destructive) {
                do { try Vault.remove(draft.pinID) } catch { self.error = error.localizedDescription }
            }
        }
        .problem($error)
    }

    private func secret(_ title: String, _ value: Binding<String>, saved: Bool) -> some View {
        HStack {
            Image(systemName: "key").foregroundStyle(Color.action).frame(width: 25)
            Text(title)
            SecureField(saved ? "Saved in Keychain" : "Optional", text: value)
                .multilineTextAlignment(.trailing).textContentType(.password)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .accessibilityIdentifier("editor." + title)
        }.frame(minHeight: 34)
    }

    private func address(_ route: Route, _ hint: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(route == .local ? "Local IP" : route.rawValue, systemImage: route.symbol)
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.action)
            TextField(hint, text: value)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .keyboardType(.asciiCapable).accessibilityIdentifier(route.rawValue)
        }.padding(.vertical, 4)
    }
}

private struct LabelField: View {
    let symbol: String
    let label: String
    let hint: String
    @Binding var value: String
    var body: some View {
        HStack {
            Image(systemName: symbol).foregroundStyle(Color.action).frame(width: 25)
            Text(label)
            TextField(hint, text: $value).multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier(label)
        }.frame(minHeight: 34)
    }
}
