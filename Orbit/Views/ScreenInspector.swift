import SwiftUI
import CoreImage
import UniformTypeIdentifiers
import rootshellVNC

extension VNCSession {
    /// Use only decoded pixels, without local controls, keyboard or status bar.
    func captureDesktop() async -> UIImage? {
        let wasActive = isPictureInPictureActive
        isPictureInPictureActive = true
        defer { isPictureInPictureActive = wasActive }
        if let frame = await nextPictureInPictureImage(),
           let output = CIContext().createCGImage(frame, from: frame.extent) {
            return UIImage(cgImage: output)
        }
        if !isHighPerformanceMode, let currentImage { return UIImage(cgImage: currentImage) }
        return nil
    }
}

struct ScreenInspector: View {
    @Binding private var sizing: DesktopSizing
    let model: Session
    let client: VNCSession
    let resetZoom: () -> Void
    let showFiles: () -> Void
    let showCurtain: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var options: ScreenOptions
    @State private var stats: VNCSessionStatistics?
    @State private var capture: UIImage?
    @State private var captureError: String?

    init(model: Session, client: VNCSession, sizing: Binding<DesktopSizing>, resetZoom: @escaping () -> Void,
         showFiles: @escaping () -> Void, showCurtain: @escaping () -> Void) {
        self.model = model
        self.client = client
        _sizing = sizing
        self.resetZoom = resetZoom
        self.showFiles = showFiles
        self.showCurtain = showCurtain
        _options = State(initialValue: model.options)
    }

    private var status: some View {
        HStack(spacing: 14) {
            DeviceIcon(model: model.mac.hardware, wallpaper: model.mac.cover)
                .frame(width: 75, height: 52)
                .overlay(alignment: .bottomTrailing) {
                    if model.tunneled {
                        Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.white)
                            .frame(width: 20, height: 20).background(Color.orbit, in: Circle())
                    }
                }
            VStack(alignment: .leading, spacing: 5) {
                Text(model.mac.name).font(.headline).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(.mint).frame(width: 7, height: 7)
                    Text([model.route?.rawValue, model.tunneled ? "SSH" : nil,
                          "\(client.framebufferWidth) × \(client.framebufferHeight)"].compactMap { $0 }.joined(separator: " · "))
                }.font(.caption).foregroundStyle(Color.muted)
            }
        }.padding(.vertical, 5)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    status
                    VStack(alignment: .leading, spacing: 7) {
                        Picker("Desktop size", selection: $sizing) {
                            ForEach(DesktopSizing.allCases, id: \.self) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }.pickerStyle(.segmented)
                        Text(sizing == .fit ? "Shows the whole desktop, including the edges." : "Crops the edges to fill this display.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("Reset zoom", systemImage: "arrow.counterclockwise") {
                        resetZoom()
                        dismiss()
                    }
                    Button {
                        model.changeMode(observe: !model.observing)
                        dismiss()
                    } label: {
                        Label(model.observing ? "Take control" : "Observe only",
                              systemImage: model.observing ? "hand.tap" : "eye")
                    }.accessibilityIdentifier("toggleObserve")
                    Button {
                        Task {
                            if let image = await client.captureDesktop() { capture = image }
                            else { captureError = "Wait for the first frame, then try again." }
                        }
                    } label: { Label("Capture screen", systemImage: "camera") }
                    Button("Open Tern on Mac", systemImage: "bird.fill") {
                        if model.tunneled { model.focusTern(); dismiss() }
                        else { model.switchTo(.tern) }
                    }.accessibilityIdentifier("focusTern")
                    Button("SSH workspaces", systemImage: "rectangle.stack") { model.switchTo(.workspaces) }
                        .accessibilityIdentifier("toWorkspaces")
                    Button("Browse Files", systemImage: "folder") { model.switchTo(.files) }
                    Button("Open SSH", systemImage: "terminal") { model.switchTo(.terminal) }
                    Button { model.minimize() } label: {
                        Label("Minimize session", systemImage: "rectangle.on.rectangle")
                    }.accessibilityIdentifier("minimize")
                }

                if !model.observing {
                    Section {
                        if let sync = model.clipboard {
                            Button("Get Mac clipboard", systemImage: "arrow.down.doc") { sync.getClipboard() }
                                .disabled(!sync.canGetClipboard)
                            Button("Send clipboard to Mac", systemImage: "arrow.up.doc") { sync.sendClipboard() }
                                .disabled(!sync.canSendClipboard)
                            Toggle("Sync clipboard", isOn: Binding(get: { sync.sharedClipboardEnabled },
                                                                 set: { sync.sharedClipboardEnabled = $0 }))
                        }
                        if client.fileTransfers.canUpload || client.fileTransfers.canDownload || !client.fileTransfers.transfers.isEmpty {
                            Button("File transfers", systemImage: "folder") { dismiss(); showFiles() }
                        }
                        if client.supportsCurtainMode {
                            Button(client.isCurtained ? "Reveal Mac display" : "Hide Mac display",
                                   systemImage: client.isCurtained ? "eye" : "eye.slash") {
                                if client.isCurtained { client.setCurtainMode(false) }
                                else { dismiss(); showCurtain() }
                            }
                        }
                    } header: { GroupTitle("Sharing and privacy") }
                }

                if !model.observing {
                    NavigationLink {
                        GestureControlsView(input: .init(get: { model.options.input }, set: { preferences in
                            options.input = preferences
                            var latest = model.options
                            latest.input = preferences
                            model.apply(latest)
                        }), detectedMac: model.mac.macControls(appleServer: client.serverUsesAppleModifierConvention))
                    } label: {
                        Label("Gestures & Keyboard", systemImage: "hand.tap")
                    }.accessibilityIdentifier("inspectorGestures")
                }
                if client.canSelectRemoteDisplay {
                    Section {
                        ForEach(Array(client.remoteDisplays.enumerated()), id: \.element.id) { index, display in
                            Button {
                                if client.selectRemoteDisplay(id: display.id) {
                                    UserDefaults.standard.set(NSNumber(value: display.id), forKey: model.mac.displayIDKey)
                                }
                            } label: {
                                HStack {
                                    Label("Display \(index + 1)", systemImage: "display")
                                    Spacer()
                                    Text("\(Int(display.frame.width)) × \(Int(display.frame.height))").font(.caption)
                                    if client.selectedRemoteDisplayID == display.id { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } header: { GroupTitle("Switch display") }
                }
                NavigationLink {
                    Form {
                        ScreenPreferences(options: $options, native: model.mac.screenLogin != .vnc, live: true)
                        Section {
                            Button("Apply to this computer") {
                                dismiss()
                                model.apply(options)
                            }.disabled(options == model.options)
                        } footer: {
                            Text("Changing picture, audio or login settings reconnects the screen. Use Edit Computer to change the SSH tunnel.")
                        }
                    }.navigationTitle("Screen options").navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label("Screen options", systemImage: "slider.horizontal.3")
                }
                Section {
                    LabeledContent("Address", value: model.route.map { model.mac.address($0) } ?? "—")
                    LabeledContent("Video", value: client.isHighPerformanceMode ? "High performance" :
                                    client.configuration.videoQualityMode == .fullQuality ? "Full quality" : "Standard")
                    if let transport = stats?.transport {
                        let bytes = transport.controlChannelBytesReceived &+ transport.mediaBytesReceived
                        LabeledContent("Received", value: ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file))
                        if let kbps = transport.recentBitrateKbps {
                            LabeledContent("Throughput", value: String(format: "%.1f Mbps", kbps / 1000))
                        }
                        if let seconds = transport.connectionUptime {
                            LabeledContent("Connected", value: Duration.seconds(seconds).formatted(.time(pattern: .hourMinuteSecond)))
                        }
                    }
                    if let fallback = client.highPerformanceFallbackReason { Text(fallback).font(.footnote) }
                } header: { GroupTitle("Connection details") }
            }
            .navigationTitle("Session controls").navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden).background { OrbitBackdrop(quiet: true) }
            .toolbar { CloseButton() }
            .task {
                while !Task.isCancelled {
                    stats = await client.currentStatistics()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            .sheet(isPresented: .init(get: { capture != nil }, set: { if !$0 { capture = nil } })) {
                if let capture { CapturedScreen(image: capture, mac: model.mac).privateWhileInactive() }
            }
            .problem($captureError)
        }.tint(.action)
    }
}

