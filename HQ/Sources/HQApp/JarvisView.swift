import SwiftUI
import HQCore

/// Jarvis's answers on Home, under the command bar.
struct JarvisPanel: View {
    @ObservedObject var jarvis = JarvisStore.shared
    @State var showAll = false

    var body: some View {
        let shown = showAll ? jarvis.entries : Array(jarvis.entries.suffix(6))
        GlassCard(padding: 20, radius: 20) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.hqAccent)
                    WidgetTitle("Jarvis")
                    Spacer()
                    if jarvis.canUndo {
                        PanelButton(title: "Undo changes", icon: "arrow.uturn.backward") { jarvis.undo() }
                    }
                    PanelButton(title: "New chat", icon: "square.and.pencil") { jarvis.reset() }
                        .help("Clear this conversation")
                }

                if jarvis.entries.count > shown.count {
                    Button("Show \(jarvis.entries.count - shown.count) earlier") { withAnimation { showAll = true } }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.hqTertiary)
                }

                ForEach(shown) { entry in
                    JarvisEntryView(entry: entry)
                }

                if jarvis.busy {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Thinking…").font(.system(size: 12.5)).foregroundStyle(.secondary)
                    }
                    .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.25), value: jarvis.entries)
            .animation(.snappy(duration: 0.25), value: jarvis.busy)
        }
        .onChange(of: jarvis.entries.isEmpty) { _, empty in if empty { showAll = false } }
    }
}

private struct PanelButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    @State var hovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.primary.opacity(hovering ? 0.09 : 0.05)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { hovering = $0 }
    }
}

struct JarvisEntryView: View {
    let entry: JarvisEntry

    var body: some View {
        switch entry.kind {
        case .user:
            HStack {
                Spacer(minLength: 80)
                Text(entry.text)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.hqAccentSoft))
                    .textSelection(.enabled)
            }
        case .reply:
            VStack(alignment: .leading, spacing: 10) {
                MarkdownLines(text: entry.text)
                if !entry.actions.isEmpty {
                    FlowRow(spacing: 6) {
                        ForEach(Array(entry.actions.enumerated()), id: \.offset) { _, action in
                            Chip(icon: "checkmark", text: action, tint: .hqGreen)
                        }
                    }
                }
            }
        case .error:
            VStack(alignment: .leading, spacing: 8) {
                Label(entry.text, systemImage: "exclamationmark.circle")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.hqRed)
                if entry.text.contains("Settings") {
                    SettingsLink { Text("Open Settings") }
                        .font(.system(size: 12))
                }
            }
        }
    }
}

/// Short Markdown answers: **bold**, *italics* and "- " bullets.
struct MarkdownLines: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, raw in
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.isEmpty {
                    Color.clear.frame(height: 2)
                } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(Color.hqAccent).frame(width: 4.5, height: 4.5).offset(y: -2.5)
                        styled(String(line.dropFirst(2)))
                    }
                } else {
                    styled(line)
                }
            }
        }
        .textSelection(.enabled)
    }

    private func styled(_ line: String) -> some View {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let attributed = (try? AttributedString(markdown: line, options: options)) ?? AttributedString(line)
        return Text(attributed)
            .font(.system(size: 13.5))
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }
}
