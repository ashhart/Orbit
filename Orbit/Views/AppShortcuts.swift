import SwiftUI
import rootshellVNC

struct AppKey: Identifiable {
    let name: String
    let caption: String
    let key: Character
    let flags: VNCKeyboardModifiers
    var id: String { name }

    init(_ name: String, _ caption: String, _ key: Character, _ flags: VNCKeyboardModifiers = .command) {
        self.name = name
        self.caption = caption
        self.key = key
        self.flags = flags
    }
}

enum ShortcutProfile: String, CaseIterable {
    case auto = "Auto", standard = "Mac", xcode = "Xcode", editor = "Code"
    case browser = "Browser", finder = "Finder", terminal = "Terminal"

    var keys: [AppKey] {
        switch self {
        case .auto, .standard:
            [AppKey("Save", "⌘S", "s"), AppKey("Find", "⌘F", "f"), AppKey("Open", "⌘O", "o")]
        case .xcode:
            [AppKey("Build", "⌘B", "b"), AppKey("Run", "⌘R", "r"), AppKey("Test", "⌘U", "u"),
             AppKey("Stop", "⌘.", ".")]
        case .editor:
            [AppKey("Commands", "⇧⌘P", "p", [.command, .shift]), AppKey("File", "⌘P", "p"),
             AppKey("Terminal", "⌃\u{0060}", "\u{0060}", .control), AppKey("Save", "⌘S", "s")]
        case .browser:
            [AppKey("Address", "⌘L", "l"), AppKey("New tab", "⌘T", "t"), AppKey("Reload", "⌘R", "r"),
             AppKey("Reopen", "⇧⌘T", "t", [.command, .shift])]
        case .finder:
            [AppKey("Go to folder", "⇧⌘G", "g", [.command, .shift]), AppKey("New folder", "⇧⌘N", "n", [.command, .shift]),
             AppKey("Info", "⌘I", "i")]
        case .terminal:
            [AppKey("New tab", "⌘T", "t"), AppKey("Clear", "⌘K", "k"), AppKey("Find", "⌘F", "f")]
        }
    }
}

extension DesktopScreen {
    var activeProfile: ShortcutProfile { preference == .auto ? detected : preference }

    var appRow: some View {
        HStack(spacing: 3) {
            Menu {
                Picker("Shortcut set", selection: $preference) {
                    ForEach(ShortcutProfile.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(activeProfile.rawValue)
                    Image(systemName: "chevron.down").font(.caption2)
                }.frame(minWidth: 60, minHeight: 44).foregroundStyle(.cyan)
            }.accessibilityIdentifier("appProfile")
            ForEach(activeProfile.keys) { item in
                Button {
                    keyboard.noteExternalInput()
                    KeyboardInputHandler(sendKeyEvent: { down, key in client.sendKeyEvent(downFlag: down, key: key) },
                                         usesAppleModifierConvention: { client.serverUsesAppleModifierConvention })
                        .handleKeyTap(item.key, supplementalModifiers: item.flags)
                } label: {
                    Text(item.name).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("appKey." + item.name)
            }
        }.font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.72)
            .padding(.horizontal, 10).buttonStyle(.plain)
    }

    func detectProfile() async {
        guard macControls, preference == .auto, model.tunneled, !model.observing,
              let connection = model.ssh else { return }
        let value = try? await connection.shortcutProfile()
        guard !Task.isCancelled, model.ssh === connection else { return }
        detected = value ?? .standard
    }
}
