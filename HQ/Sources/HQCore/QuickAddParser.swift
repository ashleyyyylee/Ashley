import Foundation

/// What quick add understood from a line like "invoice brand deal fri 3pm p1 #Chase/Deals @admin every month".
public struct ParsedTask: Equatable, Sendable {
    public enum TokenKind: String, Sendable { case date, time, recurrence, priority, project, label, deadline, reminder }

    public struct Token: Equatable, Sendable {
        public var kind: TokenKind
        public var text: String
    }

    public var title: String
    public var due: Due?
    /// From "{dec 20}" or "deadline fri".
    public var deadline: Day? = nil
    /// From "!30m", "!1h before", "!3pm", "!fri 9am".
    public var reminders: [TaskReminder] = []
    public var recurrence: RecurrenceRule?
    public var recurrenceText: String?
    /// 1...4, nil when not typed.
    public var priority: Int?
    /// From "#Chase/Deals": ["Chase", "Deals"].
    public var projectPath: [String]
    public var labels: [String]
    public var tokens: [Token]
}

/// Reads dates, times, repeat rules, priorities, #projects and @labels out of plain words.
/// Days are written day-first (20/12 is 20 December).
public struct QuickAddParser {
    public var today: Day

    public init(today: Day) {
        self.today = today
    }

