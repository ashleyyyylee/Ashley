import SwiftUI
import EventKit
import HQCore

/// One event from the Mac's Calendar app (which includes any Google, iCloud or Outlook
/// accounts added in System Settings → Internet Accounts).
struct CalEvent: Identifiable, Hashable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let color: Color
    let calendar: String

    var day: Day { Day(start) }

    var timeLabel: String {
        if allDay { return "All day" }
        return TimeOfDay(Calendar.hq.dateComponents([.hour, .minute], from: start)).label
    }
}

/// Reads calendar events with the user's permission. Never writes to calendars.
@MainActor
final class CalendarStore: ObservableObject {
    static let shared = CalendarStore()

    enum Access { case unknown, granted, denied }

    @Published private(set) var access: Access = .unknown
    /// Events from the start of the previous month to the end of the next, keyed by day.
    @Published private(set) var byDay: [Day: [CalEvent]] = [:]

    private let store = EKEventStore()
    private var range: (Day, Day)?
    private var observer: NSObjectProtocol?
    private let demo = UserDefaults.standard.bool(forKey: "HQDemo")

    private init() {
        if demo {
            access = .granted
            return
        }
        access = Self.currentAccess()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            Task { @MainActor in CalendarStore.shared.reload() }
        }
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .granted
        case .notDetermined: return .unknown
        default: return .denied
        }
    }

    func requestAccess() {
        guard !demo else { return }
        store.requestFullAccessToEvents { granted, _ in
            Task { @MainActor in
                let shared = CalendarStore.shared
                shared.access = granted ? .granted : .denied
                if granted { shared.reload() }
            }
        }
    }

    func events(on day: Day) -> [CalEvent] { byDay[day] ?? [] }

    /// Events for Jarvis between two days (inclusive), read fresh. nil when HQ isn't allowed to read the calendar.
    func jarvisEvents(from: Day, to: Day) -> [JarvisEvent]? {
        if demo {
            let all = Self.demoEvents(around: Day(Date())).filter { $0.key >= from && $0.key <= to }.flatMap(\.value)
            return all.map { JarvisEvent(title: $0.title, start: $0.start, end: $0.end, allDay: $0.allDay, calendar: $0.calendar) }
        }
        guard access == .granted else { return nil }
        let predicate = store.predicateForEvents(withStart: from.date(), end: to.adding(days: 1).date(), calendars: nil)
        return store.events(matching: predicate).map { event in
            JarvisEvent(title: event.title ?? "Untitled", start: event.startDate, end: event.endDate,
                        allDay: event.isAllDay, calendar: event.calendar?.title ?? "")
        }
    }

    /// Makes sure events around `month` (any day in it) are loaded.
    func load(around month: Day) {
        let first = month.withDay(1).adding(months: -1)
        let last = month.withDay(1).adding(months: 2).adding(days: -1)
        if let range, range.0 <= first, range.1 >= last { return }
        range = (first, last)
        reload()
    }

    func reload() {
        guard let range else { return }
        if demo {
            byDay = Self.demoEvents(around: Day(Date()))
            return
        }
        guard access == .granted else { byDay = [:]; return }
        let start = range.0.date()
        let end = range.1.adding(days: 1).date()
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        var grouped: [Day: [CalEvent]] = [:]
        for event in store.events(matching: predicate) {
            let item = CalEvent(id: event.eventIdentifier ?? UUID().uuidString,
                                title: event.title ?? "Untitled",
                                start: event.startDate, end: event.endDate, allDay: event.isAllDay,
                                color: Color(cgColor: event.calendar?.cgColor ?? CGColor(gray: 0.5, alpha: 1)),
                                calendar: event.calendar?.title ?? "")
            // Multi-day events show on each day they cover.
            var day = Day(event.startDate)
            let lastDay = Day(event.endDate.addingTimeInterval(event.isAllDay ? -1 : 0))
            var guardCount = 0
            while day <= lastDay, guardCount < 62 {
                grouped[day, default: []].append(item)
                day = day.adding(days: 1)
                guardCount += 1
            }
        }
        for key in grouped.keys {
            grouped[key]?.sort { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
        }
        byDay = grouped
    }

    /// Made-up events for screenshots.
    private static func demoEvents(around today: Day) -> [Day: [CalEvent]] {
        func event(_ offset: Int, _ hour: Int, _ minute: Int, _ length: Int, _ title: String, _ hex: UInt32, allDay: Bool = false) -> CalEvent {
            let start = Due(day: today.adding(days: offset), time: TimeOfDay(hour: hour, minute: minute)).date()
            return CalEvent(id: UUID().uuidString, title: title, start: start, end: start.addingTimeInterval(Double(length) * 60),
                            allDay: allDay, color: Color(nsColor: NSColor(hex: hex)), calendar: "Demo")
        }
        let list = [
            event(0, 7, 0, 45, "Rhythm ride · Studio 2", 0xE8735A),
            event(0, 10, 30, 30, "Content OS call", 0x4C9BE8),
            event(0, 13, 0, 60, "Lunch with Mel", 0x4DB38A),
            event(0, 16, 0, 60, "Edit Reels batch", 0x9B7BEA),
            event(1, 9, 0, 30, "Skincare brand check-in", 0x4C9BE8),
            event(2, 7, 0, 45, "Rhythm ride", 0xE8735A),
            event(3, 0, 0, 0, "Mum's birthday", 0xE3A93B, allDay: true),
            event(5, 11, 0, 90, "Brunch", 0x4DB38A),
            event(8, 14, 0, 60, "Studio team meeting", 0xE8735A),
            event(-2, 15, 0, 60, "Shoot day", 0x9B7BEA),
        ]
        return Dictionary(grouping: list, by: \.day)
    }
}
