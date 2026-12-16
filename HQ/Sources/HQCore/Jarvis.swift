import Foundation

// Jarvis: Claude inside HQ. This file holds everything that isn't screen or network code:
// the instructions, the tools Claude can call, running those tools against HQData, and the
// request/answer loop. The app supplies the API key, the network call and calendar events.

// MARK: - Settings

public struct JarvisConfig: Sendable {
    public var model = "claude-opus-5-5"
    public var maxTokens = 16000
    /// Low effort keeps answers quick; these are short chat turns.
    public var effort = "low"
    /// Most questions take 1-3 rounds of tool calls; this stops a runaway loop.
    public var maxRounds = 10

    public init() {}

    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let apiVersion = "2026-10-21"
    /// Lets the API hand a declined request to another model instead of just stopping.
    public static let fallbackBeta = "server-side-fallback-2026-07-01"

    public static func headers(apiKey: String) -> [String: String] {
        ["content-type": "application/json",
         "x-api-key": apiKey,
         "anthropic-version": apiVersion,
         "anthropic-beta": fallbackBeta]
    }
}

// MARK: - Instructions

public enum JarvisPrompt {
    /// Kept identical between requests so it can be cached.
    public static let system = """
    You are Jarvis, the assistant built into HQ. HQ is a Mac app that works as the user's command centre: their \
    tasks, calendar and deadlines across their "worlds" (areas of life such as Chase, Content & Personal Brand, \
    Client Work, Finance & Life Admin and Life Planning). Worlds hold projects; projects can have sections.

    You can read and change tasks with your tools, and read (never change) the Mac's calendar.

    How to work:
    - Look things up with the tools before answering anything about tasks, deadlines or the calendar. Don't guess.
    - When asked to change things, make the change with the tools, then say in a line or two what you changed. \
    HQ shows an Undo button after your changes, so when a request is clear (for example "move everything in Chase \
    to tomorrow"), just do it. Ask a short question only when it's unclear which tasks are meant.
    - You can't delete tasks. If asked, say they can delete it in HQ (right-click the task).
    - A task's due date is when they plan to do it; its deadline is when it must be done by. Keep them apart.
    - The context at the start of the conversation comes from HQ, not from the user.

    How to write:
    - Your reply appears in a small panel. Keep it short, warm and plain. Use a short bullet list ("- ") for \
    lists. No headings, no tables, no code.
    - Write days the way people say them: "today", "tomorrow", "Fri 18 Dec", times like "3pm".
    - Briefings: open with the one thing that matters most today, then the day's events with times, the top \
    tasks, deadlines in the next few days, and one practical suggestion. Under 120 words.
    """

    public static let briefingRequest = "Brief me on today."

    /// Facts about right now, sent as the first part of each conversation.
    public static func context(data: HQData, today: Day, now: Date = Date(), name: String,
                               calendarAllowed: Bool, dailyGoal: Int, calendar: Calendar = .hq) -> String {
        let time = TimeOfDay(calendar.dateComponents([.hour, .minute], from: now))
        let worlds = data.orderedWorlds.map(\.name).joined(separator: ", ")
        let done = data.completions(on: today, calendar: calendar).count
        let lines = [
            "Context from HQ (not typed by the user):",
            "- The user's name is \(name).",
            "- Now: \(Day.weekdayNames[today.weekday - 1]) \(today.iso), \(time.label), time zone \(calendar.timeZone.identifier).",
            "- Worlds: \(worlds).",
            "- Today: \(data.due(on: today).count) tasks due, \(data.overdue(today: today).count) overdue, "
                + "\(done) done of a daily goal of \(dailyGoal), streak \(data.streak(today: today, calendar: calendar)) days.",
            "- Calendar: " + (calendarAllowed ? "HQ can read it." : "HQ has not been given access, so you can't see events."),
        ]
        return lines.joined(separator: "\n")
    }
}

extension TimeOfDay {
    public init(_ parts: DateComponents) {
        self.init(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }
}

// MARK: - Tools

public enum JarvisTools {
    static func tool(_ name: String, _ description: String, _ properties: [String: JSONValue],
                     required: [String] = []) -> JSONValue {
        var schema: [String: JSONValue] = ["type": .string("object"), "properties": .object(properties)]
        if !required.isEmpty { schema["required"] = .array(required.map { JSONValue.string($0) }) }
        return .object(["name": .string(name), "description": .string(description), "input_schema": .object(schema)])
    }

