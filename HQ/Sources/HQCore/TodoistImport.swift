import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Todoist data (API v1)

struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension KeyedDecodingContainer where K == AnyKey {
    /// Reads a string, also accepting a number (Todoist ids have been both).
    func string(_ key: String) -> String? {
        if let value = try? decodeIfPresent(String.self, forKey: AnyKey(key)) { return value }
        if let value = try? decodeIfPresent(Int.self, forKey: AnyKey(key)) { return String(value) }
        return nil
    }
    func int(_ key: String) -> Int? { (try? decodeIfPresent(Int.self, forKey: AnyKey(key))) ?? nil }
    func bool(_ key: String) -> Bool? { (try? decodeIfPresent(Bool.self, forKey: AnyKey(key))) ?? nil }
}

public struct TodoistProject: Decodable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var parentID: String?
    public var order: Int
    public var isInbox: Bool

    public init(id: String, name: String, parentID: String? = nil, order: Int = 0, isInbox: Bool = false) {
        self.id = id
        self.name = name
        self.parentID = parentID
        self.order = order
        self.isInbox = isInbox
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.string("id") ?? UUID().uuidString
        name = c.string("name") ?? "Untitled"
        parentID = c.string("parent_id")
        order = c.int("child_order") ?? c.int("order") ?? 0
        isInbox = c.bool("inbox_project") ?? c.bool("is_inbox_project") ?? false
    }
}

public struct TodoistSection: Decodable, Sendable, Equatable {
    public var id: String
    public var projectID: String
    public var name: String
    public var order: Int

    public init(id: String, projectID: String, name: String, order: Int = 0) {
        self.id = id
        self.projectID = projectID
        self.name = name
        self.order = order
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.string("id") ?? UUID().uuidString
        projectID = c.string("project_id") ?? ""
        name = c.string("name") ?? "Untitled"
        order = c.int("section_order") ?? c.int("order") ?? 0
    }
}

public struct TodoistDue: Decodable, Sendable, Equatable {
    /// "2026-12-20", "2026-12-20T15:00:00" (local) or "2026-12-20T07:00:00Z" (UTC).
    public var date: String
    public var string: String?
    public var isRecurring: Bool

    public init(date: String, string: String? = nil, isRecurring: Bool = false) {
        self.date = date
        self.string = string
        self.isRecurring = isRecurring
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        // Older responses put the time in a separate "datetime" field.
        date = c.string("datetime") ?? c.string("date") ?? ""
        string = c.string("string")
        isRecurring = c.bool("is_recurring") ?? false
    }

    /// The day and (if any) time, in the Mac's time zone.
    public func resolved(calendar: Calendar = .hq) -> Due? {
        if date.count == 10 { return Day(iso: date).map { Due(day: $0) } }
        guard let day = Day(iso: date) else { return nil }
        let clock = date.dropFirst(11).prefix(5)
        if date.hasSuffix("Z") {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = date.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
            guard let instant = iso.date(from: date) else { return nil }
            let parts = calendar.dateComponents([.hour, .minute], from: instant)
            return Due(day: Day(instant, calendar: calendar), time: TimeOfDay(hour: parts.hour!, minute: parts.minute!))
        }
        let pieces = clock.split(separator: ":")
        guard pieces.count == 2, let h = Int(pieces[0]), let m = Int(pieces[1]) else { return Due(day: day) }
        return Due(day: day, time: TimeOfDay(hour: h, minute: m))
    }
}

public struct TodoistTask: Decodable, Sendable, Equatable {
    public var id: String
    public var projectID: String
    public var sectionID: String?
    public var parentID: String?
    public var content: String
    public var description: String
    /// Todoist's API numbers priority the other way round: 4 is the most urgent ("p1").
    public var priority: Int
    public var due: TodoistDue?
    /// "yyyy-MM-dd" from Todoist's `deadline.date`.
    public var deadline: String?
    public var labels: [String]
    public var order: Int
    public var addedAt: String?
    public var completedAt: String?
    public var commentCount: Int

