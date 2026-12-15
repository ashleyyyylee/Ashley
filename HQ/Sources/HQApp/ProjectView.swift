import SwiftUI
import HQCore

struct ProjectView: View {
    @EnvironmentObject private var model: AppModel
    let projectID: UUID

    enum Prompt: Identifiable {
        case newSection, renameProject, renameSection(Section)
        var id: String {
            switch self {
            case .newSection: return "new"
            case .renameProject: return "rename"
            case .renameSection(let s): return s.id.uuidString
            }
        }
    }

    @State private var prompt: Prompt?
    @State private var promptText = ""
    @State private var confirmingDelete = false

    var body: some View {
        let data = model.data
        if let project = data.project(projectID), let world = data.world(project.worldID) {
            Group {
                if project.viewStyle == .board {
                    VStack(alignment: .leading, spacing: 24) {
                        header(project, world)
                            .padding(.horizontal, 44)
                            .padding(.top, 40)
                        BoardView(project: project, onRenameSection: { ask(.renameSection($0), $0.name) },
                                  onAddSection: { ask(.newSection, "") })
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    Page {
                        header(project, world)
                        ProjectList(project: project, onRenameSection: { ask(.renameSection($0), $0.name) })
                        Button {
                            ask(.newSection, "")
                        } label: {
                            Label("Add section", systemImage: "plus")
                        }
                        .buttonStyle(SoftButtonStyle())
                    }
                }
            }
            .alert(promptTitle, isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } })) {
                TextField("Name", text: $promptText)
                Button("Save") { savePrompt(project) }
                Button("Cancel", role: .cancel) { prompt = nil }
            }
            .confirmationDialog("Delete “\(project.name)”?", isPresented: $confirmingDelete) {
                Button("Delete project", role: .destructive) {
                    model.route = .world(world.id)
                    model.change { $0.deleteProject(project.id) }
                }
            } message: {
                Text("Its tasks stay in \(world.name).")
            }
        } else {
            Page { PageHeader(title: "This project no longer exists") }
        }
    }

    private func header(_ project: Project, _ world: World) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    model.route = .world(world.id)
                } label: {
                    HStack(spacing: 6) {
                        WorldDot(color: world.tint)
                        Text(world.name).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                Text(project.name).font(.hqTitle)
            }
            Spacer()
            PillSegments(selection: Binding(get: { project.viewStyle },
                                            set: { style in model.change { $0.setViewStyle(style, for: project.id) } }),
                         options: ProjectViewStyle.allCases) { $0 == .list ? "List" : "Board" }
            Menu {
                Button("Add section…") { ask(.newSection, "") }
                Button("Rename project…") { ask(.renameProject, project.name) }
                Divider()
                Button("Delete project…", role: .destructive) { confirmingDelete = true }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 30, height: 30)
            }
            .menuStyle(.button)
            .buttonStyle(SoftButtonStyle())
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private var promptTitle: String {
        switch prompt {
        case .newSection: return "New section"
        case .renameProject: return "Rename project"
        case .renameSection: return "Rename section"
        case nil: return ""
        }
    }

    private func ask(_ p: Prompt, _ text: String) {
        promptText = text
        prompt = p
    }

    private func savePrompt(_ project: Project) {
        let name = promptText.trimmingCharacters(in: .whitespaces)
        defer { prompt = nil }
        guard !name.isEmpty, let prompt else { return }
        switch prompt {
        case .newSection: model.change { $0.addSection(name: name, projectID: project.id) }
        case .renameProject: model.change { $0.renameProject(project.id, to: name) }
        case .renameSection(let section): model.change { $0.renameSection(section.id, to: name) }
        }
    }
}

// MARK: - List

struct ProjectList: View {
    @EnvironmentObject private var model: AppModel
    let project: Project
    let onRenameSection: (Section) -> Void

