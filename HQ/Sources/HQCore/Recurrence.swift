import Foundation

/// A repeat rule such as "every 2 weeks on Mon, Wed" or "every last Friday".
public struct RecurrenceRule: Hashable, Sendable, Codable {
    public enum Frequency: String, Codable, Sendable { case daily, weekly, monthly, yearly }

    public struct OrdinalWeekday: Hashable, Sendable, Codable {
        /// 1...5, or -1 for the last one in the month.
        public var ordinal: Int
        /// 1 = Sunday ... 7 = Saturday.
        public var weekday: Int
        public init(ordinal: Int, weekday: Int) {
            self.ordinal = ordinal
            self.weekday = weekday
        }
    }

    public var frequency: Frequency
    public var interval: Int
    /// Weekly: the weekdays it falls on (1 = Sunday ... 7 = Saturday). Empty means the same weekday as the start.
    public var weekdays: [Int]
    /// Monthly or yearly: day of the month, or -1 for the last day.
    public var monthDay: Int?
    /// Monthly: e.g. the 2nd Monday.
    public var ordinalWeekday: OrdinalWeekday?
    /// Yearly: the month (1...12).
    public var month: Int?
    /// When true, the next date counts from the day it was completed ("every! 3 days").
    public var afterCompletion: Bool

    public init(frequency: Frequency, interval: Int = 1, weekdays: [Int] = [], monthDay: Int? = nil,
                ordinalWeekday: OrdinalWeekday? = nil, month: Int? = nil, afterCompletion: Bool = false) {
        self.frequency = frequency
        self.interval = max(1, interval)
        self.weekdays = weekdays.sorted()
        self.monthDay = monthDay
        self.ordinalWeekday = ordinalWeekday
        self.month = month
        self.afterCompletion = afterCompletion
    }

    /// Fills in what the rule leaves open (which day of the month, which month) from its first date,
    /// so "every month" started on the 31st stays on the last day instead of drifting.
    public func anchored(to day: Day) -> RecurrenceRule {
        var rule = self
        switch frequency {
        case .monthly where monthDay == nil && ordinalWeekday == nil:
            rule.monthDay = day.day >= 29 && day.day == Day.daysIn(month: day.month, year: day.year) ? -1 : day.day
        case .yearly:
            if month == nil { rule.month = day.month }
            if monthDay == nil { rule.monthDay = day.day }
        case .weekly where weekdays.isEmpty && interval > 1:
            rule.weekdays = [day.weekday]
        default:
            break
        }
        return rule
    }

    /// The first day on or after `day` that the rule falls on.
    public func first(onOrAfter day: Day) -> Day {
        switch frequency {
        case .daily:
            return day
        case .weekly:
            guard !weekdays.isEmpty else { return day }
            for offset in 0..<7 where weekdays.contains(day.adding(days: offset).weekday) {
                return day.adding(days: offset)
            }
            return day
        case .monthly:
            if let candidate = occurrence(inMonthOf: day), candidate >= day { return candidate }
            return occurrence(inMonthOf: day.adding(months: 1).withDay(1)) ?? day
        case .yearly:
            if let candidate = occurrence(inYear: day.year), candidate >= day { return candidate }
            return occurrence(inYear: day.year + 1) ?? day
        }
    }

    /// The next day the rule falls on, strictly after `day`.
    public func next(after day: Day) -> Day {
        switch frequency {
        case .daily:
            return day.adding(days: interval)
        case .weekly:
            guard !weekdays.isEmpty else { return day.adding(days: 7 * interval) }
            let weekStart = day.startOfWeek
            // Later in the same week?
            var probe = day.adding(days: 1)
            while probe < weekStart.adding(days: 7) {
                if weekdays.contains(probe.weekday) { return probe }
                probe = probe.adding(days: 1)
            }
            // Otherwise the first matching day `interval` weeks on.
            let target = weekStart.adding(days: 7 * interval)
            for offset in 0..<7 where weekdays.contains(target.adding(days: offset).weekday) {
                return target.adding(days: offset)
            }
            return target
        case .monthly:
            if monthDay == nil && ordinalWeekday == nil { return day.adding(months: interval) }
            if let candidate = occurrence(inMonthOf: day), candidate > day { return candidate }
            var month = day.withDay(1).adding(months: interval)
            for _ in 0..<24 {
                if let candidate = occurrence(inMonthOf: month) { return candidate }
                month = month.adding(months: interval)
            }
            return day.adding(months: interval)
        case .yearly:
            if let candidate = occurrence(inYear: day.year), candidate > day { return candidate }
            var year = day.year + interval
            for _ in 0..<8 {
                if let candidate = occurrence(inYear: year) { return candidate }
                year += interval
            }
            return Day(year: day.year + interval, month: day.month, day: min(day.day, 28))
        }
    }

