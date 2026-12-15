import Foundation

/// One area of life with its own colour and icon, e.g. Chase or Client Work.
public struct World: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var name: String
    /// "#RRGGBB"
    public var color: String
    /// SF Symbol name.
    public var symbol: String
    public var order: Int

    public init(id: UUID = UUID(), name: String, color: String, symbol: String, order: Int) {
        self.id = id
        self.name = name
        self.color = color
        self.symbol = symbol
        self.order = order
    }
}

public enum ProjectViewStyle: String, Codable, Sendable, CaseIterable {
    case list, board
}

public struct Project: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var worldID: UUID
    public var name: String
    public var order: Int
    public var viewStyle: ProjectViewStyle
    public var todoistID: String?

    public init(id: UUID = UUID(), worldID: UUID, name: String, order: Int = 0,
                viewStyle: ProjectViewStyle = .list, todoistID: String? = nil) {
        self.id = id
        self.worldID = worldID
        self.name = name
        self.order = order
        self.viewStyle = viewStyle
        self.todoistID = todoistID
    }
}

/// A section inside a project; on the board each section is a column.
public struct ProjectSection: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var projectID: UUID
    public var name: String
    public var order: Int
    public var todoistID: String?

    public init(id: UUID = UUID(), projectID: UUID, name: String, order: Int = 0, todoistID: String? = nil) {
        self.id = id
        self.projectID = projectID
        self.name = name
        self.order = order
        self.todoistID = todoistID
    }
}

public struct Comment: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var text: String
    public var date: Date

    public init(id: UUID = UUID(), text: String, date: Date = Date()) {
        self.id = id
        self.text = text
        self.date = date
    }
}

/// A nudge before (or at a set time ahead of) a task. Either `minutesBefore` its due time,
/// or a fixed `at` moment. Tasks with no time count as due at 9am for this.
public struct TaskReminder: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var minutesBefore: Int?
    public var at: Due?

    public init(id: UUID = UUID(), minutesBefore: Int) {
        self.id = id
        self.minutesBefore = max(0, minutesBefore)
        self.at = nil
    }

    public init(id: UUID = UUID(), at: Due) {
        self.id = id
        self.minutesBefore = nil
        self.at = at
    }

    public static let defaultHour = TimeOfDay(hour: 9)

    /// When it goes off for `task`, or nil if it can't (relative reminder on an undated task).
    public func fireDate(for task: TaskItem) -> Date? {
        if let at {
            return Due(day: at.day, time: at.time ?? Self.defaultHour).date()
        }
        guard let minutesBefore, let due = task.due else { return nil }
        let start = Due(day: due.day, time: due.time ?? Self.defaultHour).date()
        return start.addingTimeInterval(-Double(minutesBefore) * 60)
    }

    /// "30 min before", "1 hr before", "At due time", "Fri 9am".
    public func label(today: Day) -> String {
        if let at {
            return Due(day: at.day, time: at.time ?? Self.defaultHour).label(today: today)
        }
        return Self.offsetLabel(minutesBefore ?? 0)
    }

    public static func offsetLabel(_ minutes: Int) -> String {
        if minutes == 0 { return "At due time" }
        if minutes % 1440 == 0 { let d = minutes / 1440; return d == 1 ? "1 day before" : "\(d) days before" }
        if minutes % 60 == 0 { let h = minutes / 60; return h == 1 ? "1 hr before" : "\(h) hrs before" }
        return "\(minutes) min before"
    }
}