    public init(id: String, projectID: String, sectionID: String? = nil, parentID: String? = nil, content: String,
                description: String = "", priority: Int = 1, due: TodoistDue? = nil, deadline: String? = nil, labels: [String] = [],
                order: Int = 0, addedAt: String? = nil, completedAt: String? = nil, commentCount: Int = 0) {
        self.id = id
        self.projectID = projectID
        self.sectionID = sectionID
        self.parentID = parentID
        self.content = content
        self.description = description
        self.priority = priority
        self.due = due
        self.deadline = deadline
        self.labels = labels
        self.order = order
        self.addedAt = addedAt
        self.completedAt = completedAt
        self.commentCount = commentCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.string("id") ?? c.string("task_id") ?? UUID().uuidString
        projectID = c.string("project_id") ?? ""
        sectionID = c.string("section_id")
        parentID = c.string("parent_id")
        content = c.string("content") ?? ""
        description = c.string("description") ?? ""
        priority = c.int("priority") ?? 1
        due = (try? c.decodeIfPresent(TodoistDue.self, forKey: AnyKey("due"))) ?? nil
        deadline = (try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("deadline")))?.string("date")
        labels = ((try? c.decodeIfPresent([String].self, forKey: AnyKey("labels"))) ?? nil) ?? []
        order = c.int("child_order") ?? c.int("order") ?? 0
        addedAt = c.string("added_at") ?? c.string("created_at")
        completedAt = c.string("completed_at")
        commentCount = c.int("note_count") ?? c.int("comment_count") ?? 0
    }
}

public struct TodoistComment: Decodable, Sendable, Equatable {
    public var content: String
    public var postedAt: String?

    public init(content: String, postedAt: String? = nil) {
        self.content = content
        self.postedAt = postedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        content = c.string("content") ?? ""
        postedAt = c.string("posted_at")
    }
}

struct TodoistPage<T: Decodable>: Decodable {
    var items: [T]
    var nextCursor: String?

    init(from decoder: Decoder) throws {
        if let plain = try? decoder.singleValueContainer().decode([T].self) {
            items = plain
            nextCursor = nil
            return
        }
        let c = try decoder.container(keyedBy: AnyKey.self)
        items = try c.decodeIfPresent([T].self, forKey: AnyKey("results"))
            ?? c.decodeIfPresent([T].self, forKey: AnyKey("items")) ?? []
        nextCursor = c.string("next_cursor")
    }
}

/// Everything read from a Todoist account.
public struct TodoistSnapshot: Sendable, Equatable {
    public var projects: [TodoistProject]
    public var sections: [TodoistSection]
    public var tasks: [TodoistTask]
    public var completed: [TodoistTask]
    /// Todoist task id -> comments.
    public var comments: [String: [TodoistComment]]
    /// Things that could not be read (e.g. completed history), shown in the import summary.
    public var notes: [String]

    public init(projects: [TodoistProject] = [], sections: [TodoistSection] = [], tasks: [TodoistTask] = [],
                completed: [TodoistTask] = [], comments: [String: [TodoistComment]] = [:], notes: [String] = []) {
        self.projects = projects
        self.sections = sections
        self.tasks = tasks
        self.completed = completed
        self.comments = comments
        self.notes = notes
    }
}

// MARK: - Reading from Todoist

public enum TodoistError: LocalizedError, Equatable {
    case badToken
    case http(Int)
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .badToken: return "Todoist didn't accept that token. Copy it again from Todoist → Settings → Integrations → Developer."
        case .http(let code): return "Todoist answered with an error (\(code)). Try again in a minute."
        case .network(let message): return "Couldn't reach Todoist: \(message)"
        }
    }
}

public struct TodoistClient: Sendable {
    public var token: String
    public var baseURL: URL

    public init(token: String, baseURL: URL = URL(string: "https://api.todoist.com/api/v1/")!) {
        self.token = token
        self.baseURL = baseURL
    }

