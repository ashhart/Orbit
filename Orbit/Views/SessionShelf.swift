import SwiftUI

struct SessionShelf: View {
    let sessions: [Session]
    let resume: (Session) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Resume").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(sessions) { model in
                        SessionRow(model: model, resume: { resume(model) })
                            .padding(.horizontal, 12).frame(maxWidth: 260)
                            .orbitGlass(RoundedRectangle(cornerRadius: 23), interactive: true)
                    }
                }
            }
        }
    }
}

struct SessionRow: View {
    let model: Session
    let resume: () -> Void

    var body: some View {
        Button(action: resume) {
            HStack(spacing: 10) {
                DeviceIcon(model: model.mac.hardware, wallpaper: model.mac.cover)
                    .frame(width: 59, height: 44)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: model.requiresUnlock ? "lock.fill" : model.service.symbol)
                            .font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 18, height: 18).background(Color.orbit, in: Circle())
                    }
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.sessionTitle).lineLimit(1).font(.subheadline.weight(.semibold))
                    HStack(spacing: 5) {
                        let live = model.desktop?.connectionState.isConnected ?? (model.phase == .connected)
                        Circle().fill(live ? Color.green : .orange).frame(width: 6, height: 6)
                        let offline = model.phase == .paused ? "Paused" : "Disconnected"
                        Text("\(model.service.rawValue) · \(live ? model.route?.rawValue ?? "" : offline)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }.padding(.vertical, 10).contentShape(Rectangle())
        }.buttonStyle(OrbitPress()).accessibilityIdentifier("resume.\(model.service.rawValue)")
    }
}
