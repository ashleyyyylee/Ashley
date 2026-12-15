import SwiftUI
import HQCore

struct TodayView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("userName") private var name = "Ashley"
    @AppStorage("todayGrouping") private var grouping = "list"

    var body: some View {
        let data = model.data
        let today = model.today
        let overdue = data.overdue(today: today)
        let dueToday = data.due(on: today)

        Page {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(greeting), \(name)").font(.hqTitle)
                Text(today.longLabel).font(.system(size: 13)).foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 32) {
                    TopThreeCard()

                    if data.tasks.isEmpty {
                        WelcomeCard()
                    }

                    if !overdue.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                SectionLabel("Overdue", detail: "\(overdue.count)")
                                Spacer()
                                Menu {
                                    Button("Move all to today") { model.rescheduleOverdue(to: today) }
                                    Button("Move all to tomorrow") { model.rescheduleOverdue(to: today.adding(days: 1)) }
                                    Button("Move all to next week") { model.rescheduleOverdue(to: model.nextMonday) }
                                } label: {
                                    Label("Reschedule all", systemImage: "calendar.badge.clock")
                                }
                                .menuStyle(.button)
                                .buttonStyle(SoftButtonStyle())
                                .menuIndicator(.hidden)
                                .fixedSize()
                            }
                            TaskListCard(tasks: overdue)
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            SectionLabel("Today", detail: dueToday.isEmpty ? nil : "\(dueToday.count)")
                            Spacer()
                            PillSegments(selection: $grouping, options: ["list", "worlds"]) { $0 == "list" ? "List" : "By world" }
                        }
                        if grouping == "worlds" && !dueToday.isEmpty {
                            byWorld(dueToday)
                        } else {
                            TaskListCard(tasks: dueToday, showDate: false,
                                         onAdd: { model.showQuickAdd(day: today) })
                            if dueToday.isEmpty {
                                Text("Nothing else due today. Enjoy the space.")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Color.hqTertiary)
                                    .padding(.leading, 4)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 16) {
                    StatsCard()
                    ComingUpCard()
                }
                .frame(width: 250)
            }
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }

    @ViewBuilder private func byWorld(_ tasks: [TaskItem]) -> some View {
        let data = model.data
        let worlds = data.orderedWorlds.filter { world in tasks.contains { $0.worldID == world.id } }
        let inbox = tasks.filter { $0.worldID == nil }
        VStack(alignment: .leading, spacing: 18) {
            ForEach(worlds) { world in
                let items = tasks.filter { $0.worldID == world.id }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        WorldDot(color: world.tint)
                        Text(world.name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
                    }
                    .padding(.leading, 4)
                    TaskListCard(tasks: items, showPlacement: false, showDate: false)
                }
            }
            if !inbox.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Inbox").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary).padding(.leading, 4)
                    TaskListCard(tasks: inbox, showPlacement: false, showDate: false)
                }
            }
        }
    }
}

/// Up to three pinned tasks for today, in a soft lavender card.
struct TopThreeCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let pinned = model.data.pinned(today: model.today)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today's top 3").font(.hqSerif(24))
                Spacer()
                Text("\(pinned.count) of 3").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            if pinned.isEmpty {
                Text("Pin up to three tasks with the ☆ to focus your day.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(pinned.enumerated()), id: \.element.id) { index, task in
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.hqSerif(18))
                                .foregroundStyle(Color.hqAccent)
                                .frame(width: 16)
                            CheckCircle(priority: task.priority, checked: false) { model.complete(task.id) }
                            Text(task.title)
                                .font(.system(size: 14))
                                .lineLimit(1)
                                .onTapGesture { model.open(task) }
                            Spacer()
                            if let time = task.due?.time {
                                Text(time.label).font(.system(size: 12)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color.hqAccentSoft, Color.hqCard], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hqStroke))
    }
}

/// Big serif numbers, like Wispr's stats card.
struct StatsCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let data = model.data
        let today = model.today
        let left = data.due(on: today).count + data.overdue(today: today).count
        let done = data.completions(on: today).count
        let streak = data.streak(today: today)
        let next = data.due(on: today).first { task in
            guard let time = task.due?.time else { return false }
            return Due(day: today, time: time).date() > Date()
        }

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                stat(left, left == 1 ? "task left" : "tasks left")
                stat(done, "done today")
                stat(streak, "day streak")
            }
            .padding(22)
            Rectangle().fill(Color.hqStroke).frame(height: 1)
            VStack(alignment: .leading, spacing: 6) {
                Text("Next up").font(.system(size: 13, weight: .medium))
                if let next, let time = next.due?.time {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(time.label).font(.system(size: 12)).foregroundStyle(Color.hqAccent)
                        Text(next.title).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(2)
                    }
                } else {
                    Text("Nothing else timed today.").font(.system(size: 12.5)).foregroundStyle(.secondary)
                }
            }
            .padding(22)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.hqCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hqStroke))
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(value)").font(.hqSerif(28))
            Text(label).font(.system(size: 13)).foregroundStyle(.secondary)
        }
    }
}

/// How busy the next few days are.
struct ComingUpCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let data = model.data
        VStack(alignment: .leading, spacing: 10) {
            Text("Coming up").font(.system(size: 13, weight: .medium))
            ForEach(1..<5, id: \.self) { offset in
                let day = model.today.adding(days: offset)
                let count = data.due(on: day).count
                HStack {
                    Text(Due.dayLabel(day, today: model.today)).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    Spacer()
                    Text(count == 0 ? "—" : "\(count)")
                        .font(.system(size: 12.5))
                        .monospacedDigit()
                        .foregroundStyle(count == 0 ? Color.hqTertiary : Color.primary)
                }
            }
            Button("See upcoming") { model.route = .upcoming }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Color.hqAccent)
                .padding(.top, 2)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.hqCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hqStroke))
    }
}

/// Shown until the first task exists.
struct WelcomeCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Card(padding: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Bring your Todoist tasks over").font(.hqSerif(20))
                Text("Projects, sections, subtasks, repeat rules, labels and comments come across in one go. Nothing in Todoist is changed.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("Import from Todoist") { model.showingImport = true }
                        .buttonStyle(SoftButtonStyle())
                    Button("Or add a task  ⌥ Space") { model.showQuickAdd() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
        }
    }
}
