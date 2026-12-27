import Foundation

/// Accept only supported application identifiers.
public enum RemoteApp: String, Sendable, CaseIterable, Identifiable {
    case finder, safari, terminal, xcode, code, tern, files, console, editor, firefox
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .finder: "Finder"
        case .safari: "Safari"
        case .terminal, .console: "Terminal"
        case .xcode: "Xcode"
        case .code: "VS Code"
        case .tern: "Tern"
        case .files: "Files"
        case .editor: "Text Editor"
        case .firefox: "Firefox"
        }
    }

    var macBundle: String? {
        switch self {
        case .finder: "com.apple.finder"
        case .safari: "com.apple.Safari"
        case .terminal: "com.apple.Terminal"
        case .xcode: "com.apple.dt.Xcode"
        case .code: "com.microsoft.VSCode"
        case .tern: "so.stencil.tern"
        case .firefox: "org.mozilla.firefox"
        default: nil
        }
    }
    var linuxBinary: String? {
        switch self {
        case .console: "xfce4-terminal"
        case .files: "thunar"
        case .editor: "mousepad"
        case .firefox: "firefox"
        case .code: "code"
        default: nil
        }
    }
}

public enum DeviceAction: Sendable {
    case frontApp, tailnet, check(UInt16), start, stop, launch(RemoteApp, linux: Bool)

    private static let environment = #"""
    set -eu
    export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin:/snap/bin
    state="$HOME/.local/share/orbit-desktop"
    managed() { tmux -L orbit-desktop -f /dev/null has-session -t '=desktop' 2>/dev/null; }