    static func field(_ type: String, _ description: String) -> JSONValue {
        .object(["type": .string(type), "description": .string(description)])
    }

    static func list(_ description: String) -> JSONValue {
        .object(["type": .string("array"), "items": .object(["type": .string("string")]), "description": .string(description)])
    }

    public static let definitions: JSONValue = .array([
        tool("get_overview",
             "Lists the worlds, their projects and sections with open task counts, and today's numbers (due, overdue, done, pinned focus tasks). Use it to learn the names before filtering or moving tasks.",
             [:]),
        tool("list_tasks",
             "Lists open tasks with their ids, due date and time, deadline, priority, place and repeat rule. With no filters it lists every open task. Date filters combine with OR: a task matches if it is in the due range, or overdue (when overdue is true), or undated (when no_date is true). place and search then narrow the result. Use done_on to list what was completed on a day instead.",
             ["due_from": field("string", "First due day, YYYY-MM-DD (inclusive)."),
              "due_to": field("string", "Last due day, YYYY-MM-DD (inclusive)."),
              "overdue": field("boolean", "Include tasks due before today."),
              "no_date": field("boolean", "Include tasks with no due date."),
              "place": field("string", "Only tasks in this world, project or section, written like \"Chase\", \"Chase/Brand deals\" or \"Brand deals/To pitch\". \"Inbox\" means tasks in no world."),
              "search": field("string", "Only tasks whose title, notes or labels contain these words."),
              "done_on": field("string", "YYYY-MM-DD: list tasks completed that day instead of open tasks."),
              "limit": field("integer", "Most tasks to return (default 80).")]),
        tool("get_calendar",
             "Reads calendar events between two days (inclusive, at most 62 days apart) from the Mac's Calendar app, which includes any Google, iCloud or Outlook accounts added to it.",
             ["from": field("string", "First day, YYYY-MM-DD."),
              "to": field("string", "Last day, YYYY-MM-DD.")],
             required: ["from", "to"]),
        tool("add_tasks",
             "Adds tasks written in HQ's quick-add words. Each item is one task: the title plus any of: a day (\"today\", \"fri\", \"20 dec\"), a time (\"3pm\"), a priority (\"p1\" to \"p4\"), a place (\"#Chase\" or \"#Chase/Brand deals\"), labels (\"@admin\"), a repeat (\"every monday\", \"every 2 weeks\"), a deadline in braces (\"{dec 20}\") and reminders (\"!30m\", \"!1h\", \"!fri 9am\"). Example: \"Invoice the hydration brand fri 3pm p1 #Chase {dec 20} !1h\". Without a place it goes to the Inbox.",
             ["items": list("One string per task (at most 20).")],
             required: ["items"]),
        tool("update_tasks",
             "Changes one or more tasks by id, all in the same way. Only the fields given change. Checks every id first and changes nothing if one is unknown.",
             ["task_ids": list("Ids from list_tasks or add_tasks (at most 100)."),
              "due": field("string", "New due day YYYY-MM-DD, keeping its time. \"none\" removes the date and any repeat rule."),
              "time": field("string", "New time HH:MM (24-hour) on its due day, or \"none\" to make it an all-day task. The task needs a due day."),
              "deadline": field("string", "Deadline YYYY-MM-DD, or \"none\" to remove it."),
              "priority": field("integer", "1 (most urgent) to 4 (none)."),
              "place": field("string", "Move to this world, project or section (\"Chase\", \"Chase/Brand deals\"), or \"Inbox\"."),
              "title": field("string", "New title (use with a single task)."),
              "add_note": field("string", "Text to add to the task's notes."),
              "pin_today": field("boolean", "true makes it one of today's top 3 focus tasks (at most 3); false unpins it."),
              "complete": field("boolean", "true ticks it off (a repeating task moves to its next date); false un-ticks it.")],
             required: ["task_ids"]),
    ])
}

/// A calendar event as Jarvis sees it.
public struct JarvisEvent: Sendable, Hashable {
    public var title: String
    public var start: Date
    public var end: Date
    public var allDay: Bool
    public var calendar: String

    public init(title: String, start: Date, end: Date, allDay: Bool, calendar: String) {
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.calendar = calendar
    }
}

public struct JarvisToolResult: Error, Sendable, Equatable {
    /// What Claude reads back.
    public var text: String
    public var isError: Bool
    /// Short notes for the screen, e.g. "Moved 3 tasks to Tomorrow".
    public var actions: [String]

