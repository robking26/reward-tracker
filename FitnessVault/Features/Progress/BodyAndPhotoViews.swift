import Charts
import LocalAuthentication
import SwiftUI
import UIKit

extension PhotoView: Identifiable {
    var id: String { rawValue }
}

// MARK: - Face ID lock

/// Keeps progress photos behind Face ID (or the passcode) when you turn the lock on. Locks again whenever the app goes to the background.
@Observable @MainActor
final class PhotoLock {
    static let shared = PhotoLock()

    private(set) var unlocked = false
    private(set) var message: String?

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PhotoLock.shared.lock() }
        }
    }

    func lock() { unlocked = false }

    func unlock() async {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            message = "Set a passcode on this iPhone to lock your photos."
            return
        }
        do {
            unlocked = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Show your progress photos")
            message = nil
        } catch {
            message = "Still locked."
        }
    }
}

/// Shows its content only when the photo lock is off or unlocked.
struct PhotoLockGate<Content: View>: View {
    @AppStorage("photos.lock") private var lockEnabled = false
    @State private var lock = PhotoLock.shared
    let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        if !lockEnabled || lock.unlocked {
            content
        } else {
            VStack(spacing: Spacing.s) {
                Image(systemName: "faceid").font(.system(size: 34)).foregroundStyle(Palette.textTertiary)
                Text("Your photos are locked.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                if let message = lock.message {
                    Text(message).font(.footnote).foregroundStyle(Palette.warning)
                }
                Button("Unlock") { Task { await lock.unlock() } }
                    .buttonStyle(SecondaryButtonStyle(tint: Palette.kitchen))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.m)
        }
    }
}

// MARK: - Photos

/// Progress photos: take today's, see them by phase or week, compare two dates.
struct PhotoJourneyCard: View {
    @Environment(LifeModel.self) private var life
    @State private var photos: [PhotoRef] = ProgressPhotoStore.photos
    @State private var capturing: PhotoView?
    @State private var viewing: PhotoRef?
    @State private var showingCompare = false
    @State private var showingTimeline = false

    private var primaries: [PhotoRef] { PhotoCatalogue.primaries(photos) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "Progress photos", symbol: "camera.fill", tint: Palette.kitchen,
                       subtitle: "Private to this iPhone · \(primaries.count) days") {
                Menu {
                    ForEach(PhotoView.allCases) { view in
                        Button(view == .front ? "Front (daily)" : "\(view.title) (optional)") { capturing = view }
                    }
                } label: {
                    RoundIconLabel(symbol: "camera", size: 34, tint: Palette.kitchen, fill: Palette.kitchen.opacity(0.16))
                }
                .accessibilityLabel("Take a progress photo")
            }
            PhotoLockGate {
                if primaries.isEmpty {
                    Text("One front photo a day, same place, same light. They stay inside the app on this iPhone: never in your photo library, never uploaded, never analysed.")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Spacing.xs) {
                            ForEach(Array(primaries.reversed().prefix(14))) { photo in
                                Button {
                                    viewing = photo
                                } label: {
                                    VStack(spacing: 4) {
                                        PhotoThumbnail(url: photo.url)
                                        Text(photo.day.shortTitle)
                                            .font(.caption2)
                                            .foregroundStyle(Palette.textTertiary)
                                    }
                                }
                                .accessibilityLabel("Progress photo, \(photo.day.longTitle)")
                            }
                        }
                    }
                    HStack(spacing: Spacing.xs) {
                        Button("Compare") { showingCompare = true }
                            .buttonStyle(SecondaryButtonStyle(tint: Palette.kitchen))
                            .disabled(primaries.count < 2)
                        Button("Timeline") { showingTimeline = true }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
            }
        }
        .surface()
        .onAppear(perform: reload)
        .fullScreenCover(item: $capturing, onDismiss: reload) { view in PhotoCaptureView(view: view) }
        .sheet(item: $viewing, onDismiss: reload) { photo in
            NavigationStack { PhotoDetailView(photo: photo) }
        }
        .sheet(isPresented: $showingCompare) {
            NavigationStack { PhotoCompareView(primaries: primaries) }
        }
        .sheet(isPresented: $showingTimeline, onDismiss: reload) {
            NavigationStack { PhotoTimelineView() }
        }
    }

    private func reload() { photos = ProgressPhotoStore.photos }
}

