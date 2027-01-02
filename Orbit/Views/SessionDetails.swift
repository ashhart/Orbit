import SwiftUI
import LocalAuthentication
import rootshellVNC

extension SessionView {
    // Show shortcuts only when a hinge divides the session.
    var companion: some View {
        ScrollView {
            VStack(spacing: 14) {
                DeviceIcon(model: model.mac.hardware, wallpaper: model.mac.cover).frame(width: 124, height: 84)
                Text(model.mac.name).font(.title2.bold()).lineLimit(2)
                if model.phase == .connected {
                    Label(model.route?.rawValue ?? "Connected", systemImage: model.route?.symbol ?? "network")
                        .foregroundStyle(.secondary)
                    ForEach(Service.allCases.filter { $0 != model.service && !($0 == .desktop && model.service == .tern) }) { service in
                        Button { model.switchTo(service) } label: {
                            HStack(spacing: 12) {
                                ConnectionIcon(service: service, size: 30)
                                Text(service == .desktop ? "Screen Sharing" : service.rawValue)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }.padding(.horizontal, 14).frame(minHeight: 54)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 15))
                        }.buttonStyle(.plain)
                    }
                    Button("Minimize session", systemImage: "rectangle.on.rectangle") { model.minimize() }
                        .frame(minHeight: 44).accessibilityIdentifier("foldMinimize")
                }
            }.frame(maxWidth: 340).padding(20).frame(maxWidth: .infinity)
        }.defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            .background { OrbitBackdrop(quiet: true) }
    }

    @ViewBuilder var details: some View {
        switch model.phase {
        case .paused, .unlocking: ProgressView("Unlocking…")
        case .login: credentials
        case .dialing:
            ProgressView(model.reconnecting ? "Reconnecting…" : "Connecting…")
            if let detail = model.desktop?.connectionPhaseDescription { Text(detail).font(.footnote) }
            else if model.tunneled { Label("Opening SSH tunnel", systemImage: "lock.shield").font(.footnote) }
            routeList
        case .verify(let fingerprint):
            Text("Verify SSH host key").font(.headline)
            Text("Compare this fingerprint with the host’s SSH fingerprint before trusting it for both addresses.").foregroundStyle(Color.muted)
            VStack(alignment: .leading, spacing: 12) {
                if let route = model.route { Label(model.mac.address(route), systemImage: route.symbol) }
                Text(fingerprint).font(.system(.subheadline, design: .monospaced))
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading).orbitPanel(23)
            Button("Trust and connect", action: model.trust).buttonStyle(ActionStyle())
        case .failed(let reason):
            Text(reason).multilineTextAlignment(.center).font(.callout).foregroundStyle(Color.primary)
            routeList
            if model.tunneled || !model.service.showsDesktop {
                checkSSH
            }
            if let settings = URL(string: UIApplication.openSettingsURLString) {
                Link("Check Local Network permission", destination: settings).font(.footnote)
            }
            if model.mac.linux {
                Text("SSH must be enabled on the device before Orbit can configure it. On Ubuntu, check OpenSSH Server in the local terminal. For a stopped private desktop, open Device Tools and choose Start Private Desktop.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Link("Ubuntu OpenSSH setup", destination: URL(string: "https://documentation.ubuntu.com/server/how-to/security/openssh-server/")!)
            }
            Button("Try again") { model.start(only: model.only) }.buttonStyle(ActionStyle())
            if !model.usesKey { Button("Change login", action: model.askForLogin) }
            if model.canTryDirectScreen {
                Button("Try direct Mac login") { confirmDirect = true }
                    .alert("Use direct Screen Sharing once?", isPresented: $confirmDirect) {
                        Button("Use direct connection", role: .destructive) { model.tryDirectScreen() }
                        Button("Keep SSH", role: .cancel) {}
                    } message: {
                        Text("This session will use \(model.route?.rawValue ?? "the selected address") without SSH host verification. Use only a trusted network. Enter the Mac login again. Your saved settings stay unchanged.")
                    }
            }
        case .ended:
            Text("Session ended").foregroundStyle(Color.muted)
            Button("Reconnect") { model.start(only: model.only) }.buttonStyle(ActionStyle())
        case .connected: EmptyView()
        }
    }

    private var routeList: some View {
        VStack(spacing: 0) {
            ForEach(model.mac.routes()) { route in
                Button {
                    model.start(only: route)
                } label: {
                    HStack {
                        Image(systemName: route.symbol).frame(width: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(route.rawValue).font(.subheadline.bold())
                            Text(model.mac.address(route)).font(.caption).foregroundStyle(Color.muted)
                            RouteDiagnosis(session: model, route: route)
                            if let reason = model.routeFailures[route], model.attempts.count > 1 {
                                Text(reason).font(.caption).foregroundStyle(Color.muted).multilineTextAlignment(.leading)
                            }
                        }
                        Spacer()
                        if route == model.route && model.phase == .dialing { ProgressView() }
                        else if model.attempts.contains(route) { Image(systemName: "exclamationmark.circle").foregroundStyle(.orange) }
                        else { Text("Try now").font(.caption) }
                    }.frame(minHeight: 56).contentShape(Rectangle())
                }
            }
        }.padding(12).orbitPanel(23)
    }

    @ViewBuilder var checkSSH: some View {
        if let target = model.route ?? model.only ?? model.mac.routes().first {
            VStack(spacing: 8) {
                Button {
                    networkCheck.check(model.mac, route: target)
                } label: {
                    Label(networkCheck.running ? "Checking SSH…" : "Check SSH on \(target.rawValue)",
                          systemImage: "network")
                }.disabled(networkCheck.running).accessibilityIdentifier("checkSSH")
                if let result = networkCheck.result {
                    Text(result).font(.footnote).multilineTextAlignment(.center)
                        .accessibilityIdentifier("sshCheckResult")
                }
            }
        }
    }
}