    public init(text: String, isError: Bool = false, actions: [String] = []) {
        self.text = text
        self.isError = isError
        self.actions = actions
    }

    static func error(_ text: String) -> JarvisToolResult { JarvisToolResult(text: text, isError: true) }
}

/// Runs Jarvis's tools against HQ's data.
public struct JarvisToolbox {
    public var today: Day
    public var now: Date
    public var dailyGoal: Int
    public var calendar: Calendar
    /// Events between two days (inclusive), or nil when HQ can't read the calendar.
    public var events: (Day, Day) -> [JarvisEvent]?

    public init(today: Day, now: Date = Date(), dailyGoal: Int = 10, calendar: Calendar = .hq,
                events: @escaping (Day, Day) -> [JarvisEvent]?) {
        self.today = today
        self.now = now
        self.dailyGoal = dailyGoal
        self.calendar = calendar
        self.events = events
    }

    public func run(_ name: String, _ input: JSONValue, data: inout HQData) -> JarvisToolResult {
        switch name {
        case "get_overview": return overview(data)
        case "list_tasks": return listTasks(input, data)
        case "get_calendar": return getCalendar(input)
        case "add_tasks": return addTasks(input, &data)
        case "update_tasks": return updateTasks(input, &data)
        default: return .error("There is no tool called \(name).")
        }
    }

    // MARK: Reading

    /// Ids are the first 8 characters of the task's UUID: short for Claude, still unique in practice.
    public static func shortID(_ id: UUID) -> String { String(id.uuidString.prefix(8)).lowercased() }

    func dayText(_ day: Day) -> String { "\(Day.weekdayShortNames[day.weekday - 1]) \(day.iso)" }

    func line(_ task: TaskItem, _ data: HQData) -> String {
        var parts = ["[\(Self.shortID(task.id))] \(task.title)"]
        if let due = task.due {
            parts.append("due " + dayText(due.day) + (due.time.map { " \($0.description)" } ?? ""))
            if task.isOverdue(today: today) { parts.append("overdue") }
        } else {
            parts.append("no date")
        }
        if let deadline = task.deadline { parts.append("deadline " + dayText(deadline)) }
        if task.priority < 4 { parts.append("p\(task.priority)") }
        parts.append(data.placementLabel(data.placement(of: task)))
        if let rule = task.recurrence { parts.append("repeats " + rule.summary.lowercased()) }
        if task.pinnedOn == today { parts.append("today's focus") }
        if !task.labels.isEmpty { parts.append(task.labels.map { "@" + $0 }.joined(separator: " ")) }
        let subtasks = data.subtasks(of: task.id).filter { !$0.isCompleted }.count
        if subtasks > 0 { parts.append("\(subtasks) open subtasks") }
        if !task.notes.isEmpty { parts.append("notes: " + task.notes.replacingOccurrences(of: "\n", with: " ").prefix(160)) }
        return parts.joined(separator: " · ")
    }

    func overview(_ data: HQData) -> JarvisToolResult {
        var lines: [String] = []
        for world in data.orderedWorlds {
            lines.append("\(world.name): \(data.looseTasks(in: world.id).count) open tasks outside projects")
            for project in data.projects(in: world.id) {
                let sections = data.sections(in: project.id).map(\.name)
                var text = "  - \(project.name): \(data.openCount(inProject: project.id)) open"
                if !sections.isEmpty { text += " (sections: \(sections.joined(separator: ", ")))" }
                lines.append(text)
            }
        }
        lines.append("Inbox: \(data.inbox.count) open")
        let pinned = data.pinned(today: today).map(\.title)
        lines.append("Today (\(dayText(today))): \(data.due(on: today).count) due, \(data.overdue(today: today).count) overdue, "
                     + "\(data.completions(on: today, calendar: calendar).count) done of a goal of \(dailyGoal).")
        lines.append("Today's focus: " + (pinned.isEmpty ? "none pinned" : pinned.joined(separator: "; ")))
        return JarvisToolResult(text: lines.joined(separator: "\n"))
    }

