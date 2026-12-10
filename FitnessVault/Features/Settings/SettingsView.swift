import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var exportURL: URL?
    @State private var exportError: String?
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system

    var body: some View {
        @Bindable var store = model.settingsStore
        NavigationStack {
            Form {
                PlanSettingsSection()

                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Apple Health") {
                    Button {
                        Task { await model.requestHealthAccess() }
                    } label: {
                        StatusRow(title: "Apple Health", symbol: "heart",
                                  status: healthStatus, isGood: model.healthAccess == .requested)
                    }
                    if model.healthAccess == .requested {
                        Text("iOS doesn't tell apps which Health data you've allowed. If activity is missing, check Settings › Health › Data Access & Devices › 75 Hard.")
                            .font(.footnote)
                            .foregroundStyle(Palette.textTertiary)
                    }
                }

                ReminderSettingsSection()

                MaintenanceSettingsSection()

                PhotoSettingsSection()

                Section("Data") {
                    LabeledContent("Last Health sync", value: MeasureFormat.relative(model.lastHealthSync))
                    Button("Sync Apple Health Now") { Task { await model.syncHealth() } }
                }

                RetiredMoneySection()

                Section {
                    Toggle("Demo mode", isOn: $store.settings.demoMode)
                        .onChange(of: store.settings.demoMode) {
                            Task {
                                await model.refreshHealthAccess()
                                await model.syncHealth()
                            }
                        }
                    NavigationLink("Preview a date") { DatePreviewView() }
                } header: {
                    Text("Development")
                } footer: {
                    Text("Demo mode uses generated activity. Preview a date shows Today on any date using a separate, empty copy: your real records are never touched.")
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                    Text("75 Hard: make doing the right thing the easiest thing to do. Everything stays on this iPhone: no account, no analytics, no server. Progress photos are stored privately inside the app.")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            .scrollContentBackground(.hidden)
            .pageBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .presentationBackground(Palette.background)
    }

    private var healthStatus: String {
        switch model.healthAccess {
        case .unavailable: "Unavailable"
        case .notDetermined: "Allow access"
        case .requested: "Connected"
        }
    }
}

struct StatusRow: View {
    let title: String
    let symbol: String
    let status: String
    let isGood: Bool

    var body: some View {
        LabeledContent {
            HStack(spacing: Spacing.xs) {
                Circle()
                    .fill(isGood ? Palette.success : Palette.textTertiary)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(status)
            }
        } label: {
            Label(title, systemImage: symbol)
                .foregroundStyle(Palette.textPrimary)
        }
    }
}

/// Stores a secret in the Keychain. The current value is never displayed.
struct SecureTokenField: View {
    let title: String
    let item: Keychain.Item
    @State private var value = ""
    @State private var hasValue = false

    var body: some View {
        HStack {
            SecureField(hasValue ? "Saved. Enter to replace" : title, text: $value)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit(save)
            if !value.isEmpty {
                Button("Save", action: save).fontWeight(.semibold)
            } else if hasValue {
                Button("Remove", role: .destructive) {
                    Keychain.delete(item)
                    hasValue = false
                }
            }
        }
        .onAppear { hasValue = Keychain.read(item) != nil }
    }

    private func save() {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        hasValue = Keychain.save(trimmed, for: item)
        value = ""
    }
}
