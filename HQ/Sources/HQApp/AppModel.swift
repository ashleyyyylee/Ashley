import AppKit
import SwiftUI
import HQCore

enum Route: Hashable {
    case home, today, upcoming, inbox, completed
    case world(UUID)
    case project(UUID)
}

/// Holds HQ's data, saves it, and is the one place changes go through.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var data: HQData
    @Published var route: Route = .home
    @Published private(set) var today = Day(Date())
    /// The task open in the detail sheet.
    @Published var editing: TaskItem?
    @Published var showingImport = false
    /// Set when the saved file could not be read; HQ then doesn't save over it.
    @Published var loadError: String?
    @Published var saveError: String?

    let persistence: HQPersistence
    let isDemo: Bool
    private let quickAdd = QuickAddController()
    private var saveWork: DispatchWorkItem?
    private var clock: Timer?

    init() {
        let defaults = UserDefaults.standard
        isDemo = defaults.bool(forKey: "HQDemo")
        if isDemo {
            persistence = HQPersistence(folder: FileManager.default.temporaryDirectory
                .appendingPathComponent("HQDemo-\(UUID().uuidString)", isDirectory: true))
            data = .demo(today: Day(Date()))
        } else {
            persistence = HQPersistence(folder: HQPersistence.defaultFolder())
            do {
                data = try persistence.load()
            } catch {
                data = .seeded()
                loadError = "HQ couldn't read its saved file (\(persistence.fileURL.path)). Nothing will be saved until this is fixed, so the file isn't overwritten. Daily backups are in the Backups folder next to it."
            }
        }
        clock = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshDay() }
        }
        applyLaunchOptions(defaults)
    }

    private func refreshDay() {
        let now = Day(Date())
        if now != today {
            today = now
            Notifier.reschedule(data, today: today)
        }
    }

    // MARK: Saving

    /// Every change goes through here: it updates the screen and saves shortly after.
    func change(_ body: (inout HQData) -> Void) {
        var copy = data
        body(&copy)
        guard copy != data else { return }
        withAnimation(.snappy(duration: 0.22)) { data = copy }
        scheduleSave()
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func saveNow() {
        saveWork?.cancel()
        saveWork = nil
        Notifier.reschedule(data, today: today)
        guard loadError == nil else { return }
        do {
            try persistence.save(data, today: today)
            saveError = nil
        } catch {
            saveError = "Couldn't save: \(error.localizedDescription)"
        }
    }

    // MARK: Tasks

    @discardableResult
    func addTask(_ text: String, fallback: Placement = .inbox, defaultDay: Day? = nil) -> TaskItem? {
        var parsed = QuickAddParser(today: today).parse(text)
        if parsed.due == nil, let defaultDay { parsed.due = Due(day: defaultDay) }
        var added: TaskItem?
        change { added = $0.addTask(parsed, fallback: fallback) }
        return added
    }

    func complete(_ id: UUID) { change { $0.complete(id, today: today) } }
    func uncomplete(_ id: UUID) { change { $0.uncomplete(id) } }
    func reschedule(_ id: UUID, to day: Day?) { change { $0.reschedule(id, to: day) } }
    func rescheduleOverdue(to day: Day) { change { $0.rescheduleOverdue(to: day, today: today) } }
    func move(_ id: UUID, to placement: Placement) { change { $0.move(id, to: placement) } }
    func setPriority(_ id: UUID, _ p: Int) { change { $0.setPriority(id, p) } }
    func delete(_ id: UUID) { change { $0.delete(id) } }
    func update(_ task: TaskItem) { change { $0.update(task) } }

    func togglePin(_ id: UUID) {
        var ok = true
        change { ok = $0.togglePin(id, today: today) }
        if !ok { NSSound.beep() }
    }

    func open(_ task: TaskItem) { editing = task }

    /// Puts all data back to an earlier copy (Jarvis's undo).
    func restore(_ snapshot: HQData) { change { $0 = snapshot } }

    // MARK: Quick add

    func showQuickAdd(in placement: Placement? = nil, day: Day? = nil, text: String = "") {
        quickAdd.show(model: self, placement: placement, day: day, text: text)
    }

    // MARK: Dates for menus

    var thisWeekend: Day {
        let offset = (7 - today.weekday + 7) % 7
        return today.adding(days: offset)
    }

    var nextMonday: Day { today.startOfWeek.adding(days: 7) }

    // MARK: Screenshots and demo

    /// `-HQRoute today|upcoming|inbox|completed|world|project|board|detail|import|quickadd|jarvis` opens a screen at launch.
    private func applyLaunchOptions(_ defaults: UserDefaults) {
        guard let option = defaults.string(forKey: "HQRoute") else { return }
        switch option {
        case "today": route = .today
        case "upcoming": route = .upcoming
        case "inbox": route = .inbox
        case "completed": route = .completed
        case "world": if let w = data.orderedWorlds.first { route = .world(w.id) }
        case "project":
            if let p = data.projects.first(where: { $0.viewStyle == .list && !data.sections(in: $0.id).isEmpty }) {
                route = .project(p.id)
            }
        case "board":
            if let p = data.projects.first(where: { $0.viewStyle == .board }) { route = .project(p.id) }
        case "detail":
            editing = data.pinned(today: today).first
        case "import":
            showingImport = true
        case "jarvis":
            // After init finishes: JarvisStore reads AppModel.shared.
            DispatchQueue.main.async { JarvisStore.shared.showDemoConversation() }
        case "quickadd":
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.showQuickAdd(text: "Invoice the hydration brand fri 3pm p1 #Chase/Brand @admin")
            }
        default: break
        }
    }
}