/// One photo, with the other views taken that day. Export is always an explicit choice.
struct PhotoDetailView: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    let photo: PhotoRef
    @State private var confirmingDelete = false
    @State private var retaking: PhotoView?
    @State private var sameDay: [PhotoRef] = []

    init(photo: PhotoRef) { self.photo = photo }

    var body: some View {
        PhotoLockGate {
            ScrollView {
                VStack(spacing: Spacing.m) {
                    ForEach(sameDay) { item in
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            if sameDay.count > 1 {
                                Text(item.view.title).font(.caption.weight(.semibold)).foregroundStyle(Palette.textSecondary)
                            }
                            if let image = UIImage(contentsOfFile: item.url.path) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .accessibilityLabel("\(item.view.title) photo, \(item.day.longTitle)")
                            }
                        }
                    }
                    Text(PhotoCatalogue.phaseTitle(photo.day, timeline: life.timeline))
                        .font(.footnote)
                        .foregroundStyle(Palette.textTertiary)
                }
                .padding(Spacing.page)
            }
        }
        .pageBackground()
        .navigationTitle(photo.day.longTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if photo.day == life.today {
                        ForEach(PhotoView.allCases) { view in
                            Button("Retake \(view.title.lowercased())") { retaking = view }
                        }
                    }
                    ShareLink(item: photo.url) { Label("Export this photo", systemImage: "square.and.arrow.up") }
                    Button("Delete this day's photos", role: .destructive) { confirmingDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Photo options")
            }
        }
        .confirmationDialog("Delete the photos from \(photo.day.longTitle)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                for item in sameDay { ProgressPhotoStore.delete(item.url) }
                dismiss()
            }
        } message: {
            Text("They're only stored on this iPhone, so this can't be undone.")
        }
        .fullScreenCover(item: $retaking, onDismiss: reload) { view in PhotoCaptureView(view: view) }
    }

    private func reload() {
        sameDay = ProgressPhotoStore.photos.filter { $0.day == photo.day }.sorted { a, b in
            let order = PhotoView.allCases
            return (order.firstIndex(of: a.view) ?? 0) < (order.firstIndex(of: b.view) ?? 0)
        }
    }
}

/// Every day's main photo, grouped by phase of the journey or by week.
struct PhotoTimelineView: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    @State private var byWeek = false
    @State private var photos: [PhotoRef] = []
    @State private var viewing: PhotoRef?

    private let columns = [GridItem(.adaptive(minimum: 88), spacing: Spacing.xs)]

    var body: some View {
        let primaries = PhotoCatalogue.primaries(photos)
        PhotoLockGate {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Picker("Group by", selection: $byWeek) {
                        Text("Phase").tag(false)
                        Text("Week").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if byWeek {
                        let weeks = PhotoCatalogue.byWeek(primaries)
                        ForEach(Array(weeks.enumerated()), id: \.offset) { _, group in
                            section(title: "Week of \(group.week.shortTitle)", photos: group.photos)
                        }
                    } else {
                        let phases = PhotoCatalogue.byPhase(primaries, timeline: life.timeline)
                        ForEach(Array(phases.enumerated()), id: \.offset) { _, group in
                            section(title: group.phase, photos: group.photos)
                        }
                    }
                    if primaries.isEmpty {
                        Text("No photos yet.").foregroundStyle(Palette.textSecondary)
                    }
                }
                .padding(Spacing.page)
            }
        }
        .pageBackground()
        .navigationTitle("Photo timeline")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .sheet(item: $viewing, onDismiss: reload) { photo in
            NavigationStack { PhotoDetailView(photo: photo) }
        }
    }

    private func section(title: String, photos: [PhotoRef]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title).font(.headline).foregroundStyle(Palette.textPrimary)
            LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.xs) {
                ForEach(photos) { photo in
                    Button {
                        viewing = photo
                    } label: {
                        VStack(spacing: 4) {
                            PhotoThumbnail(url: photo.url)
                            Text(photo.day.shortTitle).font(.caption2).foregroundStyle(Palette.textTertiary)
                        }
                    }
                    .accessibilityLabel("Progress photo, \(photo.day.longTitle)")
                }
            }
        }
    }

    private func reload() { photos = ProgressPhotoStore.photos }
}

