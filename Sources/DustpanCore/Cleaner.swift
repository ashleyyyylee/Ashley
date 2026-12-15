import Foundation

public struct CleanFailure: Sendable {
    public let item: ScanItem
    public let reason: String
}

public struct CleanReport: Sendable {
    /// Space given back to the disk right away.
    public var deletedBytes: Int64 = 0
    /// Space that is freed once the Trash is emptied.
    public var trashedBytes: Int64 = 0
    public var removed: [ScanItem] = []
    public var failures: [CleanFailure] = []

    public init() {}
}

/// Removes scan results. It refuses anything outside the folders it was told about.
public struct Cleaner: Sendable {
    public typealias Trasher = @Sendable (URL) throws -> Void

    private let allowedRoots: [String]
    private let trasher: Trasher

    public init(allowedRoots: [URL], trasher: Trasher? = nil) {
        self.allowedRoots = allowedRoots
            .map { $0.standardizedFileURL.path }
            .filter { $0.count > 1 }  // never treat "/" as a cleanable root
        self.trasher = trasher ?? Cleaner.systemTrash
    }

    public static let systemTrash: Trasher = { url in
        #if canImport(Darwin)
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }

    /// True only for paths strictly inside one of the allowed folders (never the folder itself).
    public func isRemovable(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return allowedRoots.contains { root in
            path.hasPrefix(root + "/") && path.count > root.count + 1
        }
    }

    /// Collapses a selection to what actually needs removing: one entry per path, and nothing
    /// that sits inside another selected folder.
    public static func plan(_ items: [ScanItem]) -> [ScanItem] {
        var seen = Set<String>()
        var unique: [(path: String, item: ScanItem)] = []
        for item in items {
            let path = item.url.standardizedFileURL.path
            if seen.insert(path).inserted { unique.append((path, item)) }
        }
        return unique.compactMap { entry in
            var ancestor = (entry.path as NSString).deletingLastPathComponent
            while ancestor.count > 1 {
                if seen.contains(ancestor) { return nil }
                ancestor = (ancestor as NSString).deletingLastPathComponent
            }
            return entry.item
        }
    }

    /// Total size of a selection, without double counting.
    public static func plannedBytes(_ items: [ScanItem]) -> Int64 {
        plan(items).reduce(0) { $0 + $1.size }
    }

    public func clean(
        _ items: [ScanItem],
        isCancelled: () -> Bool = { false },
        progress: (_ done: Int, _ total: Int) -> Void = { _, _ in }
    ) -> CleanReport {
        let plan = Self.plan(items)
        let fm = FileManager.default
        var report = CleanReport()

        for (index, item) in plan.enumerated() {
            if isCancelled() { break }
            progress(index, plan.count)

            guard isRemovable(item.url) else {
                report.failures.append(CleanFailure(
                    item: item, reason: "It is outside the folders Dustpan cleans."))
                continue
            }
            guard Self.exists(item.url) else {
                // Already gone (removed by its app, or by an earlier step).
                report.removed.append(item)
                continue
            }

            let method = item.category.info.removal
            do {
                switch method {
                case .deletePermanently:
                    try fm.removeItem(at: item.url)
                    report.deletedBytes += item.size
                case .moveToTrash:
                    try trasher(item.url)
                    report.trashedBytes += item.size
                }
                report.removed.append(item)
            } catch {
                // A folder can be partly removed before hitting a file that is in use.
                if method == .deletePermanently {
                    let remaining = Self.exists(item.url) ? DiskScanner.sizeOnDisk(of: item.url) : 0
                    report.deletedBytes += max(0, item.size - remaining)
                }
                report.failures.append(CleanFailure(item: item, reason: error.localizedDescription))
            }
        }

        progress(plan.count, plan.count)
        return report
    }

    /// Existence check that does not follow a symbolic link.
    public static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }
}
