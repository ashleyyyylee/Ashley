import XCTest
@testable import HQCore

/// Tuesday 15 December 2026.
let tuesday = Day(year: 2026, month: 12, day: 15)

final class DayTests: XCTestCase {
    func testWeekdayAndArithmetic() {
        XCTAssertEqual(tuesday.weekday, 3)
        XCTAssertEqual(tuesday.adding(days: 17), Day(year: 2027, month: 1, day: 1))
        XCTAssertEqual(Day(year: 2027, month: 1, day: 1).adding(days: -17), tuesday)
        XCTAssertEqual(Day(year: 2027, month: 1, day: 31).adding(months: 1), Day(year: 2027, month: 2, day: 28))
        XCTAssertEqual(tuesday.startOfWeek, Day(year: 2026, month: 12, day: 14))
        XCTAssertEqual(Day(year: 2026, month: 12, day: 20).startOfWeek, Day(year: 2026, month: 12, day: 14))
        XCTAssertEqual(tuesday.days(to: Day(year: 2026, month: 12, day: 25)), 10)
        XCTAssertEqual(Day(iso: "2026-02-30"), nil)
        XCTAssertEqual(tuesday.longLabel, "Tuesday, 15 December")
    }

    func testDueLabels() {
        XCTAssertEqual(Due(day: tuesday).label(today: tuesday), "Today")
        XCTAssertEqual(Due(day: tuesday.adding(days: 1), time: TimeOfDay(hour: 15)).label(today: tuesday), "Tomorrow 3pm")
        XCTAssertEqual(Due(day: tuesday.adding(days: 3)).label(today: tuesday), "Fri")
        XCTAssertEqual(Due(day: Day(year: 2026, month: 12, day: 31), time: TimeOfDay(hour: 9, minute: 30)).label(today: tuesday), "31 Dec 9:30am")
        XCTAssertEqual(Due(day: Day(year: 2027, month: 2, day: 1)).label(today: tuesday), "1 Feb 2027")
    }
}

final class ParserTests: XCTestCase {
    let parser = QuickAddParser(today: tuesday)

    func testFullExample() {
        let p = parser.parse("invoice Chase brand deal fri 3pm p1 #Chase/Deals @admin")
        XCTAssertEqual(p.title, "invoice Chase brand deal")
        XCTAssertEqual(p.due, Due(day: Day(year: 2026, month: 12, day: 18), time: TimeOfDay(hour: 15)))
        XCTAssertEqual(p.priority, 1)
        XCTAssertEqual(p.projectPath, ["Chase", "Deals"])
        XCTAssertEqual(p.labels, ["admin"])
        XCTAssertNil(p.recurrence)
    }

    func testRelativeDates() {
        XCTAssertEqual(parser.parse("call mum today").due?.day, tuesday)
        XCTAssertEqual(parser.parse("call mum tmr").due?.day, tuesday.adding(days: 1))
        XCTAssertEqual(parser.parse("x tue").due?.day, tuesday, "a weekday that is today means today")
        XCTAssertEqual(parser.parse("x mon").due?.day, Day(year: 2026, month: 12, day: 21))
        XCTAssertEqual(parser.parse("x next week").due?.day, Day(year: 2026, month: 12, day: 21))
        XCTAssertEqual(parser.parse("x next fri").due?.day, Day(year: 2026, month: 12, day: 25))
        XCTAssertEqual(parser.parse("x in 3 days").due?.day, Day(year: 2026, month: 12, day: 18))
        XCTAssertEqual(parser.parse("x in a week").due?.day, Day(year: 2026, month: 12, day: 22))
        XCTAssertEqual(parser.parse("x this weekend").due?.day, Day(year: 2026, month: 12, day: 19))
        XCTAssertEqual(parser.parse("x on fri").title, "x")
    }

