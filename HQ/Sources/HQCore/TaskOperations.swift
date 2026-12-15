import Foundation

/// Where a task sits: Inbox (all nil), a world, a project, or a project's section.
public struct Placement: Hashable, Sendable {
    public var worldID: UUID?
    public var projectID: UUID?
    public var sectionID: UUID?

    public init(worldID: UUID? = nil, projectID: UUID? = nil, sectionID: UUID? = nil) {
        self.worldID = worldID
        self.projectID = projectID
        self.sectionID = sectionID
    }

    public static let inbox = Placement()
}

/// The result of reading "#Chase/Deals" against the worlds and projects that exist.
public struct ResolvedPlacement: Equatable, Sendable {
    public var placement: Placement
    /// A project that does not exist yet and will be created in the world: ("Chase" world, "Deals").
    public var newProjectName: String?
    /// The path could not be matched to anything.
    public var unmatched: Bool
}

extension HQData {
    // MARK: Lookups

    public func world(_ id: UUID?) -> World? { id.flatMap { id in worlds.first { $0.id == id } } }
    public func project(_ id: UUID?) -> Project? { id.flatMap { id in projects.first { $0.id == id } } }
    public func section(_ id: UUID?) -> ProjectSection? { id.flatMap { id in sections.first { $0.id == id } } }
    public func task(_ id: UUID?) -> TaskItem? { id.flatMap { id in tasks.first { $0.id == id } } }

    public var orderedWorlds: [World] { worlds.sorted { $0.order < $1.order } }

    public func projects(in worldID: UUID) -> [Project] {
        projects.filter { $0.worldID == worldID }.sorted { ($0.order, $0.name) < ($1.order, $1.name) }
    }

    public func sections(in projectID: UUID) -> [ProjectSection] {
        sections.filter { $0.projectID == projectID }.sorted { $0.order < $1.order }
    }

    /// "Chase › Deals › To pitch"
    public func placementLabel(_ placement: Placement) -> String {
        guard let world = world(placement.worldID) else { return "Inbox" }
        var parts = [world.name]
        if let project = project(placement.projectID) { parts.append(project.name) }
        if let section = section(placement.sectionID) { parts.append(section.name) }
        return parts.joined(separator: " › ")
    }

    public func placement(of task: TaskItem) -> Placement {
        Placement(worldID: task.worldID, projectID: task.projectID, sectionID: task.sectionID)
    }

    // MARK: Queries (open, top-level tasks unless stated)

    static func sortKey(_ t: TaskItem) -> (Int, Int, Int, Int) {
        (t.due.map { $0.day.year * 10000 + $0.day.month * 100 + $0.day.day } ?? Int.max,
         t.due?.time?.minutes ?? 24 * 60, t.priority, t.order)
    }

    static func sorted(_ items: [TaskItem]) -> [TaskItem] {
        items.sorted { sortKey($0) < sortKey($1) }
    }

    public var openTasks: [TaskItem] { tasks.filter { !$0.isCompleted && $0.parentID == nil } }

    public func overdue(today: Day) -> [TaskItem] {
        HQData.sorted(openTasks.filter { $0.isOverdue(today: today) })
    }

    public func due(on day: Day) -> [TaskItem] {
        HQData.sorted(openTasks.filter { $0.due?.day == day })
    }

    /// Open tasks whose deadline is within `days` from today (or already passed), soonest first.
    public func deadlines(today: Day, within days: Int) -> [TaskItem] {
        tasks.filter { task in
            guard !task.isCompleted, let left = task.daysToDeadline(today: today) else { return false }
            return left <= days
        }
        .sorted { ($0.deadline!, $0.priority, $0.order) < ($1.deadline!, $1.priority, $1.order) }
    }

    /// Open tasks with a deadline on `day`.
    public func deadlines(on day: Day) -> [TaskItem] {
        tasks.filter { !$0.isCompleted && $0.deadline == day }.sorted { ($0.priority, $0.order) < ($1.priority, $1.order) }
    }