    func get(_ path: String, _ query: [URLQueryItem]) async throws -> Data {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30
        let result: (Data, URLResponse) = try await withCheckedThrowingContinuation { continuation in
            URLSession.shared.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: TodoistError.network(error.localizedDescription))
                } else {
                    continuation.resume(returning: (data ?? Data(), response!))
                }
            }.resume()
        }
        let status = (result.1 as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw TodoistError.badToken }
        guard (200..<300).contains(status) else { throw TodoistError.http(status) }
        return result.0
    }

    func all<T: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> [T] {
        var items: [T] = []
        var cursor: String?
        repeat {
            var q = query + [URLQueryItem(name: "limit", value: "200")]
            if let cursor { q.append(URLQueryItem(name: "cursor", value: cursor)) }
            let page = try JSONDecoder().decode(TodoistPage<T>.self, from: try await get(path, q))
            items += page.items
            cursor = page.nextCursor
        } while cursor != nil
        return items
    }

    /// Reads projects, sections, open tasks, their comments and the last year of completed tasks.
    public func fetchEverything(now: Date = Date(), progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> TodoistSnapshot {
        var snapshot = TodoistSnapshot()
        progress("Reading projects…")
        snapshot.projects = try await all("projects")
        progress("Reading sections…")
        snapshot.sections = try await all("sections")
        progress("Reading tasks…")
        snapshot.tasks = try await all("tasks")

        let withComments = snapshot.tasks.filter { $0.commentCount > 0 }
        for (n, task) in withComments.enumerated() {
            progress("Reading comments (\(n + 1) of \(withComments.count))…")
            if let comments: [TodoistComment] = try? await all("comments", [URLQueryItem(name: "task_id", value: task.id)]) {
                snapshot.comments[task.id] = comments
            }
        }

        progress("Reading completed tasks…")
        let iso = ISO8601DateFormatter()
        var until = now
        for _ in 0..<4 {  // Todoist allows 3 months per request: read the last 12 months.
            let since = until.addingTimeInterval(-89 * 24 * 3600)
            do {
                let done: [TodoistTask] = try await all("tasks/completed/by_completion_date", [
                    URLQueryItem(name: "since", value: iso.string(from: since)),
                    URLQueryItem(name: "until", value: iso.string(from: until)),
                ])
                snapshot.completed += done
            } catch {
                snapshot.notes.append("Completed tasks could not be read, so the Completed list starts empty.")
                break
            }
            until = since
        }
        return snapshot
    }
}

// MARK: - Mapping into HQ

public enum ImportTarget: Hashable, Sendable {
    case world(UUID)
    case inbox
    case skip
}

public struct TodoistImportPlan: Sendable {
    /// A top-level Todoist project (its sub-projects come along with it).
    public struct Root: Identifiable, Sendable {
        public var id: String
        public var name: String
        public var isInbox: Bool
        public var taskCount: Int
        public var subprojectCount: Int
        public var suggested: ImportTarget
    }

    public var roots: [Root]
    public var taskCount: Int
    public var sectionCount: Int
    public var completedCount: Int
    public var commentCount: Int
    public var notes: [String]
}

public struct TodoistImportSummary: Sendable, Equatable {
    public var projectsAdded = 0
    public var sectionsAdded = 0
    public var tasksAdded = 0
    public var tasksAlreadyThere = 0
    public var completedAdded = 0
    public var warnings: [String] = []
    public init() {}
}

public enum TodoistImporter {
    static func rootID(of projectID: String, in projects: [String: TodoistProject]) -> String {
        var current = projectID
        var guardCount = 0
        while let parent = projects[current]?.parentID, projects[parent] != nil, guardCount < 20 {
            current = parent
            guardCount += 1
        }
        return current
    }