    var body: some View {
        let data = model.data
        let loose = data.tasks(inProject: project.id, section: nil)
        VStack(alignment: .leading, spacing: 30) {
            TaskListCard(tasks: loose, showPlacement: false,
                         onAdd: { model.showQuickAdd(in: Placement(worldID: project.worldID, projectID: project.id)) })
                .dropDestination(for: String.self) { items, _ in
                    drop(items, section: nil)
                }
            ForEach(data.sections(in: project.id)) { section in
                let tasks = data.tasks(inProject: project.id, section: section.id)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        SectionLabel(section.name, detail: tasks.isEmpty ? nil : "\(tasks.count)")
                        Spacer()
                        SectionMenu(section: section, onRename: { onRenameSection(section) })
                    }
                    TaskListCard(tasks: tasks, showPlacement: false, onAdd: {
                        model.showQuickAdd(in: Placement(worldID: project.worldID, projectID: project.id, sectionID: section.id))
                    })
                    .dropDestination(for: String.self) { items, _ in
                        drop(items, section: section.id)
                    }
                }
            }
        }
    }

    private func drop(_ items: [String], section: UUID?) -> Bool {
        for item in items {
            if let id = UUID(uuidString: item) {
                model.move(id, to: Placement(worldID: project.worldID, projectID: project.id, sectionID: section))
            }
        }
        return !items.isEmpty
    }
}

struct SectionMenu: View {
    @EnvironmentObject private var model: AppModel
    let section: Section
    let onRename: () -> Void

    var body: some View {
        Menu {
            Button("Rename section…", action: onRename)
            Button("Delete section", role: .destructive) { model.change { $0.deleteSection(section.id) } }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.secondary)
    }
}

// MARK: - Board

struct BoardView: View {
    @EnvironmentObject private var model: AppModel
    let project: Project
    let onRenameSection: (Section) -> Void
    let onAddSection: () -> Void

    var body: some View {
        let data = model.data
        let sections = data.sections(in: project.id)
        let loose = data.tasks(inProject: project.id, section: nil)
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                if !loose.isEmpty || sections.isEmpty {
                    BoardColumn(project: project, section: nil, title: sections.isEmpty ? "Tasks" : "No section",
                                tasks: loose, onRename: nil)
                }
                ForEach(sections) { section in
                    BoardColumn(project: project, section: section, title: section.name,
                                tasks: data.tasks(inProject: project.id, section: section.id),
                                onRename: { onRenameSection(section) })
                }
                Button(action: onAddSection) {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                        Text("Add section")
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(Color.hqTertiary)
                    .frame(width: 260, height: 48)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.hqStroke, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 44)
            .padding(.bottom, 40)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct BoardColumn: View {
    @EnvironmentObject private var model: AppModel
    let project: Project
    let section: Section?
    let title: String
    let tasks: [TaskItem]
    let onRename: (() -> Void)?
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text("\(tasks.count)").font(.system(size: 12)).foregroundStyle(Color.hqTertiary)
                Spacer()
                Button {
                    model.showQuickAdd(in: Placement(worldID: project.worldID, projectID: project.id, sectionID: section?.id))
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(IconButtonStyle())
                if let section, let onRename {
                    SectionMenu(section: section, onRename: onRename)
                }
            }
            .padding(.horizontal, 6)

            ScrollView(.vertical) {
                VStack(spacing: 8) {
                    ForEach(tasks) { task in
                        BoardCard(task: task)
                    }
                    if tasks.isEmpty {
                        Text(targeted ? "Drop here" : "No tasks")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.hqTertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.never)
        }
        .padding(10)
        .frame(width: 280)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.hqCard.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(targeted ? Color.hqAccent : Color.hqStroke, lineWidth: targeted ? 1.5 : 1))
        .dropDestination(for: String.self) { items, _ in
            for item in items {
                if let id = UUID(uuidString: item) {
                    model.move(id, to: Placement(worldID: project.worldID, projectID: project.id, sectionID: section?.id))
                }
            }
            return !items.isEmpty
        } isTargeted: { targeted = $0 }
    }
}

struct BoardCard: View {
    @EnvironmentObject private var model: AppModel
    let task: TaskItem
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            CheckCircle(priority: task.priority, checked: false) { model.complete(task.id) }
            VStack(alignment: .leading, spacing: 6) {
                Text(task.title).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                TaskMeta(task: task, showPlacement: false)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.hqPanel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(hovering ? Color.hqAccent.opacity(0.5) : Color.hqStroke))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.open(task) }
        .draggable(task.id.uuidString)
        .contextMenu { TaskMenuItems(task: task) }
    }
}
