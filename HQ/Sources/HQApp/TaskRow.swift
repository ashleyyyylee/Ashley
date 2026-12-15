import SwiftUI
import HQCore

/// The round tick box, outlined in the task's priority colour.
struct CheckCircle: View {
    let priority: Int
    var checked: Bool
    let action: () -> Void
    @State var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(checked ? Color.priority(priority == 4 ? 3 : priority) : Color.priority(priority).opacity(priority < 4 ? 0.1 : 0))
                Circle()
                    .strokeBorder(Color.priority(priority), lineWidth: 1.4)
                if checked || hovering {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(checked ? Color.white : Color.priority(priority))
                }
            }
            .frame(width: 18, height: 18)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Complete")
    }
}

/// Date, repeat, subtasks, labels and where the task lives, in one quiet line.
struct TaskMeta: View {
    @EnvironmentObject var model: AppModel
    let task: TaskItem
    var showPlacement = true
    var showDate = true

    var body: some View {
        let data = model.data
        let subtasks = data.subtasks(of: task.id)
        HStack(spacing: 12) {
            if showDate, let due = task.due {
                let overdue = due.day < model.today
                let isToday = due.day == model.today
                label("calendar", due.label(today: model.today),
                      color: overdue ? .hqRed : isToday ? .hqGreen : .secondary)
            }
            if let left = task.daysToDeadline(today: model.today) {
                label("flag.checkered", Self.deadlineText(left, task.deadline!, today: model.today),
                      color: left < 0 ? .hqRed : left <= 2 ? .hqAmber : .secondary)
                    .help("Deadline")
            }
            if !task.reminders.isEmpty {
                Image(systemName: "bell")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .help(task.reminders.map { $0.label(today: model.today) }.joined(separator: ", "))
            }
            if task.recurrence != nil || task.recurrenceText != nil {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .help(task.recurrence?.summary ?? task.recurrenceText ?? "")
            }
            if !subtasks.isEmpty {
                label("checklist", "\(subtasks.filter(\.isCompleted).count)/\(subtasks.count)", color: .secondary)
            }
            if !task.comments.isEmpty {
                label("text.bubble", "\(task.comments.count)", color: .secondary)
            }
            ForEach(task.labels, id: \.self) { tag in
                Text("@" + tag).font(.hqMeta).foregroundStyle(Color.hqTertiary)
            }
            if showPlacement {
                let place = data.placement(of: task)
                HStack(spacing: 5) {
                    if let world = data.world(place.worldID) {
                        WorldDot(color: world.tint, size: 6)
                    } else {
                        Image(systemName: "tray").font(.system(size: 9.5))
                    }
                    Text(data.placementLabel(place)).font(.hqMeta).lineLimit(1)
                }
                .foregroundStyle(Color.hqTertiary)
            }
        }
    }

    private func label(_ icon: String, _ text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9.5))
            Text(text).font(.hqMeta)
        }
        .foregroundStyle(color)
    }

    /// "Due in 3 days", "Due today", "2 days late", or the date when it's far off.
    static func deadlineText(_ left: Int, _ deadline: Day, today: Day) -> String {
        switch left {
        case ..<(-1): return "\(-left) days late"
        case -1: return "1 day late"
        case 0: return "Due today"
        case 1: return "Due tomorrow"
        case 2...6: return "Due in \(left) days"
        default: return "Due " + Due.dayLabel(deadline, today: today)
        }
    }

    var isEmpty: Bool {
        task.due == nil && task.recurrence == nil && task.labels.isEmpty && task.deadline == nil
            && task.reminders.isEmpty && !showPlacement
    }
}

/// One task in a list.
struct TaskRow: View {
    @EnvironmentObject var model: AppModel
    let task: TaskItem
    var showPlacement = true
    var showDate = true

    @State var hovering = false
    @State var checking = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CheckCircle(priority: task.priority, checked: checking) { tick() }
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .font(.hqBody)
                    .foregroundStyle(checking ? Color.secondary : Color.primary)
                    .strikethrough(checking, color: .secondary)
                    .lineLimit(2)
                TaskMeta(task: task, showPlacement: showPlacement, showDate: showDate)
            }
            Spacer(minLength: 10)
            ZStack(alignment: .trailing) {
                if let time = task.due?.time {
                    Text(time.label)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .opacity(hovering ? 0 : 1)
                }
                TaskActions(task: task)
                    .opacity(hovering ? 1 : 0)
                    .allowsHitTesting(hovering)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(hovering ? Color.hqHover : Color.clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.open(task) }
        .draggable(task.id.uuidString)
        .contextMenu { TaskMenuItems(task: task) }
    }

    private func tick() {
        withAnimation(.easeOut(duration: 0.18)) { checking = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            model.complete(task.id)
            checking = false
        }
    }
}

