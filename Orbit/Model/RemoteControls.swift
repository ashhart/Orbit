import Foundation
import Observation
import rootshellVNC

enum ControlAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case mission, apps, windows, leftSpace, rightSpace, spotlight, nextWindow, fullScreen
    case shortcuts, sessions, keyboard, pointer, pad, fit, undo, redo, escape, secondary, off
    var id: Self { self }
    var title: String {
        switch self {
        case .mission: "Mission Control"
        case .apps: "App Switcher"
        case .windows: "App Exposé"
        case .leftSpace: "Space to the Left"
        case .rightSpace: "Space to the Right"
        case .spotlight: "Spotlight"
        case .nextWindow: "Next Window"
        case .fullScreen: "Toggle Mac Full Screen"
        case .shortcuts: "Shortcuts"
        case .sessions: "Switch Sessions"
        case .keyboard: "Keyboard"
        case .pointer: "Switch Pointer"
        case .pad: "Trackpad Only"
        case .fit: "Fit or Fill"
        case .undo: "Undo"
        case .redo: "Redo"
        case .escape: "Escape"
        case .secondary: "Right Click"
        case .off: "Off"
        }
    }
    var symbol: String {
        switch self {
        case .mission: "rectangle.3.group"
        case .apps: "square.stack.3d.up"
        case .windows: "macwindow.on.rectangle"
        case .leftSpace: "rectangle.lefthalf.inset.filled.arrow.left"
        case .rightSpace: "rectangle.righthalf.inset.filled.arrow.right"
        case .spotlight: "magnifyingglass"
        case .nextWindow: "macwindow.badge.plus"
        case .fullScreen: "arrow.up.left.and.arrow.down.right"
        case .shortcuts: "command"
        case .sessions: "rectangle.on.rectangle"
        case .keyboard: "keyboard"
        case .pointer: "cursorarrow"
        case .pad: "rectangle.and.hand.point.up.left"
        case .fit: "arrow.down.right.and.arrow.up.left"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .escape: "escape"
        case .secondary: "computermouse"
        case .off: "minus.circle"
        }
    }
    var macOnly: Bool {
        switch self {
        case .mission, .apps, .windows, .leftSpace, .rightSpace, .spotlight, .nextWindow, .fullScreen: true
        default: false
        }
    }

    func chord(mac: Bool) -> [UInt32]? {
        guard mac || !macOnly else { return nil }
        typealias K = KeyboardInputHandler
        let primary = mac ? K.keysymSuperL : K.keysymControlL
        switch self {
        case .mission: return [K.keysymControlL, K.keysymUp]
        case .windows: return [K.keysymControlL, K.keysymDown]
        case .leftSpace: return [K.keysymControlL, K.keysymLeft]
        case .rightSpace: return [K.keysymControlL, K.keysymRight]
        case .spotlight: return [K.keysymSuperL, 0x20]
        case .nextWindow: return [K.keysymSuperL, 0x60]
        case .fullScreen: return [K.keysymControlL, K.keysymSuperL, 0x66]
        case .undo: return [primary, 0x7a]
        case .redo: return [K.keysymShiftL, primary, 0x7a]
        case .escape: return [K.keysymEscape]
        default: return nil
        }
    }
}

/// A missing mapping follows the host default.
struct RemoteControls: Codable, Hashable, Sendable {
    var macOverride: Bool?
    var up: ControlAction?
    var down: ControlAction?
    var left: ControlAction?
    var right: ControlAction?
    var doubleTap: ControlAction?
    var squeeze: ControlAction?
    var hold = RemoteTouchGestureConfiguration.defaultHoldDuration
    var indicators = true
    var showFeedback = true
    var controlOption: Bool?

    func action(for input: RemoteInputGesture, mac: Bool) -> ControlAction {
        let value: ControlAction = switch input {
        case .swipeUp: up ?? (mac ? .mission : .off)
        case .swipeDown: down ?? (mac ? .apps : .off)
        case .swipeLeft: left ?? (mac ? .rightSpace : .off)
        case .swipeRight: right ?? (mac ? .leftSpace : .off)
        case .pencilDoubleTap: doubleTap ?? .secondary
        case .pencilSqueeze: squeeze ?? .shortcuts
        }
        guard mac || !value.macOnly, input == .pencilDoubleTap || value != .secondary else { return .off }
        return value
    }

