import SwiftUI
import HQCore

// MARK: - Glass

/// A frosted card. Sits over the soft colour wash on Home so the blur has something to show.
struct GlassCard<Content: View>: View {
    var padding: CGFloat = 22
    var radius: CGFloat = 22
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(LinearGradient(colors: [Color.white.opacity(dark ? 0.07 : 0.5),
                                                       Color.white.opacity(dark ? 0.015 : 0.15)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(dark ? 0.22 : 0.9),
                                                                Color.white.opacity(dark ? 0.04 : 0.3)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                                        lineWidth: 1))
            .shadow(color: Color.black.opacity(dark ? 0.3 : 0.07), radius: 22, x: 0, y: 10)
    }
}

/// Blurred colour blobs in the worlds' colours, behind the glass.
struct Backdrop: View {
    @Environment(\.colorScheme) var scheme

    var body: some View {
        let strength = scheme == .dark ? 0.32 : 0.22
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                blob(0x9B7BEA, size: 520).position(x: w * 0.2, y: 140).opacity(strength)
                blob(0x4C9BE8, size: 460).position(x: w * 0.85, y: 260).opacity(strength * 0.9)
                blob(0xE8735A, size: 380).position(x: w * 0.55, y: 620).opacity(strength * 0.7)
                blob(0x4DB38A, size: 340).position(x: w * 0.1, y: 760).opacity(strength * 0.6)
            }
        }
        .allowsHitTesting(false)
    }

    private func blob(_ hex: UInt32, size: CGFloat) -> some View {
        Circle()
            .fill(Color(nsColor: NSColor(hex: hex)))
            .frame(width: size, height: size)
            .blur(radius: 110)
    }
}

struct WidgetTitle: View {
    let text: String
    var detail: String?

    init(_ text: String, detail: String? = nil) {
        self.text = text
        self.detail = detail
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .kerning(1.2)
                .foregroundStyle(.secondary)
            if let detail {
                Text(detail).font(.system(size: 11)).foregroundStyle(Color.hqTertiary)
            }
        }
    }
}

// MARK: - Home

/// The command centre: everything at a glance, tasks being one part of it.
struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var jarvis = JarvisStore.shared
    @AppStorage("userName") var name = "Ashley"

    var body: some View {
        ZStack(alignment: .top) {
            Backdrop()
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        HomeHeader(name: name)
                        CommandBar()
                        if jarvis.isOpen {
                            JarvisPanel()
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        if geo.size.width >= 1020 {
                            wide
                        } else {
                            narrow
                        }
                    }
                    .animation(.snappy(duration: 0.25), value: jarvis.isOpen)
                    .padding(.horizontal, 40)
                    .padding(.top, 36)
                    .padding(.bottom, 50)
                    .frame(maxWidth: 1240)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    /// Big windows: widgets in two columns.
    private var wide: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(spacing: 22) {
                CalendarWidget()
                HStack(alignment: .top, spacing: 22) {
                    FocusWidget()
                    TodayTasksWidget()
                }
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 22) {
                DailyRingWidget()
                DeadlinesWidget()
            }
            .frame(width: 270)
        }
    }

    /// Smaller windows: the calendar across the top, the rest in pairs below.
    private var narrow: some View {
        VStack(spacing: 22) {
            CalendarWidget()
            HStack(alignment: .top, spacing: 22) {
                DailyRingWidget().frame(width: 260)
                DeadlinesWidget()
            }
            HStack(alignment: .top, spacing: 22) {
                FocusWidget()
                TodayTasksWidget()
            }
        }
    }
}

