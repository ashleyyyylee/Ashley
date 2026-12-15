import AppKit
import SwiftUI
import HQCore

// MARK: - Colours

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }
}

extension Color {
    init(hexString: String) {
        let digits = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        self.init(nsColor: NSColor(hex: UInt32(digits, radix: 16) ?? 0x888888))
    }

    /// Behind the sidebar.
    static let hqWindow = Color(nsColor: .adaptive(light: NSColor(hex: 0xF1F0EC), dark: NSColor(hex: 0x141414)))
    /// The large rounded panel that holds each page.
    static let hqPanel = Color(nsColor: .adaptive(light: NSColor(hex: 0xFFFFFF), dark: NSColor(hex: 0x1C1C1C)))
    /// Cards inside the panel.
    static let hqCard = Color(nsColor: .adaptive(light: NSColor(hex: 0xFAF9F7), dark: NSColor(hex: 0x212121)))
    static let hqStroke = Color(nsColor: .adaptive(light: NSColor(white: 0, alpha: 0.075), dark: NSColor(white: 1, alpha: 0.075)))
    static let hqHover = Color(nsColor: .adaptive(light: NSColor(white: 0, alpha: 0.035), dark: NSColor(white: 1, alpha: 0.04)))
    static let hqSelected = Color(nsColor: .adaptive(light: NSColor(hex: 0xE4E2DC), dark: NSColor(hex: 0x2A2A2A)))
    static let hqTertiary = Color(nsColor: .adaptive(light: NSColor(white: 0, alpha: 0.38), dark: NSColor(white: 1, alpha: 0.35)))
    /// Soft lavender, used sparingly.
    static let hqAccent = Color(nsColor: .adaptive(light: NSColor(hex: 0x7B5CD6), dark: NSColor(hex: 0xC4B1F5)))
    static let hqAccentSoft = Color(nsColor: .adaptive(light: NSColor(hex: 0xEDE6FB), dark: NSColor(hex: 0x2B2538)))
    static let hqRed = Color(nsColor: NSColor(hex: 0xE5484D))
    static let hqGreen = Color(nsColor: .adaptive(light: NSColor(hex: 0x2F9E6E), dark: NSColor(hex: 0x5CC495)))
    static let hqAmber = Color(nsColor: NSColor(hex: 0xE3A93B))

    static func priority(_ p: Int) -> Color {
        switch p {
        case 1: return .hqRed
        case 2: return Color(nsColor: NSColor(hex: 0xF09A37))
        case 3: return Color(nsColor: NSColor(hex: 0x4C9BE8))
        default: return .hqTertiary
        }
    }
}

extension World {
    var tint: Color { Color(hexString: color) }
}

// MARK: - Type

extension Font {
    static let hqTitle = Font.system(size: 26, weight: .medium)
    static let hqBody = Font.system(size: 13.5)
    static let hqMeta = Font.system(size: 11.5)
    static func hqSerif(_ size: CGFloat) -> Font { .system(size: size, weight: .regular, design: .serif) }
}

// MARK: - Building blocks

/// "TODAY'S TASKS"-style label.
struct SectionLabel: View {
    let text: String
    var detail: String?

    init(_ text: String, detail: String? = nil) {
        self.text = text
        self.detail = detail
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(text.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .kerning(1.1)
                .foregroundStyle(.secondary)
            if let detail {
                Text(detail).font(.system(size: 11)).foregroundStyle(Color.hqTertiary)
            }
        }
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.hqCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hqStroke))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Thin line between rows inside a card.
struct RowDivider: View {
    var inset: CGFloat = 46
    var body: some View {
        Rectangle().fill(Color.hqStroke).frame(height: 1).padding(.leading, inset)
    }
}

/// The page frame: generous padding, left aligned, readable width.
struct Page<Content: View>: View {
    var maxWidth: CGFloat = 1000
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) { content }
                .padding(.horizontal, 44)
                .padding(.top, 40)
                .padding(.bottom, 60)
                .frame(maxWidth: maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.hqTitle)
                if let subtitle {
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 16)
            trailing
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Two or three options in a soft pill, like "Today | Past".
struct PillSegments<T: Hashable>: View {
    @Binding var selection: T
    let options: [T]
    let label: (T) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                Button {
                    withAnimation(.snappy(duration: 0.2)) { selection = option }
                } label: {
                    Text(label(option))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(selection == option ? Color.primary : Color.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(selection == option ? Color.hqSelected : .clear,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.hqCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.hqStroke))
    }
}

/// Quiet outlined button, like Wispr's "Start".
struct SoftButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(configuration.isPressed ? Color.hqSelected : Color.hqCard,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.hqStroke))
            .contentShape(Rectangle())
    }
}

/// Plain icon button for row actions.
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5))
            .foregroundStyle(.secondary)
            .frame(width: 24, height: 24)
            .background(configuration.isPressed ? Color.hqSelected : .clear,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// A quiet line inside an empty card.
struct EmptyLine: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 30)
    }
}

/// Small coloured dot for a world.
struct WorldDot: View {
    let color: Color
    var size: CGFloat = 7
    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
    }
}

/// "+ Add task" line at the bottom of a card.
struct AddRow: View {
    var title = "Add task"
    let action: () -> Void
    @State var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "plus").font(.system(size: 12, weight: .medium)).frame(width: 18)
                Text(title).font(.system(size: 13))
                Spacer()
            }
            .foregroundStyle(hovering ? Color.hqAccent : Color.hqTertiary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}


/// Lays children out left to right, wrapping onto new lines.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { y += line + spacing; x = 0; line = 0 }
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: widest, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { y += line + spacing; x = bounds.minX; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}
