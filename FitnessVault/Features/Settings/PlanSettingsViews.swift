import SwiftData
import SwiftUI

/// Targets and dates you might want to change. Configuration is possible, never required.
struct PlanSettingsSection: View {
    @Environment(LifeModel.self) private var life

    var body: some View {
        let settings = life.state.habitSettings
        Section {
            Stepper("Water before February: \(litres(settings.prepWaterMl))",
                    value: Binding(get: { settings.prepWaterMl }, set: { life.setWaterTargets(prep: $0, challenge: settings.challengeWaterMl) }),
                    in: 1_500...4_000, step: 250)
            Stepper("Water during 75 Hard: \(litres(settings.challengeWaterMl))",
                    value: Binding(get: { settings.challengeWaterMl }, set: { life.setWaterTargets(prep: settings.prepWaterMl, challenge: $0) }),
                    in: 2_000...4_000, step: 250)
            Toggle("Water paused on medical advice", isOn: Binding(get: { settings.waterSuspended }, set: { life.setWaterSuspended($0) }))
            Toggle("Pause step and exercise progression", isOn: Binding(get: { life.state.progressionPaused },
                                                                         set: { life.setProgressionPaused($0) }))
            DatePicker("75 Hard starts", selection: Binding(
                get: { life.state.challengeStart.startDate(calendar: London.calendar) },
                set: { life.setChallengeStart(DayKey($0, calendar: London.calendar)) }), displayedComponents: .date)
            NavigationLink("Schedule, office days and commitments") { ScheduleView() }
        } header: {
            Text("Plan")
        } footer: {
            Text("Four litres is your challenge target, not a rule for everyone. Drink steadily through the day, never a lot at once or late at night. Changes apply from today; earlier days keep their targets. Day 75 is \(life.timeline.challengeEnd.shortTitle).")
        }
    }
}

private func litres(_ ml: Int) -> String {
    (Double(ml) / 1000).formatted(.number.precision(.fractionLength(0...2))) + " l"
}

/// The old money vault is switched off. Its history stays; the bank tokens can be removed here.
struct RetiredMoneySection: View {
    @State private var removed = false

    var body: some View {
        Section {
            Button("Delete bank connections", role: .destructive) {
                for item in [Keychain.Item.starlingSandboxToken, .starlingProductionToken, .trading212DemoKey,
                             .trading212DemoSecret, .trading212LiveKey, .trading212LiveSecret] {
                    Keychain.delete(item)
                }
                removed = true
            }
            .disabled(removed)
        } header: {
            Text("Old money vault")
        } footer: {
            Text(removed ? "Starling and Trading 212 tokens removed from this iPhone."
                 : "Money rewards are switched off. The app no longer contacts Starling or Trading 212. Past records are kept; this removes the saved tokens.")
        }
    }
}

/// Today on any date, using a separate in-memory copy so real records are never changed.
struct DatePreviewView: View {
    @State private var date = Date.now
    @State private var preview: LifeModel?

    private let presets: [(String, DayKey)] = [
        ("10 Dec", London.day(2026, 12, 10)), ("Christmas", London.day(2026, 12, 25)), ("1 Jan", London.day(2027, 1, 1)),
        ("4 Jan", London.day(2027, 1, 4)), ("18 Jan", London.day(2027, 1, 18)), ("24 Jan", London.day(2027, 1, 24)),
        ("25 Jan", London.day(2027, 1, 25)), ("31 Jan", London.day(2027, 1, 31)), ("Day 1", London.day(2027, 2, 1)),
        ("Day 25", London.day(2027, 2, 25)), ("Day 50", London.day(2027, 3, 22)), ("Day 75", London.day(2027, 4, 16)),
        ("Maintain", London.day(2027, 5, 1)),
    ]

    var body: some View {
        Form {
            DatePicker("Date and time", selection: $date)
            Section("Shortcuts") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(presets.indices, id: \.self) { index in
                            let preset = presets[index]
                            Button(preset.0) { date = preset.1.date(atMinute: 10 * 60, calendar: London.calendar) }
                                .buttonStyle(.bordered)
                        }
                    }
                }
            }
            Button("Show Today on this date") {
                let fixed = date
                let model = LifeModel(container: LifePersistence.makeContainer(inMemory: true), now: { fixed }, isLive: false)
                model.start()
                preview = model
            }
        }
        .navigationTitle("Preview a date")
        .sheet(item: Binding(get: { preview.map(PreviewBox.init) }, set: { preview = $0?.model })) { box in
            TodayView(showingSettings: .constant(false))
                .environment(box.model)
        }
    }

    private struct PreviewBox: Identifiable {
        let model: LifeModel
        var id: ObjectIdentifier { ObjectIdentifier(model) }
    }
}
