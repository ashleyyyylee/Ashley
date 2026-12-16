import AppKit
import SwiftUI
import HQCore
import UserNotifications

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    static var current: Appearance {
        Appearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .system
    }
}

@main
struct HQApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared
    @AppStorage("appearance") var appearance = Appearance.system.rawValue

    private var scheme: ColorScheme? { Appearance(rawValue: appearance)?.colorScheme }

    var body: some Scene {
        Window("HQ", id: "main") {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(scheme)
                .frame(minWidth: 1000, minHeight: 660)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Task") { model.showQuickAdd() }
                    .keyboardShortcut("n")
                Button("Import from Todoist…") { model.showingImport = true }
            }
            CommandMenu("Go") {
                Button("Home") { model.route = .home }.keyboardShortcut("0")
                Button("Today") { model.route = .today }.keyboardShortcut("1")
                Button("Upcoming") { model.route = .upcoming }.keyboardShortcut("2")
                Button("Inbox") { model.route = .inbox }.keyboardShortcut("3")
                Button("Completed") { model.route = .completed }.keyboardShortcut("4")
                Divider()
                Button("Ask Jarvis") {
                    model.route = .home
                    JarvisStore.shared.focusAsk()
                }
                .keyboardShortcut("j")
                Button("Brief Me") {
                    model.route = .home
                    JarvisStore.shared.brief()
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .preferredColorScheme(scheme)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var hotKey: HotKey?
    private var registeredShortcut: ShortcutPreset?
    private var defaultsObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if Notifier.available {
            UNUserNotificationCenter.current().delegate = self
            Notifier.requestPermission()
        }
        registerShortcut()
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                  object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.registerShortcut() }
        }
        Notifier.reschedule(AppModel.shared.data, today: AppModel.shared.today)
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.saveNow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        true
    }

    private func registerShortcut() {
        let preset = ShortcutPreset.current
        guard preset != registeredShortcut else { return }
        hotKey = nil
        hotKey = HotKey(keyCode: preset.keyCode, modifiers: preset.modifiers) {
            Task { @MainActor in AppModel.shared.showQuickAdd() }
        }
        registeredShortcut = preset
    }

    // Show reminders even while HQ is in front.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var jarvis = JarvisStore.shared
    @State var apiKey = ""
    @AppStorage("userName") var name = "Ashley"
    @AppStorage("appearance") var appearance = Appearance.system.rawValue
    @AppStorage("quickAddShortcut") var shortcut = ShortcutPreset.optionSpace.rawValue
    @AppStorage("morningSummary") var morningSummary = true
    @AppStorage("morningSummaryHour") var summaryHour = 8
    @AppStorage("dailyGoal") var dailyGoal = 10

    var body: some View {
        Form {
            Section("You") {
                TextField("Name on the Home screen", text: $name)
                Stepper("Daily goal: \(dailyGoal) tasks", value: $dailyGoal, in: 1...50)
            }
            Section {
                if jarvis.hasKey {
                    LabeledContent("API key") {
                        HStack {
                            Label("Saved in your Keychain", systemImage: "lock.fill")
                                .foregroundStyle(.secondary)
                            Button("Remove") { jarvis.saveKey(nil) }
                        }
                    }
                } else {
                    HStack {
                        SecureField("Anthropic API key", text: $apiKey)
                        Button("Save") {
                            jarvis.saveKey(apiKey)
                            apiKey = ""
                        }
                        .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            } header: {
                Text("Jarvis")
            } footer: {
                Text("Jarvis uses Claude through your own Anthropic account: make a key at console.anthropic.com under API Keys. It's kept only in your Mac's Keychain. When you ask something, the tasks and calendar events Jarvis needs are sent to Anthropic to answer it. Ask from the bar on Home (⌘J), or press Tab there to switch between adding and asking.")
            }
            Section("Look") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.label).tag($0.rawValue) }
                }
            }
            Section {
                Picker("Shortcut", selection: $shortcut) {
                    ForEach(ShortcutPreset.allCases) { Text($0.label).tag($0.rawValue) }
                }
            } header: {
                Text("Quick add")
            } footer: {
                Text("Opens quick add from any app. Type plain words: “call studio fri 3pm p1 #Chase @admin every 2 weeks”.")
            }
            Section {
                Toggle("Morning summary", isOn: $morningSummary)
                if morningSummary {
                    Picker("At", selection: $summaryHour) {
                        ForEach(5..<12, id: \.self) { Text("\($0):00 am").tag($0) }
                    }
                }
            } header: {
                Text("Reminders")
            } footer: {
                Text("Tasks with a time also remind you at that time. Add more reminders to any task, like “!30m” or “!fri 9am”.")
            }
            Section("Your data") {
                LabeledContent("Saved in") {
                    Text(model.persistence.folder.path).textSelection(.enabled).font(.system(size: 11.5))
                }
                HStack {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([model.persistence.fileURL])
                    }
                    Button("Import from Todoist…") { model.showingImport = true }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onChange(of: morningSummary) { _, _ in Notifier.reschedule(model.data, today: model.today) }
        .onChange(of: summaryHour) { _, _ in Notifier.reschedule(model.data, today: model.today) }
    }
}