/// Two days side by side, or one over the other with a slider.
struct PhotoCompareView: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    let primaries: [PhotoRef]
    @State private var preset: PhotoComparison? = .startToLatest
    @State private var firstDay: DayKey?
    @State private var secondDay: DayKey?
    @State private var swipe = false

    init(primaries: [PhotoRef]) { self.primaries = primaries }

    private var pair: (PhotoRef, PhotoRef)? {
        if let preset { return PhotoCatalogue.pair(preset, primaries: primaries, timeline: life.timeline) }
        guard let first = primaries.first(where: { $0.day == firstDay }), let second = primaries.first(where: { $0.day == secondDay }),
              first.url != second.url else { return nil }
        return (first, second)
    }

    var body: some View {
        PhotoLockGate {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Picker("Compare", selection: $preset) {
                        ForEach(PhotoComparison.allCases) { comparison in
                            Text(comparison.title).tag(Optional(comparison))
                        }
                        Text("Choose two dates").tag(PhotoComparison?.none)
                    }
                    if preset == nil {
                        Picker("Before", selection: $firstDay) {
                            ForEach(primaries) { photo in Text(photo.day.shortTitle).tag(Optional(photo.day)) }
                        }
                        Picker("After", selection: $secondDay) {
                            ForEach(primaries) { photo in Text(photo.day.shortTitle).tag(Optional(photo.day)) }
                        }
                    }
                    Picker("Layout", selection: $swipe) {
                        Text("Side by side").tag(false)
                        Text("Slider").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if let pair, let a = UIImage(contentsOfFile: pair.0.url.path),
                       let b = UIImage(contentsOfFile: pair.1.url.path) {
                        let before = pair.0
                        let after = pair.1
                        if swipe {
                            SwipeCompare(before: a, after: b)
                            HStack {
                                Text(before.day.shortTitle)
                                Spacer()
                                Text(after.day.shortTitle)
                            }
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                        } else {
                            HStack(alignment: .top, spacing: Spacing.xs) {
                                comparePane(a, day: before.day)
                                comparePane(b, day: after.day)
                            }
                        }
                        Text("\(before.day.days(to: after.day)) days apart")
                            .font(.footnote)
                            .foregroundStyle(Palette.textTertiary)
                    } else {
                        Text("There isn't a photo near both of those dates yet.")
                            .font(.subheadline)
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
                .padding(Spacing.page)
            }
        }
        .pageBackground()
        .navigationTitle("Compare")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .onAppear {
            firstDay = firstDay ?? primaries.first?.day
            secondDay = secondDay ?? primaries.last?.day
        }
    }

    private func comparePane(_ image: UIImage, day: DayKey) -> some View {
        VStack(spacing: 4) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(day.shortTitle).font(.caption).foregroundStyle(Palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The before photo on the left of the line, the after photo on the right. Drag to move the line.
struct SwipeCompare: View {
    let before: UIImage
    let after: UIImage
    @State private var split: CGFloat = 0.5

    init(before: UIImage, after: UIImage) {
        self.before = before
        self.after = after
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                Image(uiImage: after)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: geo.size.height)
                    .clipped()
                Image(uiImage: before)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: geo.size.height)
                    .clipped()
                    .mask(alignment: .leading) { Rectangle().frame(width: width * split) }
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2)
                    .offset(x: width * split - 1)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                split = min(1, max(0, value.location.x / max(1, width)))
            })
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel("Before and after comparison")
        .accessibilityValue("\(Int(split * 100)) percent before")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: split = min(1, split + 0.1)
            case .decrement: split = max(0, split - 0.1)
            @unknown default: break
            }
        }
    }
}