    public func parse(_ input: String) -> ParsedTask {
        let words = input.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
        let lower = words.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",;")) }
        var used = Array(repeating: false, count: words.count)

        var result = ParsedTask(title: "", due: nil, recurrence: nil, recurrenceText: nil, priority: nil,
                                projectPath: [], labels: [], tokens: [])
        var day: Day?
        var time: TimeOfDay?

        func consume(_ start: Int, _ length: Int, _ kind: ParsedTask.TokenKind) {
            for k in start..<(start + length) { used[k] = true }
            result.tokens.append(.init(kind: kind, text: words[start..<(start + length)].joined(separator: " ")))
        }

        // Reminders typed as a bare time ("!3pm") land on the due day, known only at the end.
        var reminderTimes: [TimeOfDay] = []

        var i = 0
        while i < words.count {
            let word = lower[i]

            // Deadline: "{dec 20}", "{fri}"
            if result.deadline == nil, word.hasPrefix("{"),
               let end = (i..<words.count).first(where: { lower[$0].hasSuffix("}") }) {
                var inner = Array(lower[i...end])
                inner[0] = String(inner[0].dropFirst())
                inner[inner.count - 1] = String(inner[inner.count - 1].dropLast())
                inner = inner.filter { !$0.isEmpty }
                if !inner.isEmpty, let (d, length) = matchDate(inner, at: 0), length == inner.count {
                    result.deadline = d
                    consume(i, end - i + 1, .deadline)
                    i = end + 1
                    continue
                }
            }
            // Deadline: "deadline fri", "deadline: 20 dec"
            if result.deadline == nil, word == "deadline" || word == "deadline:", i + 1 < words.count,
               let (d, length) = matchDate(lower, at: i + 1) {
                result.deadline = d
                consume(i, length + 1, .deadline)
                i += length + 1
                continue
            }
            // Reminder: "!30m", "!1h before", "!30 min before", "!3pm", "!fri 9am"
            if word.hasPrefix("!"), word.count > 1 {
                var rest = lower
                rest[i] = String(word.dropFirst())
                var minutes: Int?
                var length = 0
                if let m = Self.offsetMinutes(rest[i]) {
                    minutes = m; length = 1
                } else if let n = Int(rest[i]), i + 1 < words.count, let per = Self.offsetUnit(rest[i + 1]) {
                    minutes = n * per; length = 2
                }
                if let minutes {
                    if i + length < words.count, rest[i + length] == "before" { length += 1 }
                    result.reminders.append(TaskReminder(minutesBefore: minutes))
                    consume(i, length, .reminder)
                    i += length
                    continue
                }
                if let (t, n) = matchTime(rest, at: i) {
                    reminderTimes.append(t)
                    consume(i, n, .reminder)
                    i += n
                    continue
                }
                if let (d, n) = matchDate(rest, at: i) {
                    var t: TimeOfDay?
                    var tn = 0
                    if i + n < words.count, let (tt, l) = matchTime(rest, at: i + n) { t = tt; tn = l }
                    result.reminders.append(TaskReminder(at: Due(day: d, time: t ?? TaskReminder.defaultHour)))
                    consume(i, n + tn, .reminder)
                    i += n + tn
                    continue
                }
            }

            if word.hasPrefix("#"), word.count > 1 {
                let path = String(words[i].dropFirst()).trimmingCharacters(in: CharacterSet(charactersIn: ",;"))
                result.projectPath = path.split(separator: "/").map { String($0) }.filter { !$0.isEmpty }
                consume(i, 1, .project)
                i += 1
                continue
            }
            if word.hasPrefix("@"), word.count > 1 {
                let label = String(words[i].dropFirst()).trimmingCharacters(in: CharacterSet(charactersIn: ",;"))
                if !result.labels.contains(label) { result.labels.append(label) }
                consume(i, 1, .label)
                i += 1
                continue
            }
            if result.priority == nil, word.count == 2, word.hasPrefix("p"), let p = Int(word.dropFirst()), (1...4).contains(p) {
                result.priority = p
                consume(i, 1, .priority)
                i += 1
                continue
            }
            if result.recurrence == nil, let (rule, length, ruleTime) = matchRecurrence(lower, at: i) {
                result.recurrence = rule
                result.recurrenceText = words[i..<(i + length)].joined(separator: " ")
                if let ruleTime, time == nil { time = ruleTime }
                consume(i, length, .recurrence)
                i += length
                continue
            }
            if time == nil, let (t, length) = matchTime(lower, at: i) {
                time = t
                consume(i, length, .time)
                i += length
                continue
            }
            if day == nil, let (d, length) = matchDate(lower, at: i) {
                day = d
                consume(i, length, .date)
                i += length
                continue
            }
            i += 1
        }

        let titleWords = words.indices.filter { !used[$0] }.map { words[$0] }
        result.title = titleWords.joined(separator: " ").trimmingCharacters(in: .whitespaces)

        if var rule = result.recurrence {
            let start = rule.first(onOrAfter: day ?? today)
            rule = rule.anchored(to: start)
            result.recurrence = rule
            day = start
        }
        if day == nil, time != nil { day = today }
        if let day { result.due = Due(day: day, time: time) }
        for t in reminderTimes {
            result.reminders.append(TaskReminder(at: Due(day: day ?? today, time: t)))
        }
        return result
    }

    /// "30m", "30min", "1h", "2hrs", "1d" → minutes.
    static func offsetMinutes(_ word: String) -> Int? {
        let digits = word.prefix(while: \.isNumber)
        guard !digits.isEmpty, let n = Int(digits) else { return nil }
        let unit = word.dropFirst(digits.count)
        guard !unit.isEmpty, let per = offsetUnit(String(unit)) else { return nil }
        return n * per
    }

    static func offsetUnit(_ word: String) -> Int? {
        switch word {
        case "m", "min", "mins", "minute", "minutes": return 1
        case "h", "hr", "hrs", "hour", "hours": return 60
        case "d", "day", "days": return 1440
        default: return nil
        }
    }

    // MARK: - Dates

    func matchDate(_ w: [String], at i: Int) -> (Day, Int)? {
        // "on fri", "by tomorrow", "due 20 dec"
        if ["on", "by", "due"].contains(w[i]), i + 1 < w.count, let (d, n) = matchBareDate(w, at: i + 1) {
            return (d, n + 1)
        }
        return matchBareDate(w, at: i)
    }

    private func matchBareDate(_ w: [String], at i: Int) -> (Day, Int)? {
        let word = w[i]
        let next = i + 1 < w.count ? w[i + 1] : nil

        switch word {
        case "today", "tod", "tonight": return (today, 1)
        case "tomorrow", "tmr", "tmrw", "tom": return (today.adding(days: 1), 1)
        case "weekend": return (upcoming(weekday: 7), 1)
        default: break
        }
        if word == "this", next == "weekend" { return (upcoming(weekday: 7), 2) }
        if word == "next" {
            switch next {
            case "week": return (today.startOfWeek.adding(days: 7), 2)
            case "month": return (today.withDay(1).adding(months: 1), 2)
            case "weekend": return (today.startOfWeek.adding(days: 7 + 5), 2)
            case "year": return (Day(year: today.year + 1, month: 1, day: 1), 2)
            default:
                if let next, let wd = Self.weekday(next) {
                    // The given weekday in next week.
                    let monday = today.startOfWeek.adding(days: 7)
                    return (monday.adding(days: (wd + 5) % 7), 2)
                }
            }
        }
        if word == "in", let next, i + 2 < w.count, let n = Self.number(next) {
            switch w[i + 2] {
            case "day", "days": return (today.adding(days: n), 3)
            case "week", "weeks": return (today.adding(days: 7 * n), 3)
            case "month", "months": return (today.adding(months: n), 3)
            case "year", "years": return (today.adding(months: 12 * n), 3)
            default: break
            }
        }
        if let wd = Self.weekday(word) { return (upcoming(weekday: wd), 1) }

        // "20 dec", "20th december 2027"
        if let n = Self.dayOfMonth(word), let next, let m = Self.month(next) {
            return resolve(day: n, month: m, yearWord: i + 2 < w.count ? w[i + 2] : nil, used: 2)
        }
        // "dec 20", "december 20th 2027"
        if let m = Self.month(word), let next, let n = Self.dayOfMonth(next) {
            return resolve(day: n, month: m, yearWord: i + 2 < w.count ? w[i + 2] : nil, used: 2)
        }
        // 2026-12-20
        if word.count == 10, word.filter({ $0 == "-" }).count == 2, let d = Day(iso: word) { return (d, 1) }
        // 20/12, 20/12/2026, 20/12/26
        let slash = word.split(separator: "/")
        if slash.count >= 2, slash.count <= 3, let d = Int(slash[0]), let m = Int(slash[1]), (1...12).contains(m) {
            if slash.count == 3, var y = Int(slash[2]) {
                if y < 100 { y += 2000 }
                guard d >= 1, d <= Day.daysIn(month: m, year: y) else { return nil }
                return (Day(year: y, month: m, day: d), 1)
            }
            return resolve(day: d, month: m, yearWord: nil, used: 1)
        }
        return nil
    }

    private func resolve(day: Int, month: Int, yearWord: String?, used: Int) -> (Day, Int)? {
        if let yearWord, yearWord.count == 4, let y = Int(yearWord), y > 1900 {
            guard day <= Day.daysIn(month: month, year: y) else { return nil }
            return (Day(year: y, month: month, day: day), used + 1)
        }
        guard day <= Day.daysIn(month: month, year: today.year) || (month == 2 && day == 29) else { return nil }
        var y = today.year
        if Day(year: y, month: month, day: min(day, Day.daysIn(month: month, year: y))) < today { y += 1 }
        return (Day(year: y, month: month, day: min(day, Day.daysIn(month: month, year: y))), used)
    }

    /// The next day with that weekday, today included.
    private func upcoming(weekday: Int) -> Day {
        let offset = (weekday - today.weekday + 7) % 7
        return today.adding(days: offset)
    }

    // MARK: - Times

    func matchTime(_ w: [String], at i: Int) -> (TimeOfDay, Int)? {
        if w[i] == "at", i + 1 < w.count, let (t, n) = matchBareTime(w, at: i + 1, allowBareHour: false) {
            return (t, n + 1)
        }
        return matchBareTime(w, at: i, allowBareHour: false)
    }

    private func matchBareTime(_ w: [String], at i: Int, allowBareHour: Bool) -> (TimeOfDay, Int)? {
        let word = w[i]
        if word == "noon" || word == "midday" { return (TimeOfDay(hour: 12), 1) }
        if word == "midnight" { return (TimeOfDay(hour: 0), 1) }
        // "3pm", "3:30pm", "3.30pm"
        for suffix in ["am", "pm"] where word.hasSuffix(suffix) {
            if let t = Self.clock(String(word.dropLast(2)), meridiem: suffix) { return (t, 1) }
        }
        // "3 pm"
        if i + 1 < w.count, ["am", "pm"].contains(w[i + 1]), let t = Self.clock(word, meridiem: w[i + 1]) {
            return (t, 2)
        }
        // "15:00"
        if word.contains(":"), let t = Self.clock(word, meridiem: nil) { return (t, 1) }
        return nil
    }

    static func clock(_ text: String, meridiem: String?) -> TimeOfDay? {
        let parts = text.split(whereSeparator: { $0 == ":" || $0 == "." })
        guard (1...2).contains(parts.count), let h = Int(parts[0]) else { return nil }
        let m = parts.count == 2 ? Int(parts[1]) : 0
        guard let minute = m, (0...59).contains(minute) else { return nil }
        if parts.count == 2, parts[1].count != 2 { return nil }
        switch meridiem {
        case "am":
            guard (1...12).contains(h) else { return nil }
            return TimeOfDay(hour: h == 12 ? 0 : h, minute: minute)
        case "pm":
            guard (1...12).contains(h) else { return nil }
            return TimeOfDay(hour: h == 12 ? 12 : h + 12, minute: minute)
        default:
            guard parts.count == 2, (0...23).contains(h) else { return nil }
            return TimeOfDay(hour: h, minute: minute)
        }
    }

    // MARK: - Repeat rules

    /// Returns the rule, how many words it used, and a time if one was part of it ("every day at 9am").
    func matchRecurrence(_ w: [String], at i: Int) -> (RecurrenceRule, Int, TimeOfDay?)? {
        let word = w[i]
        var rule: RecurrenceRule
        var j: Int

        switch word {
        case "daily": rule = .init(frequency: .daily); j = i + 1
        case "weekly": rule = .init(frequency: .weekly); j = i + 1
        case "fortnightly": rule = .init(frequency: .weekly, interval: 2); j = i + 1
        case "monthly": rule = .init(frequency: .monthly); j = i + 1
        case "yearly", "annually": rule = .init(frequency: .yearly); j = i + 1
        case "every", "every!", "evry", "each":
            guard let (r, end) = matchEveryBody(w, from: i + 1) else { return nil }
            rule = r
            rule.afterCompletion = word == "every!"
            j = end
        default:
            return nil
        }

        // Optional time inside the rule: "every day at 9am"
        var time: TimeOfDay?
        if j < w.count, let (t, n) = matchTime(w, at: j) {
            time = t
            j += n
        }
        // "after completion"
        if j + 1 < w.count, w[j] == "after", w[j + 1] == "completion" || w[j + 1] == "completed" {
            rule.afterCompletion = true
            j += 2
        }
        return (rule, j - i, time)
    }

    private func matchEveryBody(_ w: [String], from start: Int) -> (RecurrenceRule, Int)? {
        guard start < w.count else { return nil }
        var j = start
        var interval = 1
        if w[j] == "other" {
            interval = 2
            j += 1
        } else if let n = Int(w[j]) ?? Self.wordNumbers[w[j]], j + 1 < w.count,
                  Self.unit(w[j + 1]) != nil || Self.weekday(w[j + 1]) != nil {
            interval = n
            j += 1
        }
        guard j < w.count else { return nil }
        let word = w[j]

        if ["weekday", "weekdays", "workday", "workdays"].contains(word) {
            return (.init(frequency: .weekly, weekdays: [2, 3, 4, 5, 6]), j + 1)
        }
        if ["weekend", "weekends"].contains(word) {
            return (.init(frequency: .weekly, weekdays: [1, 7]), j + 1)
        }
        if let unit = Self.unit(word) {
            j += 1
            switch unit {
            case .daily:
                return (.init(frequency: .daily, interval: interval), j)
            case .weekly:
                // "every 2 weeks on mon, wed"
                if j + 1 < w.count, w[j] == "on", Self.weekday(w[j + 1]) != nil {
                    let (days, end) = weekdayList(w, from: j + 1)
                    return (.init(frequency: .weekly, interval: interval, weekdays: days), end)
                }
                return (.init(frequency: .weekly, interval: interval), j)
            case .monthly:
                // "every month on the 15th", "on the last day", "on the 2nd monday", "on 15"
                var k = j
                if k < w.count, w[k] == "on" { k += 1 } else {
                    return (.init(frequency: .monthly, interval: interval), j)
                }
                if k < w.count, w[k] == "the" { k += 1 }
                guard k < w.count else { return (.init(frequency: .monthly, interval: interval), j) }
                if let (ord, wd, end) = ordinalWeekday(w, at: k) {
                    return (.init(frequency: .monthly, interval: interval,
                                  ordinalWeekday: .init(ordinal: ord, weekday: wd)), end)
                }
                if w[k] == "last", k + 1 < w.count, w[k + 1] == "day" {
                    return (.init(frequency: .monthly, interval: interval, monthDay: -1), k + 2)
                }
                if let n = Self.dayOfMonth(w[k]) {
                    return (.init(frequency: .monthly, interval: interval, monthDay: n), k + 1)
                }
                return (.init(frequency: .monthly, interval: interval), j)
            case .yearly:
                // "every year on dec 20"
                if j + 2 < w.count, w[j] == "on" {
                    if let m = Self.month(w[j + 1]), let d = Self.dayOfMonth(w[j + 2]) {
                        return (.init(frequency: .yearly, interval: interval, monthDay: d, month: m), j + 3)
                    }
                    if let d = Self.dayOfMonth(w[j + 1]), let m = Self.month(w[j + 2]) {
                        return (.init(frequency: .yearly, interval: interval, monthDay: d, month: m), j + 3)
                    }
                }
                return (.init(frequency: .yearly, interval: interval), j)
            }
        }
        // "every mon, wed"
        if Self.weekday(word) != nil {
            let (days, end) = weekdayList(w, from: j)
            return (.init(frequency: .weekly, interval: interval, weekdays: days), end)
        }
        // "every 2nd monday", "every last friday"
        if let (ord, wd, end) = ordinalWeekday(w, at: j) {
            return (.init(frequency: .monthly, ordinalWeekday: .init(ordinal: ord, weekday: wd)), end)
        }
        // "every last day"
        if word == "last", j + 1 < w.count, w[j + 1] == "day" {
            return (.init(frequency: .monthly, monthDay: -1), j + 2)
        }
        // "every dec 20", "every 20 dec"
        if let m = Self.month(word), j + 1 < w.count, let d = Self.dayOfMonth(w[j + 1]) {
            return (.init(frequency: .yearly, monthDay: d, month: m), j + 2)
        }
        if let d = Self.dayOfMonth(word), j + 1 < w.count, let m = Self.month(w[j + 1]) {
            return (.init(frequency: .yearly, monthDay: d, month: m), j + 2)
        }
        // "every 15th" (but not "every 3rd workday", which isn't understood)
        let following = j + 1 < w.count ? w[j + 1] : ""
        if Self.hasOrdinalSuffix(word), let d = Self.dayOfMonth(word),
           !["day", "days", "workday", "workdays", "weekday", "weekdays", "business", "week", "month"].contains(following) {
            return (.init(frequency: .monthly, monthDay: d), j + 1)
        }
        return nil
    }

    private func weekdayList(_ w: [String], from start: Int) -> ([Int], Int) {
        var days: [Int] = []
        var j = start
        while j < w.count {
            if let wd = Self.weekday(w[j]) {
                if !days.contains(wd) { days.append(wd) }
                j += 1
            } else if w[j] == "and" || w[j] == "&", j + 1 < w.count, Self.weekday(w[j + 1]) != nil {
                j += 1
            } else {
                break
            }
        }
        return (days.sorted(), j)
    }

    private func ordinalWeekday(_ w: [String], at k: Int) -> (Int, Int, Int)? {
        guard k + 1 < w.count, let wd = Self.weekday(w[k + 1]) else { return nil }
        let word = w[k]
        if word == "last" { return (-1, wd, k + 2) }
        if let n = Self.ordinalWords[word] { return (n, wd, k + 2) }
        if Self.hasOrdinalSuffix(word), let n = Self.dayOfMonth(word), (1...5).contains(n) { return (n, wd, k + 2) }
        return nil
    }

    // MARK: - Words

    static let wordNumbers: [String: Int] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
        "seven": 7, "eight": 8, "nine": 9, "ten": 10, "twelve": 12,
    ]
    static let ordinalWords: [String: Int] = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5]

    static func number(_ word: String) -> Int? { Int(word) ?? wordNumbers[word] }

    static func unit(_ word: String) -> RecurrenceRule.Frequency? {
        switch word {
        case "day", "days": return .daily
        case "week", "weeks": return .weekly
        case "month", "months": return .monthly
        case "year", "years": return .yearly
        default: return nil
        }
    }

    static func weekday(_ word: String) -> Int? {
        switch word {
        case "sun", "sunday", "sundays": return 1
        case "mon", "monday", "mondays": return 2
        case "tue", "tues", "tuesday", "tuesdays": return 3
        case "wed", "weds", "wednesday", "wednesdays": return 4
        case "thu", "thur", "thurs", "thursday", "thursdays": return 5
        case "fri", "friday", "fridays": return 6
        case "sat", "saturday", "saturdays": return 7
        default: return nil
        }
    }

    static func month(_ word: String) -> Int? {
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let full = Day.monthNames.map { $0.lowercased() }
        if let i = full.firstIndex(of: word) { return i + 1 }
        if word == "sept" { return 9 }
        if let i = names.firstIndex(of: word) { return i + 1 }
        return nil
    }

    static func hasOrdinalSuffix(_ word: String) -> Bool {
        ["st", "nd", "rd", "th"].contains { word.hasSuffix($0) } && Int(word.dropLast(2)) != nil
    }

    /// "20", "20th", "1st" -> 1...31.
    static func dayOfMonth(_ word: String) -> Int? {
        let digits = hasOrdinalSuffix(word) ? String(word.dropLast(2)) : word
        guard let n = Int(digits), (1...31).contains(n), digits.count <= 2 else { return nil }
        return n
    }
}