    func testCalendarDates() {
        XCTAssertEqual(parser.parse("x dec 20").due?.day, Day(year: 2026, month: 12, day: 20))
        XCTAssertEqual(parser.parse("x 20th december").due?.day, Day(year: 2026, month: 12, day: 20))
        XCTAssertEqual(parser.parse("x 3 jan").due?.day, Day(year: 2027, month: 1, day: 3), "a past date means next year")
        XCTAssertEqual(parser.parse("x 20/12").due?.day, Day(year: 2026, month: 12, day: 20), "day first")
        XCTAssertEqual(parser.parse("x 5/1/27").due?.day, Day(year: 2027, month: 1, day: 5))
        XCTAssertEqual(parser.parse("x 2027-03-04").due?.day, Day(year: 2027, month: 3, day: 4))
        XCTAssertEqual(parser.parse("x mar 4 2028").due?.day, Day(year: 2028, month: 3, day: 4))
    }

    func testTimes() {
        XCTAssertEqual(parser.parse("x at 3:30pm").due, Due(day: tuesday, time: TimeOfDay(hour: 15, minute: 30)))
        XCTAssertEqual(parser.parse("x 9 am tomorrow").due, Due(day: tuesday.adding(days: 1), time: TimeOfDay(hour: 9)))
        XCTAssertEqual(parser.parse("x 18:45").due?.time, TimeOfDay(hour: 18, minute: 45))
        XCTAssertEqual(parser.parse("x 12am").due?.time, TimeOfDay(hour: 0))
        XCTAssertEqual(parser.parse("x noon").due?.time, TimeOfDay(hour: 12))
        XCTAssertNil(parser.parse("post 2 reels").due, "bare numbers are not times")
        XCTAssertEqual(parser.parse("post 2 reels").title, "post 2 reels")
    }

    func testWordsThatStayInTheTitle() {
        let p = parser.parse("may need to call every person")
        XCTAssertEqual(p.title, "may need to call every person")
        XCTAssertNil(p.due)
        XCTAssertNil(p.recurrence)
        XCTAssertEqual(parser.parse("email p5 report").priority, nil)
    }

    func testRepeatRules() {
        func rule(_ text: String) -> RecurrenceRule? { parser.parse("x " + text).recurrence }

        XCTAssertEqual(rule("every day")?.summary, "Every day")
        XCTAssertEqual(rule("daily")?.summary, "Every day")
        XCTAssertEqual(rule("every 3 days")?.summary, "Every 3 days")
        XCTAssertEqual(rule("every weekday")?.summary, "Every weekday")
        XCTAssertEqual(rule("every mon, wed")?.summary, "Every Mon, Wed")
        XCTAssertEqual(rule("every mon and fri")?.summary, "Every Mon, Fri")
        XCTAssertEqual(rule("every other week")?.summary, "Every 2 weeks on Tue")
        XCTAssertEqual(rule("every 2 weeks on thu")?.summary, "Every 2 weeks on Thu")
        XCTAssertEqual(rule("every month")?.summary, "Every month on the 15th")
        XCTAssertEqual(rule("every month on the last day")?.summary, "Every month on the last day")
        XCTAssertEqual(rule("every 15th")?.summary, "Every month on the 15th")
        XCTAssertEqual(rule("every 2nd monday")?.summary, "Every 2nd Monday")
        XCTAssertEqual(rule("every last fri")?.summary, "Every last Friday")
        XCTAssertEqual(rule("every 3 months")?.summary, "Every 3 months on the 15th")
        XCTAssertEqual(rule("every year on 20 dec")?.summary, "Every year on 20 Dec")
        XCTAssertEqual(rule("every! 3 days")?.summary, "Every 3 days after completion")
        XCTAssertEqual(rule("every 2 weeks after completion")?.afterCompletion, true)
    }

    func testRepeatSetsFirstDateAndTime() {
        let p = parser.parse("teach ride every tue, thu at 7am")
        XCTAssertEqual(p.title, "teach ride")
        XCTAssertEqual(p.due, Due(day: tuesday, time: TimeOfDay(hour: 7)))
        XCTAssertEqual(p.recurrenceText, "every tue, thu at 7am")

        let bills = parser.parse("pay card every month on the 2nd")
        XCTAssertEqual(bills.due?.day, Day(year: 2027, month: 1, day: 2))

        let started = parser.parse("review every fri starting dec 25")
        XCTAssertEqual(started.due?.day, Day(year: 2026, month: 12, day: 25))
    }
}

