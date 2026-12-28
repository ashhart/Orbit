import Foundation
import Network
import Observation

enum Service: String, CaseIterable, Identifiable {
    case desktop = "Screen", terminal = "SSH", tern = "Tern", files = "Files", tools = "Device Tools", workspaces = "SSH workspaces"
    var id: Self { self }
    var showsDesktop: Bool { self == .desktop || self == .tern }
    var symbol: String {
        switch self {
        case .desktop: "display"
        case .terminal: "terminal"
        case .files: "folder.fill"
        case .tools: "square.grid.2x2.fill"
        case .tern: "bird.fill"
        case .workspaces: "rectangle.stack"
        }
    }
    var setting: String { self == .desktop ? "Screen Sharing" : "Remote Login" }
}

enum Route: String, Codable, CaseIterable, Identifiable {
    case tailscale = "Tailscale", local = "Local"
    var id: Self { self }
    var symbol: String { self == .local ? "wifi" : "point.3.connected.trianglepath.dotted" }
}

enum ScreenLogin: String, Codable, CaseIterable {
    case mac = "Mac login", vnc = "VNC password", legacy = "Apple Remote Desktop"
}

struct Mac: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var local = ""
    var tailscale = ""
    var preferred: Route = .tailscale
    var username = ""
    var screenLogin: ScreenLogin = .mac
    var useSSHKey = false
    var screenPort: UInt16 = 5900
    var sshPort: UInt16 = 22

    // Optional so older single-record libraries decode without a migration.
    var preferences: ScreenOptions?
    var pinned: Bool?
    var wallpaper: String?
    var hardwareID: String?
    var platform: String?
    var screenEnabled: Bool?
    var linux: Bool {
        if platform == "macOS" { return false }
        return platform?.lowercased() == "linux" || hardware.isSpark
    }
    var offersScreen: Bool { screenEnabled ?? (!linux || screenLogin == .vnc) }
    var preferWorkspaceTern: Bool?
    var usesWorkspaceTern: Bool { preferWorkspaceTern ?? linux }
    // Local Keychain references only. Older profiles keep their original IDs.
    var screenSlot: UUID?
    var sshSlot: UUID?
    var cover: Wallpaper { wallpaper.flatMap(Wallpaper.init(rawValue:)) ?? .pacific }
    var options: ScreenOptions {
        get {
            var value = preferences ?? ScreenOptions()
            if screenLogin != .mac { value.tunnel = true }
            if value.tunnel {
                if value.quality == .high { value.quality = .standard }
                if value.layout == .dual { value.layout = .single }
            }
            return value
        }
        set {
            preferences = newValue
            if screenLogin != .mac { preferences?.tunnel = true }
        }
    }
    var displayIDKey: String { "display.\(id)" }

    func address(_ route: Route) -> String { route == .local ? local : tailscale }
    func port(_ service: Service) -> UInt16 { service == .desktop ? screenPort : sshPort }

    func routes(only: Route? = nil, afterLoss lost: Route? = nil) -> [Route] {
        let first = lost.map { $0 == .tailscale ? Route.local : .tailscale } ?? preferred
        let ordered: [Route] = first == .local ? [.local, .tailscale] : [.tailscale, .local]
        return ordered.filter { !address($0).isEmpty && (only == nil || only == $0) }
    }

    // Direct screen sharing stays on the selected address.
    func fixedRoute(for service: Service, selected: Route?) -> Route? {
        if service == .desktop && !options.tunnel { return selected ?? routes().first }
        return selected
    }

    func cleaned() -> Mac {
        var result = self
        result.local = Self.host(local)
        result.tailscale = Self.host(tailscale)
        result.username = username.trim
        result.name = name.trim
        if result.name.isEmpty { result.name = result.local.isEmpty ? result.tailscale : result.local }
        return result
    }

    static func host(_ text: String) -> String {
        let value = text.trim
        if value.hasPrefix("["), value.hasSuffix("]") { return String(value.dropFirst().dropLast()) }
        return value
    }

    static func validHost(_ host: String) -> Bool {
        if IPv4Address(host) != nil || IPv6Address(host) != nil { return true }
        let name = host.hasSuffix(".") ? String(host.dropLast()) : host
        guard !name.isEmpty, name.count <= 253, !name.allSatisfy({ $0.isNumber || $0 == "." }) else { return false }
        return name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { part in
            (1...63).contains(part.count) && part.first != "-" && part.last != "-" &&
            part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    var issue: String? {
        if routes().isEmpty { return "Add a local IP, a Tailscale address or both." }
        for route in routes() where !Self.validHost(address(route)) {
            return "Check the \(route.rawValue) address. Enter an IP or hostname without a port or URL prefix."
        }
        if local.lowercased() == tailscale.lowercased() { return "Use a different address for each route." }
        if username.contains(where: { $0.isWhitespace }) { return "Enter a username without spaces." }
        return nil
    }

    var pinID: String { "\(id).host" }
    func passwordID(_ service: Service) -> String {
        let account: Service = service.showsDesktop ? .desktop : .terminal
        let suffix = service.showsDesktop ? screenSlot : sshSlot
        return "\(id).\(account.rawValue)" + (suffix.map { ".\($0)" } ?? "")
    }

    func sameLoginSettings(as other: Mac) -> Bool {
        id == other.id && username == other.username && screenLogin == other.screenLogin &&
        useSSHKey == other.useSSHKey && sshPort == other.sshPort && screenPort == other.screenPort &&
        local == other.local && tailscale == other.tailscale
    }

    func erasePasswords() throws {
        for service in [Service.desktop, .terminal] { try Vault.remove(passwordID(service)) }
    }
}

extension String {
    var trim: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Transient form values. Never encoded in a library, profile export or log.
struct EditorPasswords {
    var mac = ""
    var ssh = ""
    var vnc = ""
    var sameForSSH = true

    enum InputError: LocalizedError {
        case username
        var errorDescription: String? { "Enter a username to save a login." }
    }

    func logins(for host: Mac) throws -> [(Service, Login)] {
        let native = host.screenLogin != .vnc && host.offersScreen
        let sshPassword = native && sameForSSH ? mac : ssh
        let screenPassword = native ? mac : vnc
        if host.username.trim.isEmpty && ((native && !screenPassword.isEmpty) || (!host.useSSHKey && !sshPassword.isEmpty)) {
            throw InputError.username
        }
        var values: [(Service, Login)] = []
        if !screenPassword.isEmpty {
            values.append((.desktop, Login(username: native ? host.username : "", password: screenPassword)))
        }
        if !host.useSSHKey && !sshPassword.isEmpty {
            values.append((.terminal, Login(username: host.username, password: sshPassword)))
        }
        return values
    }
}

struct Launch: Identifiable {
    let id = UUID()
    let mac: Mac
    let service: Service
    var only: Route? = nil
    var observe: Bool? = nil
    var openOMP = false
    var panel: ProjectTab?
    var continuation: SessionBookmark?
}