private struct CapturedScreen: View {
    let image: UIImage
    let mac: Mac
    @Environment(PreviewStore.self) private var previews
    @State private var applied = false
    @State private var error: String?
    @State private var confirm = false
    @State private var copied = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
                HStack(spacing: 16) {
                    Button(copied ? "Copied" : "Copy", systemImage: "doc.on.doc") {
                        guard let data = image.pngData() else {
                            error = "Couldn’t prepare this capture for copying."
                            return
                        }
                        UIPasteboard.general.setItems([[UTType.png.identifier: data]],
                            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                        copied = true
                    }.buttonStyle(ActionStyle(primary: false, compact: true))
                    let photo = Image(uiImage: image)
                    ShareLink(item: photo, preview: SharePreview("Orbit capture", image: photo)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }.buttonStyle(ActionStyle(compact: true))
                }
                Button(applied ? "Preview Saved" : "Use as Preview", systemImage: applied ? "checkmark" : "photo") {
                    confirm = true
                }.disabled(applied)
                if copied {
                    Text("Copied on this device for two minutes.").font(.footnote).foregroundStyle(.secondary)
                }
            }.padding().navigationTitle("Screen capture").navigationBarTitleDisplayMode(.inline)
                .toolbar { CloseButton() }
                .confirmationDialog("Use this screen as the library preview for \(mac.name)? Anyone who can open your library will see it. The image stays on this device.", isPresented: $confirm, titleVisibility: .visible) {
                    Button("Save Preview") {
                        do { try previews.save(image, for: mac.id); applied = true }
                        catch { self.error = error.localizedDescription }
                    }
                }.problem($error)
        }
    }
}
