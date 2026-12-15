import SwiftUI
import HQCore

// MARK: - Upcoming

struct UpcomingView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Page {
            PageHeader(title: "Upcoming", subtitle: "The next two weeks. Drag a task onto another day to move it.")
            VStack(alignment: .leading, spacing: 26) {
                ForEach(0..<14, id: \.self) { offset in
                    DayBlock(day: model.today.adding(days: offset))
                }
            }
        }
    }
}

struct DayBlock: View {
    @EnvironmentObject private var model: AppModel
    let day: Day
    @State private var targeted = false

    var body: some View {
        let tasks = model.data.due(on: day)
        let gap = model.today.days(to: day)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SectionLabel("\(Day.weekdayShortNames[day.weekday - 1]) \(day.day) \(Day.monthShortNames[day.month - 1])",
                             detail: gap == 0 ? "Today" : gap == 1 ? "Tomorrow" : nil)
                Spacer()
                Button {
                    model.showQuickAdd(day: day)
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(IconButtonStyle())
                .help("Add a task on this day")
            }
            if tasks.isEmpty {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(targeted ? Color.hqAccent : Color.hqStroke, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .frame(height: 44)
                    .overlay(Text(targeted ? "Drop to move here" : "Free").font(.system(size: 12)).foregroundStyle(Color.hqTertiary))
            } else {
                TaskListCard(tasks: tasks, showDate: false)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.hqAccent.opacity(targeted ? 1 : 0), lineWidth: 1.5))
            }
        }
        .dropDestination(for: String.self) { items, _ in
            for item in items { if let id = UUID(uuidString: item) { model.reschedule(id, to: day) } }
            return !items.isEmpty
        } isTargeted: { targeted = $0 }
    }
}

// MARK: - Inbox

struct InboxView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Page {
            PageHeader(title: "Inbox", subtitle: "Tasks that don't belong to a world yet. Use … → Move to, or drag them onto a world.")
            TaskListCard(tasks: model.data.inbox, showPlacement: false, onAdd: { model.showQuickAdd(in: .inbox) })
        }
    }
}

// MARK: - Completed

struct CompletedView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let data = model.data
        let days = (0..<30).map { model.today.adding(days: -$0) }.filter { !data.completions(on: $0).isEmpty }
        Page {
            PageHeader(title: "Completed", subtitle: "The last 30 days.")
            if days.isEmpty {
                Card { EmptyLine(text: "Ticked-off tasks will show up here.") }
            }
            ForEach(days, id: \.self) { day in
                let records = data.completions(on: day)
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(Due.dayLabel(day, today: model.today), detail: "\(records.count)")
                    Card {
                        ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                            if index > 0 { RowDivider() }
                            CompletedRow(record: record)
                        }
                    }
                }
            }
        }
    }
}

struct CompletedRow: View {
    @EnvironmentObject private var model: AppModel
    let record: CompletionRecord
    @State private var hovering = false

    var body: some View {
        let data = model.data
        let world = data.world(record.worldID)
        let canUndo = data.task(record.taskID).map { $0.isCompleted && $0.completedAt == record.completedAt } ?? false
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(world?.tint ?? Color.hqTertiary)
            VStack(alignment: .leading, spacing: 3) {
                Text(record.title).font(.hqBody).foregroundStyle(.secondary)
                Text(data.placementLabel(Placement(worldID: record.worldID, projectID: record.projectID)))
                    .font(.hqMeta)
                    .foregroundStyle(Color.hqTertiary)
            }
            Spacer()
            if canUndo && hovering {
                Button("Undo") { model.uncomplete(record.taskID!) }.buttonStyle(SoftButtonStyle())
            } else {
                Text(record.completedAt, format: .dateTime.hour().minute())
                    .font(.system(size: 12))
                    .foregroundStyle(Color.hqTertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .onHover { hovering = $0 }
    }
}

// MARK: - World

struct WorldView: View {
    @EnvironmentObject private var model: AppModel
    let worldID: UUID
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        let data = model.data
        if let world = data.world(worldID) {
            Page {
                HStack(alignment: .center, spacing: 14) {
                    Image(systemName: world.symbol)
                        .font(.system(size: 17))
                        .foregroundStyle(world.tint)
                        .frame(width: 40, height: 40)
                        .background(world.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(world.name).font(.hqTitle)
                        let open = data.openCount(inWorld: world.id)
                        Text(open == 1 ? "1 open task" : "\(open) open tasks").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        newName = ""
                        naming = true
                    } label: {
                        Label("New project", systemImage: "plus")
                    }
                    .buttonStyle(SoftButtonStyle())
                }

                let projects = data.projects(in: world.id)
                if !projects.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Projects", detail: "\(projects.count)")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], alignment: .leading, spacing: 14) {
                            ForEach(projects) { project in
                                ProjectTile(project: project, tint: world.tint)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel("Not in a project")
                    TaskListCard(tasks: data.looseTasks(in: world.id), showPlacement: false,
                                 onAdd: { model.showQuickAdd(in: Placement(worldID: world.id)) })
                }
            }
            .alert("New project in \(world.name)", isPresented: $naming) {
                TextField("Name", text: $newName)
                Button("Add") {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    var created: Project?
                    model.change { created = $0.addProject(name: name, worldID: world.id) }
                    if let created { model.route = .project(created.id) }
                }
                Button("Cancel", role: .cancel) {}
            }
        } else {
            Page { PageHeader(title: "This world no longer exists") }
        }
    }
}

struct ProjectTile: View {
    @EnvironmentObject private var model: AppModel
    let project: Project
    let tint: Color
    @State private var hovering = false

    var body: some View {
        let data = model.data
        let open = data.openCount(inProject: project.id)
        let next = data.openTasks.filter { $0.projectID == project.id && $0.due != nil }
            .min { ($0.due!.day, $0.due!.time ?? TimeOfDay(hour: 23, minute: 59)) < ($1.due!.day, $1.due!.time ?? TimeOfDay(hour: 23, minute: 59)) }
        Button {
            model.route = .project(project.id)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    WorldDot(color: tint)
                    Spacer()
                    Image(systemName: project.viewStyle == .board ? "rectangle.split.3x1" : "list.bullet")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.hqTertiary)
                }
                Text(project.name).font(.system(size: 15, weight: .medium)).lineLimit(1)
                Text(open == 1 ? "1 open" : "\(open) open").font(.system(size: 12)).foregroundStyle(.secondary)
                if let next, let due = next.due {
                    Text("Next: \(due.label(today: model.today)) · \(next.title)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.hqTertiary)
                        .lineLimit(1)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .background(hovering ? Color.hqSelected.opacity(0.6) : Color.hqCard,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hqStroke))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .dropDestination(for: String.self) { items, _ in
            for item in items {
                if let id = UUID(uuidString: item) {
                    model.move(id, to: Placement(worldID: project.worldID, projectID: project.id))
                }
            }
            return !items.isEmpty
        }
    }
}
