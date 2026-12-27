import SwiftUI
import CoreSpotlight
import LocalAuthentication

extension HomeView {
    // Bound SwiftUI metadata depth at presentation roots on the phone's smaller release stack.
    var content: some View {
        presentations(AnyView(libraryRoot.blur(radius: openFolder == nil || reduced ? 0 : 6)), inFolder: false)
            .fullScreenCover(isPresented: Binding(get: { openFolder != nil }, set: { if !$0 { showFolder(nil) } })) {
                if let folder = openFolder {
                    presentations(AnyView(folderPanel(folder).opacity(locked ? 0 : 1).accessibilityHidden(locked)), inFolder: true)
                        .presentationBackground(.clear)
                        .privateWhileInactive()
                        .zoomFromMac(reduced ? nil : folder.id, in: folderMotion)
                }
            }
    }

    private func folderPanel(_ folder: DeviceFolder) -> some View {
        OpenFolder(folder: folder, devices: matches.filter { folder.members.contains($0.id) },
                   list: layout == .list, compact: gridSize < 156,
                   close: { showFolder(nil) },
                   edit: { panel = .folder(folder, editing: true) },
                   add: { panel = .edit(Mac()) },
                   remove: { removingFolder = folder }) { mac, list in
            tile(mac, list: list, inFolder: true)
        }
    }

    // Present from the active folder so the tab rail cannot intercept taps.
    private func scoped<T>(_ binding: Binding<T?>, _ inFolder: Bool) -> Binding<T?> {
        Binding(get: { (openFolder != nil) == inFolder ? binding.wrappedValue : nil },
                set: { if (openFolder != nil) == inFolder { binding.wrappedValue = $0 } })
    }

    private func presentations(_ surface: AnyView, inFolder: Bool) -> AnyView {
        let modals = surface
        .sheet(item: scoped($panel, inFolder), onDismiss: openAfterSheet) { page in
            NavigationStack {
                switch page {
                case .edit(let mac): MacEditor(mac: mac, library: library, initialFolder: openFolderID)
                case .folder(let folder, let editing):
                    FolderEditor(library: library, folder: folder, editing: editing)
                case .tailnet:
                    TailnetView(library: library) { selected in
                        tailnetSelection = selected.id
                        nextPanel = library.macs.contains(where: { $0.id == selected.id }) ? .details(selected) : .edit(selected)
                        panel = nil
                    }.toolbar { CloseButton() }
                case .details(let mac):
                    ConnectionSheet(mac: mac, wallpaper: library.artwork(for: mac),
                                    activeSSH: minimized.first {
                                        $0.mac.sameLoginSettings(as: mac) && $0.phase == .connected &&
                                            !$0.requiresUnlock && $0.ssh != nil
                                    }?.ssh,
                                    initialRoute: tailnetSelection == mac.id && !mac.tailscale.isEmpty ? .tailscale : nil) { launch in
                        afterSheet = launch
                        panel = nil
                    }
                case .artwork(let mac):
                    PreviewPicker(mac: mac, library: library)
                        .presentationDetents([.height(520), .large])
                case .settings: SettingsView(library: library)
                case .monitoring: MonitoringSettings().toolbar { CloseButton() }
                case .guide: GuideView().toolbar { CloseButton() }
                }
            }.tint(.action).privateWhileInactive()
                .zoomFromMac(source(for: page), in: tileMotion)
        }
        .fullScreenCover(item: scoped($active, inFolder), onDismiss: completeSwitch) { session in
            SessionView(model: session) { active = nil }
                .id(session.id)
                // Let the system keyboard follow this window, even over a dark desktop.
                .preferredColorScheme(libraryAppearance)
        }
        let alerts = AnyView(modals)
        .alert("Remove \(deleting?.name ?? "Mac")?", isPresented: .init(
            get: { deleting != nil && (openFolder != nil) == inFolder }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { mac in
            Button("Remove", role: .destructive) {
                minimized.filter { $0.mac.id == mac.id }.forEach { $0.close() }
                minimized.removeAll { $0.mac.id == mac.id }
                do { try library.remove(mac) } catch { self.error = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("This removes its addresses, saved passwords and trusted SSH host key from Orbit.") }
        .alert("Remove Folder?", isPresented: .init(get: { removingFolder != nil && (openFolder != nil) == inFolder },
                set: { if !$0 { removingFolder = nil } }), presenting: removingFolder) { folder in
            Button("Remove Folder", role: .destructive) {
                do {
                    if openFolderID == folder.id { showFolder(nil) }
                    try library.removeFolder(folder.id)
                } catch { self.error = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { folder in
            Text("The devices in “\(folder.name)” will return to Connections. Their logins and open sessions will stay intact.")
        }
        .problem(scoped($error, inFolder))
        .tint(.action)
        return AnyView(alerts)
    }

    private func openAfterSheet() {
        if let pending = nextPanel {
            nextPanel = nil
            if !locked && scene == .active { panel = pending }
            return
        }
        tailnetSelection = nil
        guard let launch = afterSheet else { return }
        afterSheet = nil
        guard scene == .active, !locked, library.macs.contains(where: { $0.id == launch.mac.id }) else { return }
        connect(launch)
    }
}
