import Foundation

/// The kinds of clutter Swift looks for.
public enum CategoryID: String, CaseIterable, Identifiable, Sendable {
    case caches
    case logs
    case trash
    case developer
    case oldDownloads
    case largeFiles
    case media

    public var id: String { rawValue }
}

public enum MediaKind: String, Sendable {
    case photo
    case video
}

/// How an item leaves the disk when it is cleaned.
public enum RemovalMethod: Sendable, Equatable {
    /// Removed immediately. Used for junk that apps rebuild on their own.
    case deletePermanently
    /// Moved to the Trash so it can still be put back. Used for personal files.
    case moveToTrash
}

public struct CategoryInfo: Sendable {
    public let title: String
    public let summary: String
    /// SF Symbol name.
    public let symbol: String
    public let removal: RemovalMethod
    /// Whether everything found is ticked automatically after a scan.
    public let selectedByDefault: Bool
}

extension CategoryID {
    public var info: CategoryInfo {
        switch self {
        case .caches:
            return CategoryInfo(
                title: "App Caches",
                summary: "Temporary files apps keep to load faster. They are rebuilt when needed.",
                symbol: "shippingbox",
                removal: .deletePermanently,
                selectedByDefault: true)
        case .logs:
            return CategoryInfo(
                title: "Logs",
                summary: "Activity and crash logs written by apps. Safe to remove.",
                symbol: "doc.text",
                removal: .deletePermanently,
                selectedByDefault: true)
        case .trash:
            return CategoryInfo(
                title: "Trash",
                summary: "Files already in the Trash. Emptying it cannot be undone.",
                symbol: "trash",
                removal: .deletePermanently,
                selectedByDefault: false)
        case .developer:
            return CategoryInfo(
                title: "Developer Junk",
                summary: "Build leftovers and package-manager caches. Tools re-download them on demand.",
                symbol: "hammer",
                removal: .deletePermanently,
                selectedByDefault: true)
        case .oldDownloads:
            return CategoryInfo(
                title: "Old Downloads",
                summary: "Items in Downloads you have not touched in a while. Moved to the Trash.",
                symbol: "arrow.down.circle",
                removal: .moveToTrash,
                selectedByDefault: false)
        case .largeFiles:
            return CategoryInfo(
                title: "Large Files",
                summary: "The biggest files in your personal folders. Review before removing; moved to the Trash.",
                symbol: "externaldrive",
                removal: .moveToTrash,
                selectedByDefault: false)
        case .media:
            return CategoryInfo(
                title: "Photos & Videos",
                summary: "Photos and footage in your personal folders, biggest first. Move them to a drive or remove them.",
                symbol: "photo.on.rectangle",
                removal: .moveToTrash,
                selectedByDefault: false)
        }
    }
}

/// One removable file or folder found by a scan.
public struct ScanItem: Identifiable, Hashable, Sendable {
    public let url: URL
    public let category: CategoryID
    public let name: String
    /// Short context shown under the name (for example the containing folder).
    public let detail: String
    /// Bytes this item occupies on disk, including everything inside a folder.
    public let size: Int64
    public let modified: Date?
    public let isDirectory: Bool
    /// Set for photos and videos.
    public let mediaKind: MediaKind?
    /// Project the file belongs to, judged by its name or folder (for example "Chase").
    public let project: String?

    /// The file path. An item listed in two categories shares one id, so ticking it once ticks it everywhere.
    public var id: String { url.path }

    public init(
        url: URL, category: CategoryID, name: String, detail: String,
        size: Int64, modified: Date?, isDirectory: Bool,
        mediaKind: MediaKind? = nil, project: String? = nil
    ) {
        self.url = url
        self.category = category
        self.name = name
        self.detail = detail
        self.size = size
        self.modified = modified
        self.isDirectory = isDirectory
        self.mediaKind = mediaKind
        self.project = project
    }
}

public enum CategoryStatus: Sendable, Equatable {
    case ok
    /// None of the folders for this category exist on this Mac.
    case notPresent
    /// macOS would not let the app look inside.
    case permissionDenied
}

public struct CategoryResult: Identifiable, Sendable {
    public let category: CategoryID
    public var items: [ScanItem]
    public var status: CategoryStatus

    public var id: String { category.rawValue }
    public var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }

    public init(category: CategoryID, items: [ScanItem], status: CategoryStatus) {
        self.category = category
        self.items = items
        self.status = status
    }
}

public enum ByteFormat {
    /// "1.2 GB" style text, matching how Finder reports sizes.
    public static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.zeroPadsFractionDigits = false
        return formatter.string(fromByteCount: max(0, bytes))
    }
}