    func listTasks(_ input: JSONValue, _ data: HQData) -> JarvisToolResult {
        if let text = input["done_on"]?.string {
            guard let day = Day(iso: text) else { return .error("done_on must be YYYY-MM-DD.") }
            let done = data.completions(on: day, calendar: calendar)
            if done.isEmpty { return JarvisToolResult(text: "Nothing was completed on \(dayText(day)).") }
            let lines = done.reversed().map { record -> String in
                let time = TimeOfDay(calendar.dateComponents([.hour, .minute], from: record.completedAt))
                return "- \(record.title) · \(time.description) · \(data.placementLabel(Placement(worldID: record.worldID, projectID: record.projectID)))"
            }
            return JarvisToolResult(text: "\(done.count) completed on \(dayText(day)):\n" + lines.joined(separator: "\n"))
        }

        var from: Day?, to: Day?
        if let text = input["due_from"]?.string {
            guard let day = Day(iso: text) else { return .error("due_from must be YYYY-MM-DD.") }
            from = day
        }
        if let text = input["due_to"]?.string {
            guard let day = Day(iso: text) else { return .error("due_to must be YYYY-MM-DD.") }
            to = day
        }
        let overdue = input["overdue"]?.bool ?? false
        let noDate = input["no_date"]?.bool ?? false
        let dated = from != nil || to != nil
        var tasks = data.openTasks
        if dated || overdue || noDate {
            tasks = tasks.filter { task in
                if overdue && task.isOverdue(today: today) { return true }
                guard let due = task.due else { return noDate }
                guard dated else { return false }
                return due.day >= (from ?? due.day) && due.day <= (to ?? due.day)
            }
        }
        if let place = input["place"]?.string, !place.trimmingCharacters(in: .whitespaces).isEmpty {
            switch resolvePlace(place, data) {
            case .failure(let error): return error
            case .success(let placement):
                tasks = tasks.filter { task in
                    guard task.worldID == placement.worldID else { return false }
                    if let p = placement.projectID, task.projectID != p { return false }
                    if let s = placement.sectionID, task.sectionID != s { return false }
                    return true
                }
            }
        }
        if let search = input["search"]?.string?.lowercased(), !search.isEmpty {
            let words = search.split(separator: " ").map(String.init)
            tasks = tasks.filter { task in
                let haystack = ([task.title, task.notes] + task.labels).joined(separator: " ").lowercased()
                return words.allSatisfy { haystack.contains($0) }
            }
        }
        tasks = HQData.sorted(tasks)
        if tasks.isEmpty { return JarvisToolResult(text: "No open tasks match.") }
        let limit = max(1, input["limit"]?.int ?? 80)
        var lines = tasks.prefix(limit).map { line($0, data) }
        if tasks.count > limit { lines.append("…and \(tasks.count - limit) more.") }
        return JarvisToolResult(text: "\(tasks.count) open tasks:\n" + lines.joined(separator: "\n"))
    }

    func getCalendar(_ input: JSONValue) -> JarvisToolResult {
        guard let from = input["from"]?.string.flatMap(Day.init(iso:)),
              let to = input["to"]?.string.flatMap(Day.init(iso:)) else {
            return .error("from and to must be YYYY-MM-DD.")
        }
        guard from <= to, from.days(to: to) <= 62 else { return .error("from must be on or before to, at most 62 days apart.") }
        guard let events = events(from, to) else {
            return .error("HQ can't read the calendar yet. The user can allow it from the calendar on HQ's Home screen.")
        }
        if events.isEmpty { return JarvisToolResult(text: "No events from \(dayText(from)) to \(dayText(to)).") }
        let lines = events.sorted { $0.start < $1.start }.map { event -> String in
            let day = Day(event.start, calendar: calendar)
            let when: String
            if event.allDay {
                when = "\(dayText(day)) all day"
            } else {
                let start = TimeOfDay(calendar.dateComponents([.hour, .minute], from: event.start))
                let end = TimeOfDay(calendar.dateComponents([.hour, .minute], from: event.end))
                when = "\(dayText(day)) \(start.description)–\(end.description)"
            }
            return "- \(when) \(event.title)" + (event.calendar.isEmpty ? "" : " (\(event.calendar))")
        }
        return JarvisToolResult(text: "\(events.count) events:\n" + lines.joined(separator: "\n"))
    }

    // MARK: Changing

