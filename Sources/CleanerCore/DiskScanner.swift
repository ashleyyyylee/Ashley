import Foundation

public struct ScanOptions: Sendable {
    /// Files at least this big show up under Large Files.
    public var largeFileThreshold: Int64 = 100_000_000
    /// Downloads untouched for this many days show up under Old Downloads.
    public var oldDownloadAgeDays: Int = 90
    /// Most Large Files results to keep (biggest first).
    public var largeFileLimit: Int = 300
    /// Photos and videos smaller than this are ignored (icons, thumbnails), unless they belong to a project.
    public var mediaMinimumSize: Int64 = 1_000_000
    /// Most photos, and most videos, to keep (biggest first). Project files are always kept.
    public var mediaLimitPerKind: Int = 500
    /// Words that mark a file as part of a project when they appear in its name or folder.
    public var projectKeywords: [String] = ["Chase"]
    /// Cache folder to leave alone because it belongs to the running app.
    public var ownBundleID: String?

    public init() {}
}

/// Finds removable clutter under a home folder. It only reads; nothing is changed on disk.
public struct DiskScanner: Sendable {
    public let home: URL
    public let options: ScanOptions
    public let now: Date

    public init(home: URL, options: ScanOptions = ScanOptions(), now: Date = Date()) {
        self.home = home.standardizedFileURL
        self.options = options
        self.now = now
    }

    // MARK: Where each category looks

    struct Root {
        let url: URL
        let label: String
    }

    func roots(for category: CategoryID) -> [Root] {
        func root(_ relativePath: String, _ label: String? = nil) -> Root {
            Root(
                url: home.appendingPathComponent(relativePath, isDirectory: true),
                label: label ?? relativePath)
        }
        switch category {
        case .caches:
            return [root("Library/Caches")]
        case .logs:
            return [root("Library/Logs")]
        case .trash:
            return [root(".Trash", "Trash")]
        case .developer:
            return [
                root("Library/Developer/Xcode/DerivedData", "Xcode build data"),
                root("Library/Developer/Xcode/iOS DeviceSupport", "Xcode device support"),
                root("Library/Developer/CoreSimulator/Caches", "Simulator caches"),
                root(".npm/_cacache", "npm cache"),
                root(".gradle/caches", "Gradle cache"),
                root(".cache", "Command-line tool caches"),
            ]
        case .oldDownloads:
            return [root("Downloads")]
        case .largeFiles:
            return ["Downloads", "Documents", "Desktop", "Movies", "Music", "Pictures"].map { root($0) }
        case .media:
            return ["Downloads", "Documents", "Desktop", "Movies", "Pictures"].map { root($0) }
        }
    }

    /// Every folder whose contents a scan may offer for removal.
    public var removableRoots: [URL] {
        CategoryID.allCases.flatMap { roots(for: $0).map(\.url) }
    }

    // MARK: Scanning

    public func scanAll(
        isCancelled: () -> Bool = { false },
        onStart: (CategoryID) -> Void = { _ in }
    ) -> [CategoryResult] {
        var results: [CategoryResult] = []
        for category in CategoryID.allCases {
            if isCancelled() { break }
            onStart(category)
            results.append(scan(category, isCancelled: isCancelled))
        }
        return results
    }

    public func scan(_ category: CategoryID, isCancelled: () -> Bool = { false }) -> CategoryResult {
        switch category {
        case .caches:
            let own = options.ownBundleID
            return scanChildren(category, skipHidden: false, dropEmpty: true, isCancelled: isCancelled) { url in
                // System caches are managed by macOS; leave them alone.
                let name = url.lastPathComponent
                return !name.hasPrefix("com.apple.") && name != own
            }
        case .logs, .developer:
            return scanChildren(category, skipHidden: false, dropEmpty: true, isCancelled: isCancelled) { _ in true }
        case .trash:
            return scanChildren(category, skipHidden: false, dropEmpty: false, isCancelled: isCancelled) { url in
                url.lastPathComponent != ".DS_Store"
            }
        case .oldDownloads:
            let cutoff = now.addingTimeInterval(-Double(options.oldDownloadAgeDays) * 86_400)
            return scanChildren(category, skipHidden: true, dropEmpty: false, isCancelled: isCancelled) { url in
                guard let touched = Self.lastTouched(url) else { return false }
                return touched < cutoff
            }
        case .largeFiles:
            return scanLargeFiles(isCancelled: isCancelled)
        case .media:
            return scanMedia(isCancelled: isCancelled)
        }
    }