struct HomeHeader: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var calendar = CalendarStore.shared
    let name: String

    var body: some View {
        let data = model.data
        let today = model.today
        let tasks = data.due(on: today).count + data.overdue(today: today).count
        let events = calendar.events(on: today).count
        let deadlines = data.deadlines(on: today).count

        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(greeting), \(name)").font(.system(size: 30, weight: .medium))
                Text(summary(tasks: tasks, events: events, deadlines: deadlines))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            TimelineView(.everyMinute) { context in
                VStack(alignment: .trailing, spacing: 2) {
                    Text(context.date, format: .dateTime.hour().minute())
                        .font(.hqSerif(34))
                        .monospacedDigit()
                    Text(today.longLabel).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }

    private func summary(tasks: Int, events: Int, deadlines: Int) -> String {
        var parts = [tasks == 1 ? "1 task" : "\(tasks) tasks"]
        if calendar.access == .granted { parts.append(events == 1 ? "1 event" : "\(events) events") }
        if deadlines > 0 { parts.append(deadlines == 1 ? "1 deadline" : "\(deadlines) deadlines") }
        return parts.joined(separator: " · ") + " today"
    }
}

// MARK: - Command bar

/// Type anything: a new task (same words as quick add), or a question or request for Jarvis.
/// It guesses which from the words; Tab or the mode button switches.
struct CommandBar: View {
    enum Mode { case add, ask }

    @EnvironmentObject var model: AppModel
    @ObservedObject var jarvis = JarvisStore.shared
    @State var text = ""
    @State var added: String?
    @State var chosen: Mode?
    @FocusState var focused: Bool

    init() {}

    private var mode: Mode { chosen ?? (JarvisIntent.looksLikeQuestion(text) ? .ask : .add) }

    var body: some View {
        let parsed = QuickAddParser(today: model.today).parse(text)
        let asking = mode == .ask
        GlassCard(padding: 0, radius: 18) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { chosen = asking ? .add : .ask }
                        focused = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: asking ? "sparkles" : "plus")
                                .font(.system(size: 11, weight: .bold))
                            Text(asking ? "Ask" : "Add").font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(asking ? Color.hqAccent : Color.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(asking ? Color.hqAccentSoft : Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .help("Switch between adding a task and asking Jarvis (Tab)")

                    TextField(asking ? "Ask Jarvis… “What's my week like?” “Move everything in Chase to tomorrow”"
                                     : "Add a task, or ask Jarvis… “Call the bank fri 3pm !30m #Finance”",
                              text: $text)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .focused($focused)
                        .onSubmit(submit)
                        .onKeyPress(.tab) {
                            withAnimation(.snappy(duration: 0.2)) { chosen = asking ? .add : .ask }
                            return .handled
                        }

                    trailing(asking: asking)

                    Button("") { focused = true }
                        .keyboardShortcut("k", modifiers: .command)
                        .opacity(0)
                        .frame(width: 0, height: 0)
                }
                .padding(.leading, 12)
                .padding(.trailing, 16)
                .padding(.vertical, 12)

                if !asking, !text.trimmingCharacters(in: .whitespaces).isEmpty {
                    FlowRow(spacing: 6) { chips(parsed) }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 13)
                }
            }
        }
        .onChange(of: text) { _, value in if value.isEmpty { chosen = nil } }
        .onChange(of: jarvis.wantsFocus) { _, wants in if wants { takeFocus() } }
        .onAppear { if jarvis.wantsFocus { takeFocus() } }
    }

    @ViewBuilder private func trailing(asking: Bool) -> some View {
        if let added {
            Label(added, systemImage: "checkmark")
                .font(.system(size: 11.5))
                .foregroundStyle(Color.hqGreen)
                .lineLimit(1)
                .transition(.opacity)
        } else if jarvis.busy {
            ProgressView().controlSize(.small)
        } else if !text.isEmpty {
            Text(asking ? "↩ Ask Jarvis" : "↩ Add task").font(.system(size: 11)).foregroundStyle(Color.hqTertiary)
        } else {
            Button { jarvis.brief() } label: {
                Label("Brief me", systemImage: "sun.max")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Jarvis sums up your day")
            Text("⌘K").font(.system(size: 11)).foregroundStyle(Color.hqTertiary)
        }
    }

    private func takeFocus() {
        jarvis.wantsFocus = false
        chosen = .ask
        focused = true
    }

    private func submit() {
        if mode == .ask {
            guard !jarvis.busy else { NSSound.beep(); return }
            jarvis.ask(text)
            text = ""
        } else {
            add()
        }
    }

    @ViewBuilder private func chips(_ p: ParsedTask) -> some View {
        let data = model.data
        if let due = p.due {
            Chip(icon: "calendar", text: due.label(today: model.today), tint: due.day < model.today ? .hqRed : .hqGreen)
        }
        if let deadline = p.deadline {
            Chip(icon: "flag.checkered", text: "Deadline " + Due.dayLabel(deadline, today: model.today), tint: .hqAmber)
        }
        if let rule = p.recurrence {
            Chip(icon: "arrow.triangle.2.circlepath", text: rule.summary, tint: .secondary)
        }
        ForEach(p.reminders) { reminder in
            Chip(icon: "bell", text: reminder.label(today: model.today), tint: .secondary)
        }
        if let priority = p.priority, priority < 4 {
            Chip(icon: "flag.fill", text: "P\(priority)", tint: .priority(priority))
        }
        let place = p.projectPath.isEmpty ? Placement.inbox : data.resolve(path: p.projectPath).placement
        Chip(icon: place.worldID == nil ? "tray" : "folder", text: data.placementLabel(place), tint: .secondary,
             dot: data.world(place.worldID)?.tint)
        ForEach(p.labels, id: \.self) { label in
            Chip(icon: "tag", text: label, tint: .secondary)
        }
    }

    private func add() {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty,
              let task = model.addTask(text) else { return }
        text = ""
        withAnimation { added = "Added “\(task.title)”" }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            withAnimation { added = nil }
        }
    }
}

