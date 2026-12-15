import SwiftUI
import HQCore

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 256)
            VStack(spacing: 0) {
                TopBar()
                    .frame(height: 44)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.hqPanel)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.hqStroke))
                    .padding(.trailing, 10)
                    .padding(.bottom, 10)
            }
        }
        .background(Color.hqWindow)
        .ignoresSafeArea()
        .sheet(item: $model.editing) { task in
            TaskDetailView(task: task)
                .environmentObject(model)
        }
        .sheet(isPresented: $model.showingImport) {
            ImportView()
                .environmentObject(model)
        }
        .alert("HQ couldn't open your data", isPresented: Binding(get: { model.loadError != nil }, set: { _ in })) {
            Button("OK") {}
        } message: {
            Text(model.loadError ?? "")
        }
    }

    @ViewBuilder private var content: some View {
        switch model.route {
        case .home: HomeView()
        case .today: TodayView()
        case .upcoming: UpcomingView()
        case .inbox: InboxView()
        case .completed: CompletedView()
        case .world(let id): WorldView(worldID: id).id(id)
        case .project(let id): ProjectView(projectID: id).id(id)
        }
    }
}

/// The strip above the panel: save problems on the left, quick actions on the right.
struct TopBar: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("appearance") var appearance = Appearance.system.rawValue
    @Environment(\.colorScheme) var scheme

    var body: some View {
        HStack(spacing: 6) {
            if let error = model.saveError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.hqRed)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                appearance = (scheme == .dark ? Appearance.light : Appearance.dark).rawValue
            } label: {
                Image(systemName: scheme == .dark ? "sun.max" : "moon")
            }
            .buttonStyle(IconButtonStyle())
            .help("Switch light / dark")
            Button {
                model.showQuickAdd()
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(IconButtonStyle())
            .help("New task (\(ShortcutPreset.current.label))")
        }
        .padding(.horizontal, 18)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("expandedWorlds") var expandedRaw = ""
    @State var newProjectWorld: World?
    @State var newProjectName = ""
    @State var renaming: Project?
    @State var renameText = ""

    private var expanded: Set<String> { Set(expandedRaw.split(separator: ",").map(String.init)) }

    var body: some View {
        let data = model.data
        let today = model.today
        VStack(alignment: .leading, spacing: 2) {
            Spacer().frame(height: 46)

            HStack(spacing: 9) {
                Logo()
                Text("HQ").font(.system(size: 20, weight: .semibold)).kerning(0.5)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 16)

            SidebarRow(icon: "square.grid.2x2", title: "Home", selected: model.route == .home) { model.route = .home }
            SidebarRow(icon: "plus.circle", title: "New task", trailing: ShortcutPreset.current.label, selected: false) {
                model.showQuickAdd()
            }

            SectionLabel("Tasks")
                .padding(.horizontal, 10)
                .padding(.top, 22)
                .padding(.bottom, 6)
            SidebarRow(icon: "sun.max", title: "Today",
                       count: data.due(on: today).count + data.overdue(today: today).count,
                       selected: model.route == .today) { model.route = .today }
            SidebarRow(icon: "calendar", title: "Upcoming", selected: model.route == .upcoming) { model.route = .upcoming }
            SidebarRow(icon: "tray", title: "Inbox", count: data.inbox.count, selected: model.route == .inbox) {
                model.route = .inbox
            }
            .dropDestination(for: String.self) { items, _ in
                items.compactMap(UUID.init(uuidString:)).forEach { model.move($0, to: .inbox) }
                return !items.isEmpty
            }
            SidebarRow(icon: "checkmark.circle", title: "Completed", selected: model.route == .completed) {
                model.route = .completed
            }

            SectionLabel("Worlds")
                .padding(.horizontal, 10)
                .padding(.top, 22)
                .padding(.bottom, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(data.orderedWorlds) { world in
                        worldRows(world)
                    }
                }
            }
            .scrollIndicators(.never)

            Spacer(minLength: 8)
            Rectangle().fill(Color.hqStroke).frame(height: 1).padding(.horizontal, 6).padding(.bottom, 6)
            SidebarRow(icon: "square.and.arrow.down", title: "Import from Todoist", selected: false) {
                model.showingImport = true
            }
            SettingsLink {
                SidebarRowLabel(icon: "gearshape", title: "Settings", selected: false)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 10)
        .alert("New project in \(newProjectWorld?.name ?? "")",
               isPresented: Binding(get: { newProjectWorld != nil }, set: { if !$0 { newProjectWorld = nil } })) {
            TextField("Name", text: $newProjectName)
            Button("Add") {
                let name = newProjectName.trimmingCharacters(in: .whitespaces)
                if let world = newProjectWorld, !name.isEmpty {
                    var created: Project?
                    model.change { created = $0.addProject(name: name, worldID: world.id) }
                    setExpanded(world.id, true)
                    if let created { model.route = .project(created.id) }
                }
                newProjectWorld = nil
            }
            Button("Cancel", role: .cancel) { newProjectWorld = nil }
        }
        .alert("Rename project", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let project = renaming { model.change { $0.renameProject(project.id, to: renameText) } }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    @ViewBuilder private func worldRows(_ world: World) -> some View {
        let data = model.data
        let isOpen = expanded.contains(world.id.uuidString)
        let projects = data.projects(in: world.id)
        WorldRow(world: world, count: data.openCount(inWorld: world.id), expanded: isOpen, hasProjects: !projects.isEmpty,
                 selected: model.route == .world(world.id),
                 onSelect: { model.route = .world(world.id) },
                 onToggle: { setExpanded(world.id, !isOpen) })
            .contextMenu {
                Button("New project…") {
                    newProjectName = ""
                    newProjectWorld = world
                }
            }
            .dropDestination(for: String.self) { items, _ in
                items.compactMap(UUID.init(uuidString:)).forEach { model.move($0, to: Placement(worldID: world.id)) }
                return !items.isEmpty
            }
        if isOpen {
            ForEach(projects) { project in
                ProjectRow(project: project, tint: world.tint, count: data.openCount(inProject: project.id),
                           selected: model.route == .project(project.id)) {
                    model.route = .project(project.id)
                }
                .contextMenu {
                    Button("Rename…") {
                        renameText = project.name
                        renaming = project
                    }
                    Button("Delete project", role: .destructive) {
                        if model.route == .project(project.id) { model.route = .world(world.id) }
                        model.change { $0.deleteProject(project.id) }
                    }
                }
                .dropDestination(for: String.self) { items, _ in
                    items.compactMap(UUID.init(uuidString:)).forEach {
                        model.move($0, to: Placement(worldID: world.id, projectID: project.id))
                    }
                    return !items.isEmpty
                }
            }
        }
    }

    private func setExpanded(_ id: UUID, _ open: Bool) {
        var set = expanded
        if open { set.insert(id.uuidString) } else { set.remove(id.uuidString) }
        expandedRaw = set.sorted().joined(separator: ",")
    }
}

/// Four soft dots, one per colour, as a tiny logo.
struct Logo: View {
    var body: some View {
        let colors = World.defaults().prefix(4).map(\.tint)
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 2.5).fill(colors[0])
                RoundedRectangle(cornerRadius: 2.5).fill(colors[1])
            }
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 2.5).fill(colors[2])
                RoundedRectangle(cornerRadius: 2.5).fill(colors[3])
            }
        }
        .frame(width: 18, height: 18)
    }
}