final class RecurrenceTests: XCTestCase {
    func testWeeklyWithDays() {
        let rule = RecurrenceRule(frequency: .weekly, weekdays: [3, 5])  // Tue, Thu
        XCTAssertEqual(rule.next(after: tuesday), Day(year: 2026, month: 12, day: 17))
        XCTAssertEqual(rule.next(after: Day(year: 2026, month: 12, day: 17)), Day(year: 2026, month: 12, day: 22))
    }

    func testEveryTwoWeeks() {
        let rule = RecurrenceRule(frequency: .weekly, interval: 2, weekdays: [2, 6])  // Mon, Fri
        XCTAssertEqual(rule.next(after: Day(year: 2026, month: 12, day: 14)), Day(year: 2026, month: 12, day: 18))
        XCTAssertEqual(rule.next(after: Day(year: 2026, month: 12, day: 18)), Day(year: 2026, month: 12, day: 28))
    }

    func testMonthlyLastDayAndClamping() {
        let last = RecurrenceRule(frequency: .monthly, monthDay: -1)
        XCTAssertEqual(last.next(after: Day(year: 2027, month: 1, day: 31)), Day(year: 2027, month: 2, day: 28))
        XCTAssertEqual(last.next(after: Day(year: 2027, month: 2, day: 28)), Day(year: 2027, month: 3, day: 31))

        let thirty = RecurrenceRule(frequency: .monthly, monthDay: 30)
        XCTAssertEqual(thirty.next(after: Day(year: 2027, month: 1, day: 30)), Day(year: 2027, month: 2, day: 28))
        XCTAssertEqual(thirty.next(after: Day(year: 2027, month: 2, day: 28)), Day(year: 2027, month: 3, day: 30))

        let anchored = RecurrenceRule(frequency: .monthly).anchored(to: Day(year: 2027, month: 1, day: 31))
        XCTAssertEqual(anchored.monthDay, -1)
    }

    func testOrdinalWeekday() {
        let second = RecurrenceRule(frequency: .monthly, ordinalWeekday: .init(ordinal: 2, weekday: 2))
        XCTAssertEqual(second.next(after: tuesday), Day(year: 2027, month: 1, day: 11))
        let lastFriday = RecurrenceRule(frequency: .monthly, ordinalWeekday: .init(ordinal: -1, weekday: 6))
        XCTAssertEqual(lastFriday.first(onOrAfter: tuesday), Day(year: 2026, month: 12, day: 25))
        let fifthMonday = RecurrenceRule(frequency: .monthly, ordinalWeekday: .init(ordinal: 5, weekday: 2))
        XCTAssertEqual(fifthMonday.next(after: tuesday), Day(year: 2027, month: 3, day: 29), "months without one are skipped")
    }

    func testYearlyLeapDay() {
        let rule = RecurrenceRule(frequency: .yearly, monthDay: 29, month: 2)
        XCTAssertEqual(rule.next(after: Day(year: 2028, month: 2, day: 29)), Day(year: 2029, month: 2, day: 28))
    }

    func testNextDueSkipsMissedDays() {
        let daily = RecurrenceRule(frequency: .daily)
        XCTAssertEqual(daily.nextDue(from: tuesday.adding(days: -5), completedOn: tuesday), tuesday.adding(days: 1))
        let weekly = RecurrenceRule(frequency: .weekly, weekdays: [6])
        XCTAssertEqual(weekly.nextDue(from: Day(year: 2026, month: 12, day: 11), completedOn: tuesday),
                       Day(year: 2026, month: 12, day: 18))
        let after = RecurrenceRule(frequency: .daily, interval: 3, afterCompletion: true)
        XCTAssertEqual(after.nextDue(from: tuesday.adding(days: -1), completedOn: tuesday), tuesday.adding(days: 3))
    }
}
