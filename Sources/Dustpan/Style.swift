import AppKit
import DustpanCore
import SwiftUI

extension CategoryID {
    var tint: Color {
        switch self {
        case .caches: return .blue
        case .logs: return .gray
        case .trash: return .red
        case .developer: return .orange
        case .oldDownloads: return .green
        case .largeFiles: return .purple
        }
    }
}

/// A tick box that can also show "some but not all".
struct CheckBox: View {
    let state: CheckState
    let label: String
    let action: () -> Void

    private var symbol: String {
        switch state {
        case .off: return "square"
        case .mixed: return "minus.square.fill"
        case .on: return "checkmark.square.fill"
        }
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(state == .off ? Color.secondary : Color.accentColor)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(state == .on ? "selected" : (state == .mixed ? "partly selected" : "not selected"))
    }
}

/// Rounded colour tile with an SF Symbol, like the icons in System Settings.
struct SymbolTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 28

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(tint.gradient)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            )
    }
}

/// Friendly names and icons for files and for app cache folders.
@MainActor
enum Finder {
    private static var appURLs: [String: URL?] = [:]
    private static var icons: [String: NSImage] = [:]

    private static func appURL(forBundleID bundleID: String) -> URL? {
        if let known = appURLs[bundleID] { return known }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        appURLs[bundleID] = url
        return url
    }

    static func title(for item: ScanItem) -> String {
        guard item.category == .caches, let app = appURL(forBundleID: item.name) else { return item.name }
        return app.deletingPathExtension().lastPathComponent
    }

    static func subtitle(for item: ScanItem) -> String {
        if item.category == .caches {
            return title(for: item) == item.name ? "~/" + item.detail : item.name
        }
        var parts = [item.detail]
        if let modified = item.modified {
            parts.append("changed " + modified.formatted(.relative(presentation: .named)))
        }
        return parts.joined(separator: " · ")
    }

    static func icon(for item: ScanItem) -> NSImage {
        if let cached = icons[item.id] { return cached }
        let path: String
        if item.category == .caches, let app = appURL(forBundleID: item.name) {
            path = app.path
        } else {
            path = item.url.path
        }
        let image = NSWorkspace.shared.icon(forFile: path)
        icons[item.id] = image
        return image
    }

    static func reveal(_ item: ScanItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    static func openPrivacySettings(fullDiskAccess: Bool) {
        let pane = fullDiskAccess ? "Privacy_AllFiles" : "Privacy_FilesAndFolders"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