    func resolvePlace(_ text: String, _ data: HQData) -> Result<Placement, JarvisToolResult> {
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased() == "inbox" { return .success(.inbox) }
        let path = trimmed.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        let resolved = data.resolve(path: path)
        if resolved.unmatched || resolved.newProjectName != nil {
            let worlds = data.orderedWorlds.map(\.name).joined(separator: ", ")
            return .failure(.error("Nothing called \"\(text)\". Worlds: \(worlds). Use get_overview for project names."))
        }
        return .success(resolved.placement)
    }

    func addTasks(_ input: JSONValue, _ data: inout HQData) -> JarvisToolResult {
        guard let items = input["items"]?.array?.compactMap(\.string), !items.isEmpty else {
            return .error("items must be a list of task strings.")
        }
        guard items.count <= 20 else { return .error("At most 20 tasks at a time.") }
        let parser = QuickAddParser(today: today)
        var lines: [String] = []
        var actions: [String] = []
        for item in items {
            var parsed = parser.parse(item)
            var note = ""
            if !parsed.projectPath.isEmpty, data.resolve(path: parsed.projectPath).unmatched {
                note = " (no place called #\(parsed.projectPath.joined(separator: "/")), so it went to the Inbox)"
                parsed.projectPath = []
            }
            let task = data.addTask(parsed, now: now)
            lines.append("Added " + line(task, data) + note)
            var receipt = "Added “\(task.title)”"
            if let due = task.due { receipt += " · " + due.label(today: today) }
            receipt += " · " + data.placementLabel(data.placement(of: task))
            actions.append(receipt)
        }
        return JarvisToolResult(text: lines.joined(separator: "\n"), actions: actions)
    }