    mutating func assign(_ value: ControlAction, to input: RemoteInputGesture) {
        switch input {
        case .swipeUp: up = value
        case .swipeDown: down = value
        case .swipeLeft: left = value
        case .swipeRight: right = value
        case .pencilDoubleTap: doubleTap = value
        case .pencilSqueeze: squeeze = value
        }
    }

    func gestures(mac: Bool) -> RemoteTouchGestureConfiguration {
        func mapping(_ input: RemoteInputGesture) -> RemoteSwipeAction {
            action(for: input, mac: mac) == .off ? .none : .host
        }
        return .init(holdDuration: hold, swipeUp: mapping(.swipeUp), swipeDown: mapping(.swipeDown),
                     swipeLeft: mapping(.swipeLeft), swipeRight: mapping(.swipeRight),
                     showsButtonIndicator: indicators)
    }
}

extension Mac {
    func macControls(appleServer: Bool = false) -> Bool {
        !linux && (appleServer || platform == "macOS" || screenLogin != .vnc)
    }
}

/// Release Command on completion, cancellation or timeout.
@MainActor @Observable
final class RemoteKeys {
    typealias Sink = @MainActor (Bool, UInt32) -> Void
    private(set) var switching = false
    @ObservationIgnored private var sink: Sink?
    @ObservationIgnored private var held: [UInt32] = []
    @ObservationIgnored private var timeout: Task<Void,Never>?
    private let switchTimeout: Duration
    private typealias K = KeyboardInputHandler

    init(switchTimeout: Duration = .seconds(12)) { self.switchTimeout = switchTimeout }

    func press(_ keys: [UInt32], send: @escaping Sink) {
        guard !keys.isEmpty, !switching else { return }
        finish()
        sink = send
        held = keys
        for key in keys { send(true, key) }
        expire(after: .milliseconds(75))
    }

    func begin(send: @escaping Sink) {
        guard !switching else { return }
        finish()
        switching = true
        sink = send
        held = [K.keysymSuperL]
        send(true, K.keysymSuperL)
        step(back: false)
    }

    func step(back: Bool) {
        guard switching, let sink else { return }
        if back { sink(true, K.keysymShiftL) }
        sink(true, K.keysymTab)
        sink(false, K.keysymTab)
        if back { sink(false, K.keysymShiftL) }
        expire(after: switchTimeout)
    }

    func finish(cancel: Bool = false) {
        timeout?.cancel()
        timeout = nil
        if let sink {
            if switching && cancel {
                sink(true, K.keysymEscape)
                sink(false, K.keysymEscape)
            }
            for key in held.reversed() { sink(false, key) }
        }
        sink = nil
        held = []
        switching = false
    }

    private func expire(after delay: Duration) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            self?.finish(cancel: true)
        }
    }
}

enum MacScreenLock {
    private struct Console: Decodable {
        let CGSSessionUniqueSessionUUID: UUID
        let kCGSSessionUserNameKey: String
        let kCGSSessionOnConsoleKey: Bool
        let kCGSessionLoginDoneKey: Bool
        let CGSSessionScreenIsLocked: Bool
    }

    // Missing keys, multiple users and non-boolean flags are inconclusive.
    static func lockedSession(in data: Data, username: String) -> UUID? {
        guard !username.isEmpty, let users = try? JSONDecoder().decode([Console].self, from: data),
              users.count == 1, let user = users.first, user.kCGSSessionUserNameKey == username,
              user.kCGSSessionOnConsoleKey, user.kCGSessionLoginDoneKey,
              user.CGSSessionScreenIsLocked else { return nil }
        return user.CGSSessionUniqueSessionUUID
    }

    // The Mac can be unlocked by someone else while the keys travel. Press Return only if the
    // same locked session is confirmed after typing, otherwise erase what was typed.
    @MainActor static func submit(_ keys: [UInt32], session: UUID,
                                  confirm: () async -> UUID?, tap: (UInt32) -> Void) async -> Bool {
        keys.forEach(tap)
        guard await confirm() == session else {
            keys.forEach { _ in tap(KeyboardInputHandler.keysymBackspace) }
            return false
        }
        tap(KeyboardInputHandler.keysymReturn)
        return true
    }
}
