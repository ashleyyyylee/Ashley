import XCTest
@testable import HQCore

final class JarvisTests: XCTestCase {
    let today = tuesday

    func sample() -> HQData {
        var data = HQData.seeded()
        let parser = QuickAddParser(today: today)
        for line in ["Film studio reel today 3pm #Chase", "Reply to riders today #Chase p2",
                     "Invoice the skincare brand #Client", "Draft newsletter fri #Content",
                     "Renew car insurance {dec 28} #Finance", "Someday idea"] {
            data.addTask(parser.parse(line))
        }
        // Due yesterday, so it's overdue.
        data.reschedule(data.tasks[2].id, to: today.adding(days: -1))
        return data
    }

    func toolbox(events: [JarvisEvent]? = []) -> JarvisToolbox {
        JarvisToolbox(today: today, now: today.date().addingTimeInterval(10 * 3600), events: { _, _ in events })
    }

    func id(_ title: String, _ data: HQData) -> String {
        JarvisToolbox.shortID(data.tasks.first { $0.title == title }!.id)
    }

    func testListTasksFilters() {
        var data = sample()
        let box = toolbox()
        let all = box.run("list_tasks", [:], data: &data)
        XCTAssertTrue(all.text.hasPrefix("6 open tasks"))

        let todayAndLate = box.run("list_tasks", ["due_from": .string(today.iso), "due_to": .string(today.iso), "overdue": true], data: &data)
        XCTAssertTrue(todayAndLate.text.hasPrefix("3 open tasks"), todayAndLate.text)
        XCTAssertTrue(todayAndLate.text.contains("overdue"))
        XCTAssertTrue(todayAndLate.text.contains("due Tue 2026-12-15 15:00"))

        let chase = box.run("list_tasks", ["place": "Chase"], data: &data)
        XCTAssertTrue(chase.text.hasPrefix("2 open tasks"), chase.text)
        let undated = box.run("list_tasks", ["no_date": true], data: &data)
        XCTAssertTrue(undated.text.contains("Someday idea") && undated.text.contains("Renew car insurance"))
        XCTAssertTrue(undated.text.contains("deadline Mon 2026-12-28"))

        XCTAssertTrue(box.run("list_tasks", ["place": "Nowhere"], data: &data).isError)
        XCTAssertTrue(box.run("list_tasks", ["due_from": "friday"], data: &data).isError)
        XCTAssertEqual(box.run("list_tasks", ["search": "zzz"], data: &data).text, "No open tasks match.")
    }

    func testMoveEverythingInChaseToTomorrow() {
        var data = sample()
        let ids: [JSONValue] = [.string(id("Film studio reel", data)), .string(id("Reply to riders", data))]
        let result = toolbox().run("update_tasks", ["task_ids": .array(ids), "due": .string(today.adding(days: 1).iso)], data: &data)
        XCTAssertFalse(result.isError, result.text)
        XCTAssertEqual(result.actions.first, "2 tasks: due Tomorrow")
        let film = data.tasks.first { $0.title == "Film studio reel" }!
        XCTAssertEqual(film.due, Due(day: today.adding(days: 1), time: TimeOfDay(hour: 15)))
        XCTAssertEqual(data.tasks.first { $0.title == "Reply to riders" }!.due?.day, today.adding(days: 1))
    }

    func testUpdateChecksEverythingFirst() {
        var data = sample()
        let before = data
        let bad = toolbox().run("update_tasks", ["task_ids": [.string(id("Someday idea", data)), "ffffffff"], "priority": 1], data: &data)
        XCTAssertTrue(bad.isError)
        XCTAssertEqual(data, before)

        let noDay = toolbox().run("update_tasks", ["task_ids": [.string(id("Someday idea", data))], "time": "09:30"], data: &data)
        XCTAssertTrue(noDay.isError)
        XCTAssertEqual(data, before)

        XCTAssertTrue(toolbox().run("update_tasks", ["task_ids": [.string(id("Someday idea", data))], "priority": 7], data: &data).isError)
        XCTAssertEqual(data, before)
    }

    func testUpdateManyFields() {
        var data = sample()
        let task = id("Someday idea", data)
        let result = toolbox().run("update_tasks", [
            "task_ids": [.string(task)], "due": .string(today.adding(days: 3).iso), "time": "09:30",
            "deadline": .string(today.adding(days: 5).iso), "place": "Life Planning", "priority": 2,
            "title": "Plan 2027", "add_note": "Start with goals", "pin_today": true,
        ], data: &data)
        XCTAssertFalse(result.isError, result.text)
        let item = data.tasks.first { JarvisToolbox.shortID($0.id) == task }!
        XCTAssertEqual(item.title, "Plan 2027")
        XCTAssertEqual(item.due, Due(day: today.adding(days: 3), time: TimeOfDay(hour: 9, minute: 30)))
        XCTAssertEqual(item.deadline, today.adding(days: 5))
        XCTAssertEqual(data.world(item.worldID)?.name, "Life Planning")
        XCTAssertEqual(item.priority, 2)
        XCTAssertEqual(item.notes, "Start with goals")
        XCTAssertEqual(item.pinnedOn, today)

        let done = toolbox().run("update_tasks", ["task_ids": [.string(task)], "complete": true], data: &data)
        XCTAssertEqual(done.actions, ["“Plan 2027”: ticked off"])
        XCTAssertTrue(data.task(item.id)!.isCompleted)
        XCTAssertTrue(toolbox().run("list_tasks", ["done_on": .string(today.iso)], data: &data).text.contains("Plan 2027"))
    }