struct SidebarRowLabel: View {
    let icon: String
    let title: String
    var count: Int?
    var trailing: String?
    let selected: Bool
    var hovering = false

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 13.5))
                .frame(width: 18)
                .foregroundStyle(selected ? Color.primary : Color.secondary)
            Text(title).font(.system(size: 13.5, weight: selected ? .medium : .regular))
            Spacer()
            if let count, count > 0 {
                Text("\(count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.hqTertiary)
            }
            if let trailing {
                Text(trailing).font(.system(size: 11)).foregroundStyle(Color.hqTertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(selected ? Color.hqSelected : hovering ? Color.hqHover : .clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
    }
}

struct SidebarRow: View {
    let icon: String
    let title: String
    var count: Int?
    var trailing: String?
    let selected: Bool
    let action: () -> Void
    @State var hovering = false

    var body: some View {
        Button(action: action) {
            SidebarRowLabel(icon: icon, title: title, count: count, trailing: trailing, selected: selected, hovering: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct WorldRow: View {
    let world: World
    let count: Int
    let expanded: Bool
    let hasProjects: Bool
    let selected: Bool
    let onSelect: () -> Void
    let onToggle: () -> Void
    @State var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onSelect) {
                HStack(spacing: 11) {
                    Image(systemName: world.symbol)
                        .font(.system(size: 12.5))
                        .foregroundStyle(world.tint)
                        .frame(width: 18)
                    Text(world.name)
                        .font(.system(size: 13.5, weight: selected ? .medium : .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // One small slot on the right: the count at rest, the
            // expand chevron on hover (or while open), so long names fit.
            ZStack {
                if hasProjects && (hovering || expanded) {
                    Button(action: onToggle) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color.hqTertiary)
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else if count > 0 {
                    Text("\(count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.hqTertiary)
                }
            }
            .frame(width: 20, alignment: .trailing)
        }
        .padding(.leading, 10)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .background(selected ? Color.hqSelected : hovering ? Color.hqHover : .clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { hovering = $0 }
    }
}

struct ProjectRow: View {
    let project: Project
    let tint: Color
    let count: Int
    let selected: Bool
    let action: () -> Void
    @State var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle().fill(tint.opacity(0.55)).frame(width: 5, height: 5).frame(width: 18)
                Text(project.name)
                    .font(.system(size: 12.5, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if count > 0 {
                    Text("\(count)").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Color.hqTertiary)
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 10)
            .padding(.vertical, 5)
            .background(selected ? Color.hqSelected : hovering ? Color.hqHover : .clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
