import SwiftUI

/// The daily reflection: a mood, optional energy, four optional one-liners and anything else you want to write.
/// A minute or two unless you choose to write more. Also edits an existing entry.
struct ReflectionComposer: View {
    @Environment(JournalModel.self) private var journal
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    private let editing: JournalEntry?
    @State private var mood: Mood?
    @State private var energy: Int?
    @State private var feelings: [String] = []
    @State private var answers: [String] = Array(repeating: "", count: ReflectionPrompt.allCases.count)
    @State private var text = ""
    @State private var loaded = false

    init(editing: JournalEntry? = nil) {
        self.editing = editing
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionTitle(title: "Mood")
                    HStack(spacing: Spacing.xs) {
                        ForEach(Mood.allCases) { option in
                            MoodButton(mood: option, selected: mood == option) {
                                withAnimation(.snappy) { mood = option }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionTitle(title: "Energy", detail: "Optional")
                    HStack(spacing: Spacing.xs) {
                        ForEach(1...5, id: \.self) { level in
                            let on = energy == level
                            Button {
                                energy = on ? nil : level
                            } label: {
                                Text("\(level)")
                                    .font(.headline.monospacedDigit())
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .foregroundStyle(on ? Palette.onAccent : Palette.textPrimary)
                                    .background(on ? Palette.frost : Palette.elevated,
                                                in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Energy \(level) of 5")
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    HStack {
                        Text("Flat")
                        Spacer()
                        Text("Full of it")
                    }
                    .font(.caption2)
                    .foregroundStyle(Palette.textTertiary)
                }

                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionTitle(title: "Reflect", detail: "Answer any, or none")
                    ForEach(ReflectionPrompt.allCases) { prompt in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(prompt.question)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.textSecondary)
                            TextField("One sentence is plenty", text: $answers[prompt.rawValue], axis: .vertical)
                                .lineLimit(1...4)
                                .padding(Spacing.s)
                                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionTitle(title: "Feeling", detail: "Pick any")
                    ChipFlow().callAsFunction {
                        ForEach(JournalFeelings.all, id: \.self) { feeling in
                            let on = feelings.contains(feeling)
                            Button {
                                if on { feelings.removeAll { $0 == feeling } } else { feelings.append(feeling) }
                            } label: {
                                Chip(text: feeling, tint: on ? Palette.onAccent : Palette.textSecondary,
                                     fill: on ? JournalStyle.tint(mood ?? .good) : Palette.elevated)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }

                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionTitle(title: "Anything else", detail: "Optional")
                    TextField("Write as much or as little as you like", text: $text, axis: .vertical)
                        .lineLimit(3...12)
                        .padding(Spacing.s)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                }

                Text("Your journal stays on this iPhone. It's never shown in widgets or notifications.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textTertiary)
            }
            .padding(.horizontal, Spacing.page)
            .padding(.bottom, Spacing.xl)
        }
        .pageBackground()
        .navigationTitle(editing == nil ? "Today's reflection" : "Edit entry")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(mood == nil)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let editing else { return }
        mood = editing.mood
        energy = editing.energy
        feelings = editing.feelings
        text = editing.text
        answers = ReflectionPrompt.allCases.map { editing.answer($0) }
    }

    private func save() {
        guard let mood else { return }
        let hasAnswers = answers.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if let editing {
            journal.update(editing, mood: mood, feelings: feelings, text: text, energy: energy, answers: hasAnswers ? answers : nil)
        } else {
            journal.add(mood: mood, feelings: feelings, text: text, prompt: "Daily reflection", routineItemID: "journal",
                        energy: energy, answers: hasAnswers ? answers : nil)
        }
        life.journalChanged()
        dismiss()
    }
}

/// The reflection answers inside an entry, for the entry view.
struct ReflectionAnswers: View {
    let entry: JournalEntry

    var body: some View {
        let answered = ReflectionPrompt.allCases.filter { !entry.answer($0).isEmpty }
        if entry.energy != nil || !answered.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.s) {
                if let energy = entry.energy {
                    Chip(text: "Energy \(energy) / 5", symbol: "bolt.fill", tint: Palette.frost, fill: Palette.frost.opacity(0.14))
                }
                ForEach(answered) { prompt in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(prompt.question).font(.caption.weight(.semibold)).foregroundStyle(Palette.textSecondary)
                        Text(entry.answer(prompt)).font(.body).foregroundStyle(Palette.textPrimary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface()
        }
    }
}