    /// Lists the direct children of each root as one removable item apiece.
    private func scanChildren(
        _ category: CategoryID,
        skipHidden: Bool,
        dropEmpty: Bool,
        isCancelled: () -> Bool,
        include: (URL) -> Bool
    ) -> CategoryResult {
        var items: [ScanItem] = []
        var sawRoot = false
        var denied = false

        for root in roots(for: category) {
            switch Self.list(root.url, skipHidden: skipHidden) {
            case .missing:
                continue
            case .denied:
                denied = true
            case .children(let urls):
                sawRoot = true
                for url in urls where include(url) {
                    if isCancelled() { break }
                    let item = Self.makeItem(url, category: category, detail: root.label, isCancelled: isCancelled)
                    if dropEmpty && item.size == 0 { continue }
                    items.append(item)
                }
            }
        }

        items.sort { $0.size > $1.size }
        let status: CategoryStatus = sawRoot ? .ok : (denied ? .permissionDenied : .notPresent)
        return CategoryResult(category: category, items: items, status: status)
    }

    /// Photo and media libraries look like single files in Finder; never offer them up.
    static let protectedPackageExtensions: Set<String> = [
        "photoslibrary", "photolibrary", "aplibrary", "migratedphotolibrary",
        "musiclibrary", "tvlibrary", "itlp",
    ]

    private func scanLargeFiles(isCancelled: () -> Bool) -> CategoryResult {
        let fm = FileManager.default
        let keys = Self.itemKeys
        var items: [ScanItem] = []
        var sawRoot = false
        var denied = false

        for root in roots(for: .largeFiles) {
            switch Self.list(root.url, skipHidden: true) {
            case .missing:
                continue
            case .denied:
                denied = true
                continue
            case .children:
                sawRoot = true
            }

            guard let walker = fm.enumerator(
                at: root.url,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true })
            else { continue }

            for case let url as URL in walker {
                if isCancelled() { break }
                let values = try? url.resourceValues(forKeys: keys)
                if values?.isSymbolicLink == true { continue }

                var size: Int64 = 0
                var isDirectory = false
                if values?.isDirectory == true {
                    // Folders are only reported when Finder shows them as one file (a "package").
                    guard Self.isPackage(values) else { continue }
                    if Self.protectedPackageExtensions.contains(url.pathExtension.lowercased()) { continue }
                    size = Self.sizeOnDisk(of: url, isCancelled: isCancelled)
                    isDirectory = true
                } else {
                    size = Self.fileBytes(values)
                }
                guard size >= options.largeFileThreshold else { continue }

                items.append(ScanItem(
                    url: url,
                    category: .largeFiles,
                    name: url.lastPathComponent,
                    detail: relativeFolder(of: url),
                    size: size,
                    modified: values?.contentModificationDate,
                    isDirectory: isDirectory))
            }
        }