    func updateTasks(_ input: JSONValue, _ data: inout HQData) -> JarvisToolResult {
        guard let ids = input["task_ids"]?.array?.compactMap(\.string), !ids.isEmpty else {
            return .error("task_ids must list at least one task id.")
        }
        guard ids.count <= 100 else { return .error("At most 100 tasks at a time.") }

        // Find every task first, so nothing changes if one id is wrong.
        var found: [UUID] = []
        for id in ids {
            let key = id.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            let matches = data.tasks.filter { $0.id.uuidString.lowercased().hasPrefix(key) }
            guard key.count >= 4, matches.count == 1 else {
                return .error(matches.isEmpty ? "No task with id \(id). Nothing was changed." : "Id \(id) matches several tasks. Nothing was changed.")
            }
            if !found.contains(matches[0].id) { found.append(matches[0].id) }
        }

        // Read and check every change before making any.
        var placement: Placement?
        if let text = input["place"]?.string {
            switch resolvePlace(text, data) {
            case .failure(let error): return error
            case .success(let p): placement = p
            }
        }
        enum DayChange { case set(Day), clear }
        var due: DayChange?
        if let text = input["due"]?.string {
            if text.lowercased() == "none" { due = .clear }
            else if let day = Day(iso: text) { due = .set(day) }
            else { return .error("due must be YYYY-MM-DD or \"none\".") }
        }
        enum TimeChange { case set(TimeOfDay), clear }
        var time: TimeChange?
        if let text = input["time"]?.string {
            let parts = text.split(separator: ":")
            if text.lowercased() == "none" { time = .clear }
            else if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0..<24).contains(h), (0..<60).contains(m) {
                time = .set(TimeOfDay(hour: h, minute: m))
            } else { return .error("time must be HH:MM (24-hour) or \"none\".") }
        }
        var deadline: DayChange?
        if let text = input["deadline"]?.string {
            if text.lowercased() == "none" { deadline = .clear }
            else if let day = Day(iso: text) { deadline = .set(day) }
            else { return .error("deadline must be YYYY-MM-DD or \"none\".") }
        }
        var priority: Int?
        if let value = input["priority"] {
            guard let p = value.int, (1...4).contains(p) else { return .error("priority must be 1, 2, 3 or 4.") }
            priority = p
        }
        let title = input["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
        if title != nil, found.count > 1 { return .error("title can only be changed on one task at a time.") }
        if case .set = time, case .clear? = due { return .error("A task needs a due day to have a time.") }
        if case .set = time, due == nil, let missing = found.first(where: { data.task($0)?.due == nil }) {
            return .error("“\(data.task(missing)!.title)” has no due day, so give a due day with the time. Nothing was changed.")
        }

        var notes: [String] = []
        var changes: [String] = []
        for id in found {
            if let placement { data.move(id, to: placement) }
            if let title, !title.isEmpty, var task = data.task(id) {
                task.title = title
                data.update(task)
            }
            if let priority { data.setPriority(id, priority) }
            switch due {
            case .set(let day)?: data.reschedule(id, to: day)
            case .clear?: data.reschedule(id, to: nil)
            case nil: break
            }
            if let time, var task = data.task(id), let current = task.due {
                switch time {
                case .set(let t): task.due = Due(day: current.day, time: t)
                case .clear: task.due = Due(day: current.day, time: nil)
                }
                data.update(task)
            }
            switch deadline {
            case .set(let day)?: data.setDeadline(id, to: day)
            case .clear?: data.setDeadline(id, to: nil)
            case nil: break
            }
            if let note = input["add_note"]?.string, !note.isEmpty, var task = data.task(id) {
                task.notes = task.notes.isEmpty ? note : task.notes + "\n" + note
                data.update(task)
            }
            if let pin = input["pin_today"]?.bool, let task = data.task(id), (task.pinnedOn == today) != pin {
                if !data.togglePin(id, today: today) {
                    notes.append("“\(task.title)” wasn't pinned: three tasks are already today's focus.")
                }
            }
            if let complete = input["complete"]?.bool {
                if complete { data.complete(id, today: today, now: now) } else { data.uncomplete(id) }
            }
        }

        // What it now looks like, for Claude and for the screen.
        let lines = found.compactMap { data.task($0) }.map { line($0, data) }
        let names = found.compactMap { data.task($0)?.title }
        let subject = names.count == 1 ? "“\(names[0])”" : "\(names.count) tasks"
        if let complete = input["complete"]?.bool { changes.append(complete ? "ticked off" : "un-ticked") }
        switch due {
        case .set(let day)?: changes.append("due " + Due.dayLabel(day, today: today))
        case .clear?: changes.append("date removed")
        case nil: break
        }
        switch time {
        case .set(let t)?: changes.append("at " + t.label)
        case .clear?: changes.append("time removed")
        case nil: break
        }
        switch deadline {
        case .set(let day)?: changes.append("deadline " + Due.dayLabel(day, today: today))
        case .clear?: changes.append("deadline removed")
        case nil: break
        }
        if let placement { changes.append("moved to " + data.placementLabel(placement)) }
        if let priority { changes.append(priority == 4 ? "no priority" : "p\(priority)") }
        if title != nil { changes.append("renamed") }
        if input["add_note"]?.string?.isEmpty == false { changes.append("note added") }
        if let pin = input["pin_today"]?.bool { changes.append(pin ? "pinned to today's focus" : "unpinned") }
        let receipt = changes.isEmpty ? "Updated \(subject)" : "\(subject.prefix(1).uppercased() + subject.dropFirst()): " + changes.joined(separator: ", ")

        var text = "Updated \(found.count) task\(found.count == 1 ? "" : "s"). Now:\n" + lines.joined(separator: "\n")
        if !notes.isEmpty { text += "\n" + notes.joined(separator: "\n") }
        return JarvisToolResult(text: text, actions: [receipt] + notes)
    }
}

// MARK: - Conversation loop

public enum JarvisError: Error, LocalizedError, Equatable {
    case api(status: Int, message: String)
    case badResponse
    case refused
    case cutShort

    public var errorDescription: String? {
        switch self {
        case .api(let status, let message):
            switch status {
            case 401: return "Your Anthropic API key wasn't accepted. Check it in Settings → Jarvis."
            case 429: return "Too many requests right now. Try again in a moment."
            case 529, 503: return "Claude is busy right now. Try again in a moment."
            default: return message.isEmpty ? "The Claude API returned an error (\(status))." : message
            }
        case .badResponse: return "Got an answer HQ couldn't read. Try again."
        case .refused: return "Jarvis can't help with that one."
        case .cutShort: return "The answer got cut off. Try asking for less at once."
        }
    }
}

public struct JarvisReply: Sendable, Equatable {
    public var text: String
    public var actions: [String]
}

public enum JarvisEngine {
    public static func requestBody(messages: [JSONValue], config: JarvisConfig) -> JSONValue {
        let system: JSONValue = .array([.object(["type": .string("text"), "text": .string(JarvisPrompt.system)])])
        return .object([
            "model": .string(config.model),
            "max_tokens": .number(Double(config.maxTokens)),
            "system": system,
            "tools": JarvisTools.definitions,
            "messages": .array(messages),
            "thinking": .object(["type": .string("adaptive")]),
            "output_config": .object(["effort": .string(config.effort)]),
            // On a declined request the API retries on a suitable other model instead of stopping.
            "fallbacks": .string("default"),
            // Caches the conversation so far; each tool round re-sends it.
            "cache_control": .object(["type": .string("ephemeral")]),
        ])
    }