    public func pinned(today: Day) -> [TaskItem] {
        HQData.sorted(tasks.filter { !$0.isCompleted && $0.pinnedOn == today })
    }

    public var inbox: [TaskItem] {
        HQData.sorted(openTasks.filter { $0.worldID == nil })
    }

    /// Tasks in the world itself, not in any of its projects.
    public func looseTasks(in worldID: UUID) -> [TaskItem] {
        HQData.sorted(openTasks.filter { $0.worldID == worldID && $0.projectID == nil })
    }

    public func tasks(inProject projectID: UUID, section sectionID: UUID?) -> [TaskItem] {
        openTasks.filter { $0.projectID == projectID && $0.sectionID == sectionID }
            .sorted { ($0.order, HQData.sortKey($0).0) < ($1.order, HQData.sortKey($1).0) }
    }

    public func openCount(inWorld worldID: UUID) -> Int {
        openTasks.filter { $0.worldID == worldID }.count
    }

    public func openCount(inProject projectID: UUID) -> Int {
        openTasks.filter { $0.projectID == projectID }.count
    }

    public func subtasks(of taskID: UUID) -> [TaskItem] {
        tasks.filter { $0.parentID == taskID }.sorted { $0.order < $1.order }
    }

    public func completions(on day: Day, calendar: Calendar = .hq) -> [CompletionRecord] {
        completions.filter { Day($0.completedAt, calendar: calendar) == day }.sorted { $0.completedAt > $1.completedAt }
    }

    /// Consecutive days, up to today, with at least one task done. Today counts only once something is done.
    public func streak(today: Day, calendar: Calendar = .hq) -> Int {
        let days = Set(completions.map { Day($0.completedAt, calendar: calendar) })
        var day = days.contains(today) ? today : today.adding(days: -1)
        var count = 0
        while days.contains(day) {
            count += 1
            day = day.adding(days: -1)
        }
        return count
    }

    // MARK: Placement from "#path"

    static func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Matches "#Chase", "#Deals", "#Chase/Deals", "#Deals/To pitch" or "#Chase/Deals/To pitch".
    /// Names are compared without spaces, punctuation or case, and a unique prefix is enough ("#client" finds Client Work).
    public func resolve(path: [String]) -> ResolvedPlacement {
        guard !path.isEmpty else { return ResolvedPlacement(placement: .inbox, newProjectName: nil, unmatched: false) }
        let keys = path.map(HQData.normalized)

        func match<T>(_ items: [T], _ name: (T) -> String, _ key: String) -> T? {
            if let exact = items.first(where: { HQData.normalized(name($0)) == key }) { return exact }
            let prefixed = items.filter { HQData.normalized(name($0)).hasPrefix(key) }
            return prefixed.count == 1 ? prefixed[0] : nil
        }

        if let world = match(worlds, { $0.name }, keys[0]) {
            guard keys.count > 1 else {
                return ResolvedPlacement(placement: Placement(worldID: world.id), newProjectName: nil, unmatched: false)
            }
            if let project = match(projects(in: world.id), { $0.name }, keys[1]) {
                var placement = Placement(worldID: world.id, projectID: project.id)
                if keys.count > 2, let section = match(sections(in: project.id), { $0.name }, keys[2]) {
                    placement.sectionID = section.id
                }
                return ResolvedPlacement(placement: placement, newProjectName: nil, unmatched: false)
            }
            return ResolvedPlacement(placement: Placement(worldID: world.id), newProjectName: path[1], unmatched: false)
        }
        if let project = match(projects, { $0.name }, keys[0]) {
            var placement = Placement(worldID: project.worldID, projectID: project.id)
            if keys.count > 1, let section = match(sections(in: project.id), { $0.name }, keys[1]) {
                placement.sectionID = section.id
            }
            return ResolvedPlacement(placement: placement, newProjectName: nil, unmatched: false)
        }
        return ResolvedPlacement(placement: .inbox, newProjectName: nil, unmatched: true)
    }

    // MARK: Changes