    public static func plan(_ snapshot: TodoistSnapshot, worlds: [World]) -> TodoistImportPlan {
        let byID = Dictionary(snapshot.projects.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var taskCounts: [String: Int] = [:]
        for task in snapshot.tasks { taskCounts[rootID(of: task.projectID, in: byID), default: 0] += 1 }
        var subCounts: [String: Int] = [:]
        for project in snapshot.projects where project.parentID != nil {
            subCounts[rootID(of: project.id, in: byID), default: 0] += 1
        }
        let roots = snapshot.projects
            .filter { $0.parentID == nil || byID[$0.parentID!] == nil }
            .sorted { ($0.isInbox ? 0 : 1, $0.order) < ($1.isInbox ? 0 : 1, $1.order) }
            .map { project in
                TodoistImportPlan.Root(id: project.id, name: project.name, isInbox: project.isInbox,
                                       taskCount: taskCounts[project.id] ?? 0,
                                       subprojectCount: subCounts[project.id] ?? 0,
                                       suggested: project.isInbox ? .inbox : guess(project.name, worlds: worlds))
            }
        return TodoistImportPlan(roots: roots, taskCount: snapshot.tasks.count, sectionCount: snapshot.sections.count,
                                 completedCount: snapshot.completed.count,
                                 commentCount: snapshot.comments.values.reduce(0) { $0 + $1.count },
                                 notes: snapshot.notes)
    }

    /// Suggests a world from words in the project's name; Inbox when nothing fits.
    public static func guess(_ name: String, worlds: [World]) -> ImportTarget {
        let text = " " + name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }.reduce("") { $0 + String($1) } + " "
        func world(_ prefix: String) -> UUID? {
            worlds.first { HQData.normalized($0.name).hasPrefix(prefix) }?.id
        }
        let rules: [(String, [String])] = [
            ("chase", ["chase"]),
            ("client", ["client", "clients", "ugc", "content os", "contentos", "lead", "leads", "agency", "freelance", "mindful"]),
            ("content", ["content", "brand", "instagram", "insta", "ig", "reel", "reels", "carousel", "carousels",
                         "threads", "youtube", "tiktok", "posting", "social", "creator"]),
            ("finance", ["finance", "money", "bill", "bills", "admin", "home", "personal", "errands", "health",
                         "budget", "tax", "taxes", "shopping", "household", "life admin"]),
            ("lifeplanning", ["goal", "goals", "career", "plan", "planning", "habit", "habits", "learning",
                              "growth", "someday", "vision", "dreams"]),
        ]
        for (prefix, words) in rules where words.contains(where: { text.contains(" \($0) ") }) {
            if let id = world(prefix) { return .world(id) }
        }
        return .inbox
    }

