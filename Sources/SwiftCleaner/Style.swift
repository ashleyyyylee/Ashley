import AppKit
import CleanerCore
import SwiftUI

// MARK: - Colours

enum Theme {
    static let accent = Color(red: 0.22, green: 0.58, blue: 1.0)
    static let highlight = Color(red: 0.62, green: 0.86, blue: 1.0)
    static let secondaryText = Color.white.opacity(0.74)
    static let tertiaryText = Color.white.opacity(0.5)

    static let backdropTop = Color(red: 0.10, green: 0.42, blue: 0.95)
    static let backdropMiddle = Color(red: 0.04, green: 0.25, blue: 0.72)
    static let backdropBottom = Color(red: 0.02, green: 0.08, blue: 0.30)
}

/// The blue the glass sits on: a deep gradient with two soft glows for the glass to pick up.
struct BlueBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.backdropTop, Theme.backdropMiddle, Theme.backdropBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing)
            Circle()
                .fill(Color.cyan.opacity(0.30))
                .frame(width: 460, height: 460)
                .blur(radius: 130)
                .offset(x: 120, y: -260)
            Circle()
                .fill(Color(red: 0.42, green: 0.36, blue: 1.0).opacity(0.32))
                .frame(width: 520, height: 520)
                .blur(radius: 150)
                .offset(x: -300, y: 300)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Glass

extension View {
    /// Puts the view on a pane of frosted blue glass.
    func glassPanel(cornerRadius: CGFloat = 20) -> some View {
        modifier(FrostedPanel(cornerRadius: cornerRadius))
    }

    /// Glass button: Liquid Glass on macOS 26 and later, a frosted capsule before that.
    func glassButton(prominent: Bool = false) -> some View {
        modifier(GlassButton(prominent: prominent))
    }
}

private struct FrostedPanel: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(shape.fill(LinearGradient(
                colors: [Color.white.opacity(0.17), Color.white.opacity(0.07)],
                startPoint: .top,
                endPoint: .bottom)))
            .overlay(shape.strokeBorder(GlassEdge.rim, lineWidth: 1))
    }
}

private struct GlassButton: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.buttonStyle(LiquidGlassButtonStyle(prominent: prominent))
        } else {
            content.buttonStyle(FrostedButtonStyle(prominent: prominent))
        }
        #else
        content.buttonStyle(FrostedButtonStyle(prominent: prominent))
        #endif
    }
}

#if compiler(>=6.2)
/// Real Liquid Glass: blue-tinted for the main action, clear for secondary ones.
@available(macOS 26.0, *)
private struct LiquidGlassButtonStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        LiquidGlassButton(configuration: configuration, prominent: prominent)
    }

    private struct LiquidGlassButton: View {
        let configuration: Configuration
        let prominent: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .glassEffect(
                    prominent ? .regular.tint(Theme.accent).interactive() : .clear.interactive(),
                    in: .capsule)
                .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
                .contentShape(Capsule())
        }
    }
}
#endif

private enum GlassEdge {
    /// Bright along the top edge, fading out below, like light catching a pane.
    static let rim = LinearGradient(
        colors: [Color.white.opacity(0.60), Color.white.opacity(0.10)],
        startPoint: .top,
        endPoint: .bottom)
}

private struct FrostedButtonStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        FrostedButton(configuration: configuration, prominent: prominent)
    }

    private struct FrostedButton: View {
        let configuration: Configuration
        let prominent: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(Capsule().fill(fill))
                .overlay(
                    // Gloss across the top half.
                    Capsule()
                        .fill(LinearGradient(
                            colors: [Color.white.opacity(0.30), Color.white.opacity(0)],
                            startPoint: .top,
                            endPoint: .center))
                        .padding(1.5)
                        .allowsHitTesting(false)
                )
                .overlay(Capsule().strokeBorder(GlassEdge.rim, lineWidth: 1))
                .shadow(color: prominent ? Theme.accent.opacity(0.55) : .clear, radius: 12, y: 5)
                .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.45)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .contentShape(Capsule())
        }

        private var fill: AnyShapeStyle {
            if prominent {
                return AnyShapeStyle(LinearGradient(
                    colors: [Color(red: 0.36, green: 0.72, blue: 1.0), Color(red: 0.10, green: 0.44, blue: 1.0)],
                    startPoint: .top,
                    endPoint: .bottom))
            }
            return AnyShapeStyle(Color.white.opacity(0.14))
        }
    }
}

/// A thin glass progress bar.
struct GlassBar: View {
    let fraction: Double
    var warning = false

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16))
                Capsule()
                    .fill(LinearGradient(
                        colors: warning
                            ? [Color.orange, Color.red]
                            : [Theme.highlight, Color.white],
                        startPoint: .leading,
                        endPoint: .trailing))
                    .frame(width: max(6, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityValue("\(Int(fraction * 100)) percent")
    }
}

// MARK: - Small pieces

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
                .foregroundStyle(state == .off ? Theme.tertiaryText : Color.white)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(state == .on ? "selected" : (state == .mixed ? "partly selected" : "not selected"))
    }
}

/// Small glass tile with an SF Symbol.
struct SymbolTile: View {
    let symbol: String
    var size: CGFloat = 28

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        shape
            .fill(LinearGradient(
                colors: [Color.white.opacity(0.30), Color.white.opacity(0.12)],
                startPoint: .top,
                endPoint: .bottom))
            .overlay(shape.strokeBorder(Color.white.opacity(0.35), lineWidth: 0.75))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.48, weight: .semibold))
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
