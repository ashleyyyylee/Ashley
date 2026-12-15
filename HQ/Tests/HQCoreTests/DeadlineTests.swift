import XCTest
@testable import HQCore

final class DeadlineTests: XCTestCase {
    let parser = QuickAddParser(today: tuesday)

    func testDeadlineInBraces() {
        let p = parser.parse("Pitch deck fri {dec 20} p1")
        XCTAssertEqual(p.title, "Pitch deck")
        XCTAssertEqual(p.due?.day, Day(year: 2026, month: 12, day: 18))
        XCTAssertEqual(p.deadline, Day(year: 2026, month: 12, day: 20))
        XCTAssertEqual(p.priority, 1)
        XCTAssertEqual(parser.parse("Tax return {31 jan}").deadline, Day(year: 2027, month: 1, day: 31))
        XCTAssertEqual(parser.parse("Report {fri}").deadline, Day(year: 2026, month: 12, day: 18))
    }

    func testDeadlineWord() {
        let p = parser.parse("Send contract deadline next mon")
        XCTAssertEqual(p.title, "Send contract")
        XCTAssertEqual(p.deadline, Day(year: 2026, month: 12, day: 21))
        XCTAssertNil(p.due)
        XCTAssertEqual(parser.parse("Deadline for the pitch").title, "Deadline for the pitch")
    }

    func testReminders() {
        let p = parser.parse("Call the bank tomorrow 3pm !30m !1h before !2pm")
        XCTAssertEqual(p.title, "Call the bank")
        XCTAssertEqual(p.reminders.compactMap(\.minutesBefore), [30, 60])
        XCTAssertEqual(p.reminders.compactMap(\.at), [Due(day: tuesday.adding(days: 1), time: TimeOfDay(hour: 14))])
        let q = parser.parse("Renew passport !fri 9am !30 min before")
        XCTAssertEqual(q.title, "Renew passport")
        XCTAssertEqual(q.reminders.first?.at, Due(day: Day(year: 2026, month: 12, day: 18), time: TimeOfDay(hour: 9)))
        XCTAssertEqual(q.reminders.last?.minutesBefore, 30)
        XCTAssertEqual(parser.parse("Launch! today").title, "Launch!")
        XCTAssertEqual(TaskReminder.offsetLabel(90), "90 min before")
        XCTAssertEqual(TaskReminder.offsetLabel(120), "2 hrs before")
        XCTAssertEqual(TaskReminder.offsetLabel(1440), "1 day before")
    }

    func testReminderFireDates() {
        var task = TaskItem(title: "x", due: Due(day: tuesday, time: TimeOfDay(hour: 15)))
        let r = TaskReminder(minutesBefore: 30)
        XCTAssertEqual(r.fireDate(for: task), Due(day: tuesday, time: TimeOfDay(hour: 14, minute: 30)).date())
        task.due = nil
        XCTAssertNil(r.fireDate(for: task))
        task.due = Due(day: tuesday)
        XCTAssertEqual(r.fireDate(for: task), Due(day: tuesday, time: TimeOfDay(hour: 8, minute: 30)).date())
    }

    func testDeadlineAndRemindersFollowRepeats() {
        var data = HQData.seeded()
        let task = data.addTask(parser.parse("Weekly report every fri {sat} !fri 9am !1h"))
        XCTAssertEqual(task.deadline, Day(year: 2026, month: 12, day: 19))
        data.complete(task.id, today: tuesday)
        let next = data.task(task.id)!
        XCTAssertEqual(next.due?.day, Day(year: 2026, month: 12, day: 25))
        XCTAssertEqual(next.deadline, Day(year: 2026, month: 12, day: 26))
        XCTAssertEqual(next.reminders.first?.at?.day, Day(year: 2026, month: 12, day: 25))
        XCTAssertEqual(next.reminders.last?.minutesBefore, 60)
    }

    func testDeadlineQueries() {
        var data = HQData.seeded()
        let a = data.addTask(parser.parse("A {dec 20}"))
        let b = data.addTask(parser.parse("B {dec 16}"))
        let late = data.addTask(parser.parse("Late"))
        data.setDeadline(late.id, to: Day(year: 2026, month: 12, day: 10))
        _ = data.addTask(parser.parse("C {jan 30}"))
        XCTAssertEqual(data.deadlines(today: tuesday, within: 7).map(\.id), [late.id, b.id, a.id])
        XCTAssertEqual(data.deadlines(on: Day(year: 2026, month: 12, day: 20)).map(\.id), [a.id])
        data.setDeadline(a.id, to: nil)
        XCTAssertEqual(data.deadlines(today: tuesday, within: 7).map(\.id), [late.id, b.id])
    }

    func testOldFilesWithoutNewFieldsStillLoad() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Old","notes":"","priority":4,"labels":[],"order":0,"createdAt":"2026-12-01T10:00:00Z","comments":[]}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let task = try decoder.decode(TaskItem.self, from: Data(json.utf8))
        XCTAssertEqual(task.title, "Old")
        XCTAssertEqual(task.reminders, [])
        XCTAssertNil(task.deadline)
    }

    func testTodoistDeadlineImports() throws {
        let json = #"{"id":"1","project_id":"p","content":"Ship","priority":1,"deadline":{"date":"2026-12-24","lang":"en"}}"#
        let t = try JSONDecoder().decode(TodoistTask.self, from: Data(json.utf8))
        XCTAssertEqual(t.deadline, "2026-12-24")
    }
}