    func testAddTasks() {
        var data = HQData.seeded()
        let result = toolbox().run("add_tasks", ["items": ["Call the bank fri 3pm #Finance", "Pitch idea #Nowhere"]], data: &data)
        XCTAssertFalse(result.isError)
        XCTAssertEqual(data.tasks.count, 2)
        XCTAssertEqual(result.actions.first, "Added “Call the bank” · Fri 3pm · Finance & Life Admin")
        XCTAssertTrue(result.text.contains("went to the Inbox"))
        XCTAssertNil(data.tasks.last?.worldID)
    }

    func testCalendar() {
        var data = HQData.seeded()
        let start = Due(day: today, time: TimeOfDay(hour: 7)).date()
        let event = JarvisEvent(title: "Rhythm ride", start: start, end: start.addingTimeInterval(2700), allDay: false, calendar: "Chase")
        let result = toolbox(events: [event]).run("get_calendar", ["from": .string(today.iso), "to": .string(today.iso)], data: &data)
        XCTAssertEqual(result.text, "1 events:\n- Tue 2026-12-15 07:00–07:45 Rhythm ride (Chase)")
        XCTAssertTrue(toolbox(events: nil).run("get_calendar", ["from": .string(today.iso), "to": .string(today.iso)], data: &data).isError)
        XCTAssertTrue(toolbox().run("get_calendar", ["from": "2026-12-01", "to": "2027-03-01"], data: &data).isError)
    }

    func testIntent() {
        XCTAssertTrue(JarvisIntent.looksLikeQuestion("What's my week like"))
        XCTAssertTrue(JarvisIntent.looksLikeQuestion("move everything from Chase to tomorrow"))
        XCTAssertTrue(JarvisIntent.looksLikeQuestion("Brief me"))
        XCTAssertTrue(JarvisIntent.looksLikeQuestion("any deadlines this week?"))
        XCTAssertTrue(JarvisIntent.looksLikeQuestion("? clean up my inbox"))
        XCTAssertFalse(JarvisIntent.looksLikeQuestion("Call the bank fri 3pm"))
        XCTAssertFalse(JarvisIntent.looksLikeQuestion("Brief the editor on reels"))
        XCTAssertFalse(JarvisIntent.looksLikeQuestion("Move studio bikes"))
    }

    func testJSONEncodingIsStable() throws {
        let value: JSONValue = ["b": 1, "a": ["x": .number(2.5), "y": true, "z": nil]]
        XCTAssertEqual(String(data: try value.encoded(), encoding: .utf8), #"{"a":{"x":2.5,"y":true,"z":null},"b":1}"#)
        XCTAssertEqual(try JSONValue.decode(value.encoded()), value)
    }

    // MARK: Loop

    func testLoopRunsToolsThenAnswers() async throws {
        var data = sample()
        let box = toolbox()
        let replies: [String] = [
            #"{"stop_reason":"tool_use","content":[{"type":"thinking","thinking":"","signature":"abc"},{"type":"text","text":"Checking."},{"type":"tool_use","id":"tu_1","name":"list_tasks","input":{"place":"Chase"}},{"type":"tool_use","id":"tu_2","name":"get_overview","input":{}}]}"#,
            #"{"stop_reason":"end_turn","content":[{"type":"text","text":"You have 2 Chase tasks."}]}"#,
        ]
        var sent: [JSONValue] = []
        let (messages, reply) = try await JarvisEngine.run(history: [], user: [["type": "text", "text": "What's on in Chase?"]],
            send: { body in
                sent.append(try JSONValue.decode(body))
                return (200, Data(replies[sent.count - 1].utf8))
            },
            runTool: { name, input in box.run(name, input, data: &data) })

        XCTAssertEqual(reply.text, "You have 2 Chase tasks.")
        XCTAssertEqual(messages.count, 4)
        XCTAssertEqual(sent.count, 2)
        let first = sent[0]
        XCTAssertEqual(first["model"]?.string, "claude-opus-5-5")
        XCTAssertEqual(first["fallbacks"]?.string, "default")
        XCTAssertEqual(first["tools"]?.array?.count, 5)
        // The assistant turn goes back unchanged, thinking block included, then both results in one user turn.
        let second = sent[1]["messages"]!.array!
        XCTAssertEqual(second[1]["content"]?.array?.first?["signature"]?.string, "abc")
        let results = second[2]["content"]!.array!
        XCTAssertEqual(results.map { $0["tool_use_id"]?.string }, ["tu_1", "tu_2"])
        XCTAssertTrue(results[0]["content"]!.string!.hasPrefix("2 open tasks"))
    }

    func testLoopErrors() async {
        do {
            _ = try await JarvisEngine.run(history: [], user: [["type": "text", "text": "hi"]],
                send: { _ in (401, Data(#"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#.utf8)) },
                runTool: { _, _ in JarvisToolResult(text: "") })
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? JarvisError, .api(status: 401, message: "invalid x-api-key"))
        }
        do {
            _ = try await JarvisEngine.run(history: [], user: [["type": "text", "text": "hi"]],
                send: { _ in (200, Data(#"{"stop_reason":"refusal","content":[]}"#.utf8)) },
                runTool: { _, _ in JarvisToolResult(text: "") })
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? JarvisError, .refused)
        }
    }

    func testTrailingUserTurnIsJoined() {
        var messages: [JSONValue] = [["role": "user", "content": [["type": "text", "text": "a"]]]]
        JarvisEngine.appendUser([["type": "text", "text": "b"]], to: &messages)
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0]["content"]?.array?.count, 2)
    }
}