    """#

    /// Run setup through the interactive terminal.
    public static let setup = environment + #"""
    [ "$(uname -s)" = Linux ] && [ -x /usr/bin/apt-get ] || exit 91
    [ "$(id -u)" != 0 ] || { echo 'Use a regular Linux user with sudo access.'; exit 92; }
    umask 077
    echo 'Orbit will set up a private TigerVNC desktop with Xfce on display :9.'
    if ! command -v tigervncserver >/dev/null || ! command -v tigervncpasswd >/dev/null ||
       ! command -v startxfce4 >/dev/null || ! command -v tmux >/dev/null ||
       ! command -v dbus-launch >/dev/null || ! command -v xfwm4 >/dev/null; then
      echo 'Approve the package installation here. Your SSH password is never reused.'
      sudo /usr/bin/apt-get update
      sudo /usr/bin/apt-get install --no-install-recommends tigervnc-standalone-server tigervnc-tools xfce4-session xfwm4 xfdesktop4 xfce4-panel xfce4-settings xfce4-terminal thunar mousepad dbus-x11 tmux xauth x11-xserver-utils
    fi
    mkdir -p "$state"
    chmod 700 "$state"
    if [ ! -s "$state/passwd" ]; then
      echo 'Choose a separate 8-character VNC password. Answer n for view-only.'
      tigervncpasswd "$state/passwd"
    fi
    [ -s "$state/passwd" ] || exit 93
    chmod 600 "$state/passwd"
    echo 'Setup complete. Return to Orbit to start the desktop.'
    """#

    var body: String {
        get throws {
            switch self {
            case .frontApp:
                return Self.environment + #"""
                [ "$(uname -s)" = Darwin ] || exit 0
                app=$(/usr/bin/lsappinfo front 2>/dev/null) || exit 0
                case "$(/usr/bin/lsappinfo info -only bundleID "$app" 2>/dev/null)" in
                  *com.apple.dt.Xcode*) echo Xcode ;;
                  *com.microsoft.VSCode*|*com.todesktop.230313mzl4w4u92*) echo Code ;;
                  *com.apple.Safari*|*com.google.Chrome*|*org.mozilla.firefox*) echo Browser ;;
                  *com.apple.finder*) echo Finder ;;
                  *com.apple.Terminal*|*com.googlecode.iterm2*|*so.stencil.tern*) echo Terminal ;;
                  *) echo Mac ;;
                esac
                """#
            case .tailnet:
                return Self.environment + #"""
                if command -v tailscale >/dev/null; then exec tailscale status --json; fi
                if [ -x /Applications/Tailscale.app/Contents/MacOS/Tailscale ]; then
                    exec /Applications/Tailscale.app/Contents/MacOS/Tailscale status --json
                fi
                exit 90
                """#
            case .check(let port):
                return Self.environment + """
                printf 'orbit-device/1\\n'
                case "$(uname -s)" in
                  Darwin)
                    echo macOS
                    echo finder; echo terminal; echo safari
                    if [ -d /Applications/Xcode.app ]; then echo xcode; fi
                    if [ -d '/Applications/Visual Studio Code.app' ]; then echo code; fi
                    if [ -d /Applications/Tern.app ] || [ -d "$HOME/Applications/Tern.app" ]; then echo tern; fi
                    if [ -d /Applications/Firefox.app ]; then echo firefox; fi
                    if /usr/bin/nc -z -G 2 127.0.0.1 \(port) 2>/dev/null; then echo screen; fi
                    ;;
                  Linux)
                    echo linux
                    if [ -x /usr/bin/apt-get ] && [ "$(id -u)" != 0 ]; then echo apt; fi
                    if command -v tigervncserver >/dev/null && command -v startxfce4 >/dev/null && command -v tmux >/dev/null && [ -s "$state/passwd" ]; then echo ready; fi
                    if managed; then echo managed; fi
                    if command -v xfce4-terminal >/dev/null; then echo console; fi
                    if command -v thunar >/dev/null; then echo files; fi
                    if command -v mousepad >/dev/null; then echo editor; fi
                    if command -v code >/dev/null; then echo code; fi
                    if command -v firefox >/dev/null; then echo firefox; fi
                    if [ -x /usr/bin/python3 ]; then
                      if /usr/bin/python3 -c 'import socket; s=socket.create_connection(("127.0.0.1",\(port)),2); assert s.recv(4,socket.MSG_WAITALL)==b"RFB "' 2>/dev/null; then echo screen; fi
                    elif command -v nc >/dev/null && nc -z -w 2 127.0.0.1 \(port) 2>/dev/null; then echo screen
                    else echo unchecked; fi
                    ;;
                  *) echo other ;;
                esac
                printf 'orbit-device/end\\n'
                """
            case .start:
                return Self.environment + #"""
                [ "$(uname -s)" = Linux ] && [ -s "$state/passwd" ] || exit 93
                if ! managed; then
                  [ ! -S /tmp/.X11-unix/X9 ] || exit 94
                  umask 077
                  tmux -L orbit-desktop -f /dev/null new-session -d -s desktop \
                      /usr/bin/tigervncserver :9 -fg -localhost yes -rfbport 5909 \
                      -SecurityTypes VncAuth -PasswordFile "$state/passwd" \
                      -geometry 1920x1080 -depth 24 -xstartup /usr/bin/startxfce4 || exit 94
                fi
                for tick in 1 2 3 4 5 6 7 8 9 10; do
                  sleep 1
                  managed || exit 94
                  if [ -S /tmp/.X11-unix/X9 ]; then exit 0; fi
                done
                exit 94
                """#
            case .stop:
                return Self.environment + #"""
                managed || exit 95
                exec tmux -L orbit-desktop -f /dev/null kill-session -t '=desktop'
                """#
            case .launch(let app, let linux):
                if linux {
                    guard let binary = app.linuxBinary else { throw LaunchError.invalidIdentifier }
                    return Self.environment + """
                    managed && [ -S /tmp/.X11-unix/X9 ] || exit 95
                    command -v \(binary) >/dev/null || exit 96
                    export DISPLAY=:9
                    unset WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
                    nohup \(binary) </dev/null >/dev/null 2>&1 &
                    """
                }
                guard let bundle = app.macBundle else { throw LaunchError.invalidIdentifier }
                return "/usr/bin/open -b " + bundle + " || exit 96"
            }
        }
    }
}
