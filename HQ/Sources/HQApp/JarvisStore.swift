import Foundation
import SwiftUI
import HQCore

/// One line in the Jarvis panel.
struct JarvisEntry: Identifiable, Equatable {
    enum Kind { case user, reply, error }
    let id = UUID()
    var kind: Kind
    var text: String
    var actions: [String] = []
}

/// Talks to Claude for Jarvis, runs its tools on HQ's data, and keeps the conversation and an undo copy.
@MainActor
final class JarvisStore: ObservableObject {
    static let shared = JarvisStore()
    static let keyAccount = "anthropic-api-key"

    @Published private(set) var entries: [JarvisEntry] = []
    @Published private(set) var busy = false
    @Published private(set) var canUndo = false
    @Published private(set) var hasKey: Bool
    /// Set to ask the command bar to focus in Ask mode (⌘J).
    @Published var wantsFocus = false

    /// The conversation as sent to the API, kept exactly (thinking blocks included).
    private var messages: [JSONValue] = []
    private var before: HQData?
    private var after: HQData?
    private var running: Task<Void, Never>?
    private let demo = UserDefaults.standard.bool(forKey: "HQDemo")

    private init() {
        hasKey = demo || Keychain.get(Self.keyAccount) != nil
    }

    var isOpen: Bool { !entries.isEmpty || busy }

    // MARK: Key

    func saveKey(_ key: String?) {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        Keychain.set(trimmed?.isEmpty == false ? trimmed : nil, for: Self.keyAccount)
        hasKey = demo || Keychain.get(Self.keyAccount) != nil
    }

    // MARK: Asking

    func brief() { ask(JarvisPrompt.briefingRequest) }

    func focusAsk() { wantsFocus = true }

    func ask(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // A leading "?" only switches the command bar to Jarvis; it isn't part of the question.
        let question = (trimmed.hasPrefix("?") ? String(trimmed.dropFirst()) : trimmed).trimmingCharacters(in: .whitespaces)
        guard !busy, !question.isEmpty else { return }
        entries.append(JarvisEntry(kind: .user, text: question))

        if demo {
            busy = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.entries.append(JarvisEntry(kind: .reply, text: Self.demoReply))
                self?.busy = false
            }
            return
        }
        guard let key = Keychain.get(Self.keyAccount) else {
            entries.append(JarvisEntry(kind: .error, text: "Jarvis needs your Anthropic API key. Add it in Settings → Jarvis."))
            return
        }

        let model = AppModel.shared
        var user: [JSONValue] = []
        if messages.isEmpty {
            let context = JarvisPrompt.context(data: model.data, today: model.today,
                                               name: UserDefaults.standard.string(forKey: "userName") ?? "Ashley",
                                               calendarAllowed: CalendarStore.shared.access == .granted,
                                               dailyGoal: dailyGoal)
            user.append(.object(["type": .string("text"), "text": .string(context)]))
        }
        user.append(.object(["type": .string("text"), "text": .string(question)]))
        let snapshot = model.data
        busy = true

        running = Task {
            do {
                let (conversation, reply) = try await JarvisEngine.run(
                    history: messages, user: user,
                    send: { body in try await Self.send(body, key: key) },
                    runTool: { name, input in await self.runTool(name, input) })
                messages = conversation
                let text = reply.text.isEmpty && !reply.actions.isEmpty ? "Done." : reply.text
                entries.append(JarvisEntry(kind: .reply, text: text, actions: reply.actions))
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch let error as URLError {
                entries.append(JarvisEntry(kind: .error, text: error.code == .timedOut
                    ? "Claude took too long to answer. Try again."
                    : "Couldn't reach Claude. Check your internet connection."))
            } catch {
                entries.append(JarvisEntry(kind: .error, text: (error as? LocalizedError)?.errorDescription ?? "\(error)"))
            }
            // Offer undo when this answer changed anything.
            if model.data != snapshot {
                before = snapshot
                after = model.data
                canUndo = true
            }
            busy = false
            running = nil
        }
    }

    private var dailyGoal: Int {
        let value = UserDefaults.standard.integer(forKey: "dailyGoal")
        return value > 0 ? value : 10
    }

    private func runTool(_ name: String, _ input: JSONValue) -> JarvisToolResult {
        let model = AppModel.shared
        let box = JarvisToolbox(today: model.today, dailyGoal: dailyGoal, events: { from, to in
            MainActor.assumeIsolated { CalendarStore.shared.jarvisEvents(from: from, to: to) }
        })
        var result = JarvisToolResult(text: "")
        if name == "add_tasks" || name == "update_tasks" {
            model.change { result = box.run(name, input, data: &$0) }
        } else {
            var copy = model.data
            result = box.run(name, input, data: &copy)
        }
        return result
    }

    /// One request to the Messages API. Retries briefly when the API is busy or the network drops.
    nonisolated static func send(_ body: Data, key: String) async throws -> (status: Int, body: Data) {
        var request = URLRequest(url: JarvisConfig.endpoint, timeoutInterval: 180)
        request.httpMethod = "POST"
        for (name, value) in JarvisConfig.headers(apiKey: key) { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = body
        var attempt = 0
        while true {
            attempt += 1
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if [429, 500, 502, 503, 504, 529].contains(status), attempt < 3 {
                    try await Task.sleep(for: .seconds(2 * attempt))
                    continue
                }
                return (status, data)
            } catch let error as URLError where attempt < 3 && [.networkConnectionLost, .timedOut].contains(error.code) {
                continue
            }
        }
    }

    // MARK: Undo and reset

    func undo() {
        guard let before, let after else { return }
        let model = AppModel.shared
        if model.data == after {
            model.restore(before)
            entries.append(JarvisEntry(kind: .reply, text: "Undone. Everything is back as it was."))
        } else {
            entries.append(JarvisEntry(kind: .error, text: "Tasks have changed since, so I can't undo safely. Change them back by hand."))
        }
        self.before = nil
        self.after = nil
        canUndo = false
    }

    func reset() {
        running?.cancel()
        running = nil
        busy = false
        messages = []
        entries = []
        before = nil
        after = nil
        canUndo = false
    }

    // MARK: Demo (screenshots; no network)

    static let demoReply = """
    Here's today:
    - 7am Rhythm ride at Studio 2, then the Content OS call at 10:30
    - Lunch with Mel at 1pm, Reels editing at 4pm
    - **UGC hooks are due tomorrow**, the invoice on Fri
    Best gap for the hooks is 2–4pm, before editing.
    """

    func showDemoConversation() {
        entries = [
            JarvisEntry(kind: .user, text: "What's my week like?"),
            JarvisEntry(kind: .reply, text: """
            Busy start, lighter weekend:
            - **Today:** ride at 7am, Content OS call 10:30, lunch with Mel, Reels editing at 4pm
            - **Tomorrow:** skincare check-in at 9am; **UGC hooks deadline**
            - **Fri:** invoice deadline; brunch on Sunday
            Want me to move the Chase admin to Thursday to free up today?
            """),
            JarvisEntry(kind: .user, text: "Yes, move everything in Chase to tomorrow"),
            JarvisEntry(kind: .reply, text: "Done: your Chase tasks are on tomorrow now, times kept.",
                        actions: ["4 tasks: due Tomorrow"]),
        ]
        before = AppModel.shared.data
        after = AppModel.shared.data
        canUndo = true
    }
}