    /// The date after a recurring task is completed on `today`, given the date it was due.
    public func nextDue(from due: Day, completedOn today: Day) -> Day {
        if afterCompletion { return next(after: today) }
        let candidate = next(after: due)
        return candidate > today ? candidate : next(after: today)
    }

    private func occurrence(inMonthOf day: Day) -> Day? {
        let y = day.year, m = day.month
        let length = Day.daysIn(month: m, year: y)
        if let ordinalWeekday {
            if ordinalWeekday.ordinal == -1 {
                var probe = Day(year: y, month: m, day: length)
                while probe.weekday != ordinalWeekday.weekday { probe = probe.adding(days: -1) }
                return probe
            }
            var probe = Day(year: y, month: m, day: 1)
            while probe.weekday != ordinalWeekday.weekday { probe = probe.adding(days: 1) }
            let result = probe.adding(days: 7 * (ordinalWeekday.ordinal - 1))
            return result.month == m ? result : nil
        }
        let wanted = monthDay ?? day.day
        return Day(year: y, month: m, day: wanted == -1 ? length : min(wanted, length))
    }

    private func occurrence(inYear year: Int) -> Day? {
        let m = month ?? 1
        let wanted = monthDay ?? 1
        let length = Day.daysIn(month: m, year: year)
        return Day(year: year, month: m, day: wanted == -1 ? length : min(wanted, length))
    }

    /// Plain-English summary, e.g. "Every 2 weeks on Mon, Wed".
    public var summary: String {
        var text: String
        let every = interval == 1 ? "Every" : "Every \(interval)"
        switch frequency {
        case .daily:
            text = interval == 1 ? "Every day" : "Every \(interval) days"
        case .weekly:
            let days = weekdays.map { Day.weekdayShortNames[$0 - 1] }
            if weekdays == [2, 3, 4, 5, 6] && interval == 1 {
                text = "Every weekday"
            } else if weekdays == [1, 7] && interval == 1 {
                text = "Every weekend"
            } else if days.isEmpty {
                text = interval == 1 ? "Every week" : "Every \(interval) weeks"
            } else if interval == 1 {
                text = "Every " + days.joined(separator: ", ")
            } else {
                text = "Every \(interval) weeks on " + days.joined(separator: ", ")
            }
        case .monthly:
            let unit = interval == 1 ? "Every month" : "Every \(interval) months"
            if let ow = ordinalWeekday {
                let name = Day.weekdayNames[ow.weekday - 1]
                let which = ow.ordinal == -1 ? "last" : RecurrenceRule.ordinalWord(ow.ordinal)
                text = interval == 1 ? "Every \(which) \(name)" : "\(unit) on the \(which) \(name)"
            } else if let monthDay {
                text = "\(unit) on the " + (monthDay == -1 ? "last day" : RecurrenceRule.ordinalWord(monthDay))
            } else {
                text = unit
            }
        case .yearly:
            let unit = interval == 1 ? "Every year" : "\(every) years"
            if let month, let monthDay {
                let dayText = monthDay == -1 ? "last day of" : "\(monthDay)"
                text = "\(unit) on \(dayText) \(Day.monthShortNames[month - 1])"
            } else {
                text = unit
            }
        }
        if afterCompletion { text += " after completion" }
        return text
    }

    static func ordinalWord(_ n: Int) -> String {
        let suffix: String
        switch (n % 100, n % 10) {
        case (11...13, _): suffix = "th"
        case (_, 1): suffix = "st"
        case (_, 2): suffix = "nd"
        case (_, 3): suffix = "rd"
        default: suffix = "th"
        }
        return "\(n)\(suffix)"
    }
}

extension Day {
    public func withDay(_ value: Int) -> Day {
        Day(year: year, month: month, day: min(value, Day.daysIn(month: month, year: year)))
    }
}
