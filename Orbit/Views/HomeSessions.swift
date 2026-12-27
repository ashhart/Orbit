import SwiftUI
import CoreSpotlight
import LocalAuthentication

extension HomeView {
    func connect(_ request: Launch) {
        var current = request.mac
        current.wallpaper = library.artwork(for: request.mac).rawValue
        let service: Service = request.service == .desktop && !current.offersScreen ? .tools : request.service
        let model = Session(Launch(mac: current, service: service, only: request.only,
                                   observe: request.observe, openOMP: request.openOMP,
                                   panel: request.panel, continuation: request.continuation))
        model.onSwitch = { [weak model] service in
            guard let model, active?.id == model.id else { return }
            guard let current = library.macs.first(where: { $0.id == request.mac.id }) else { return }
            scheduled = Launch(mac: current, service: service, only: model.only)
        }
        model.updateOtherSessions(minimized)
        model.selectSession = { [weak model] id in
            guard let model, active?.id == model.id, !locked, scene == .active,
                  minimized.contains(where: { $0.id == id && $0.phase == .connected }) else { return false }
            sessionToResume = id
            return true
        }
        model.onMinimize = { [weak model] in
            guard let model, active?.id == model.id else { return }
            minimized.append(model)
            if scheduled == nil && sessionToResume == nil { page = .library }
            active = nil
        }
        model.saveOptions = { options in
            guard var updated = library.macs.first(where: { $0.id == request.mac.id }) else { return }
            // A concurrent editor in another window may have changed the transport.
            let tunnel = updated.options.tunnel
            updated.options = options
            updated.options.tunnel = tunnel
            do { try library.save(updated) } catch { self.error = error.localizedDescription }
        }
        model.savePrivateDesktop = { username in
            try library.usePrivateDesktop(for: request.mac, username: username)
        }
        model.saveKeyMode = { username in
            try library.enableDeviceKey(for: request.mac, username: username)
        }
        active = model
    }

    func completeSwitch() {
        if let id = sessionToResume {
            sessionToResume = nil
            guard scene == .active, !locked, let existing = minimized.first(where: {
                $0.id == id && $0.phase == .connected
            }), library.macs.contains(where: { $0.id == existing.mac.id }) else { return }
            resume(existing)
            return
        }
        guard let launch = scheduled else { return }
        scheduled = nil
        guard scene == .active, !locked, library.macs.contains(where: { $0.id == launch.mac.id }) else { return }
        if let match = minimized.last(where: {
            $0.mac.sameLoginSettings(as: launch.mac) && ($0.service == launch.service || $0.request.service == launch.service) && $0.phase == .connected
                && (launch.only == nil || launch.only == $0.route)
        }) {
            resume(match)
        } else { connect(launch) }
    }

    func resume(_ model: Session) {
        minimized.removeAll { $0.id == model.id }
        model.updateOtherSessions(minimized)
        active = model
    }

    @ViewBuilder var liveSessions: some View {
        Group {
            if minimized.isEmpty {
                ContentUnavailableView {
                    Label("No open sessions", systemImage: "rectangle.stack")
                } description: {
                    Text("Minimize a screen, file browser, SSH shell or workspace to return to it here.")
                } actions: {
                    Button("Open Library") { page = .library }
                        .buttonStyle(ActionStyle()).frame(maxWidth: 216)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(minimized) { model in
                            SessionRow(model: model, resume: { resume(model) })
                                .padding(.horizontal, 16).padding(.vertical, 3)
                                .orbitGlass(RoundedRectangle(cornerRadius: 23), interactive: true)
                        }
                    }.frame(maxWidth: 660).padding(18)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { OrbitBackdrop(quiet: minimized.isEmpty) }.navigationTitle("Sessions")
    }
}
