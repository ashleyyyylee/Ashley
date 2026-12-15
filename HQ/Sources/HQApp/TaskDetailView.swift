import SwiftUI
import HQCore

/// Everything about one task. Changes apply when you press Save.
struct TaskDetailView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss

    @State var draft: TaskItem
    @State var hasDate: Bool
    @State var hasTime: Bool
    @State var day: Date
    @State var time: Date
    @State var repeatText: String
    @State var labelsText: String
    @State var hasDeadline: Bool
    @State var deadlineDate: Date
    @State var newReminder = ""
    @State var newSubtask = ""
    @State var newComment = ""

    init(task: TaskItem) {
        _draft = State(initialValue: task)
        _hasDate = State(initialValue: task.due != nil)
        _hasTime = State(initialValue: task.due?.time != nil)
        let due = task.due ?? Due(day: Day(Date()), time: TimeOfDay(hour: 9))
        _day = State(initialValue: due.day.date())
        _time = State(initialValue: Due(day: due.day, time: due.time ?? TimeOfDay(hour: 9)).date())
        _repeatText = State(initialValue: task.recurrenceText ?? task.recurrence?.summary.lowercased() ?? "")
        _labelsText = State(initialValue: task.labels.joined(separator: ", "))
        _hasDeadline = State(initialValue: task.deadline != nil)
        _deadlineDate = State(initialValue: (task.deadline ?? task.due?.day ?? Day(Date()).adding(days: 7)).date())
    }

    /// "30m", "1h", "1 day", "fri 9am", "3pm" typed in the reminder field.
    private var parsedReminder: TaskReminder? {
        let text = newReminder.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let parsed = QuickAddParser(today: model.today).parse("!" + text)
        guard parsed.title.isEmpty, var reminder = parsed.reminders.first else { return nil }
        // A bare time means that time on the task's own day.
        if let at = reminder.at, Self.isBareTime(text) {
            reminder.at = Due(day: hasDate ? Day(day) : model.today, time: at.time)
        }
        return reminder
    }

    private static func isBareTime(_ text: String) -> Bool {
        var t = text.lowercased().replacingOccurrences(of: " ", with: "")
        if t.hasPrefix("at") { t = String(t.dropFirst(2)) }
        if t == "noon" || t == "midnight" { return true }
        if t.hasSuffix("am") || t.hasSuffix("pm") { t = String(t.dropLast(2)) } else if !t.contains(":") { return false }
        return !t.isEmpty && t.allSatisfy { $0.isNumber || $0 == ":" || $0 == "." }
    }

    private func addReminder(_ reminder: TaskReminder) {
        guard !draft.reminders.contains(where: { $0.minutesBefore == reminder.minutesBefore && $0.at == reminder.at }) else { return }
        draft.reminders.append(reminder)
    }

    private var parsedRule: RecurrenceRule? {
        let text = repeatText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return QuickAddParser(today: model.today).parse(text).recurrence
    }

    var body: some View {
        let data = model.data
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .top, spacing: 12) {
                        CheckCircle(priority: draft.priority, checked: draft.isCompleted) {
                            model.complete(draft.id)
                            dismiss()
                        }
                        .padding(.top, 5)
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Task name", text: $draft.title, axis: .vertical)
                                .textFieldStyle(.plain)
                                .font(.system(size: 20, weight: .medium))
                            TextField("Notes", text: $draft.notes, axis: .vertical)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(1...10)
                        }
                    }

                    Card(padding: 18) {
                        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 14) {
                            GridRow {
                                fieldLabel("Date")
                                HStack(spacing: 10) {
                                    Toggle("", isOn: $hasDate).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                                    if hasDate {
                                        DatePicker("", selection: $day, displayedComponents: .date).labelsHidden().fixedSize()
                                        Toggle("Time", isOn: $hasTime).toggleStyle(.checkbox)
                                        if hasTime {
                                            DatePicker("", selection: $time, displayedComponents: .hourAndMinute)
                                                .labelsHidden().fixedSize()
                                        }
                                    }
                                }
                            }
                            GridRow {
                                fieldLabel("Deadline")
                                HStack(spacing: 10) {
                                    Toggle("", isOn: $hasDeadline).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                                    if hasDeadline {
                                        DatePicker("", selection: $deadlineDate, displayedComponents: .date).labelsHidden().fixedSize()
                                        Text("the day it must be done by")
                                            .font(.system(size: 11.5)).foregroundStyle(Color.hqTertiary)
                                    }
                                }
                            }
                            GridRow {
                                fieldLabel("Reminders")
                                reminderEditor
                            }
                            GridRow {
                                fieldLabel("Repeat")
                                VStack(alignment: .leading, spacing: 4) {
                                    TextField("e.g. every 2 weeks on mon", text: $repeatText)
                                        .textFieldStyle(.roundedBorder)
                                    if !repeatText.trimmingCharacters(in: .whitespaces).isEmpty {
                                        Text(parsedRule?.summary ?? "Not understood. Try “every mon, thu” or “every month on the 1st”.")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(parsedRule == nil ? Color.hqAmber : Color.secondary)
                                    }
                                }
                            }
                            GridRow {
                                fieldLabel("Priority")
                                Picker("", selection: $draft.priority) {
                                    Text("P1").tag(1)
                                    Text("P2").tag(2)
                                    Text("P3").tag(3)
                                    Text("None").tag(4)
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width: 240)
                            }
                            GridRow {
                                fieldLabel("Where")
                                Menu {
                                    PlacementMenuItems { place in
                                        draft.worldID = place.worldID
                                        draft.projectID = place.projectID
                                        draft.sectionID = place.sectionID
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        if let world = data.world(draft.worldID) { WorldDot(color: world.tint) }
                                        Text(data.placementLabel(data.placement(of: draft)))
                                    }
                                }
                                .fixedSize()
                                .disabled(draft.parentID != nil)
                            }
                            GridRow {
                                fieldLabel("Labels")
                                TextField("e.g. admin, calls", text: $labelsText).textFieldStyle(.roundedBorder)
                            }
                        }
                    }

                    if draft.parentID == nil {
                        subtasks
                    }
                    comments
                }
                .padding(28)
            }

            Rectangle().fill(Color.hqStroke).frame(height: 1)
            HStack {
                Button("Delete", role: .destructive) {
                    model.delete(draft.id)
                    dismiss()
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.hqRed)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .frame(width: 600, height: 700)
        .background(Color.hqPanel)
    }

    private var reminderEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !draft.reminders.isEmpty {
                FlowRow(spacing: 6) {
                    ForEach(draft.reminders) { reminder in
                        HStack(spacing: 5) {
                            Image(systemName: "bell").font(.system(size: 9.5))
                            Text(reminder.label(today: model.today)).font(.system(size: 11.5))
                            Button {
                                draft.reminders.removeAll { $0.id == reminder.id }
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.hqTertiary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.hqCard, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.hqStroke))
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("e.g. 30m, 1h, 1 day, fri 9am", text: $newReminder)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        if let r = parsedReminder { addReminder(r); newReminder = "" }
                    }
                Menu("Add") {
                    Button("At due time") { addReminder(TaskReminder(minutesBefore: 0)) }
                    Button("15 min before") { addReminder(TaskReminder(minutesBefore: 15)) }
                    Button("30 min before") { addReminder(TaskReminder(minutesBefore: 30)) }
                    Button("1 hr before") { addReminder(TaskReminder(minutesBefore: 60)) }
                    Button("1 day before") { addReminder(TaskReminder(minutesBefore: 1440)) }
                }
                .fixedSize()
            }
            if !newReminder.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(parsedReminder.map { "Press Return to add: " + $0.label(today: model.today) }
                     ?? "Not understood. Try “30m”, “2h”, “1 day” or “fri 9am”.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(parsedReminder == nil ? Color.hqAmber : Color.secondary)
            }
            if !hasDate && draft.reminders.contains(where: { $0.minutesBefore != nil }) {
                Text("“Before” reminders need a date.").font(.system(size: 11.5)).foregroundStyle(Color.hqAmber)
            }
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 12.5)).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
    }

    private var subtasks: some View {
        let subs = model.data.subtasks(of: draft.id)
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Subtasks", detail: subs.isEmpty ? nil : "\(subs.filter(\.isCompleted).count)/\(subs.count)")
            Card {
                ForEach(Array(subs.enumerated()), id: \.element.id) { index, sub in
                    if index > 0 { RowDivider() }
                    HStack(spacing: 12) {
                        CheckCircle(priority: sub.priority, checked: sub.isCompleted) {
                            if sub.isCompleted { model.uncomplete(sub.id) } else { model.complete(sub.id) }
                        }
                        Text(sub.title)
                            .font(.hqBody)
                            .strikethrough(sub.isCompleted)
                            .foregroundStyle(sub.isCompleted ? Color.secondary : Color.primary)
                        Spacer()
                        Button {
                            model.delete(sub.id)
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .buttonStyle(IconButtonStyle())
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                }
                if !subs.isEmpty { RowDivider() }
                HStack(spacing: 12) {
                    Image(systemName: "plus").font(.system(size: 12)).foregroundStyle(Color.hqTertiary).frame(width: 18)
                    TextField("Add a subtask", text: $newSubtask)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            let title = newSubtask.trimmingCharacters(in: .whitespaces)
                            guard !title.isEmpty else { return }
                            model.change { $0.addSubtask(title: title, to: draft.id) }
                            newSubtask = ""
                        }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }
        }
    }

    private var comments: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Comments", detail: draft.comments.isEmpty ? nil : "\(draft.comments.count)")
            Card {
                ForEach(draft.comments) { comment in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(comment.text).font(.system(size: 13)).textSelection(.enabled)
                        Text(comment.date, format: .dateTime.day().month().hour().minute())
                            .font(.hqMeta)
                            .foregroundStyle(Color.hqTertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    RowDivider(inset: 16)
                }
                TextField("Add a comment", text: $newComment, axis: .vertical)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .onSubmit {
                        let text = newComment.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        draft.comments.append(Comment(text: text))
                        newComment = ""
                    }
            }
        }
    }

    private func save() {
        var task = draft
        task.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if task.title.isEmpty { task.title = "Untitled" }
        let comment = newComment.trimmingCharacters(in: .whitespacesAndNewlines)
        if !comment.isEmpty { task.comments.append(Comment(text: comment)) }

        let text = repeatText.trimmingCharacters(in: .whitespaces)
        task.recurrenceText = text.isEmpty ? nil : text
        task.recurrence = parsedRule

        if hasDate {
            let parts = Calendar.hq.dateComponents([.hour, .minute], from: time)
            task.due = Due(day: Day(day), time: hasTime ? TimeOfDay(hour: parts.hour ?? 9, minute: parts.minute ?? 0) : nil)
        } else if let rule = task.recurrence {
            task.due = Due(day: rule.first(onOrAfter: model.today))
        } else {
            task.due = nil
        }
        task.deadline = hasDeadline ? Day(deadlineDate) : nil
        if let r = parsedReminder, !task.reminders.contains(where: { $0.minutesBefore == r.minutesBefore && $0.at == r.at }) {
            task.reminders.append(r)
        }
        task.labels = labelsText.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "@")) }
            .filter { !$0.isEmpty }
        model.update(task)
        dismiss()
    }
}
