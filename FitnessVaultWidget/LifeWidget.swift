import SwiftUI
import WidgetKit

/// 75 Hard today: the rings, points, the next thing to do and what's left. Small, medium and Lock Screen sizes.
/// It shows what the app last saved; it never shows photos, journal text or finance details.
struct LifeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: LifeWidgetSnapshot.kind, provider: LifeProvider()) { entry in
            LifeWidgetView(entry: entry)
                .containerBackground(WidgetPalette.background, for: .widget)
        }
        .configurationDisplayName("75 Hard")
        .description("Your rings, points and the next thing to do.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LifeEntry: TimelineEntry {
    let date: Date
    let snapshot: LifeWidgetSnapshot?

    /// A snapshot from an earlier day isn't shown as today's.
    var isCurrent: Bool {
        guard let snapshot else { return false }
        return Calendar.current.isDate(snapshot.updatedAt, inSameDayAs: date)
    }
}

struct LifeProvider: TimelineProvider {
    func placeholder(in context: Context) -> LifeEntry { LifeEntry(date: .now, snapshot: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping (LifeEntry) -> Void) {
        completion(LifeEntry(date: .now, snapshot: LifeWidgetSnapshot.load() ?? (context.isPreview ? .placeholder : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LifeEntry>) -> Void) {
        let now = Date.now
        let snapshot = LifeWidgetSnapshot.load()
        var entries = [LifeEntry(date: now, snapshot: snapshot)]
        if let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) {
            entries.append(LifeEntry(date: midnight, snapshot: snapshot))
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

struct LifeWidgetView: View {
    let entry: LifeEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = entry.snapshot, entry.isCurrent {
            switch family {
            case .accessoryCircular:
                Gauge(value: snapshot.completion) {
                    Text("75")
                } currentValueLabel: {
                    Text("\(snapshot.remainingCount)")
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .accessibilityLabel("\(snapshot.remainingCount) essentials left")
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(snapshot.countdown).font(.headline).lineLimit(1)
                    Text("\(snapshot.remainingCount) left · \(snapshot.points) pts").font(.caption)
                    Text(snapshot.nextUp).font(.caption).lineLimit(1)
                }
            case .accessoryInline:
                Text("\(snapshot.countdown) · \(snapshot.remainingCount) left")
            case .systemMedium:
                medium(snapshot)
            default:
                small(snapshot)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "checklist").font(.title2).foregroundStyle(WidgetPalette.accent)
                Text("Open 75 Hard to load today").font(.caption).multilineTextAlignment(.center)
                    .foregroundStyle(WidgetPalette.textSecondary)
            }
        }
    }

    private func rings(_ snapshot: LifeWidgetSnapshot, width: CGFloat) -> some View {
        TriRingsView(move: snapshot.move, train: snapshot.train, habits: snapshot.habits, lineWidth: width, spacing: 2)
    }

    private func small(_ snapshot: LifeWidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                rings(snapshot, width: 9).frame(width: 66, height: 66)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(Int((snapshot.completion * 100).rounded()))%")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(WidgetPalette.textPrimary)
                    Text("\(snapshot.points) pts").font(.caption2).foregroundStyle(WidgetPalette.textSecondary)
                }
            }
            Spacer(minLength: 0)
            Text(snapshot.remainingCount == 0 ? "All essentials done" : "\(snapshot.remainingCount) essentials left")
                .font(.caption.weight(.semibold))
                .foregroundStyle(WidgetPalette.textPrimary)
            Text(snapshot.nextUp).font(.caption2).foregroundStyle(WidgetPalette.textSecondary).lineLimit(2)
        }
    }

    private func medium(_ snapshot: LifeWidgetSnapshot) -> some View {
        HStack(spacing: 14) {
            VStack(spacing: 6) {
                rings(snapshot, width: 11).frame(width: 92, height: 92)
                Text("\(snapshot.points) pts · \(snapshot.weekPoints) wk")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(WidgetPalette.textSecondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(snapshot.countdown).font(.caption.weight(.semibold)).foregroundStyle(WidgetPalette.accent).lineLimit(1)
                Text("Next: \(snapshot.nextUp)").font(.subheadline.weight(.semibold))
                    .foregroundStyle(WidgetPalette.textPrimary).lineLimit(2)
                ForEach(snapshot.remaining.prefix(3), id: \.self) { item in
                    Label(item, systemImage: "circle")
                        .font(.caption)
                        .foregroundStyle(WidgetPalette.textSecondary)
                        .lineLimit(1)
                }
                if snapshot.remainingCount == 0 {
                    Label("All essentials done", systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(WidgetPalette.accent)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
