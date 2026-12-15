import XCTest
@testable import HQCore

final class OperationsTests: XCTestCase {
    var data = HQData.seeded()
    var chase: World { data.orderedWorlds[0] }

    func testQuickAddResolvesAndCreatesProjects() {
        let deals = data.addProject(name: "Brand deals", worldID: chase.id)
        let section = data.addSection(name: "To pitch", projectID: deals.id)
        let parser = QuickAddParser(today: tuesday)

        let a = data.addTask(parser.parse("pitch gym #chase/branddeals/topitch"))
        XCTAssertEqual(a.projectID, deals.id)
        XCTAssertEqual(a.sectionID, section.id)

        let b = data.addTask(parser.parse("pitch gym #brand"))
        XCTAssertEqual(b.projectID, deals.id, "a unique prefix of a project name is enough")

        let c = data.addTask(parser.parse("new thing #Chase/Merch"))
        XCTAssertEqual(data.project(c.projectID)?.name, "Merch")
        XCTAssertEqual(data.project(c.projectID)?.worldID, chase.id)

        let d = data.addTask(parser.parse("loose #client"))
        XCTAssertEqual(data.world(d.worldID)?.name, "Client Work")
        XCTAssertNil(d.projectID)

        let e = data.addTask(parser.parse("nowhere #nope"))
        XCTAssertNil(e.worldID)
        XCTAssertTrue(data.resolve(path: ["nope"]).unmatched)

        let f = data.addTask(parser.parse("default place"), fallback: Placement(worldID: chase.id))
        XCTAssertEqual(f.worldID, chase.id)
    }

    func testCompletingRepeatingTaskMovesItOn() {
        let parser = QuickAddParser(today: tuesday)
        let task = data.addTask(parser.parse("teach ride every tue, thu at 7am"))
        data.complete(task.id, today: tuesday)
        let after = data.task(task.id)!
        XCTAssertFalse(after.isCompleted)
        XCTAssertEqual(after.due, Due(day: Day(year: 2026, month: 12, day: 17), time: TimeOfDay(hour: 7)))
        XCTAssertEqual(data.completions.count, 1)
    }

    func testCompletingAndUndoing() {
        let parent = data.addTask(QuickAddParser(today: tuesday).parse("film reel today"))
        let sub = data.addSubtask(title: "lights", to: parent.id)!
        data.complete(parent.id, today: tuesday)
        XCTAssertTrue(data.task(parent.id)!.isCompleted)
        XCTAssertTrue(data.task(sub.id)!.isCompleted, "subtasks are completed with their parent")
        XCTAssertEqual(data.streak(today: Day(Date())), 1)
        data.uncomplete(parent.id)
        XCTAssertFalse(data.task(parent.id)!.isCompleted)
        XCTAssertTrue(data.completions.isEmpty)
    }

    func testTodayOverdueAndRescheduling() {
        let parser = QuickAddParser(today: tuesday)
        let late = data.addTask(parser.parse("late 2026-12-10 3pm"))
        _ = data.addTask(parser.parse("now today"))
        _ = data.addTask(parser.parse("urgent today p1"))
        XCTAssertEqual(data.overdue(today: tuesday).map(\.id), [late.id])
        XCTAssertEqual(data.due(on: tuesday).map(\.priority), [1, 4], "urgent first")

        data.rescheduleOverdue(to: tuesday, today: tuesday)
        XCTAssertTrue(data.overdue(today: tuesday).isEmpty)
        XCTAssertEqual(data.task(late.id)?.due, Due(day: tuesday, time: TimeOfDay(hour: 15)), "the time is kept")

        data.reschedule(late.id, to: nil)
        XCTAssertNil(data.task(late.id)?.due)
    }

    func testPinningIsLimitedToThree() {
        let parser = QuickAddParser(today: tuesday)
        let ids = (0..<4).map { data.addTask(parser.parse("task \($0)")).id }
        XCTAssertTrue(data.togglePin(ids[0], today: tuesday))
        XCTAssertTrue(data.togglePin(ids[1], today: tuesday))
        XCTAssertTrue(data.togglePin(ids[2], today: tuesday))
        XCTAssertFalse(data.togglePin(ids[3], today: tuesday))
        XCTAssertEqual(data.pinned(today: tuesday).count, 3)
        XCTAssertTrue(data.pinned(today: tuesday.adding(days: 1)).isEmpty, "pins are for one day")
    }

