import AppKit
import SwiftUI
import HQCore

/// A borderless floating panel that can take typing even while another app is in front.
final class QuickAddPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class QuickAddController {
    private var panel: QuickAddPanel?
    private var observer: NSObjectProtocol?

    func show(model: AppModel, placement: Placement?, day: Day?, text: String) {
        close()
        let panel = QuickAddPanel(contentRect: NSRect(x: 0, y: 0, width: 700, height: 190),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = QuickAddView(placement: placement, defaultDay: day, initialText: text) { [weak self] in
            self?.close()
        }
        .environmentObject(model)
        .preferredColorScheme(Appearance.current.colorScheme)
        let hosting = NSHostingView(rootView: view)
        panel.contentView = hosting
        let size = hosting.fittingSize
        if size.width > 100, size.height > 50 { panel.setContentSize(size) }

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2,
                                         y: frame.maxY - frame.height * 0.22 - panel.frame.height))
        }
        panel.makeKeyAndOrderFront(nil)
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel,
                                                          queue: .main) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
        self.panel = panel
    }

    func close() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

struct QuickAddView: View {
    @EnvironmentObject var model: AppModel
    let placement: Placement?
    let defaultDay: Day?
    let initialText: String
    let onClose: () -> Void

    @State var text = ""
    @FocusState var focused: Bool

    init(placement: Placement?, defaultDay: Day?, initialText: String, onClose: @escaping () -> Void) {
        self.placement = placement
        self.defaultDay = defaultDay
        self.initialText = initialText
        self.onClose = onClose
        _text = State(initialValue: initialText)
    }

    private var parsed: ParsedTask { QuickAddParser(today: model.today).parse(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(Color.hqAccent)
                TextField("New task", text: $text, prompt: Text("Try “Invoice brand deal fri 3pm p1 #Chase @admin”"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 18))
                    .focused($focused)
                    .onSubmit(add)
            }
            HStack(spacing: 6) {
                chips
                Spacer(minLength: 12)
                Text("↩ add   esc close")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.hqTertiary)
            }
            .frame(height: 24)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(width: 640, alignment: .leading)
        .background(Color.hqPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.hqStroke))
        .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
        .padding(30)
        .background(
            Button("", action: onClose).keyboardShortcut(.cancelAction).opacity(0)
        )
        .onExitCommand(perform: onClose)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
        }
    }

    @ViewBuilder private var chips: some View {
        let p = parsed
        let due = p.due ?? defaultDay.map { Due(day: $0) }
        if let due {
            Chip(icon: "calendar", text: due.label(today: model.today),
                 tint: due.day < model.today ? .hqRed : .hqGreen)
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
        placementChip(p)
        ForEach(p.labels, id: \.self) { label in
            Chip(icon: "tag", text: label, tint: .secondary)
        }
    }

    @ViewBuilder private func placementChip(_ p: ParsedTask) -> some View {
        let data = model.data
        if p.projectPath.isEmpty {
            let place = placement ?? .inbox
            Chip(icon: place.worldID == nil ? "tray" : "folder", text: data.placementLabel(place), tint: .secondary,
                 dot: data.world(place.worldID)?.tint)
        } else {
            let resolved = data.resolve(path: p.projectPath)
            if resolved.unmatched {
                Chip(icon: "questionmark.folder", text: "No “\(p.projectPath.joined(separator: "/"))” · Inbox", tint: .hqAmber)
            } else if let name = resolved.newProjectName {
                Chip(icon: "folder.badge.plus", text: "New project “\(name)” in \(data.placementLabel(resolved.placement))",
                     tint: .secondary, dot: data.world(resolved.placement.worldID)?.tint)
            } else {
                Chip(icon: "folder", text: data.placementLabel(resolved.placement), tint: .secondary,
                     dot: data.world(resolved.placement.worldID)?.tint)
            }
        }
    }

    private func add() {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.addTask(text, fallback: placement ?? .inbox, defaultDay: defaultDay)
        text = ""
        onClose()
    }
}

struct Chip: View {
    let icon: String
    let text: String
    var tint: Color
    var dot: Color?

    var body: some View {
        HStack(spacing: 5) {
            if let dot {
                WorldDot(color: dot, size: 6)
            } else {
                Image(systemName: icon).font(.system(size: 10, weight: .medium)).foregroundStyle(tint)
            }
            Text(text).font(.system(size: 11.5)).foregroundStyle(Color.primary.opacity(0.85)).lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.hqCard, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.hqStroke))
    }
}
