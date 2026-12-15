import AppKit
import CleanerCore
import QuickLookThumbnailing
import SwiftUI

// MARK: - Colours

enum Theme {
    /// Deep navy used for text on the pale glass.
    static let ink = Color(red: 0.06, green: 0.15, blue: 0.36)
    static let secondaryText = ink.opacity(0.68)
    static let tertiaryText = ink.opacity(0.42)
    static let accent = Color(red: 0.16, green: 0.47, blue: 0.96)
    static let accentLight = Color(red: 0.43, green: 0.70, blue: 1.0)
    static let hairline = ink.opacity(0.09)
}

/// Pale, softly clouded blue with a fine grain, for the glass to sit on.
struct BlueBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.94, green: 0.96, blue: 0.99),
                    Color(red: 0.86, green: 0.92, blue: 0.99),
                    Color(red: 0.80, green: 0.89, blue: 0.99),
                ],
                startPoint: .top,
                endPoint: .bottom)
            Capsule()
                .fill(Color(red: 0.36, green: 0.61, blue: 0.95).opacity(0.75))
                .frame(width: 420, height: 150)
                .rotationEffect(.degrees(28))
                .blur(radius: 70)
                .offset(x: 330, y: -150)
            Ellipse()
                .fill(Color(red: 0.55, green: 0.75, blue: 0.98).opacity(0.70))
                .frame(width: 300, height: 520)
                .blur(radius: 90)
                .offset(x: -380, y: -120)
            Ellipse()
                .fill(Color(red: 0.50, green: 0.70, blue: 0.97).opacity(0.55))
                .frame(width: 360, height: 320)
                .blur(radius: 100)
                .offset(x: -250, y: 300)
            Ellipse()
                .fill(Color.white.opacity(0.70))
                .frame(width: 320, height: 300)
                .blur(radius: 90)
                .offset(x: -40, y: -60)
            Image(nsImage: Grain.image)
                .resizable(resizingMode: .tile)
                .opacity(0.10)
                .blendMode(.overlay)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

/// A small tile of random grey speckle, generated once.
private enum Grain {
    static let image: NSImage = {
        let side = 192
        var pixels = [UInt8](repeating: 0, count: side * side)
        for index in pixels.indices {
            pixels[index] = UInt8.random(in: 40...215)
        }
        guard
            let provider = CGDataProvider(data: Data(pixels) as CFData),
            let speckle = CGImage(
                width: side, height: side,
                bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return NSImage(size: NSSize(width: 1, height: 1)) }
        return NSImage(cgImage: speckle, size: NSSize(width: side / 2, height: side / 2))
    }()
}

// MARK: - Glass

extension View {
    /// Puts the view on a pane of frosted glass.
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
            .background(
                shape
                    .fill(LinearGradient(
                        colors: [Color.white.opacity(0.66), Color.white.opacity(0.40)],
                        startPoint: .top,
                        endPoint: .bottom))
                    .shadow(color: Theme.ink.opacity(0.10), radius: 18, y: 8)
            )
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
/// Real Liquid Glass: blue-tinted for the main action, plain for secondary ones.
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
                .foregroundStyle(prominent ? Color.white : Theme.ink)
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .glassEffect(
                    prominent ? .regular.tint(Theme.accent).interactive() : .regular.interactive(),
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
        colors: [Color.white.opacity(0.95), Color.white.opacity(0.45)],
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
                .foregroundStyle(prominent ? Color.white : Theme.ink)
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(Capsule().fill(fill))
                .overlay(
                    // Gloss across the top half.
                    Capsule()
                        .fill(LinearGradient(
                            colors: [Color.white.opacity(prominent ? 0.32 : 0.55), Color.white.opacity(0)],
                            startPoint: .top,
                            endPoint: .center))
                        .padding(1.5)
                        .allowsHitTesting(false)
                )
                .overlay(Capsule().strokeBorder(GlassEdge.rim, lineWidth: 1))
                .shadow(
                    color: prominent ? Theme.accent.opacity(0.40) : Theme.ink.opacity(0.12),
                    radius: prominent ? 12 : 8, y: 4)
                .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.45)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .contentShape(Capsule())
        }

        private var fill: AnyShapeStyle {
            if prominent {
                return AnyShapeStyle(LinearGradient(
                    colors: [Color(red: 0.36, green: 0.66, blue: 1.0), Color(red: 0.11, green: 0.43, blue: 0.95)],
                    startPoint: .top,
                    endPoint: .bottom))
            }
            return AnyShapeStyle(Color.white.opacity(0.62))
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
                Capsule().fill(Theme.ink.opacity(0.10))
                Capsule()
                    .fill(LinearGradient(
                        colors: warning
                            ? [Color.orange, Color.red]
                            : [Theme.accentLight, Theme.accent],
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
                .foregroundStyle(state == .off ? Theme.tertiaryText : Theme.accent)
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
                colors: [Color.white.opacity(0.95), Color.white.opacity(0.60)],
                startPoint: .top,
                endPoint: .bottom))
            .overlay(shape.strokeBorder(Color.white, lineWidth: 0.75))
            .shadow(color: Theme.ink.opacity(0.10), radius: 3, y: 1)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            )
    }
}

/// A small rounded label, such as "Chase" or "Video".
struct Tag: View {
    let text: String
    var strong = false

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(strong ? Color.white : Theme.accent)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(strong ? Theme.accent : Theme.accent.opacity(0.12)))
    }
}

/// A real picture of the file where macOS can make one, otherwise its icon.
struct Thumbnail: View {
    let item: ScanItem
    var size: CGFloat = 28
    @State private var picture: NSImage?

    var body: some View {
        Group {
            if let picture {
                Image(nsImage: picture)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(nsImage: Finder.icon(for: item))
                    .resizable()
                    .interpolation(.high)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.18, style: .continuous))
        .task(id: item.id) {
            guard item.mediaKind != nil else { return }
            picture = await Thumbnails.picture(for: item.url, side: size)
        }
    }
}

@MainActor
enum Thumbnails {
    private static let cache = NSCache<NSString, NSImage>()

    static func picture(for url: URL, side: CGFloat) async -> NSImage? {
        let key = url.path as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: side, height: side),
            scale: 2,
            representationTypes: .thumbnail)
        guard let made = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        let image = made.nsImage
        cache.setObject(image, forKey: key)
        return image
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