    func testDeletingProjectKeepsTasksInWorld() {
        let project = data.addProject(name: "Classes", worldID: chase.id)
        let task = data.addTask(QuickAddParser(today: tuesday).parse("playlist #classes"))
        data.deleteProject(project.id)
        XCTAssertEqual(data.task(task.id)?.worldID, chase.id)
        XCTAssertNil(data.task(task.id)?.projectID)
    }

    func testMovingTaskMovesSubtasks() {
        let parent = data.addTask(QuickAddParser(today: tuesday).parse("parent"))
        let sub = data.addSubtask(title: "child", to: parent.id)!
        data.move(parent.id, to: Placement(worldID: chase.id))
        XCTAssertEqual(data.task(sub.id)?.worldID, chase.id)
    }

    func testSaveAndLoad() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = HQPersistence(folder: folder)
        XCTAssertEqual(try store.load().worlds.count, 5, "a fresh store has the five worlds")
        let demo = HQData.demo(today: tuesday, now: Date(timeIntervalSince1970: 1_797_000_000))
        try store.save(demo, today: tuesday)
        XCTAssertEqual(try store.load(), demo)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Backups/hq-2026-12-15.json").path))
        try? FileManager.default.removeItem(at: folder)
    }

    func testDemoDataIsUsable() {
        let demo = HQData.demo(today: tuesday)
        XCTAssertFalse(demo.due(on: tuesday).isEmpty)
        XCTAssertFalse(demo.overdue(today: tuesday).isEmpty)
        XCTAssertEqual(demo.pinned(today: tuesday).count, 3)
        XCTAssertEqual(demo.orderedWorlds.map(\.name),
                       ["Chase", "Content & Personal Brand", "Client Work", "Finance & Life Admin", "Life Planning"])
    }
}

final class TodoistImportTests: XCTestCase {
    let json = """
    {
      "projects": {"results": [
        {"id": "p0", "name": "Inbox", "inbox_project": true, "child_order": 0},
        {"id": "p1", "name": "Chase Studio", "child_order": 1},
        {"id": "p2", "name": "Partnerships", "parent_id": "p1", "child_order": 0},
        {"id": "p3", "name": "Groceries", "child_order": 2},
        {"id": "p4", "name": "Random", "child_order": 3}
      ], "next_cursor": null},
      "sections": {"results": [{"id": "s1", "project_id": "p2", "name": "To pitch", "section_order": 1}]},
      "tasks": {"results": [
        {"id": "t1", "project_id": "p2", "section_id": "s1", "content": "Pitch gym", "priority": 4,
         "due": {"date": "2026-12-18T15:00:00", "string": "fri 3pm", "is_recurring": false}, "labels": ["deals"],
         "child_order": 1, "added_at": "2026-12-01T10:00:00Z", "note_count": 1},
        {"id": "t2", "project_id": "p2", "parent_id": "t1", "content": "Find contact", "priority": 1, "child_order": 1},
        {"id": "t3", "project_id": "p2", "parent_id": "t2", "content": "Ask friend", "priority": 1, "child_order": 2},
        {"id": "t4", "project_id": "p0", "content": "Pay rent", "priority": 3,
         "due": {"date": "2027-01-01", "string": "every month on the 1st", "is_recurring": true}},
        {"id": "t5", "project_id": "p3", "content": "Milk", "priority": 1},
        {"id": "t6", "project_id": "p4", "content": "Odd repeat", "priority": 1,
         "due": {"date": "2026-12-20", "string": "every 3rd workday", "is_recurring": true}}
      ]},
      "completed": {"items": [
        {"id": "c1", "project_id": "p1", "content": "Old thing", "completed_at": "2026-12-10T08:00:00.000000Z"}
      ]}
    }
    """

    struct Fixture: Decodable {
        var projects: TodoistPage<TodoistProject>
        var sections: TodoistPage<TodoistSection>
        var tasks: TodoistPage<TodoistTask>
        var completed: TodoistPage<TodoistTask>
    }