// MARK: - Daily ring

/// How many tasks are done today out of a daily goal (10 unless changed in Settings).
struct DailyRingWidget: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("dailyGoal") var goal = 10

    var body: some View {
        let data = model.data
        let today = model.today
        let done = data.completions(on: today).count
        let target = max(goal, 1)
        let progress = min(1, Double(done) / Double(target))
        let left = data.due(on: today).count + data.overdue(today: today).count

        GlassCard {
            VStack(spacing: 16) {
                HStack {
                    WidgetTitle("Today's progress")
                    Spacer()
                }
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.08), lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(AngularGradient(colors: [Color(nsColor: NSColor(hex: 0x9B7BEA)),
                                                         Color(nsColor: NSColor(hex: 0x4C9BE8)),
                                                         Color(nsColor: NSColor(hex: 0x4DB38A)),
                                                         Color(nsColor: NSColor(hex: 0x9B7BEA))],
                                                center: .center),
                                style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(duration: 0.6), value: progress)
                    VStack(spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(done)").font(.hqSerif(40))
                            Text("/\(target)").font(.hqSerif(18)).foregroundStyle(.secondary)
                        }
                        Text(done >= target ? "Goal hit" : "done").font(.system(size: 11.5)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 150, height: 150)
                .padding(.vertical, 4)

                HStack {
                    stat("\(left)", left == 1 ? "task left" : "tasks left")
                    Spacer()
                    stat("\(data.streak(today: today))", "day streak")
                }
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.hqSerif(20))
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Calendar

/// A month at a glance with your events and tasks, and the selected day's agenda beside it.
struct CalendarWidget: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var calendar = CalendarStore.shared
    @State var month: Day?
    @State var selected: Day?

    var body: some View {
        let today = model.today
        let shownMonth = month ?? today.withDay(1)
        let day = selected ?? today

        GlassCard(padding: 0) {
            HStack(alignment: .top, spacing: 0) {
                MonthGrid(month: shownMonth, selected: day,
                          onSelect: { selected = $0 },
                          onMove: { step in
                              month = shownMonth.adding(months: step)
                              calendar.load(around: shownMonth.adding(months: step))
                          },
                          onToday: { month = nil; selected = nil })
                    .padding(22)
                    .frame(width: 286)
                Rectangle().fill(Color.primary.opacity(0.06)).frame(width: 1)
                AgendaList(day: day)
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(minHeight: 300, alignment: .top)
        }
        .onAppear { calendar.load(around: shownMonth) }
    }
}

struct MonthGrid: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var calendar = CalendarStore.shared
    let month: Day
    let selected: Day
    let onSelect: (Day) -> Void
    let onMove: (Int) -> Void
    let onToday: () -> Void

    private static let monthNames = ["January", "February", "March", "April", "May", "June", "July",
                                     "August", "September", "October", "November", "December"]

    var body: some View {
        let start = month.startOfWeek
        let columns = Array(repeating: GridItem(.fixed(32), spacing: 2), count: 7)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                Text("\(Self.monthNames[month.month - 1]) \(String(month.year))").font(.hqSerif(19))
                Spacer()
                Button(action: { onMove(-1) }) { Image(systemName: "chevron.left") }
                    .buttonStyle(IconButtonStyle())
                Button("Today", action: onToday)
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.hqAccent)
                Button(action: { onMove(1) }) { Image(systemName: "chevron.right") }
                    .buttonStyle(IconButtonStyle())
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, letter in
                    Text(letter).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.hqTertiary)
                        .frame(height: 16)
                }
                // Keyed by Day, not by number, so they never clash with the letter row's ids.
                ForEach((0..<42).map { start.adding(days: $0) }, id: \.self) { day in
                    DayCell(day: day, inMonth: day.month == month.month, isToday: day == model.today,
                            isSelected: day == selected, dots: dots(for: day))
                        .onTapGesture { onSelect(day) }
                }
            }
        }
    }

    private func dots(for day: Day) -> [Color] {
        var colors: [Color] = calendar.events(on: day).prefix(2).map(\.color)
        let data = model.data
        if let task = data.due(on: day).first {
            colors.append(data.world(task.worldID)?.tint ?? Color.secondary)
        }
        if !data.deadlines(on: day).isEmpty { colors.append(.hqAmber) }
        return Array(colors.prefix(3))
    }
}