// MARK: - Weight

/// Display values for charts: kilograms, or stones as a decimal.
private func chartValue(_ kg: Double, _ unit: WeightUnit) -> Double {
    unit == .kilograms ? kg : kg / WeightUnit.kilogramsPerPound / WeightUnit.poundsPerStone
}

struct WeightCard: View {
    @Environment(LifeModel.self) private var life
    @State private var showingWeighIn = false
    @State private var showingHistory = false

    var body: some View {
        let unit = life.bodySettings.unit
        let entries = life.bodyEntries
        let weights = BodyStats.dailyWeights(entries)
        let trend = BodyStats.trend(weights)
        let fat = BodyStats.dailyBodyFat(entries).last
        VStack(alignment: .leading, spacing: Spacing.m) {
            CardHeader(title: "Weight", symbol: "scalemass", tint: Palette.rose,
                       subtitle: "Weekly check-in · \(weekdayName(life.weighInWeekday))s") {
                Button {
                    showingWeighIn = true
                } label: {
                    RoundIconLabel(symbol: "plus", size: 34, tint: Palette.rose, fill: Palette.rose.opacity(0.16))
                }
                .accessibilityLabel("Add a weigh-in")
            }
            if let summary = life.bodySummary {
                HeadlineValue(value: unit.format(summary.trendKg), caption: summary.direction)
                HStack(spacing: Spacing.xs) {
                    Chip(text: "\(unit.formatChange(summary.totalChange)) since start", symbol: "arrow.up.arrow.down")
                    if let change = summary.fourWeekChange {
                        Chip(text: "\(unit.formatChange(change)) in 4 weeks")
                    }
                }
                Chart {
                    if let low = life.bodySettings.targetLowKg, let high = life.bodySettings.targetHighKg,
                       let first = weights.first, let last = weights.last, first.day != last.day {
                        RectangleMark(xStart: .value("From", first.day.startDate(calendar: London.calendar)),
                                      xEnd: .value("To", last.day.startDate(calendar: London.calendar)),
                                      yStart: .value("Low", chartValue(low, unit)), yEnd: .value("High", chartValue(high, unit)))
                            .foregroundStyle(Palette.success.opacity(0.12))
                    }
                    ForEach(weights.map { ChartPoint(date: $0.day.startDate(calendar: London.calendar), value: chartValue($0.kg, unit)) }) { point in
                        PointMark(x: .value("Date", point.date), y: .value("Weight", point.value))
                            .foregroundStyle(Palette.textTertiary.opacity(0.6))
                            .symbolSize(14)
                    }
                    ForEach(trend.map { ChartPoint(date: $0.day.startDate(calendar: London.calendar), value: chartValue($0.kg, unit)) }) { point in
                        LineMark(x: .value("Date", point.date), y: .value("Trend", point.value))
                            .foregroundStyle(Palette.rose)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                            .interpolationMethod(.catmullRom)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .quietAxes()
                .frame(height: 150)
                .accessibilityLabel("Weight trend")
                Text(summary.withinNormalFluctuation
                     ? "Your latest reading is within the normal day-to-day swing of about 1 kg. Water and food move the scales; the trend line is what counts."
                     : "Your latest reading is more than 1 kg from the trend. One reading rarely means much; see where the trend goes.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let fat {
                    Chip(text: String(format: "Body fat ≈ %.1f%%", fat.percent) + " (\(fat.day.shortTitle))", symbol: "percent")
                }
            } else {
                EmptyCardText(text: "Weigh in once a week, same morning, before breakfast. Smart scales that write to Apple Health are picked up automatically.")
            }
            Button("History and settings") { showingHistory = true }
                .buttonStyle(SecondaryButtonStyle())
        }
        .surface()
        .sheet(isPresented: $showingWeighIn) { NavigationStack { WeighInSheet() } }
        .sheet(isPresented: $showingHistory) { NavigationStack { BodyHistoryView() } }
    }
}

func weekdayName(_ weekday: Int) -> String {
    let names = London.calendar.weekdaySymbols
    return names.indices.contains(weekday - 1) ? names[weekday - 1] : "Sunday"
}

struct WeighInSheet: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    @State private var stones = ""
    @State private var pounds = ""
    @State private var kilograms = ""
    @State private var bodyFat = ""

    private var unit: WeightUnit { life.bodySettings.unit }

    private func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    private var weightKg: Double? {
        switch unit {
        case .kilograms:
            return number(kilograms).flatMap { (30...300).contains($0) ? $0 : nil }
        case .stonesPounds:
            guard let st = number(stones) else { return nil }
            let kg = WeightUnit.kilograms(stones: Int(st), pounds: number(pounds) ?? 0)
            return (30...300).contains(kg) ? kg : nil
        }
    }

    private var fatPercent: Double? { number(bodyFat).flatMap { (3...70).contains($0) ? $0 : nil } }

    var body: some View {
        Form {
            DatePicker("When", selection: $date, in: ...Date.now)
            Section("Weight") {
                if unit == .kilograms {
                    TextField("Kilograms", text: $kilograms).keyboardType(.decimalPad)
                } else {
                    HStack {
                        TextField("Stone", text: $stones).keyboardType(.numberPad)
                        Text("st").foregroundStyle(Palette.textSecondary)
                        TextField("Pounds", text: $pounds).keyboardType(.decimalPad)
                        Text("lb").foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            Section {
                TextField("Body fat % (optional)", text: $bodyFat).keyboardType(.decimalPad)
            } footer: {
                Text("Scales estimate body fat from water levels, so it jumps about. Only the trend over weeks means anything.")
            }
            Section {
                Text("A reading you enter replaces Apple Health's for that day.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Weigh-in")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    life.logBody(kilograms: weightKg, bodyFat: fatPercent, at: date)
                    dismiss()
                }
                .disabled(weightKg == nil && fatPercent == nil)
            }
        }
        .onAppear {
            guard let latest = life.latestWeightKg else { return }
            switch unit {
            case .kilograms: kilograms = String(format: "%.1f", latest)
            case .stonesPounds:
                let split = WeightUnit.stonesAndPounds(latest)
                stones = "\(split.stones)"
                pounds = String(format: "%.0f", split.pounds)
            }
        }
    }
}

struct BodyHistoryView: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let unit = life.bodySettings.unit
        Form {
            BodySettingsSection()
            Section("Readings") {
                let entries = Array(life.bodyEntries.reversed())
                if entries.isEmpty {
                    Text("No readings yet.").foregroundStyle(Palette.textSecondary)
                }
                ForEach(entries) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.subheadline)
                            Text(entry.source == .health ? "Apple Health" : "Entered by you")
                                .font(.caption)
                                .foregroundStyle(Palette.textTertiary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            if let kg = entry.kilograms { Text(unit.format(kg)).font(.subheadline.monospacedDigit()) }
                            if let fat = entry.bodyFatPercent {
                                Text(String(format: "%.1f%% fat", fat)).font(.caption.monospacedDigit()).foregroundStyle(Palette.textSecondary)
                            }
                        }
                    }
                    .swipeActions {
                        if entry.source == .manual {
                            Button("Delete", role: .destructive) { life.deleteBody(entry.id) }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Weight")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}

/// Unit, weekly check-in day and an optional target range.
struct BodySettingsSection: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let settings = life.bodySettings
        let unit = settings.unit
        let step = unit == .kilograms ? 0.5 : WeightUnit.kilogramsPerPound
        Section {
            Picker("Units", selection: Binding(get: { settings.unit }, set: { value in
                var copy = settings
                copy.unit = value
                life.setBodySettings(copy)
            })) {
                ForEach(WeightUnit.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Weekly check-in", selection: Binding(get: { life.weighInWeekday }, set: { life.setWeighInWeekday($0) })) {
                ForEach(1...7, id: \.self) { Text(weekdayName($0)).tag($0) }
            }
            Toggle("Target range", isOn: Binding(get: { settings.targetLowKg != nil }, set: { on in
                var copy = settings
                let base = life.latestWeightKg ?? life.calorieProfile.weightKg
                copy.targetLowKg = on ? (base - 5).rounded() : nil
                copy.targetHighKg = on ? (base - 2).rounded() : nil
                life.setBodySettings(copy)
            }))
            if let low = settings.targetLowKg, let high = settings.targetHighKg {
                Stepper("From \(unit.format(low))", value: Binding(get: { low }, set: { value in
                    var copy = settings
                    copy.targetLowKg = min(value, high)
                    life.setBodySettings(copy)
                }), in: 40...200, step: step)
                Stepper("To \(unit.format(high))", value: Binding(get: { high }, set: { value in
                    var copy = settings
                    copy.targetHighKg = max(value, low)
                    life.setBodySettings(copy)
                }), in: 40...200, step: step)
            }
        } header: {
            Text("Settings")
        } footer: {
            Text("A range, not a single number: weight moves about a kilo day to day. A new check-in day starts from tomorrow's plan.")
        }
    }
}

// MARK: - Calories

struct CalorieCard: View {
    @Environment(LifeModel.self) private var life
    @State private var showingCalculator = false

    var body: some View {
        let result = CalorieCalculator.calculate(life.calorieProfile, weightKg: life.latestWeightKg)
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "Calories", symbol: "fork.knife", tint: Palette.fresh, subtitle: "An estimate to start from, not a rule")
            HStack(alignment: .top, spacing: Spacing.l) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Maintenance").font(.caption).foregroundStyle(Palette.textSecondary)
                    Text("\(result.maintenance.formatted()) kcal").font(.title3.weight(.semibold).monospacedDigit())
                }
                if let range = result.lossRange {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: "To lose %.2g kg a week", result.rateUsed)).font(.caption).foregroundStyle(Palette.textSecondary)
                        Text("\(range.lowerBound.formatted())–\(range.upperBound.formatted())")
                            .font(.title3.weight(.semibold).monospacedDigit())
                    }
                }
            }
            .foregroundStyle(Palette.textPrimary)
            Button("Adjust the calculator") { showingCalculator = true }
                .buttonStyle(SecondaryButtonStyle())
        }
        .surface()
        .sheet(isPresented: $showingCalculator) { NavigationStack { CalorieCalculatorView() } }
    }
}