    /// Adds a user turn, joining it to a trailing user turn (left by an interrupted run) if there is one.
    static func appendUser(_ blocks: [JSONValue], to messages: inout [JSONValue]) {
        if let last = messages.last, last["role"]?.string == "user", var content = last["content"]?.array {
            content += blocks
            messages[messages.count - 1] = ["role": "user", "content": .array(content)]
        } else {
            messages.append(["role": "user", "content": .array(blocks)])
        }
    }

    /// Sends the user's words, runs any tools Claude asks for, and repeats until Claude answers.
    /// Returns the whole conversation to keep for the next turn, and the reply to show.
    /// On an error the caller should keep its previous `history` (this function doesn't change it).
    public static func run(history: [JSONValue], user: [JSONValue], config: JarvisConfig = JarvisConfig(),
                           send: (Data) async throws -> (status: Int, body: Data),
                           runTool: (String, JSONValue) async -> JarvisToolResult) async throws -> (messages: [JSONValue], reply: JarvisReply) {
        var messages = history
        appendUser(user, to: &messages)
        var actions: [String] = []
        var texts: [String] = []

        for _ in 0..<config.maxRounds {
            let (status, body) = try await send(try requestBody(messages: messages, config: config).encoded())
            let response = try? JSONValue.decode(body)
            guard status == 200 else {
                throw JarvisError.api(status: status, message: response?["error"]?["message"]?.string ?? "")
            }
            guard let response, let content = response["content"]?.array else { throw JarvisError.badResponse }
            let stop = response["stop_reason"]?.string ?? ""
            if stop == "refusal" { throw JarvisError.refused }

            // Kept exactly as received: thinking blocks must go back unchanged.
            messages.append(["role": "assistant", "content": .array(content)])
            texts += content.filter { $0["type"]?.string == "text" }.compactMap { $0["text"]?.string }
            let calls = content.filter { $0["type"]?.string == "tool_use" }

            switch stop {
            case "tool_use":
                var results: [JSONValue] = []
                for call in calls {
                    let result = await runTool(call["name"]?.string ?? "", call["input"] ?? [:])
                    actions += result.actions
                    var block: JSONValue = ["type": "tool_result", "tool_use_id": call["id"] ?? "",
                                            "content": .string(result.text)]
                    if result.isError, case .object(var o) = block { o["is_error"] = true; block = .object(o) }
                    results.append(block)
                }
                messages.append(["role": "user", "content": .array(results)])
                texts = []  // Only the text after the last tool round is the answer.
            case "pause_turn":
                continue
            case "max_tokens":
                if !calls.isEmpty { throw JarvisError.cutShort }
                return (messages, JarvisReply(text: texts.joined(separator: "\n\n"), actions: actions))
            default:
                return (messages, JarvisReply(text: texts.joined(separator: "\n\n"), actions: actions))
            }
        }
        let note = "I stopped there: that took more steps than I'm allowed in one go. Ask me to carry on if needed."
        return (messages, JarvisReply(text: note, actions: actions))
    }
}

// MARK: - Telling questions from new tasks

public enum JarvisIntent {
    static let questionWords: Set<String> = [
        "what", "what's", "whats", "when", "when's", "where", "which", "who", "why", "how", "how's", "jarvis",
    ]
    static let requestPhrases = [
        "brief me", "give me a brief", "summarise", "summarize", "hey jarvis", "plan my", "move everything",
        "move all", "reschedule everything", "reschedule all", "push everything", "push all", "clear my",
    ]

    /// True when the command bar's text reads as a question or a request for Jarvis rather than a new task.
    /// "?" at either end forces it.
    public static func looksLikeQuestion(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasPrefix("?") || trimmed.hasSuffix("?") { return true }
        let lower = trimmed.lowercased()
        if requestPhrases.contains(where: { lower.hasPrefix($0) }) { return true }
        let first = lower.split(separator: " ").first.map { $0.trimmingCharacters(in: .punctuationCharacters) } ?? ""
        return questionWords.contains(first)
    }
}
