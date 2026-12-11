import EventKit
import Foundation

/// Native Apple Reminders helper backed by `EventKit` (replaces `create_pios_reminders.swift` & `rg`).
public struct ReminderService: Sendable {
    public init() {}

    public func installDailyHealthReminders(listName: String = "PIOS Network") async throws -> [String] {
        let store = EKEventStore()
        let granted = try await store.requestFullAccessToReminders()
        guard granted else {
            throw PIOSError.reminderAccessDenied(
                "Reminders access denied. Grant access in System Settings → Privacy & Security → Reminders."
            )
        }

        let calendar: EKCalendar
        if let existing = store.calendars(for: .reminder).first(where: { $0.title == listName }) {
            calendar = existing
        } else {
            let newCal = EKCalendar(for: .reminder, eventStore: store)
            newCal.title = listName
            guard let source = store.defaultCalendarForNewReminders()?.source
                ?? store.sources.first(where: { $0.sourceType == .local })
                ?? store.sources.first else {
                throw PIOSError.reminderAccessDenied("No EventKit reminder source available.")
            }
            newCal.source = source
            try store.saveCalendar(newCal, commit: true)
            calendar = newCal
        }

        try await removeExistingDailyReminders(in: calendar, store: store)

        let notes = """
        Run PIOS daily network health check via native PIOS CLI or app:
        pios health
        """

        let scheduleTimes = [
            ("PIOS Daily Health (10am)", 10, 0),
            ("PIOS Daily Health (10pm)", 22, 0),
        ]

        let cal = Calendar.current
        let now = Date()
        var created: [String] = []

        for (title, hour, minute) in scheduleTimes {
            var comps = cal.dateComponents([.year, .month, .day], from: now)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            guard var due = cal.date(from: comps) else { continue }
            if due <= now {
                due = cal.date(byAdding: .day, value: 1, to: due) ?? due
            }

            let reminder = EKReminder(eventStore: store)
            reminder.calendar = calendar
            reminder.title = title
            reminder.notes = notes
            reminder.dueDateComponents = cal.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            reminder.isCompleted = false
            reminder.recurrenceRules = [EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)]
            reminder.addAlarm(EKAlarm(absoluteDate: due))

            try store.save(reminder, commit: true)
            created.append(title)
        }

        return created
    }

    private func removeExistingDailyReminders(in calendar: EKCalendar, store: EKEventStore) async throws {
        let predicate = store.predicateForReminders(in: [calendar])
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            store.fetchReminders(matching: predicate) { items in
                for item in (items ?? []) where (item.title ?? "").hasPrefix("PIOS Daily Health") {
                    try? store.remove(item, commit: true)
                }
                continuation.resume()
            }
        }
    }
}