struct CalorieCalculatorView: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    @State private var profile = CalorieProfile()
    @State private var useOwnMaintenance = false
    @State private var loaded = false

    var body: some View {
        let result = CalorieCalculator.calculate(profile, weightKg: life.latestWeightKg)
        Form {
            Section("You") {
                Stepper("Age \(profile.age)", value: $profile.age, in: 18...90)
                Picker("Sex", selection: $profile.sex) {
                    ForEach(Sex.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Stepper("Height \(Int(profile.heightCm)) cm", value: $profile.heightCm, in: 140...215, step: 1)
                if let latest = life.latestWeightKg {
                    LabeledContent("Weight", value: "\(life.bodySettings.unit.format(latest)) (latest)")
                } else {
                    Stepper("Weight \(life.bodySettings.unit.format(profile.weightKg))", value: $profile.weightKg, in: 40...250, step: 0.5)
                }
                Picker("Activity", selection: $profile.activity) {
                    ForEach(ActivityFactor.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            Section("Goal") {
                Picker("Rate", selection: $profile.lossPerWeekKg) {
                    Text("Maintain").tag(0.0)
                    Text("0.25 kg a week").tag(0.25)
                    Text("0.5 kg a week").tag(0.5)
                    Text("0.75 kg a week").tag(0.75)
                    Text("1 kg a week").tag(1.0)
                }
                Toggle("Use my own maintenance figure", isOn: $useOwnMaintenance)
                if useOwnMaintenance {
                    Stepper("Maintenance \((profile.manualMaintenance ?? result.maintenance).formatted()) kcal",
                            value: Binding(get: { profile.manualMaintenance ?? result.maintenance },
                                           set: { profile.manualMaintenance = $0 }),
                            in: 1_200...5_000, step: 50)
                }
            }
            Section("Result") {
                LabeledContent("Resting energy", value: "\(result.bmr.formatted()) kcal")
                LabeledContent("Maintenance", value: "\(result.maintenance.formatted()) kcal")
                if let range = result.lossRange {
                    LabeledContent("Daily target", value: "\(range.lowerBound.formatted())–\(range.upperBound.formatted()) kcal")
                }
                LabeledContent("Never below", value: "\(result.floor.formatted()) kcal")
            }
            Section {
                ForEach(result.assumptions, id: \.self) { line in
                    Text(line).font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            } header: {
                Text("Assumptions")
            } footer: {
                Text("Formulas are averages and can be out by 10% or more. If your weight trend doesn't move after three or four weeks, adjust by 100–200 kcal. Speak to a GP or dietitian if you have a medical condition.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Calorie calculator")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var saved = profile
                    if !useOwnMaintenance { saved.manualMaintenance = nil }
                    life.setCalorieProfile(saved)
                    dismiss()
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            profile = life.calorieProfile
            useOwnMaintenance = profile.manualMaintenance != nil
        }
    }
}

// MARK: - Alcohol-free and achievements

struct AlcoholFreeCard: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let streak = life.alcoholFreeStreak
        let days = life.alcoholFreeDays
        let year = Timeline.dryJanuary.year
        let january = London.day(year, 1, 1).through(London.day(year, 1, 31))
        let januaryDone = january.filter(days.contains).count
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "Alcohol-free", symbol: "wineglass", tint: Palette.frost,
                       subtitle: "Counted from the days you tick it")
            HeadlineValue(value: "\(streak)", unit: streak == 1 ? "day in a row" : "days in a row")
            if life.today >= London.day(year, 1, 1) && life.today <= London.day(year, 2, 7) {
                ThinProgressBar(progress: Double(januaryDone) / 31, height: 8)
                Text("Dry January: \(januaryDone) of 31 days")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .surface()
    }
}

struct AchievementsCard: View {
    @Environment(LifeModel.self) private var life

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: Spacing.xs)]

    var body: some View {
        let earned = life.earnedAchievements
        VStack(alignment: .leading, spacing: Spacing.s) {
            CardHeader(title: "Achievements", symbol: "rosette", tint: Palette.accent,
                       subtitle: "\(earned.count) of \(Achievement.allCases.count) · once earned, kept")
            LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.xs) {
                ForEach(Achievement.allCases) { achievement in
                    let day = earned[achievement]
                    VStack(spacing: 6) {
                        IconTile(symbol: achievement.symbol, tint: day == nil ? Palette.textTertiary : Palette.accent, size: 40,
                                 filled: day != nil)
                        Text(achievement.title)
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(day == nil ? Palette.textTertiary : Palette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(day?.shortTitle ?? achievement.detail)
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Palette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                    .padding(Spacing.xs)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(day.map { "\(achievement.title), earned \($0.longTitle)" } ?? "\(achievement.title), not yet: \(achievement.detail)")
                }
            }
        }
        .surface()
    }
}

// MARK: - Settings

/// Photo privacy settings.
struct PhotoSettingsSection: View {
    @AppStorage("photos.lock") private var lockEnabled = false
    @AppStorage("photos.alignmentGuide") private var showGuide = true
    @State private var confirmingDelete = false
    @State private var count = ProgressPhotoStore.all().count

    var body: some View {
        Section {
            Toggle("Lock with Face ID", isOn: $lockEnabled)
                .onChange(of: lockEnabled) { _, on in if on { PhotoLock.shared.lock() } }
            Toggle("Show the last photo as a guide", isOn: $showGuide)
            Button("Delete All Progress Photos", role: .destructive) { confirmingDelete = true }
                .disabled(count == 0)
        } header: {
            Text("Progress photos")
        } footer: {
            Text("\(count) photos, stored only inside the app on this iPhone with complete file protection. They're not in your photo library, not backed up by the app, and never analysed.")
        }
        .confirmationDialog("Delete all \(count) progress photos?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete All", role: .destructive) {
                ProgressPhotoStore.deleteAll()
                count = 0
            }
        } message: {
            Text("This can't be undone.")
        }
    }
}