    func snapshot() throws -> TodoistSnapshot {
        let f = try JSONDecoder().decode(Fixture.self, from: Data(json.utf8))
        return TodoistSnapshot(projects: f.projects.items, sections: f.sections.items, tasks: f.tasks.items,
                               completed: f.completed.items,
                               comments: ["t1": [TodoistComment(content: "They replied!", postedAt: "2026-12-02T09:00:00Z")]])
    }

    func testPlanSuggestsWorlds() throws {
        let data = HQData.seeded()
        let plan = TodoistImporter.plan(try snapshot(), worlds: data.worlds)
        XCTAssertEqual(plan.roots.map(\.name), ["Inbox", "Chase Studio", "Groceries", "Random"])
        XCTAssertEqual(plan.roots[1].taskCount, 3)
        XCTAssertEqual(plan.roots[1].subprojectCount, 1)
        XCTAssertEqual(plan.roots[1].suggested, .world(data.orderedWorlds[0].id))
        XCTAssertEqual(plan.roots[0].suggested, .inbox)
        XCTAssertEqual(plan.roots[3].suggested, .inbox)
        XCTAssertEqual(plan.completedCount, 1)
    }

    func testApplyMapsEverything() throws {
        var data = HQData.seeded()
        let snap = try snapshot()
        let chase = data.orderedWorlds[0].id
        let admin = data.orderedWorlds[3].id
        let targets: [String: ImportTarget] = ["p0": .inbox, "p1": .world(chase), "p3": .world(admin), "p4": .skip]
        let summary = TodoistImporter.apply(snap, targets: targets, into: &data, today: tuesday)

        XCTAssertEqual(summary.projectsAdded, 3)
        XCTAssertEqual(summary.sectionsAdded, 1)
        XCTAssertEqual(summary.tasksAdded, 5)
        XCTAssertEqual(summary.completedAdded, 1)
        XCTAssertEqual(Set(data.projects.map(\.name)), ["Chase Studio", "Chase Studio / Partnerships", "Groceries"])

        let pitch = data.tasks.first { $0.title == "Pitch gym" }!
        XCTAssertEqual(pitch.priority, 1)
        XCTAssertEqual(pitch.due, Due(day: Day(year: 2026, month: 12, day: 18), time: TimeOfDay(hour: 15)))
        XCTAssertEqual(data.section(pitch.sectionID)?.name, "To pitch")
        XCTAssertEqual(pitch.labels, ["deals"])
        XCTAssertEqual(pitch.comments.map(\.text), ["They replied!"])

        let grandchild = data.tasks.first { $0.title == "Ask friend" }!
        XCTAssertEqual(grandchild.parentID, pitch.id, "deeper subtasks hang off the top task")

        let rent = data.tasks.first { $0.title == "Pay rent" }!
        XCTAssertNil(rent.worldID)
        XCTAssertEqual(rent.priority, 2)
        XCTAssertEqual(rent.recurrence?.summary, "Every month on the 1st")
        XCTAssertEqual(rent.due?.day, Day(year: 2027, month: 1, day: 1))

        XCTAssertNil(data.tasks.first { $0.title == "Odd repeat" }, "skipped project")

        // Running it again adds nothing.
        let again = TodoistImporter.apply(snap, targets: targets, into: &data, today: tuesday)
        XCTAssertEqual(again.tasksAdded, 0)
        XCTAssertEqual(again.projectsAdded, 0)
        XCTAssertEqual(again.completedAdded, 0)
        XCTAssertEqual(again.tasksAlreadyThere, 5)
    }

    func testUnreadableRepeatIsReported() throws {
        var data = HQData.seeded()
        let summary = TodoistImporter.apply(try snapshot(), targets: ["p4": .inbox], into: &data, today: tuesday)
        let odd = data.tasks.first { $0.title == "Odd repeat" }!
        XCTAssertEqual(odd.labels, ["random"], "a project sent to the Inbox becomes a label")
        XCTAssertEqual(odd.recurrenceText, "every 3rd workday")
        XCTAssertNil(odd.recurrence)
        XCTAssertEqual(summary.warnings.count, 1)
    }

    func testUTCDueBecomesLocal() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")!
        let due = TodoistDue(date: "2026-12-18T20:30:00Z").resolved(calendar: calendar)
        XCTAssertEqual(due, Due(day: Day(year: 2026, month: 12, day: 19), time: TimeOfDay(hour: 4, minute: 30)))
    }
}