struct DayCell: View {
    let day: Day
    let inMonth: Bool
    let isToday: Bool
    let isSelected: Bool
    let dots: [Color]
    @State var hovering = false

    var body: some View {
        VStack(spacing: 3) {
            Text("\(day.day)")
                .font(.system(size: 12, weight: isToday ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isToday ? Color.white : inMonth ? Color.primary : Color.hqTertiary)
                .frame(width: 26, height: 26)
                .background {
                    if isToday {
                        Circle().fill(Color.hqAccent)
                    } else if isSelected {
                        Circle().strokeBorder(Color.hqAccent, lineWidth: 1.2)
                    } else if hovering {
                        Circle().fill(Color.hqHover)
                    }
                }
            HStack(spacing: 2) {
                ForEach(Array(dots.enumerated()), id: \.offset) { _, color in
                    Circle().fill(color).frame(width: 4, height: 4)
                }
            }
            .frame(height: 4)
        }
        .frame(height: 36)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

/// Events and timed tasks for one day, in time order, then the day's other tasks and deadlines.
struct AgendaList: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var calendar = CalendarStore.shared
    let day: Day

    private enum Item: Identifiable {
        case event(CalEvent)
        case task(TaskItem)
        var id: String {
            switch self {
            case .event(let e): return "e" + e.id
            case .task(let t): return "t" + t.id.uuidString
            }
        }
    }

    var body: some View {
        let data = model.data
        let events = calendar.events(on: day)
        let tasks = data.due(on: day)
        let timed = items(events: events.filter { !$0.allDay }, tasks: tasks.filter { $0.due?.time != nil })
        let untimed = tasks.filter { $0.due?.time == nil }
        let deadlines = data.deadlines(on: day)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(day == model.today ? "Today" : Due.dayLabel(day, today: model.today))
                        .font(.system(size: 15, weight: .medium))
                    Text(day.longLabel).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    model.showQuickAdd(day: day)
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(IconButtonStyle())
                .help("Add a task on this day")
            }

            if calendar.access != .granted {
                calendarAccessNote
            }

            VStack(alignment: .leading, spacing: 9) {
                ForEach(events.filter(\.allDay)) { event in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(event.color).frame(width: 3, height: 16)
                        Text(event.title).font(.system(size: 12.5)).lineLimit(1)
                        Spacer()
                        Text("All day").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                ForEach(deadlines) { task in
                    HStack(spacing: 8) {
                        Image(systemName: "flag.checkered").font(.system(size: 10)).foregroundStyle(Color.hqAmber).frame(width: 14)
                        Text("Deadline: " + task.title).font(.system(size: 12.5)).lineLimit(1)
                            .onTapGesture { model.open(task) }
                        Spacer()
                    }
                }
                ForEach(timed) { item in
                    switch item {
                    case .event(let event): eventRow(event)
                    case .task(let task): taskRow(task)
                    }
                }
                if !untimed.isEmpty {
                    if !timed.isEmpty || !events.isEmpty { Rectangle().fill(Color.primary.opacity(0.06)).frame(height: 1).padding(.vertical, 2) }
                    ForEach(untimed.prefix(4)) { task in taskRow(task) }
                    if untimed.count > 4 {
                        Text("+ \(untimed.count - 4) more").font(.system(size: 11.5)).foregroundStyle(Color.hqTertiary)
                            .padding(.leading, 30)
                    }
                }
                if events.isEmpty && tasks.isEmpty && deadlines.isEmpty {
                    Text("Nothing planned. A clear day.").font(.system(size: 12.5)).foregroundStyle(Color.hqTertiary)
                }
            }
        }
    }

    private func items(events: [CalEvent], tasks: [TaskItem]) -> [Item] {
        let calendar = Calendar.hq
        func minutes(_ date: Date) -> Int {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
        let all: [(Int, Item)] = events.map { (minutes($0.start), Item.event($0)) }
            + tasks.map { ($0.due?.time?.minutes ?? 0, Item.task($0)) }
        return all.sorted { $0.0 < $1.0 }.map(\.1)
    }

    private func eventRow(_ event: CalEvent) -> some View {
        HStack(spacing: 8) {
            Text(event.timeLabel).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 48, alignment: .leading)
            RoundedRectangle(cornerRadius: 2).fill(event.color).frame(width: 3, height: 16)
            Text(event.title).font(.system(size: 12.5)).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 0)
        }
    }

