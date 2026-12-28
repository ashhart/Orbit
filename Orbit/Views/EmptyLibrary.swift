import SwiftUI

struct EmptyLibrary: View {
    let add: () -> Void
    let nearby: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var appeared = false

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 12)
                    ZStack {
                        DeviceIcon(model: .display, wallpaper: .pacific).frame(width: 226)
                            .overlay { terminal.offset(y: -19) }
                            .offset(x: -19, y: -19)
                        DeviceIcon(model: .dgxSpark).frame(width: 134)
                            .offset(x: appeared || reduced ? -91 : -49, y: 45)
                        DeviceIcon(model: .macBookPro, wallpaper: .iris).frame(width: 158)
                            .offset(x: appeared || reduced ? 72 : 26, y: 28)
                    }.frame(height: 188).shadow(color: .black.opacity(0.14), radius: 9, y: 8)
                        .scaleEffect(min(1, viewport.size.width / 345)).accessibilityHidden(true)
                        .onAppear { withAnimation(reduced ? nil : .spring(duration: 0.8, bounce: 0.17)) { appeared = true } }
                    Text("Connect to your computer").font(.title.bold()).tracking(-0.65).padding(.top, 18)
                    Text("Find a Mac or Linux computer nearby or on Tailscale.")
                        .font(.body).foregroundStyle(.primary.opacity(0.77))
                        .frame(maxWidth: 294).padding(.top, 9)
                    VStack(spacing: 12) {
                        Button(action: add) { Label("Add a Computer", systemImage: "plus") }
                            .buttonStyle(ActionStyle()).accessibilityIdentifier("add")
                        Button(action: nearby) { Label("Find Nearby", systemImage: "dot.radiowaves.left.and.right") }
                            .buttonStyle(ActionStyle(primary: false))
                    }.orbitCluster().frame(maxWidth: 262).padding(.top, 28)
                    Spacer(minLength: 36)
                }
                .padding(.horizontal, 18).padding(.bottom, 38).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: viewport.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private var terminal: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 3) {
                Circle().fill(.red)
                Circle().fill(.yellow)
                Circle().fill(.green)
            }.frame(width: 21, height: 5)
            HStack(spacing: 5) {
                Text(verbatim: "user@linux:~$").font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(red: 0.44, green: 1, blue: 0.8))
                Rectangle().fill(.white).frame(width: 6, height: 12)
            }
        }
        .padding(8)
        .frame(width: 124, height: 52, alignment: .topLeading)
        .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 5))
    }
}
