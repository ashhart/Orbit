import SwiftUI

extension MacHardware {
    var image: UIImage? {
        UIImage(named: isSpark ? "Hardware-\(rawValue)" : "MacIcons/\(rawValue).png")
    }

    fileprivate var productWidth: CGFloat {
        switch self {
        case .dgxSpark: 391
        case .hpZGX: 248
        case .acerGN100: 288
        case .asusGX10: 332
        case .gigabyteAtom, .dellGB10: 250
        case .msiXpert: 280
        case .lenovoPGX: 266
        default: 300
        }
    }

    // Fit the visible hardware rather than its transparent margins.
    fileprivate var placement: (side: CGFloat, centerY: CGFloat) {
        switch self {
        case .studio:    (326, 0.52)
        case .mini:      (264, 0.50)
        case .macBookPro: (350, 0.56)
        case .macBookAir: (334, 0.56)
        case .iMac:      (228, 0.52)
        case .macPro:    (194, 0.49)
        case .display:   (241, 0.55)
        default: (300, 0.5)
        }
    }

    // Reserve room for the transparent margins in hardware artwork.
    fileprivate var screenRect: CGRect? {
        switch self {
        case .macBookPro: CGRect(x: 84, y: 135.5, width: 232, height: 151)
        case .macBookAir: CGRect(x: 85, y: 140, width: 230, height: 150.5)
        case .iMac: CGRect(x: 19, y: 55, width: 362, height: 203)
        case .display: CGRect(x: 16.5, y: 81.5, width: 367, height: 207)
        default: nil
        }
    }

    var symbol: String {
        switch self {
        case .studio: "macstudio"
        case .mini: "macmini"
        case .macBookPro, .macBookAir: "laptopcomputer"
        case .iMac: "desktopcomputer"
        case .macPro: "macpro.gen3"
        case .display: "display"
        default: "cpu"
        }
    }
}

// Account for padding in the supplied artwork.
private struct SparkOutline: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for (i, point) in [CGPoint(x: 223, y: 153), CGPoint(x: 694, y: 154),
                           CGPoint(x: 799, y: 196), CGPoint(x: 798, y: 329),
                           CGPoint(x: 279, y: 326), CGPoint(x: 223, y: 274)].enumerated() {
            let v = CGPoint(x: rect.width * point.x / 880, y: rect.height * point.y / 495)
            if i == 0 { p.move(to: v) } else { p.addLine(to: v) }
        }
        p.closeSubpath()
        return p
    }
}

private struct DisplayMask: Shape {
    let notch: Bool
    func path(in rect: CGRect) -> Path {
        guard notch else { return Path(rect) }
        let unit = rect.width / 232
        var p = Path()
        p.addRoundedRect(in: rect, cornerSize: CGSize(width: 4 * unit, height: 4 * unit))
        let cutout = CGRect(x: rect.midX - 14.5 * unit, y: -2 * unit, width: 29 * unit, height: 8 * unit)
        return p.subtracting(Path(roundedRect: cutout, cornerRadius: 2 * unit))
    }
}

struct DeviceIcon: View {
    let model: MacHardware
    var wallpaper: Wallpaper? = nil

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.size
            let factor = min(frame.width / 300, frame.height / 200)
            if model.isSpark, let icon = model.image {
                let width = model.productWidth * factor
                let height = width * icon.size.height / icon.size.width
                let product = Image(uiImage: icon).renderingMode(.original).resizable()
                    .interpolation(.high).frame(width: width, height: height)
                if model == .dgxSpark {
                    product.clipShape(SparkOutline())
                        .position(x: frame.width / 2 - width * 0.081, y: frame.height / 2 + height * 0.014)
                } else {
                    product.position(x: frame.width / 2, y: frame.height / 2 - (model == .lenovoPGX ? height * 0.02 : 0))
                }
            } else if let icon = model.image {
                let placement = model.placement
                let side = placement.side * factor
                Image(uiImage: icon).renderingMode(.original).resizable().interpolation(.high)
                    .frame(width: side, height: side)
                    .overlay {
                        if let wallpaper, let screen = model.screenRect {
                            let factor = side / 400
                            Image(wallpaper.rawValue).resizable().scaledToFill()
                                .frame(width: screen.width * factor, height: screen.height * factor)
                                .clipShape(DisplayMask(notch: model == .macBookAir || model == .macBookPro))
                                .position(x: screen.midX * factor, y: screen.midY * factor)
                        }
                    }
                    .position(x: frame.width / 2, y: frame.height / 2 + side * (0.5 - placement.centerY))
            } else {
                Image(systemName: model.symbol).resizable().scaledToFit()
                    .symbolRenderingMode(.hierarchical).foregroundStyle(.secondary)
                    .frame(width: frame.width, height: frame.height).scaleEffect(0.75)
            }
        }
        .aspectRatio(1.5, contentMode: .fit)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.title)
    }
}

struct ConnectionIcon: View {
    let service: Service
    var omp = false
    var size: CGFloat = 34

    var body: some View {
        Group {
            if service == .tools {
                Image(systemName: "square.grid.2x2.fill").font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(.white).frame(width: size, height: size)
                    .background(Color.indigo.gradient, in: RoundedRectangle(cornerRadius: size * 0.24))
            } else if service == .files {
                Image(systemName: "folder.fill")
                    .font(.system(size: size * 0.56, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(LinearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: size * 0.24))
            } else if omp {
                Image("OhMyPi").renderingMode(.original).resizable().interpolation(.high)
            } else if let icon = UIImage(named: "MacIcons/\(service.iconFile).png") {
                // App icons supplied by macOS include their own optical padding.
                Image(uiImage: icon).renderingMode(.original).resizable().interpolation(.high)
                    .scaleEffect(1.24)
            } else {
                Image(systemName: service.symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Color.action.gradient, in: RoundedRectangle(cornerRadius: size * 0.24))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private extension Service {
    var iconFile: String {
        switch self {
        case .desktop: "screen"
        case .terminal, .workspaces: "terminal"
        case .tern: "tern"
        case .files: "files"
        case .tools: "tools"
        }
    }
}

struct DevicePicker: View {
    @Binding var mac: Mac
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                choice(nil)
            } footer: {
                Text("Automatic uses the connection name and hostname. Choose a model below for a custom icon.")
            }
            Section("Mac and desktop") {
                ForEach(MacHardware.allCases.filter { !$0.isSpark }) { model in choice(model) }
            }
            Section("DGX Spark and GB10") {
                ForEach(MacHardware.sparkFamily) { model in choice(model) }
            }
        }
        .scrollContentBackground(.hidden).background { OrbitBackdrop(quiet: true) }
        .navigationTitle("Device Icon").navigationBarTitleDisplayMode(.inline)
    }

    private func choice(_ model: MacHardware?) -> some View {
        let active = model == mac.hardwareID.flatMap(MacHardware.init(rawValue:))
        return Button {
            mac.hardwareID = model?.rawValue
            dismiss()
        } label: {
            HStack(spacing: 15) {
                DeviceIcon(model: model ?? mac.suggestedHardware, wallpaper: mac.cover)
                    .frame(width: 68, height: 46).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model?.title ?? "Automatic").foregroundStyle(.primary)
                    if model == nil {
                        Text(mac.suggestedHardware.title).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if active {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.action)
                }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("device.\(model?.rawValue ?? "auto")")
    }
}