        items.sort { $0.size > $1.size }
        if items.count > options.largeFileLimit {
            items.removeSubrange(options.largeFileLimit...)
        }
        let status: CategoryStatus = sawRoot ? .ok : (denied ? .permissionDenied : .notPresent)
        return CategoryResult(category: .largeFiles, items: items, status: status)
    }

    public static let photoExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "bmp", "webp",
        "raw", "dng", "cr2", "cr3", "nef", "arw", "orf", "rw2", "raf",
    ]

    public static let videoExtensions: Set<String> = [
        "mov", "mp4", "m4v", "avi", "mkv", "mts", "m2ts", "wmv", "flv", "webm",
        "3gp", "mpg", "mpeg", "mxf", "braw", "r3d", "insv",
    ]

    public static func mediaKind(of url: URL) -> MediaKind? {
        let ext = url.pathExtension.lowercased()
        if videoExtensions.contains(ext) { return .video }
        if photoExtensions.contains(ext) { return .photo }
        return nil
    }

    /// The project keyword found in the file's name or any folder between it and the home folder.
    func project(of url: URL) -> String? {
        var path = url.standardizedFileURL.path
        if path.hasPrefix(home.path + "/") { path = String(path.dropFirst(home.path.count + 1)) }
        let lowered = path.lowercased()
        return options.projectKeywords.first { !$0.isEmpty && lowered.contains($0.lowercased()) }
    }

    /// Photos and videos in the personal folders. Libraries and other packages are not opened.
    private func scanMedia(isCancelled: () -> Bool) -> CategoryResult {
        let fm = FileManager.default
        let keys = Self.itemKeys
        var items: [ScanItem] = []
        var sawRoot = false
        var denied = false

        for root in roots(for: .media) {
            switch Self.list(root.url, skipHidden: true) {
            case .missing:
                continue
            case .denied:
                denied = true
                continue
            case .children:
                sawRoot = true
            }

            guard let walker = fm.enumerator(
                at: root.url,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true })
            else { continue }

            for case let url as URL in walker {
                if isCancelled() { break }
                guard let kind = Self.mediaKind(of: url) else { continue }
                let values = try? url.resourceValues(forKeys: keys)
                guard values?.isRegularFile == true else { continue }

                let size = Self.fileBytes(values)
                let owner = project(of: url)
                guard owner != nil || size >= options.mediaMinimumSize else { continue }

                items.append(ScanItem(
                    url: url,
                    category: .media,
                    name: url.lastPathComponent,
                    detail: relativeFolder(of: url),
                    size: size,
                    modified: values?.contentModificationDate,
                    isDirectory: false,
                    mediaKind: kind,
                    project: owner))
            }
        }

        items.sort { $0.size > $1.size }
        var kept: [MediaKind: Int] = [:]
        items = items.filter { item in
            if item.project != nil { return true }
            guard let kind = item.mediaKind else { return false }
            kept[kind, default: 0] += 1
            return kept[kind, default: 0] <= options.mediaLimitPerKind
        }
        let status: CategoryStatus = sawRoot ? .ok : (denied ? .permissionDenied : .notPresent)
        return CategoryResult(category: .media, items: items, status: status)
    }

    /// The containing folder, written relative to the home folder ("Movies/Exports").
    private func relativeFolder(of url: URL) -> String {
        let parent = url.deletingLastPathComponent().standardizedFileURL.path
        let prefix = home.path
        if parent == prefix { return "Home" }
        if parent.hasPrefix(prefix + "/") { return String(parent.dropFirst(prefix.count + 1)) }
        return parent
    }

    // MARK: File system helpers

    static let itemKeys: Set<URLResourceKey> = {
        var keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey,
            .fileSizeKey, .contentModificationDateKey, .creationDateKey,
        ]
        #if canImport(Darwin)
        keys.formUnion([.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isPackageKey, .addedToDirectoryDateKey])
        #endif
        return keys
    }()

    enum Listing {
        case missing
        case denied
        case children([URL])
    }

    static func list(_ directory: URL, skipHidden: Bool) -> Listing {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .missing
        }
        do {
            let urls = try fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: Array(itemKeys),
                options: skipHidden ? [.skipsHiddenFiles] : [])
            return .children(urls)
        } catch {
            return .denied
        }
    }

    static func makeItem(
        _ url: URL, category: CategoryID, detail: String, isCancelled: () -> Bool
    ) -> ScanItem {
        let values = try? url.resourceValues(forKeys: itemKeys)
        let isLink = values?.isSymbolicLink ?? false
        return ScanItem(
            url: url,
            category: category,
            name: url.lastPathComponent,
            detail: detail,
            size: sizeOnDisk(of: url, isCancelled: isCancelled),
            modified: values?.contentModificationDate,
            isDirectory: (values?.isDirectory ?? false) && !isLink)
    }

    /// Bytes used by a file, or by everything inside a folder. Symbolic links are never followed.
    public static func sizeOnDisk(of url: URL, isCancelled: () -> Bool = { false }) -> Int64 {
        let values = try? url.resourceValues(forKeys: itemKeys)
        if values?.isSymbolicLink == true { return 0 }
        if values?.isDirectory != true { return fileBytes(values) }

        guard let walker = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: Array(itemKeys),
            options: [],
            errorHandler: { _, _ in true })
        else { return 0 }

        var total: Int64 = 0
        for case let file as URL in walker {
            if isCancelled() { break }
            total += fileBytes(try? file.resourceValues(forKeys: itemKeys))
        }
        return total
    }

    static func fileBytes(_ values: URLResourceValues?) -> Int64 {
        guard let values, values.isRegularFile == true else { return 0 }
        #if canImport(Darwin)
        return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
        #else
        return Int64(values.fileSize ?? 0)
        #endif
    }

    static func isPackage(_ values: URLResourceValues?) -> Bool {
        #if canImport(Darwin)
        return values?.isPackage == true
        #else
        return false
        #endif
    }

    /// The most recent moment the item was changed or (on macOS) put into its folder.
    static func lastTouched(_ url: URL) -> Date? {
        guard let values = try? url.resourceValues(forKeys: itemKeys) else { return nil }
        var dates: [Date] = []
        if let modified = values.contentModificationDate { dates.append(modified) }
        #if canImport(Darwin)
        if let added = values.addedToDirectoryDate { dates.append(added) }
        if let created = values.creationDate { dates.append(created) }
        #endif
        return dates.max()
    }
}