    /// Adds a task from quick add. `fallback` is where it goes when no #project was typed.
    @discardableResult
    public mutating func addTask(_ parsed: ParsedTask, fallback: Placement = .inbox, now: Date = Date()) -> TaskItem {
        var placement = fallback
        if !parsed.projectPath.isEmpty {
            let resolved = resolve(path: parsed.projectPath)
            placement = resolved.placement
            if let name = resolved.newProjectName, let worldID = placement.worldID {
                placement.projectID = addProject(name: name, worldID: worldID).id
            }
        }
        let task = TaskItem(title: parsed.title.isEmpty ? "Untitled" : parsed.title,
                            worldID: placement.worldID, projectID: placement.projectID, sectionID: placement.sectionID,
                            priority: parsed.priority ?? 4, due: parsed.due, deadline: parsed.deadline,
                            reminders: parsed.reminders, recurrence: parsed.recurrence,
                            recurrenceText: parsed.recurrenceText, labels: parsed.labels,
                            order: nextOrder(in: placement), createdAt: now)
        tasks.append(task)
        return task
    }

    @discardableResult
    public mutating func addSubtask(title: String, to parentID: UUID, now: Date = Date()) -> TaskItem? {
        guard let parent = task(parentID) else { return nil }
        let order = (subtasks(of: parentID).map(\.order).max() ?? -1) + 1
        let sub = TaskItem(title: title, worldID: parent.worldID, projectID: parent.projectID,
                           sectionID: parent.sectionID, parentID: parentID, order: order, createdAt: now)
        tasks.append(sub)
        return sub
    }

    func nextOrder(in placement: Placement) -> Int {
        (tasks.filter { $0.worldID == placement.worldID && $0.projectID == placement.projectID
            && $0.sectionID == placement.sectionID }.map(\.order).max() ?? -1) + 1
    }

