import AppKit
import Carbon.HIToolbox
import Foundation
import HQCore
import Security
import UserNotifications

// MARK: - Global shortcut

/// A system-wide keyboard shortcut (works while another app is in front, no extra permission needed).
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    init?(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { hotKey.action() }
            return noErr
        }, 1, &spec, me, &handlerRef)
        guard installed == noErr else { return nil }
        let id = EventHotKeyID(signature: OSType(0x4851_4B31), id: 1)  // "HQK1"
        let registered = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard registered == noErr else {
            if let handlerRef { RemoveEventHandler(handlerRef) }
            handlerRef = nil
            return nil
        }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}

enum ShortcutPreset: String, CaseIterable, Identifiable {
    case optionSpace, controlOptionSpace, shiftCommandSpace

    var id: String { rawValue }

    var label: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .controlOptionSpace: return "⌃⌥ Space"
        case .shiftCommandSpace: return "⇧⌘ Space"
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .optionSpace: return UInt32(optionKey)
        case .controlOptionSpace: return UInt32(controlKey | optionKey)
        case .shiftCommandSpace: return UInt32(shiftKey | cmdKey)
        }
    }

    var keyCode: UInt32 { UInt32(kVK_Space) }

    static var current: ShortcutPreset {
        ShortcutPreset(rawValue: UserDefaults.standard.string(forKey: "quickAddShortcut") ?? "") ?? .optionSpace
    }
}

// MARK: - Keychain

enum Keychain {
    private static let service = "app.hq.mac"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String?, for account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}

// MARK: - Reminders

/// Mac notifications: one at the time of each timed task, and a morning summary.
enum Notifier {
    static var available: Bool {
        Bundle.main.bundleIdentifier != nil && !UserDefaults.standard.bool(forKey: "HQDemo")
    }

    static func requestPermission() {
        guard available else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func reschedule(_ data: HQData, today: Day) {
        guard available else { return }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        let now = Date()
        let horizon = now.addingTimeInterval(14 * 24 * 3600)
        let calendar = Calendar.hq
        var requests: [UNNotificationRequest] = []

        let timed = data.openTasks.compactMap { task -> (TaskItem, Date)? in
            guard let due = task.due, due.time != nil else { return nil }
            let date = due.date(calendar: calendar)
            return date > now && date < horizon ? (task, date) : nil
        }.sorted { $0.1 < $1.1 }.prefix(30)

        for (task, date) in timed {
            let content = UNMutableNotificationContent()
            content.title = task.title
            content.body = [task.due?.time?.label, data.placementLabel(data.placement(of: task))]
                .compactMap { $0 }.joined(separator: " · ")
            content.sound = .default
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            requests.append(UNNotificationRequest(identifier: "task-\(task.id.uuidString)", content: content,
                                                  trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }

        // Custom reminders. macOS keeps at most 64 pending, so the soonest win.
        let reminders = data.tasks.filter { !$0.isCompleted }.flatMap { task in
            task.reminders.compactMap { reminder -> (TaskItem, TaskReminder, Date)? in
                guard let date = reminder.fireDate(for: task), date > now, date < horizon else { return nil }
                return (task, reminder, date)
            }
        }.sorted { $0.2 < $1.2 }.prefix(25)

        for (task, reminder, date) in reminders {
            let content = UNMutableNotificationContent()
            content.title = task.title
            var body: [String] = []
            if let due = task.due { body.append(due.label(today: today)) }
            if let deadline = task.deadline { body.append("deadline " + Due.dayLabel(deadline, today: today)) }
            content.body = body.isEmpty ? "Reminder" : body.joined(separator: " · ")
            content.sound = .default
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            requests.append(UNNotificationRequest(identifier: "reminder-\(reminder.id.uuidString)", content: content,
                                                  trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }

        let defaults = UserDefaults.standard
        if defaults.object(forKey: "morningSummary") as? Bool ?? true {
            let hour = defaults.object(forKey: "morningSummaryHour") as? Int ?? 8
            for offset in 0..<7 {
                let day = today.adding(days: offset)
                let tasks = data.due(on: day) + (offset == 0 ? data.overdue(today: today) : [])
                let deadlines = data.deadlines(on: day)
                guard !tasks.isEmpty || !deadlines.isEmpty else { continue }
                let date = Due(day: day, time: TimeOfDay(hour: hour)).date(calendar: calendar)
                guard date > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = tasks.count == 1 ? "1 task today" : "\(tasks.count) tasks today"
                var lines = deadlines.prefix(2).map { "Deadline: " + $0.title }
                lines += tasks.prefix(3).map(\.title)
                content.body = lines.joined(separator: " · ")
                let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                requests.append(UNNotificationRequest(identifier: "summary-\(day.iso)", content: content,
                                                      trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            }
        }
        for request in requests { center.add(request) }
    }
}
