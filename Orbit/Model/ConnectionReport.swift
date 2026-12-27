import SwiftUI

enum ConnectionStep: Int, CaseIterable {
    case network, negotiation, identity, login, channel, screen, ready

    var title: String {
        switch self {
        case .network: "Network"
        case .negotiation: "SSH negotiation"
        case .identity: "Computer identity"
        case .login: "SSH sign-in"
        case .channel: "SSH channel"
        case .screen: "Screen Sharing"
        case .ready: "Connected"
        }
    }

    func advice(_ route: Route, mac: Mac) -> String {
        switch self {
        case .network: route == .local ? "Check Wi-Fi, Local Network permission and the local address." :
            "Check that Tailscale is connected on both devices and the saved address is current."
        case .negotiation: "Confirm that port \(mac.sshPort) is for SSH. The connection stopped before sign-in."
        case .identity: "Verify the saved host key on the computer before changing trust."
        case .login: "Check the account name, its login method and Remote Login permissions."
        case .channel: "SSH accepted the account. Check that this account can open the requested service."
        case .screen: "Check screen access for this account and the sharing service on port \(mac.screenPort)."
        case .ready: "The session was connected before it stopped."
        }
    }
}

struct ConnectionReport {
    private(set) var steps = [Route: ConnectionStep]()
    private(set) var failures = Set<Route>()
    mutating func advance(_ step: ConnectionStep, on route: Route?) {
        guard let route, step.rawValue >= (steps[route]?.rawValue ?? 0) else { return }
        steps[route] = step
    }
    mutating func fail(on route: Route?) {
        if let route { failures.insert(route) }
    }
}

struct RouteDiagnosis: View {
    let session: Session
    let route: Route

    var body: some View {
        if let step = session.diagnostics.steps[route] {
            let failed = session.diagnostics.failures.contains(route)
            HStack(spacing: 4) {
                ForEach(ConnectionStep.allCases.filter { show($0) }, id: \.self) { progress in
                    Capsule().fill(progress.rawValue < step.rawValue || step == .ready ? Color.green :
                        progress == step ? (failed ? .orange : .blue) : Color.secondary.opacity(0.16))
                        .frame(height: 3)
                }
            }.accessibilityHidden(true)
            Text(failed ? "Stopped at \(step.title)" : step.title)
                .font(.caption.weight(.semibold)).foregroundStyle(failed ? Color.orange : Color.secondary)
                .accessibilityIdentifier("stage." + route.rawValue)
            if failed {
                Text(step.advice(route, mac: session.mac)).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func show(_ step: ConnectionStep) -> Bool {
        if step == .screen { return session.service.showsDesktop }
        return session.tunneled || !session.service.showsDesktop || step == .ready
    }
}