    private func taskRow(_ task: TaskItem) -> some View {
        HStack(spacing: 8) {
            Text(task.due?.time?.label ?? "").font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 48, alignment: .leading)
            CheckCircle(priority: task.priority, checked: false) { model.complete(task.id) }
                .scaleEffect(0.85)
            Text(task.title).font(.system(size: 12.5)).lineLimit(1).layoutPriority(1)
                .onTapGesture { model.open(task) }
            Spacer(minLength: 0)
            if let world = model.data.world(task.worldID) { WorldDot(color: world.tint, size: 6) }
        }
    }

    @ViewBuilder private var calendarAccessNote: some View {
        if calendar.access == .unknown {
            Button {
                calendar.requestAccess()
            } label: {
                Label("Show my calendar events", systemImage: "calendar.badge.plus")
            }
            .buttonStyle(SoftButtonStyle())
        } else {
            Text("Calendar access is off. Turn on HQ in System Settings → Privacy & Security → Calendars.")
                .font(.system(size: 11.5))
                .foregroundStyle(Color.hqTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Focus, today, deadlines

struct FocusWidget: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let pinned = model.data.pinned(today: model.today)
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    WidgetTitle("Top 3", detail: "\(pinned.count) of 3")
                    Spacer()
                }
                if pinned.isEmpty {
                    Text("Pin up to three tasks with the ☆ to focus your day.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(Array(pinned.enumerated()), id: \.element.id) { index, task in
                        HStack(spacing: 10) {
                            Text("\(index + 1)").font(.hqSerif(17)).foregroundStyle(Color.hqAccent).frame(width: 14)
                            CheckCircle(priority: task.priority, checked: false) { model.complete(task.id) }
                            Text(task.title).font(.system(size: 13)).lineLimit(2)
                                .onTapGesture { model.open(task) }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }
}

struct TodayTasksWidget: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let data = model.data
        let today = model.today
        let overdue = data.overdue(today: today)
        let tasks = data.due(on: today).filter { $0.pinnedOn != today }

        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    WidgetTitle("Tasks", detail: "\(tasks.count + overdue.count)")
                    Spacer()
                    Button("Open") { model.route = .today }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.hqAccent)
                }
                if !overdue.isEmpty {
                    Button {
                        model.route = .today
                    } label: {
                        Label("\(overdue.count) overdue", systemImage: "exclamationmark.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.hqRed)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(tasks.prefix(5)) { task in
                    HStack(spacing: 10) {
                        CheckCircle(priority: task.priority, checked: false) { model.complete(task.id) }
                        Text(task.title).font(.system(size: 13)).lineLimit(1)
                            .onTapGesture { model.open(task) }
                        Spacer(minLength: 0)
                        if let time = task.due?.time {
                            Text(time.label).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                }
                if tasks.count > 5 {
                    Text("+ \(tasks.count - 5) more").font(.system(size: 11.5)).foregroundStyle(Color.hqTertiary)
                }
                if tasks.isEmpty && overdue.isEmpty {
                    Text("All clear for today.").font(.system(size: 12.5)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct DeadlinesWidget: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let today = model.today
        let items = model.data.deadlines(today: today, within: 14)
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                WidgetTitle("Deadlines", detail: items.isEmpty ? nil : "\(items.count)")
                if items.isEmpty {
                    Text("Nothing due in the next two weeks. Add one with {date} in a task, like {20 dec}.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(items.prefix(6)) { task in
                    let left = task.daysToDeadline(today: today) ?? 0
                    Button {
                        model.open(task)
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "flag.checkered")
                                .font(.system(size: 10.5))
                                .foregroundStyle(left < 0 ? Color.hqRed : left <= 2 ? Color.hqAmber : Color.secondary)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(task.title).font(.system(size: 12.5)).lineLimit(2).multilineTextAlignment(.leading)
                                Text(TaskMeta.deadlineText(left, task.deadline!, today: today))
                                    .font(.system(size: 11))
                                    .foregroundStyle(left < 0 ? Color.hqRed : left <= 2 ? Color.hqAmber : Color.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