public struct TaskItem: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var title: String
    public var notes: String
    /// nil = Inbox.
    public var worldID: UUID?
    public var projectID: UUID?
    public var sectionID: UUID?
    /// Set for subtasks.
    public var parentID: UUID?
    /// 1 (most urgent, "p1") ... 4 (none).
    public var priority: Int
    public var due: Due?
    /// The day it truly has to be done by. Separate from `due` (when you plan to do it).
    public var deadline: Day?
    public var reminders: [TaskReminder]
    public var recurrence: RecurrenceRule?
    /// The words the repeat rule was typed as, e.g. "every 2nd monday". Kept even if they couldn't be understood.
    public var recurrenceText: String?
    public var labels: [String]
    public var order: Int
    public var createdAt: Date
    public var completedAt: Date?
    /// Pinned as one of the day's top 3.
    public var pinnedOn: Day?
    public var comments: [Comment]
    public var todoistID: String?

    public init(id: UUID = UUID(), title: String, notes: String = "", worldID: UUID? = nil, projectID: UUID? = nil,
                sectionID: UUID? = nil, parentID: UUID? = nil, priority: Int = 4, due: Due? = nil,
                deadline: Day? = nil, reminders: [TaskReminder] = [],
                recurrence: RecurrenceRule? = nil, recurrenceText: String? = nil, labels: [String] = [],
                order: Int = 0, createdAt: Date = Date(), completedAt: Date? = nil, pinnedOn: Day? = nil,
                comments: [Comment] = [], todoistID: String? = nil) {
        self.id = id
        self.title = title
        self.notes = notes
        self.worldID = worldID
        self.projectID = projectID
        self.sectionID = sectionID
        self.parentID = parentID
        self.priority = priority
        self.due = due
        self.deadline = deadline
        self.reminders = reminders
        self.recurrence = recurrence
        self.recurrenceText = recurrenceText
        self.labels = labels
        self.order = order
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.pinnedOn = pinnedOn
        self.comments = comments
        self.todoistID = todoistID
    }

    enum CodingKeys: String, CodingKey {
        case id, title, notes, worldID, projectID, sectionID, parentID, priority, due, deadline, reminders
        case recurrence, recurrenceText, labels, order, createdAt, completedAt, pinnedOn, comments, todoistID
    }

    /// Reads files saved before newer fields existed.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        worldID = try c.decodeIfPresent(UUID.self, forKey: .worldID)
        projectID = try c.decodeIfPresent(UUID.self, forKey: .projectID)
        sectionID = try c.decodeIfPresent(UUID.self, forKey: .sectionID)
        parentID = try c.decodeIfPresent(UUID.self, forKey: .parentID)
        priority = try c.decodeIfPresent(Int.self, forKey: .priority) ?? 4
        due = try c.decodeIfPresent(Due.self, forKey: .due)
        deadline = try c.decodeIfPresent(Day.self, forKey: .deadline)
        reminders = try c.decodeIfPresent([TaskReminder].self, forKey: .reminders) ?? []
        recurrence = try c.decodeIfPresent(RecurrenceRule.self, forKey: .recurrence)
        recurrenceText = try c.decodeIfPresent(String.self, forKey: .recurrenceText)
        labels = try c.decodeIfPresent([String].self, forKey: .labels) ?? []
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        pinnedOn = try c.decodeIfPresent(Day.self, forKey: .pinnedOn)
        comments = try c.decodeIfPresent([Comment].self, forKey: .comments) ?? []
        todoistID = try c.decodeIfPresent(String.self, forKey: .todoistID)
    }

    public var isCompleted: Bool { completedAt != nil }

    /// Days until the deadline (negative once it has passed), nil without one.
    public func daysToDeadline(today: Day) -> Int? {
        guard let deadline else { return nil }
        return today.days(to: deadline)
    }

    public func isOverdue(today: Day) -> Bool {
        guard let due, !isCompleted else { return false }
        return due.day < today
    }
}

/// A record that a task was done, kept for the Completed view (one per occurrence of a repeating task).
public struct CompletionRecord: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var taskID: UUID?
    public var title: String
    public var worldID: UUID?
    public var projectID: UUID?
    public var completedAt: Date

    public init(id: UUID = UUID(), taskID: UUID?, title: String, worldID: UUID?, projectID: UUID?, completedAt: Date) {
        self.id = id
        self.taskID = taskID
        self.title = title
        self.worldID = worldID
        self.projectID = projectID
        self.completedAt = completedAt
    }
}

/// Everything HQ stores, saved as one JSON file.
public struct HQData: Sendable, Codable, Equatable {
    public var version: Int
    public var worlds: [World]
    public var projects: [Project]
    public var sections: [ProjectSection]
    public var tasks: [TaskItem]
    public var completions: [CompletionRecord]

    public init(version: Int = 1, worlds: [World] = [], projects: [Project] = [], sections: [ProjectSection] = [],
                tasks: [TaskItem] = [], completions: [CompletionRecord] = []) {
        self.version = version
        self.worlds = worlds
        self.projects = projects
        self.sections = sections
        self.tasks = tasks
        self.completions = completions
    }

    /// A fresh store with the five worlds and nothing else.
    public static func seeded() -> HQData {
        HQData(worlds: World.defaults())
    }
}

extension World {
    public static func defaults() -> [World] {
        [
            World(name: "Chase", color: "#E8735A", symbol: "figure.indoor.cycle", order: 0),
            World(name: "Content & Personal Brand", color: "#9B7BEA", symbol: "sparkles", order: 1),
            World(name: "Client Work", color: "#4C9BE8", symbol: "briefcase", order: 2),
            World(name: "Finance & Life Admin", color: "#4DB38A", symbol: "creditcard", order: 3),
            World(name: "Life Planning", color: "#E3A93B", symbol: "mountain.2", order: 4),
        ]
    }
}
