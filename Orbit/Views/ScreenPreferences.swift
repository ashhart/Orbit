import SwiftUI

struct ScreenPreferences: View {
    @Binding var options: ScreenOptions
    var native: Bool
    var live = false
    var allowsDirect = false
    @State private var confirmDirect = false
    @AppStorage("audio") private var audio = false

    var body: some View {
        if !live {
            Section {
                Toggle(isOn: Binding(get: { options.tunnel }, set: { enabled in
                    if enabled { options.tunnel = true }
                    else if allowsDirect { confirmDirect = true }
                })) {
                    Label("Screen over SSH", systemImage: "lock.shield")
                }.disabled(!allowsDirect).accessibilityIdentifier("screenTunnel")
                    .alert("Use direct Screen Sharing?", isPresented: $confirmDirect) {
                        Button("Use direct connection", role: .destructive) { options.tunnel = false }
                        Button("Keep SSH", role: .cancel) {}
                    } message: {
                        Text("Direct mode skips SSH host verification and stays on one address. Only use it on a trusted network or Tailscale.")
                    }
            } footer: {
                if !allowsDirect {
                    Text("VNC password and Apple Remote Desktop require Screen over SSH. Make sure the host allows SSH access.")
                } else if options.tunnel {
                    Text("Orbit verifies the SSH host key before sharing the screen. Enable Remote Login on the Mac. The tunnel supports Standard and Full quality.")
                } else {
                    Text("Direct Mac login uses the selected address without SSH host verification or automatic fallback.")
                }
            }
        }
        Section {
            Picker("Quality", selection: $options.quality) {
                ForEach(ScreenQuality.allCases.filter { !options.tunnel || $0 != .high }, id: \.self) {
                    Text($0.label).tag($0)
                }
            }
            if options.resolvedQuality() == .high {
                Toggle("Remote audio", isOn: .init(get: { options.audio ?? audio }, set: { options.audio = $0 }))
            }
            if native {
                Picker("Displays", selection: $options.layout) {
                    ForEach(ScreenLayout.allCases.filter { $0 != .dual || options.resolvedQuality() == .high }, id: \.self) {
                        Text($0.label).tag($0)
                    }
                }
                Picker("Mac session", selection: $options.separateSession) {
                    Text("Share console").tag(false)
                    Text("Separate session").tag(true)
                }
            }
        } header: { GroupTitle("Picture and sound") } footer: {
            if native {
                Text("Fit this device follows rotation and window size. Virtual displays and separate logins require a compatible Mac. High performance uses the primary display or virtual displays.")
            } else {
                Text("Classic VNC uses the remote computer’s own desktop size.")
            }
        }
        Section {
            if !live { Toggle("Start in observe mode", isOn: $options.observe) }
            if native {
                Toggle("Lock Mac on disconnect", isOn: $options.lockOnExit)
            }
            VStack {
                HStack {
                    Text("Trackpad speed")
                    Spacer()
                    Text("\(options.pointerSpeed, specifier: "%.1f")×").foregroundStyle(Color.muted).monospacedDigit()
                }
                Slider(value: $options.pointerSpeed, in: 0.5...2.0, step: 0.1)
                    .accessibilityLabel("Trackpad speed")
            }.padding(.vertical, 4)
        } header: { GroupTitle("Control") } footer: {
            if options.lockOnExit && native {
                Text("Sends Control–Command–Q when you close an active control session. Observe mode never sends a lock command.")
            }
        }
        .onChange(of: options.tunnel) {
            if options.tunnel && options.quality == .high { options.quality = .standard }
        }
        .onChange(of: options.resolvedQuality()) {
            if options.layout == .dual && options.resolvedQuality() != .high { options.layout = .single }
        }
    }
}

struct ProfileScreenSettings: View {
    @Binding var options: ScreenOptions
    let login: ScreenLogin
    var body: some View {
        Form {
            ScreenPreferences(options: $options, native: login != .vnc, allowsDirect: login == .mac)
        }.navigationTitle("Screen options").navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden).background { OrbitBackdrop(quiet: true) }
    }
}
