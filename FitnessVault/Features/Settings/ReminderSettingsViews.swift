import SwiftUI
import UserNotifications

/// Asks for notifications in context, once, from Today, rather than at first launch.
struct ReminderPermissionBanner: View {
    @Environment(LifeModel.self) private var life
    @AppStorage("reminders.bannerDismissed") private var dismissed = false
    @State private var status: UNAuthorizationStatus = .authorized

    var body: some View {
        Group {
            if status == .notDetermined && !dismissed && life.notificationPreferences.enabled && life.isLive {
                NoticeBanner(symbol: "bell.badge", title: "Reminders that know what's done",
                             message: "A morning overview, what's left in the afternoon and evening, and deadline risks with a next step. Nothing for things you've already done.",
                             tint: Palette.frost, actionTitle: "Turn on") {
                    Task {
                        await LifeNotificationHandler.requestPermission()
                        status = await LifeNotificationHandler.authorizationStatus()
                        dismissed = true
                        life.scheduleReminders()
                    }
                }
                .overlay(alignment: .topTrailing) {
                    Button {
                        dismissed = true
                    } label: {
                        Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Palette.textTertiary).padding(10)
                    }
                    .accessibilityLabel("Not now")
                }
            }
        }
        .task { status = await LifeNotificationHandler.authorizationStatus() }
    }
}

/// Settings › Reminders: what to be reminded about and when.
struct ReminderSettingsSection: View {
    @Environment(LifeModel.self) private var life
    @State private var status: UNAuthorizationStatus = .notDetermined

    var body: some View {
        let prefs = life.notificationPreferences
        Section {
            Toggle("Reminders", isOn: binding(\.enabled))
            if prefs.enabled {
                if status == .denied {
                    Text("Notifications are off for 75 Hard in iOS Settings, so nothing can be shown.")
                        .font(.footnote)
                        .foregroundStyle(Palette.warning)
                } else if status == .notDetermined {
                    Button("Allow Notifications") {
                        Task {
                            await LifeNotificationHandler.requestPermission()
                            status = await LifeNotificationHandler.authorizationStatus()
                            life.scheduleReminders()
                        }
                    }
                }
                Toggle("Morning overview", isOn: binding(\.morning))
                timePicker("Working days", \.workdayMorningMinute)
                timePicker("Days off", \.dayOffMorningMinute)
                Toggle("Afternoon: what's left", isOn: binding(\.afternoon))
                Toggle("Evening checklist", isOn: binding(\.evening))
                timePicker("Evening", \.eveningMinute)
                Toggle("Planned project task", isOn: binding(\.tasks))
                Toggle("Deadline risks", isOn: binding(\.deadlines))
                Toggle("Exercise still to do", isOn: binding(\.exercise))
                Toggle("Weekly weigh-in", isOn: binding(\.weighIn))
                Toggle("Sunday review", isOn: binding(\.weeklyReview))
                Toggle("Challenge milestones", isOn: binding(\.milestones))
            }
        } header: {
            Text("Reminders")
        } footer: {
            Text("Planned from what's actually left and re-planned whenever you tick something, so finished things drop out. Nothing before 7:00 or after 21:30, and nothing on days marked ill. iOS decides exactly when they arrive.")
        }
        .task { status = await LifeNotificationHandler.authorizationStatus() }
    }

    private func binding(_ key: WritableKeyPath<NotificationPreferences, Bool>) -> Binding<Bool> {
        Binding(get: { life.notificationPreferences[keyPath: key] }, set: { value in
            var prefs = life.notificationPreferences
            prefs[keyPath: key] = value
            life.setNotificationPreferences(prefs)
        })
    }

    private func timePicker(_ title: String, _ key: WritableKeyPath<NotificationPreferences, Int>) -> some View {
        let binding = Binding<Date>(get: {
            let minute = life.notificationPreferences[keyPath: key]
            return Calendar.current.startOfDay(for: .now).addingTimeInterval(TimeInterval(minute * 60))
        }, set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            var prefs = life.notificationPreferences
            prefs[keyPath: key] = min(max(minute, NotificationPreferences.earliestMinute), NotificationPreferences.latestMinute)
            life.setNotificationPreferences(prefs)
        })
        return DatePicker(title, selection: binding, displayedComponents: .hourAndMinute)
            .padding(.leading, Spacing.m)
    }
}
