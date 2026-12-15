import AppKit
import SwiftUI
import HQCore

/// One-time move from Todoist: paste the token, check where each project goes, import.
struct ImportView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    enum Stage {
        case token
        case loading(String)
        case preview(TodoistSnapshot, TodoistImportPlan)
        case done(TodoistImportSummary)
    }

    @State private var stage: Stage = .token
    @State private var token = Keychain.get("todoist") ?? ""
    @State private var error: String?
    @State private var targets: [String: ImportTarget] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Import from Todoist").font(.hqSerif(24))
                    Text("Nothing in Todoist is changed or deleted. Running it again only adds what's new.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(28)

            Rectangle().fill(Color.hqStroke).frame(height: 1)

            Group {
                switch stage {
                case .token: tokenStep
                case .loading(let message): loadingStep(message)
                case .preview(let snapshot, let plan): previewStep(snapshot, plan)
                case .done(let summary): doneStep(summary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 640, height: 600)
        .background(Color.hqPanel)
        .onAppear {
            if model.isDemo, case .token = stage { showDemoPreview() }
        }
    }

    // MARK: Steps

    private var tokenStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("1. In Todoist, open Settings → Integrations → Developer and copy your API token.")
                Text("2. Paste it here. It is kept in your Mac's Keychain.")
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)

            SecureField("API token", text: $token)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13, design: .monospaced))
                .onSubmit(fetch)

            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.hqRed)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            HStack {
                Button("Open Todoist settings") {
                    NSWorkspace.shared.open(URL(string: "https://app.todoist.com/app/settings/integrations/developer")!)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.hqAccent)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Read my Todoist", action: fetch)
                    .keyboardShortcut(.defaultAction)
                    .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(28)
    }

    private func loadingStep(_ message: String) -> some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.small)
            Text(message).font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func previewStep(_ snapshot: TodoistSnapshot, _ plan: TodoistImportPlan) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(plan.taskCount) tasks · \(plan.roots.count) projects · \(plan.sectionCount) sections · \(plan.commentCount) comments")
                    .font(.system(size: 13, weight: .medium))
                Text(plan.completedCount > 0
                     ? "Plus \(plan.completedCount) tasks completed in the last 12 months, for your Completed list."
                     : "Choose a world for each project. Sub-projects and sections come along.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(plan.roots.enumerated()), id: \.element.id) { index, root in
                        if index > 0 { RowDivider(inset: 0) }
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(root.name).font(.system(size: 13.5, weight: .medium))
                                Text(detail(root)).font(.system(size: 11.5)).foregroundStyle(Color.hqTertiary)
                            }
                            Spacer()
                            Picker("", selection: binding(for: root)) {
                                Text("Inbox").tag(ImportTarget.inbox)
                                Divider()
                                ForEach(model.data.orderedWorlds) { world in
                                    Text(world.name).tag(ImportTarget.world(world.id))
                                }
                                Divider()
                                Text("Don't import").tag(ImportTarget.skip)
                            }
                            .labelsHidden()
                            .frame(width: 230)
                        }
                        .padding(.vertical, 10)
                    }
                }
                .padding(.horizontal, 28)
            }

            Rectangle().fill(Color.hqStroke).frame(height: 1)
            HStack {
                Text("Projects sent to the Inbox keep their name as a label.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.hqTertiary)
                Spacer()
                Button("Back") { stage = .token }
                Button("Import") { apply(snapshot) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
        }
    }

    private func doneStep(_ summary: TodoistImportSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(summary.tasksAdded)").font(.hqSerif(40))
                Text("tasks imported").font(.system(size: 15)).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("\(summary.projectsAdded) projects, \(summary.sectionsAdded) sections, \(summary.completedAdded) completed tasks")
                if summary.tasksAlreadyThere > 0 {
                    Text("\(summary.tasksAlreadyThere) were already in HQ and were left as they are.")
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)

            if !summary.warnings.isEmpty {
                SectionLabel("Worth a look", detail: "\(summary.warnings.count)")
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(summary.warnings, id: \.self) { warning in
                            Text("• " + warning).font(.system(size: 12.5)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer()
            HStack {
                Spacer()
                Button("Done") {
                    model.route = .today
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
    }

    // MARK: Actions

    private func detail(_ root: TodoistImportPlan.Root) -> String {
        var parts = [root.taskCount == 1 ? "1 task" : "\(root.taskCount) tasks"]
        if root.subprojectCount > 0 { parts.append(root.subprojectCount == 1 ? "1 sub-project" : "\(root.subprojectCount) sub-projects") }
        if root.isInbox { parts.append("your Todoist Inbox") }
        return parts.joined(separator: " · ")
    }

    private func binding(for root: TodoistImportPlan.Root) -> Binding<ImportTarget> {
        Binding(get: { targets[root.id] ?? root.suggested }, set: { targets[root.id] = $0 })
    }

    private func fetch() {
        let clean = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        error = nil
        Keychain.set(clean, for: "todoist")
        stage = .loading("Connecting to Todoist…")
        let worlds = model.data.worlds
        Task {
            do {
                let snapshot = try await TodoistClient(token: clean).fetchEverything { message in
                    Task { @MainActor in
                        if case .loading = stage { stage = .loading(message) }
                    }
                }
                let plan = TodoistImporter.plan(snapshot, worlds: worlds)
                await MainActor.run {
                    targets = Dictionary(plan.roots.map { ($0.id, $0.suggested) }, uniquingKeysWith: { a, _ in a })
                    stage = .preview(snapshot, plan)
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                    stage = .token
                }
            }
        }
    }

    private func apply(_ snapshot: TodoistSnapshot) {
        var summary = TodoistImportSummary()
        model.change { data in
            summary = TodoistImporter.apply(snapshot, targets: targets, into: &data, today: model.today)
        }
        model.saveNow()
        stage = .done(summary)
    }

    private func showDemoPreview() {
        let snapshot = TodoistSnapshot(
            projects: [
                TodoistProject(id: "1", name: "Inbox", order: 0, isInbox: true),
                TodoistProject(id: "2", name: "Chase studio", order: 1),
                TodoistProject(id: "3", name: "Instagram content", order: 2),
                TodoistProject(id: "4", name: "UGC clients", order: 3),
                TodoistProject(id: "5", name: "Bills & admin", order: 4),
                TodoistProject(id: "6", name: "2027 goals", order: 5),
                TodoistProject(id: "7", name: "Travel", order: 6),
            ],
            tasks: (0..<42).map { TodoistTask(id: "t\($0)", projectID: "\(2 + $0 % 6)", content: "Task \($0)") }
        )
        let plan = TodoistImporter.plan(snapshot, worlds: model.data.worlds)
        targets = Dictionary(plan.roots.map { ($0.id, $0.suggested) }, uniquingKeysWith: { a, _ in a })
        stage = .preview(snapshot, plan)
    }
}
