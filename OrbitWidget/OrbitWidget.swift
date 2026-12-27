import SwiftUI
import WidgetKit

private struct FavoriteEntry: TimelineEntry { let date: Date }
private struct FavoriteProvider: TimelineProvider {
    func placeholder(in context: Context) -> FavoriteEntry { .init(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (FavoriteEntry) -> Void) {
        completion(placeholder(in: context))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<FavoriteEntry>) -> Void) {
        completion(Timeline(entries: [placeholder(in: context)], policy: .never))
    }
}

/// The widget opens the saved favourite through a link.
private struct FavoriteWidgetView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.widgetRenderingMode) private var rendering

    private var compact: Bool { family == .systemSmall }

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 7) {
                Image("Logo").resizable().frame(width: 24, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                Text("Orbit").font(.headline)
                Spacer(minLength: 0)
                Label("Favorite Mac", systemImage: "star.fill")
                    .font(.caption.weight(.semibold))
                    .labelStyle(StarLabel(compact: compact))
                    .foregroundStyle(.secondary)
            }.lineLimit(1).minimumScaleFactor(0.8)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                if compact {
                    GridRow {
                        shortcut("screen", "Screen", "display")
                        shortcut("observe", "Observe", "eye")
                    }
                    GridRow {
                        shortcut("ssh", "SSH", "terminal")
                        shortcut("tern", "Tern", "bird.fill")
                    }
                } else {
                    GridRow {
                        shortcut("screen", "Screen", "display")
                        shortcut("observe", "Observe", "eye")
                        shortcut("ssh", "SSH", "terminal")
                        shortcut("tern", "Tern", "bird.fill")
                    }
                }
            }
        }
        .containerBackground(for: .widget) {
            if opaque || rendering != .fullColor {
                Color(uiColor: .systemBackground)
            } else {
                Image("Horizon").resizable()
            }
        }
        .widgetURL(URL(string: "orbit://screen/favorite"))
    }

    private func shortcut(_ path: String, _ label: String, _ icon: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 16 : 21, style: .continuous)
        return Link(destination: URL(string: "orbit://\(path)/favorite")!) {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: compact ? 17 : 21, weight: .medium))
                if !compact {
                    Text(label).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.76)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.primary)
            .background(Color(uiColor: .secondarySystemGroupedBackground)
                .opacity(opaque ? 1 : scheme == .dark ? 0.76 : 0.69), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(scheme == .dark ? 0.17 : 0.45), lineWidth: 0.75))
        }.accessibilityLabel(label)
    }

    private struct StarLabel: LabelStyle {
        let compact: Bool
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 4) {
                configuration.icon
                if !compact { configuration.title }
            }
        }
    }
}

@main
struct OrbitWidgets: WidgetBundle {
    var body: some Widget {
        OrbitStatusWidget()
        OrbitWidget()
    }
}

struct OrbitWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitFavorite", provider: FavoriteProvider()) { _ in
            FavoriteWidgetView()
        }.configurationDisplayName("Favorite Mac")
            .description("Open your favorite Mac in Screen, Observe, SSH or Tern mode.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
