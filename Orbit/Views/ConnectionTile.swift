import SwiftUI

struct ConnectionTile<Actions: View>: View {
    let mac: Mac
    let wallpaper: Wallpaper
    let list: Bool
    let showsLarge: Bool
    let compact: Bool
    let monitor: Bool
    let connected: Bool
    let tap: ConnectionTap
    let open: () -> Void
    @ViewBuilder let actions: () -> Actions
    @Environment(\.colorScheme) private var scheme
    @AppStorage("showDeviceIcons") private var showIcons = true
    @Environment(PreviewStore.self) private var previews
    private var hardwareTile: Bool { showIcons && !previews.contains(mac.id) }

    @Environment(\.accessibilityReduceMotion) private var reduced
    private var online: Bool? {
        if connected { return true }
        switch StatusCenter.shared.reading(mac.id)?.presence(at: .now) {
        case .online: return true
        case .offline: return false
        default: return nil
        }
    }
    private var stateLabel: String {
        guard let online else { return "Checking connection" }
        return online ? "Reachable" : "Not responding"
    }

    private struct StatusKey: Hashable {
        let mac: Mac
        let poll: Bool
    }

    var body: some View {
        Group {
            if list { row }
            else if hardwareTile { device }
            else { preview }
        }
        .transition(.opacity.combined(with: reduced ? .identity : .scale(scale: 0.94)))
        .overlay(alignment: .topLeading) {
            if monitor || connected {
                Circle()
                    .fill(online == true ? Color.green : online == false ? .gray : .orange)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().stroke(.white.opacity(0.92), lineWidth: 1.4))
                    .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                    .padding(compact && !list ? 10 : 13)
                    .allowsHitTesting(false)
                    .accessibilityElement().accessibilityLabel(stateLabel)
            }
        }
        .task(id: StatusKey(mac: mac, poll: monitor && !connected)) {
            if monitor && !connected { await StatusCenter.shared.monitor(mac) }
        }
    }

    private var row: some View {
        HStack(spacing: 6) {
            Button(action: open) {
                HStack(spacing: 14) {
                    if hardwareTile {
                        DeviceIcon(model: mac.hardware, wallpaper: wallpaper)
                            .frame(width: 72, height: 54).accessibilityHidden(true)
                    } else {
                        ComputerImage(mac: mac, wallpaper: wallpaper)
                            .frame(width: 72, height: 54).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        name.font(.headline)
                        Text(mac.address(mac.routes().first ?? mac.preferred))
                            .font(.subheadline).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(OrbitPress()).accessibilityIdentifier("connection.\(mac.name)")
            .contextMenu(menuItems: actions)
            options.foregroundStyle(Color.secondary)
        }
        .padding(.vertical, 9).padding(.leading, 13).padding(.trailing, 5)
        .background { GallerySurface(radius: GalleryTileMetrics.rowRadius) }
    }

    private var device: some View {
        let metrics = GalleryTileMetrics(large: showsLarge, compact: compact)
        let shape = RoundedRectangle(cornerRadius: metrics.radius, style: .continuous)
        return ZStack(alignment: compact ? .topTrailing : .bottomTrailing) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 4) {
                    Color.clear
                        .aspectRatio(metrics.imageRatio, contentMode: .fit)
                        .overlay {
                            DeviceIcon(model: mac.hardware, wallpaper: wallpaper)
                                .padding(.horizontal, showsLarge ? 14 : compact ? 8 : 12)
                                .shadow(color: .black.opacity(scheme == .dark ? 0.24 : 0.12), radius: 4, y: 4)
                        }
                        .padding(.top, compact ? 26 : 9)
                    VStack(alignment: .leading, spacing: 3) {
                        name.font(metrics.title)
                            .minimumScaleFactor(0.84)
                        HStack(spacing: 5) {
                            let first = mac.routes().first ?? mac.preferred
                            Image(systemName: first.symbol)
                                .font(.caption2.weight(.semibold))
                            if showsLarge {
                                Text(mac.address(mac.routes().first ?? mac.preferred))
                                    .lineLimit(1).truncationMode(.middle)
                            } else {
                                Text(!compact && mac.routes().count == 2 ? "\(first.rawValue) first" : first.rawValue)
                            }
                        }
                        .font(.caption).foregroundStyle(.primary.opacity(0.72))
                        .lineLimit(1)
                    }
                    .padding(metrics.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(shape)
                .orbitGlass(shape, interactive: true)
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.23 : 0.76),
                                                .white.opacity(0.02), .white.opacity(0.24)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.8
                    ).allowsHitTesting(false)
                }
                .contentShape(.contextMenuPreview, shape)
            }
            .buttonStyle(OrbitPress()).accessibilityIdentifier("connection.\(mac.name)")
            .accessibilityLabel(mac.name)
            .accessibilityValue(mac.hardware.title).accessibilityHint(tap.rawValue)
            .contextMenu(menuItems: actions)
            options.padding(.bottom, metrics.menuBottom).padding(.trailing, showsLarge ? 8 : 3)
        }
    }

    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: showsLarge ? 30 : 24, style: .continuous)
        return ZStack(alignment: .bottomTrailing) {
            Button(action: open) {
                Color.clear.aspectRatio(showsLarge ? 1.66 : 1.19, contentMode: .fit)
                    .background {
                        ComputerImage(mac: mac, wallpaper: wallpaper)
                            .overlay(LinearGradient(colors: [.clear, .clear, .black.opacity(0.65)],
                                                    startPoint: .top, endPoint: .bottom))
                    }
                    .overlay(alignment: .bottomLeading) {
                        name.font(.headline).foregroundStyle(.white)
                            .padding(.leading, 15).padding(.trailing, 48).padding(.bottom, 16)
                    }
                    .clipShape(shape)
                    .contentShape(.contextMenuPreview, shape)
            }
            .buttonStyle(OrbitPress()).accessibilityIdentifier("connection.\(mac.name)")
            .accessibilityLabel(mac.name).accessibilityValue(mac.hardware.title).accessibilityHint(tap.rawValue)
            .contextMenu(menuItems: actions)
            options.foregroundStyle(.white).padding(4)
        }.shadow(color: .black.opacity(0.14), radius: 12, y: 6)
    }

    private var name: some View {
        HStack(spacing: 4) {
            if mac.pinned == true {
                Image(systemName: "star.fill").font(.caption)
                    .foregroundStyle(Color.orange)
                    .transition(.scale.combined(with: .opacity))
            }
            Text(mac.name).lineLimit(list ? 2 : 1).truncationMode(.middle)
        }
    }

    private var options: some View {
        Menu(content: actions, label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        })
        .buttonStyle(.plain).accessibilityLabel("Mac options")
    }
}