    public mutating func update(_ task: TaskItem) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        let old = tasks[index]
        var task = task
        if let rule = task.recurrence, let due = task.due, rule != old.recurrence || due != old.due {
            task.recurrence = rule.anchored(to: due.day)
        }
        tasks[index] = task
        // Subtasks follow their parent when it moves.
        if old.worldID != task.worldID || old.projectID != task.projectID || old.sectionID != task.sectionID {
            for i in tasks.indices where tasks[i].parentID == task.id {
                tasks[i].worldID = task.worldID
                tasks[i].projectID = task.projectID
                tasks[i].sectionID = task.sectionID
            }
        }
    }

    /// Ticks a task off. A repeating task moves to its next date instead and a completion is recorded.
    public mutating func complete(_ id: UUID, today: Day, now: Date = Date()) {
        guard let index = tasks.firstIndex(where: { $0.id == id }), !tasks[index].isCompleted else { return }
        let task = tasks[index]
        completions.append(CompletionRecord(taskID: task.id, title: task.title, worldID: task.worldID,
                                            projectID: task.projectID, completedAt: now))
        if let rule = task.recurrence, let due = task.due {
            let next = rule.nextDue(from: due.day, completedOn: today)
            let shift = due.day.days(to: next)
            tasks[index].due = Due(day: next, time: due.time)
            // The deadline and any fixed-time reminders move along with it.
            tasks[index].deadline = task.deadline?.adding(days: shift)
            tasks[index].reminders = task.reminders.map { reminder in
                var reminder = reminder
                if let at = reminder.at { reminder.at = Due(day: at.day.adding(days: shift), time: at.time) }
                return reminder
            }
            tasks[index].pinnedOn = nil
            // Subtasks of a repeating task start fresh each time.
            for i in tasks.indices where tasks[i].parentID == id { tasks[i].completedAt = nil }
            return
        }
        tasks[index].completedAt = now
        for i in tasks.indices where tasks[i].parentID == id && tasks[i].completedAt == nil {
            tasks[i].completedAt = now
        }
    }

    /// Undoes a completion of a one-off task (and removes its latest completion record).
    public mutating func uncomplete(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }), let done = tasks[index].completedAt else { return }
        tasks[index].completedAt = nil
        if let record = completions.lastIndex(where: { $0.taskID == id && $0.completedAt == done }) {
            completions.remove(at: record)
        }
    }

    /// Moves a task to another day, keeping its time. nil removes the date (and any repeat rule).
    public mutating func reschedule(_ id: UUID, to day: Day?) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        guard let day else {
            tasks[index].due = nil
            tasks[index].recurrence = nil
            tasks[index].recurrenceText = nil
            return
        }
        tasks[index].due = Due(day: day, time: tasks[index].due?.time)
    }

    public mutating func setDeadline(_ id: UUID, to day: Day?) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].deadline = day
    }

    public mutating func addReminder(_ reminder: TaskReminder, to id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        guard !tasks[index].reminders.contains(where: { $0.minutesBefore == reminder.minutesBefore && $0.at == reminder.at })
        else { return }
        tasks[index].reminders.append(reminder)
    }

    public mutating func removeReminder(_ reminderID: UUID, from id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].reminders.removeAll { $0.id == reminderID }
    }

    /// Moves every overdue task to `day`.
    public mutating func rescheduleOverdue(to day: Day, today: Day) {
        for task in overdue(today: today) { reschedule(task.id, to: day) }
    }

    public mutating func move(_ id: UUID, to placement: Placement) {
        guard var task = task(id) else { return }
        task.worldID = placement.worldID
        task.projectID = placement.projectID
        task.sectionID = placement.sectionID
        task.order = nextOrder(in: placement)
        update(task)
    }

    public mutating func setPriority(_ id: UUID, _ priority: Int) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].priority = min(4, max(1, priority))
    }

    /// Pins or unpins a task as one of today's top 3. Returns false when three are already pinned.
    @discardableResult
    public mutating func togglePin(_ id: UUID, today: Day) -> Bool {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return false }
        if tasks[index].pinnedOn == today {
            tasks[index].pinnedOn = nil
            return true
        }
        guard pinned(today: today).count < 3 else { return false }
        tasks[index].pinnedOn = today
        return true
    }

    public mutating func delete(_ id: UUID) {
        let doomed = Set([id] + tasks.filter { $0.parentID == id }.map(\.id))
        tasks.removeAll { doomed.contains($0.id) }
    }

    public mutating func addComment(_ text: String, to id: UUID, now: Date = Date()) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].comments.append(Comment(text: text, date: now))
    }

    // MARK: Projects and sections

    @discardableResult
    public mutating func addProject(name: String, worldID: UUID) -> Project {
        let order = (projects(in: worldID).map(\.order).max() ?? -1) + 1
        let project = Project(worldID: worldID, name: name, order: order)
        projects.append(project)
        return project
    }

    public mutating func renameProject(_ id: UUID, to name: String) {
        guard let index = projects.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        projects[index].name = name
    }

    public mutating func setViewStyle(_ style: ProjectViewStyle, for id: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].viewStyle = style
    }

    /// Deletes a project; its tasks stay in the world.
    public mutating func deleteProject(_ id: UUID) {
        for i in tasks.indices where tasks[i].projectID == id {
            tasks[i].projectID = nil
            tasks[i].sectionID = nil
        }
        sections.removeAll { $0.projectID == id }
        projects.removeAll { $0.id == id }
    }

    @discardableResult
    public mutating func addSection(name: String, projectID: UUID) -> ProjectSection {
        let order = (sections(in: projectID).map(\.order).max() ?? -1) + 1
        let section = ProjectSection(projectID: projectID, name: name, order: order)
        sections.append(section)
        return section
    }

    public mutating func renameSection(_ id: UUID, to name: String) {
        guard let index = sections.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        sections[index].name = name
    }

    /// Deletes a section; its tasks stay in the project.
    public mutating func deleteSection(_ id: UUID) {
        for i in tasks.indices where tasks[i].sectionID == id { tasks[i].sectionID = nil }
        sections.removeAll { $0.id == id }
    }
}
