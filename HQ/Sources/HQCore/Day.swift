import Foundation

extension Calendar {
    /// Gregorian calendar in the Mac's time zone, weeks starting on Monday.
    public static var hq: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
    }
}

/// A calendar day with no time zone attached. Stored as "yyyy-MM-dd".
public struct Day: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar = .hq) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    /// Parses "yyyy-MM-dd" (anything after the 10th character is ignored).
    public init?(iso: String) {
        let head = iso.prefix(10).split(separator: "-")
        guard head.count == 3, let y = Int(head[0]), let m = Int(head[1]), let d = Int(head[2]),
              (1...12).contains(m), d >= 1, d <= Day.daysIn(month: m, year: y) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    public var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var description: String { iso }

    public func date(calendar: Calendar = .hq) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    public func adding(days: Int) -> Day {
        Day(julian: julian + days)
    }

    private init(julian: Int) {
        let a = julian + 32044
        let b = (4 * a + 3) / 146097
        let c = a - 146097 * b / 4
        let d = (4 * c + 3) / 1461
        let e = c - 1461 * d / 4
        let m = (5 * e + 2) / 153
        self.init(year: 100 * b + d - 4800 + m / 10, month: m + 3 - 12 * (m / 10), day: e - (153 * m + 2) / 5 + 1)
    }

    /// Adds months, keeping the day where possible and otherwise using the month's last day.
    public func adding(months: Int) -> Day {
        let total = (year * 12 + (month - 1)) + months
        let y = total / 12
        let m = total % 12 + 1
        return Day(year: y, month: m, day: min(day, Day.daysIn(month: m, year: y)))
    }

    /// 1 = Sunday ... 7 = Saturday.
    public var weekday: Int {
        // Zeller-style calculation so it does not depend on a calendar or time zone.
        let t = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4]
        let y = month < 3 ? year - 1 : year
        let w = (y + y / 4 - y / 100 + y / 400 + t[month - 1] + day) % 7  // 0 = Sunday
        return w + 1
    }

    /// Days from `self` to `other` (positive when `other` is later).
    public func days(to other: Day) -> Int {
        other.julian - julian
    }

    private var julian: Int {
        let a = (14 - month) / 12
        let y = year + 4800 - a
        let m = month + 12 * a - 3
        return day + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045
    }

    /// The Monday on or before this day.
    public var startOfWeek: Day {
        let offset = (weekday + 5) % 7  // Monday -> 0, Sunday -> 6
        return adding(days: -offset)
    }

    public static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    public static func < (lhs: Day, rhs: Day) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let day = Day(iso: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad day \(text)"))
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(iso)
    }
}

/// A time of day, stored as "HH:mm".
public struct TimeOfDay: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public var hour: Int
    public var minute: Int

    public init(hour: Int, minute: Int = 0) {
        self.hour = hour
        self.minute = minute
    }

    public var minutes: Int { hour * 60 + minute }
    public var description: String { String(format: "%02d:%02d", hour, minute) }

    /// "3pm", "3:30pm", "15:00" style label for the interface.
    public var label: String {
        let suffix = hour < 12 ? "am" : "pm"
        let h = hour % 12 == 0 ? 12 : hour % 12
        return minute == 0 ? "\(h)\(suffix)" : String(format: "%d:%02d%@", h, minute, suffix)
    }

    public static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool { lhs.minutes < rhs.minutes }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        let parts = text.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad time \(text)"))
        }
        self.init(hour: h, minute: m)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// When a task is due: a day, and optionally a time on that day.
public struct Due: Hashable, Sendable, Codable {
    public var day: Day
    public var time: TimeOfDay?

    public init(day: Day, time: TimeOfDay? = nil) {
        self.day = day
        self.time = time
    }

    public func date(calendar: Calendar = .hq) -> Date {
        var parts = DateComponents(year: day.year, month: day.month, day: day.day)
        parts.hour = time?.hour ?? 0
        parts.minute = time?.minute ?? 0
        return calendar.date(from: parts)!
    }

    /// "Today", "Tomorrow", "Yesterday", "Fri" (within a week) or "20 Dec" (or "20 Dec 2027"), plus the time.
    public func label(today: Day) -> String {
        var text = Due.dayLabel(day, today: today)
        if let time { text += " " + time.label }
        return text
    }

    public static func dayLabel(_ day: Day, today: Day) -> String {
        let gap = today.days(to: day)
        switch gap {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case 2...6: return Day.weekdayShortNames[day.weekday - 1]
        default:
            let base = "\(day.day) \(Day.monthShortNames[day.month - 1])"
            return day.year == today.year ? base : base + " \(day.year)"
        }
    }
}

extension Day {
    public static let weekdayShortNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    public static let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    public static let monthShortNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    public static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August",
                                    "September", "October", "November", "December"]

    /// "Tuesday, 15 December"
    public var longLabel: String {
        "\(Day.weekdayNames[weekday - 1]), \(day) \(Day.monthNames[month - 1])"
    }
}