    static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = text.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return iso.date(from: text)
    }

    /// Adds the snapshot to `data`. Anything imported before (same Todoist id) is left as it is, so it is safe to run twice.
    @discardableResult
    public static func apply(_ snapshot: TodoistSnapshot, targets: [String: ImportTarget], into data: inout HQData,
                             today: Day, now: Date = Date()) -> TodoistImportSummary {
        var summary = TodoistImportSummary()
        summary.warnings = snapshot.notes
        let byID = Dictionary(snapshot.projects.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        func target(of projectID: String) -> ImportTarget {
            let root = rootID(of: projectID, in: byID)
            return targets[root] ?? (byID[root]?.isInbox == true ? .inbox : .skip)
        }
        func fullName(_ project: TodoistProject) -> String {
            var names = [project.name]
            var current = project
            var guardCount = 0
            while let parent = current.parentID.flatMap({ byID[$0] }), guardCount < 20 {
                names.insert(parent.name, at: 0)
                current = parent
                guardCount += 1
            }
            return names.joined(separator: " / ")
        }

        // Projects
        var placements: [String: Placement] = [:]
        var inboxLabel: [String: String] = [:]
        let ordered = snapshot.projects.sorted { (fullName($0), $0.order) < (fullName($1), $1.order) }
        for project in ordered {
            switch target(of: project.id) {
            case .skip:
                continue
            case .inbox:
                placements[project.id] = .inbox
                if !project.isInbox { inboxLabel[project.id] = HQData.normalized(project.name) }
            case .world(let worldID):
                if let existing = data.projects.first(where: { $0.todoistID == project.id }) {
                    placements[project.id] = Placement(worldID: existing.worldID, projectID: existing.id)
                } else {
                    let order = (data.projects(in: worldID).map(\.order).max() ?? -1) + 1
                    let new = Project(worldID: worldID, name: fullName(project), order: order, todoistID: project.id)
                    data.projects.append(new)
                    summary.projectsAdded += 1
                    placements[project.id] = Placement(worldID: worldID, projectID: new.id)
                }
            }
        }

        // Sections
        var sectionIDs: [String: UUID] = [:]
        for section in snapshot.sections.sorted(by: { $0.order < $1.order }) {
            guard let projectID = placements[section.projectID]?.projectID else { continue }
            if let existing = data.sections.first(where: { $0.todoistID == section.id }) {
                sectionIDs[section.id] = existing.id
                continue
            }
            let new = ProjectSection(projectID: projectID, name: section.name, order: section.order, todoistID: section.id)
            data.sections.append(new)
            sectionIDs[section.id] = new.id
            summary.sectionsAdded += 1
        }

        // Tasks: parents before subtasks. Deeper levels hang off the top-level task.
        let tasksByID = Dictionary(snapshot.tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func topAncestor(_ task: TodoistTask) -> String? {
            var current = task
            var guardCount = 0
            while let parent = current.parentID.flatMap({ tasksByID[$0] }), guardCount < 20 {
                current = parent
                guardCount += 1
            }
            return current.id == task.id ? nil : current.id
        }
        func depth(_ task: TodoistTask) -> Int { topAncestor(task) == nil ? 0 : 1 }

        var taskIDs: [String: UUID] = [:]
        for existing in data.tasks { if let tid = existing.todoistID { taskIDs[tid] = existing.id } }
        let parser = QuickAddParser(today: today)

        for task in snapshot.tasks.sorted(by: { (depth($0), $0.order) < (depth($1), $1.order) }) {
            guard let placement = placements[task.projectID] else { continue }
            if taskIDs[task.id] != nil {
                summary.tasksAlreadyThere += 1
                continue
            }
            var item = TaskItem(title: task.content, notes: task.description, worldID: placement.worldID,
                                projectID: placement.projectID,
                                sectionID: task.sectionID.flatMap { sectionIDs[$0] },
                                priority: min(4, max(1, 5 - task.priority)), labels: task.labels, order: task.order,
                                createdAt: date(task.addedAt) ?? now, todoistID: task.id)
            item.deadline = task.deadline.flatMap { Day(iso: String($0.prefix(10))) }
            if let label = inboxLabel[task.projectID], !item.labels.contains(label) { item.labels.append(label) }
            if let parent = topAncestor(task) {
                guard let parentID = taskIDs[parent] else { continue }
                item.parentID = parentID
            }
            if let due = task.due {
                item.due = due.resolved()
                if due.isRecurring, let words = due.string {
                    item.recurrenceText = words
                    if let rule = parser.parse(words).recurrence, let day = item.due?.day {
                        item.recurrence = rule.anchored(to: day)
                    } else {
                        summary.warnings.append("Couldn't read the repeat rule “\(words)” on “\(task.content)”. It was imported with its next date only.")
                    }
                }
            }
            item.comments = (snapshot.comments[task.id] ?? []).map {
                Comment(text: $0.content, date: date($0.postedAt) ?? now)
            }
            data.tasks.append(item)
            taskIDs[task.id] = item.id
            summary.tasksAdded += 1
        }

        // Completed history
        let seen = Set(data.completions.map { "\($0.title)|\($0.completedAt.timeIntervalSince1970)" })
        for task in snapshot.completed {
            guard let doneAt = date(task.completedAt) else { continue }
            let key = "\(task.content)|\(doneAt.timeIntervalSince1970)"
            if seen.contains(key) { continue }
            let placement = placements[task.projectID] ?? .inbox
            data.completions.append(CompletionRecord(taskID: nil, title: task.content, worldID: placement.worldID,
                                                     projectID: placement.projectID, completedAt: doneAt))
            summary.completedAdded += 1
        }
        return summary
    }
}