/// Reschedule, pin and more: shown when the pointer is over a task.
struct TaskActions: View {
    @EnvironmentObject var model: AppModel
    let task: TaskItem
    @State var pickingDate = false
    @State var pickedDate = Date()

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                RescheduleItems(task: task, pickDate: { pickingDate = true })
            } label: {
                Image(systemName: "calendar")
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 24, height: 24)
            .help("Reschedule")
            .popover(isPresented: $pickingDate, arrowEdge: .bottom) {
                DatePopover(date: $pickedDate) { day in
                    model.reschedule(task.id, to: day)
                    pickingDate = false
                }
            }

            Button {
                model.togglePin(task.id)
            } label: {
                Image(systemName: task.pinnedOn == model.today ? "star.fill" : "star")
                    .foregroundStyle(task.pinnedOn == model.today ? Color.hqAmber : Color.secondary)
            }
            .buttonStyle(IconButtonStyle())
            .help("Pin to today's top 3")

            Menu {
                TaskMenuItems(task: task, includeReschedule: false)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 24, height: 24)
        }
        .foregroundStyle(.secondary)
    }
}

struct DatePopover: View {
    @Binding var date: Date
    let onPick: (Day) -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            DatePicker("", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
            Button("Set date") { onPick(Day(date)) }
                .buttonStyle(SoftButtonStyle())
                .keyboardShortcut(.defaultAction)
        }
        .padding(14)
        .frame(width: 260)
    }
}

struct RescheduleItems: View {
    @EnvironmentObject var model: AppModel
    let task: TaskItem
    var pickDate: (() -> Void)?

    var body: some View {
        Button("Today") { model.reschedule(task.id, to: model.today) }
        Button("Tomorrow") { model.reschedule(task.id, to: model.today.adding(days: 1)) }
        Button("This weekend") { model.reschedule(task.id, to: model.thisWeekend) }
        Button("Next week") { model.reschedule(task.id, to: model.nextMonday) }
        if let pickDate {
            Button("Pick a date…", action: pickDate)
        }
        Divider()
        Button("No date") { model.reschedule(task.id, to: nil) }
    }
}

/// Everything you can do to a task, used for right-click and the "…" menu.
struct TaskMenuItems: View {
    @EnvironmentObject var model: AppModel
    let task: TaskItem
    var includeReschedule = true

    var body: some View {
        Button("Open") { model.open(task) }
        Button(task.pinnedOn == model.today ? "Unpin from top 3" : "Pin to top 3") { model.togglePin(task.id) }
        if includeReschedule {
            Menu("Reschedule") { RescheduleItems(task: task) }
        }
        Menu("Priority") {
            ForEach(1...4, id: \.self) { p in
                let name = p == 4 ? "P4 (none)" : "P\(p)"
                Button(task.priority == p ? name + "  ✓" : name) { model.setPriority(task.id, p) }
            }
        }
        Menu("Move to") {
            PlacementMenuItems { model.move(task.id, to: $0) }
        }
        Divider()
        Button("Delete", role: .destructive) { model.delete(task.id) }
    }
}

/// Inbox, then each world with its projects and sections.
struct PlacementMenuItems: View {
    @EnvironmentObject var model: AppModel
    let onPick: (Placement) -> Void

    var body: some View {
        let data = model.data
        Button("Inbox") { onPick(.inbox) }
        Divider()
        ForEach(data.orderedWorlds) { world in
            Menu(world.name) {
                Button("\(world.name) (no project)") { onPick(Placement(worldID: world.id)) }
                let projects = data.projects(in: world.id)
                if !projects.isEmpty { Divider() }
                ForEach(projects) { project in
                    let sections = data.sections(in: project.id)
                    if sections.isEmpty {
                        Button(project.name) { onPick(Placement(worldID: world.id, projectID: project.id)) }
                    } else {
                        Menu(project.name) {
                            Button("No section") { onPick(Placement(worldID: world.id, projectID: project.id)) }
                            ForEach(sections) { section in
                                Button(section.name) {
                                    onPick(Placement(worldID: world.id, projectID: project.id, sectionID: section.id))
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A list of tasks inside a card, with thin dividers and an optional "Add task" line.
struct TaskListCard: View {
    let tasks: [TaskItem]
    var showPlacement = true
    var showDate = true
    var emptyText = "Nothing here."
    var onAdd: (() -> Void)?

    var body: some View {
        Card {
            if tasks.isEmpty && onAdd == nil {
                EmptyLine(text: emptyText)
            }
            ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                if index > 0 { RowDivider() }
                TaskRow(task: task, showPlacement: showPlacement, showDate: showDate)
            }
            if let onAdd {
                if !tasks.isEmpty { RowDivider() }
                AddRow(action: onAdd)
            }
        }
    }
}
