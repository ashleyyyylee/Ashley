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

    public var isCompleted: Bool { completedAt != nil }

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
