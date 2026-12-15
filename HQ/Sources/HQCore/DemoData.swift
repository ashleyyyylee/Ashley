import Foundation

extension HQData {
    /// Made-up tasks for screenshots and trying the app with `-HQDemo YES`. None of it is real data.
    public static func demo(today: Day, now: Date = Date()) -> HQData {
        var data = HQData.seeded()
        let w = data.orderedWorlds.map(\.id)
        let chase = w[0], content = w[1], client = w[2], admin = w[3], planning = w[4]

        let deals = data.addProject(name: "Brand deals", worldID: chase)
        data.setViewStyle(.board, for: deals.id)
        let pitch = data.addSection(name: "To pitch", projectID: deals.id)
        let talking = data.addSection(name: "Talking", projectID: deals.id)
        let signed = data.addSection(name: "Signed", projectID: deals.id)
        let classes = data.addProject(name: "Classes", worldID: chase)
        let reels = data.addProject(name: "Reels", worldID: content)
        let ideas = data.addSection(name: "Ideas", projectID: reels.id)
        let filming = data.addSection(name: "Filming", projectID: reels.id)
        let editing = data.addSection(name: "Editing", projectID: reels.id)
        _ = data.addProject(name: "Threads", worldID: content)
        let ugc = data.addProject(name: "UGC ads", worldID: client)
        let os = data.addProject(name: "Content OS", worldID: client)
        let bills = data.addProject(name: "Bills", worldID: admin)
        _ = data.addProject(name: "Home", worldID: admin)
        let goals = data.addProject(name: "2027 goals", worldID: planning)

        func add(_ title: String, _ placement: Placement, due: Int? = nil, time: TimeOfDay? = nil, priority: Int = 4,
                 repeat rule: RecurrenceRule? = nil, repeatText: String? = nil, labels: [String] = [],
                 pinned: Bool = false, deadline: Int? = nil, reminders: [TaskReminder] = []) -> UUID {
            var task = TaskItem(title: title, worldID: placement.worldID, projectID: placement.projectID,
                                sectionID: placement.sectionID, priority: priority,
                                due: due.map { Due(day: today.adding(days: $0), time: time) },
                                recurrence: rule, recurrenceText: repeatText, labels: labels,
                                order: data.nextOrder(in: placement), createdAt: now)
            if pinned { task.pinnedOn = today }
            task.deadline = deadline.map { today.adding(days: $0) }
            task.reminders = reminders
            if let rule, let day = task.due?.day { task.recurrence = rule.anchored(to: day) }
            data.tasks.append(task)
            return task.id
        }
        func at(_ project: Project, _ section: ProjectSection? = nil) -> Placement {
            Placement(worldID: project.worldID, projectID: project.id, sectionID: section?.id)
        }

        _ = add("Send invoice for the activewear collab", at(deals, signed), due: -1, priority: 1, labels: ["admin"],
                deadline: 2)
        _ = add("Reply to the hydration brand about rates", at(deals, talking), due: 0, time: TimeOfDay(hour: 11), priority: 2)
        _ = add("Shortlist three studio partners to pitch", at(deals, pitch), due: 3)
        _ = add("Draft the January partnership deck", at(deals, pitch), deadline: 9)
        _ = add("Teach the 7am rhythm ride", at(classes), due: 0, time: TimeOfDay(hour: 7),
                repeat: .init(frequency: .weekly, weekdays: [3, 5]), repeatText: "every tue, thu")
        _ = add("Build the Saturday playlist", at(classes), due: 2, priority: 3)
        let reel = add("Film: morning ride routine Reel", at(reels, filming), due: 0, time: TimeOfDay(hour: 15),
                       priority: 1, pinned: true, reminders: [TaskReminder(minutesBefore: 30)])
        _ = add("Hook ideas for the year-in-review carousel", at(reels, ideas), due: 1)
        _ = add("Edit the studio tour Reel", at(reels, editing), due: 4, priority: 2)
        _ = add("Script three UGC hooks for the skincare brief", at(ugc), due: 0, priority: 1, pinned: true, deadline: 1)
        _ = add("Content OS call prep", at(os), due: 1, time: TimeOfDay(hour: 10), labels: ["calls"])
        _ = add("Pay the credit card bill", at(bills), due: -2, priority: 1,
                repeat: .init(frequency: .monthly), repeatText: "every month")
        _ = add("Renew car insurance", at(bills), due: 6, deadline: 12)
        _ = add("Plan Q1 goals", at(goals), due: 0, pinned: true)
        _ = add("Weekly review", Placement(worldID: planning), due: 5,
                repeat: .init(frequency: .weekly, weekdays: [1]), repeatText: "every sunday")
        _ = add("Book a dentist appointment", .inbox)
        _ = add("Look into a podcast mic", .inbox, priority: 3)

        _ = data.addSubtask(title: "Set up lights", to: reel, now: now)
        _ = data.addSubtask(title: "Record voiceover", to: reel, now: now)

        // A few days of history for the Completed view, the streak and today's ring.
        let doneToday = ["Post the Tuesday carousel", "Reply to Mel", "Pay the phone bill", "Upload class playlist",
                         "Approve UGC edits"]
        for (index, title) in doneToday.enumerated() {
            let when = now.addingTimeInterval(-Double(index + 1) * 1800)
            guard Day(when) == today else { continue }
            data.completions.append(CompletionRecord(taskID: nil, title: title, worldID: index % 2 == 0 ? content : admin,
                                                     projectID: nil, completedAt: when))
        }
        for daysAgo in 0..<4 {
            let when = Calendar.hq.date(byAdding: .day, value: -daysAgo, to: now)!
            data.completions.append(CompletionRecord(taskID: nil, title: daysAgo == 0 ? "Post the Tuesday carousel" : "Teach the 7am ride",
                                                     worldID: daysAgo == 0 ? content : chase, projectID: nil,
                                                     completedAt: when))
        }
        return data
    }
}
