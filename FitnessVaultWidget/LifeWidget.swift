import AppIntents
import SwiftUI
import WidgetKit

/// 75 Hard today: the rings, points, the next thing to do and what's left. Home Screen and Lock Screen sizes.
/// One-tap habits and water can be logged straight from the widget; they go into the same store as the app.
/// It shows what the app last saved; it never shows photos, journal text or finance details.
struct LifeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: LifeWidgetSnapshot.kind, provider: LifeProvider()) { entry in
            LifeWidgetView(entry: entry)
                .containerBackground(WidgetPalette.background, for: .widget)
                .widgetURL(LifeLinks.today)
        }
        .configurationDisplayName("75 Hard")
        .description("Your rings, what's left and the next thing to do. Tick habits and add water without opening the app.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// Steps on the Lock Screen.
struct LifeStepsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: LifeWidgetSnapshot.stepsKind, provider: LifeProvider()) { entry in
            LifeStepsView(entry: entry)
                .containerBackground(WidgetPalette.background, for: .widget)
                .widgetURL(LifeLinks.today)
        }
        .configurationDisplayName("75 Hard steps")
        .description("Today's steps against your target.")
        .supportedFamilies([.accessoryCircular])
    }
}

enum LifeLinks {
    static let today = URL(string: "seventyfivehard://today")!
    static let train = URL(string: "seventyfivehard://train")!
    static let life = URL(string: "seventyfivehard://life")!
}

struct LifeEntry: TimelineEntry {
    let date: Date
    let snapshot: LifeWidgetSnapshot?

    /// A snapshot from an earlier day isn't shown as today's.
    var isCurrent: Bool {
        guard let snapshot else { return false }
        return snapshot.day.isEmpty || snapshot.day == LifeWidgetActions.londonDay(date)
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
                    Text(snapshot.challengeDay.map { "Day \($0) of 75" } ?? snapshot.countdown).font(.headline).lineLimit(1)
                    Text(snapshot.remainingCount == 0 ? "All essentials done" : "\(snapshot.remainingCount) essentials left")
                        .font(.caption)
                    if let steps = snapshot.steps {
                        Text("\(Int(steps.value).formatted()) / \(Int(steps.target).formatted()) steps").font(.caption)
                    }
                }
            case .accessoryInline:
                Text("\(snapshot.challengeDay.map { "Day \($0)" } ?? snapshot.countdown) · \(snapshot.remainingCount) left")
            case .systemMedium:
                medium(snapshot)
            case .systemLarge:
                large(snapshot)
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
                rings(snapshot, width: 11).frame(width: 84, height: 84)
                Text(snapshot.challengeDay.map { "Day \($0)" } ?? "\(snapshot.points) pts")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(WidgetPalette.textSecondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(snapshot.countdown).font(.caption.weight(.semibold)).foregroundStyle(WidgetPalette.accent).lineLimit(1)
                Text("Next: \(snapshot.nextUp)").font(.subheadline.weight(.semibold))
                    .foregroundStyle(WidgetPalette.textPrimary).lineLimit(1)
                let open = openItems(snapshot)
                if open.isEmpty {
                    Label("All essentials done", systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(WidgetPalette.accent)
                } else {
                    ForEach(open.prefix(3)) { item in ItemRow(item: item, compact: true) }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func large(_ snapshot: LifeWidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                rings(snapshot, width: 11).frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.challengeDay.map { "Day \($0) of 75" } ?? snapshot.countdown)
                        .font(.headline).foregroundStyle(WidgetPalette.textPrimary).lineLimit(1)
                    Text("\(Int((snapshot.completion * 100).rounded()))% · \(snapshot.points) pts · \(snapshot.weekPoints) this week")
                        .font(.caption.monospacedDigit()).foregroundStyle(WidgetPalette.textSecondary)
                    if let workouts = snapshot.workouts {
                        Text(workouts).font(.caption).foregroundStyle(WidgetPalette.textSecondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            let essentials = (snapshot.items ?? []).filter(\.essential)
            ForEach(essentials.prefix(7)) { item in ItemRow(item: item, compact: false) }
            if essentials.isEmpty {
                Text("Next: \(snapshot.nextUp)").font(.subheadline).foregroundStyle(WidgetPalette.textPrimary)
            }
            Spacer(minLength: 0)
            if let task = snapshot.nextTask {
                Link(destination: LifeLinks.life) {
                    Label(task, systemImage: "hammer").font(.caption).foregroundStyle(WidgetPalette.textSecondary).lineLimit(1)
                }
            }
            HStack(spacing: 8) {
                if snapshot.water != nil {
                    Button(intent: AddWaterIntent(millilitres: 500)) {
                        Label("500 ml", systemImage: "drop.fill").font(.caption.weight(.semibold)).frame(maxWidth: .infinity)
                    }
                    .tint(WidgetPalette.accent)
                }
                Link(destination: LifeLinks.train) {
                    Label("Train", systemImage: "figure.strengthtraining.traditional").font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(WidgetPalette.elevated, in: Capsule())
                }
                Link(destination: LifeLinks.today) {
                    Label("Today", systemImage: "checklist").font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(WidgetPalette.elevated, in: Capsule())
                }
            }
            .foregroundStyle(WidgetPalette.textPrimary)
        }
    }

    /// Unfinished essentials, the ones you can tick first.
    private func openItems(_ snapshot: LifeWidgetSnapshot) -> [LifeWidgetSnapshot.Item] {
        let open = (snapshot.items ?? []).filter { $0.essential && !$0.done }
        return open.filter { $0.kind != .shown } + open.filter { $0.kind == .shown }
    }
}

/// A checklist row: a tick button for one-tap habits, +250 ml for water, progress text for the rest.
private struct ItemRow: View {
    let item: LifeWidgetSnapshot.Item
    let compact: Bool

    var body: some View {
        HStack(spacing: 6) {
            switch item.kind {
            case .check where !item.done:
                Button(intent: CompleteHabitIntent(habitID: item.id)) {
                    Image(systemName: "circle").foregroundStyle(WidgetPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tick \(item.title)")
            case .water where !item.done:
                Button(intent: AddWaterIntent(millilitres: 250)) {
                    Image(systemName: "plus.circle").foregroundStyle(WidgetPalette.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add 250 ml of water")
            default:
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle.dotted")
                    .foregroundStyle(item.done ? WidgetPalette.accent : WidgetPalette.textTertiary)
            }
            Text(item.title)
                .font(compact ? .caption : .subheadline)
                .foregroundStyle(item.done ? WidgetPalette.textTertiary : WidgetPalette.textPrimary)
                .strikethrough(item.done && item.kind == .check)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let detail = item.detail, !item.done {
                Text(detail).font(.caption2.monospacedDigit()).foregroundStyle(WidgetPalette.textSecondary).lineLimit(1)
            }
        }
    }
}

struct LifeStepsView: View {
    let entry: LifeEntry

    var body: some View {
        if let snapshot = entry.snapshot, entry.isCurrent, let steps = snapshot.steps {
            Gauge(value: steps.fraction) {
                Image(systemName: "figure.walk")
            } currentValueLabel: {
                Text(steps.value >= 1_000 ? "\(Int(steps.value / 1_000))k" : "\(Int(steps.value))")
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .accessibilityLabel("\(Int(steps.value)) of \(Int(steps.target)) steps")
        } else {
            Image(systemName: "figure.walk")
        }
    }
}
