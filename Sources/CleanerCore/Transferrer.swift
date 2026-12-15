import Foundation

public struct TransferReport: Sendable {
    /// Bytes now safely at the destination.
    public var movedBytes: Int64 = 0
    public var moved: [ScanItem] = []
    public var failures: [CleanFailure] = []

    public init() {}
}

/// Moves personal files to another folder (an external drive, a cloud-synced folder).
/// Each file is copied, the copy is checked, and only then does the original go to the Trash.
public struct Transferrer: Sendable {
    private let home: URL
    private let cleaner: Cleaner
    private let trasher: Cleaner.Trasher

    public init(home: URL, allowedRoots: [URL], trasher: Cleaner.Trasher? = nil) {
        self.home = home.standardizedFileURL
        self.cleaner = Cleaner(allowedRoots: allowedRoots, trasher: trasher)
        self.trasher = trasher ?? Cleaner.systemTrash
    }

    /// Only personal files can be moved out; junk is not worth keeping.
    public static func isTransferable(_ item: ScanItem) -> Bool {
        item.category.info.removal == .moveToTrash
    }

    /// Where an item lands: the same folders it sat in under the home folder, recreated at the destination.
    public func target(for item: ScanItem, in destination: URL) -> URL {
        let path = item.url.standardizedFileURL.path
        let relative = path.hasPrefix(home.path + "/")
            ? String(path.dropFirst(home.path.count + 1))
            : item.url.lastPathComponent
        return Self.unused(destination.appendingPathComponent(relative))
    }

    /// Free space at the destination, if it can be read.
    public static func freeSpace(at destination: URL) -> Int64? {
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: destination.path)
        return (attributes?[.systemFreeSize] as? NSNumber)?.int64Value
    }

    public func transfer(
        _ items: [ScanItem],
        to destination: URL,
        isCancelled: () -> Bool = { false },
        progress: (_ done: Int, _ total: Int) -> Void = { _, _ in }
    ) -> TransferReport {
        let fm = FileManager.default
        let plan = Cleaner.plan(items.filter(Self.isTransferable))
        let destinationPath = destination.standardizedFileURL.path
        var report = TransferReport()

        for (index, item) in plan.enumerated() {
            if isCancelled() { break }
            progress(index, plan.count)

            func fail(_ reason: String) {
                report.failures.append(CleanFailure(item: item, reason: reason))
            }

            let sourcePath = item.url.standardizedFileURL.path
            guard cleaner.isRemovable(item.url) else {
                fail("It is outside the folders Swift manages.")
                continue
            }
            guard Cleaner.exists(item.url) else {
                fail("It is no longer there.")
                continue
            }
            guard destinationPath != sourcePath, !destinationPath.hasPrefix(sourcePath + "/") else {
                fail("The destination is inside this item.")
                continue
            }

            let target = target(for: item, in: destination)
            guard target.standardizedFileURL.path != sourcePath else {
                fail("It is already in that folder.")
                continue
            }

            do {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: item.url, to: target)
            } catch {
                try? fm.removeItem(at: target)  // drop a half-written copy; the original is untouched
                fail("Could not copy it: \(error.localizedDescription)")
                continue
            }

            let original = Self.footprint(of: item.url)
            guard Self.footprint(of: target) == original else {
                try? fm.removeItem(at: target)
                fail("The copy did not match the original, so the original was kept.")
                continue
            }

            report.movedBytes += original.bytes
            do {
                try trasher(item.url)
                report.moved.append(item)
            } catch {
                fail("It was copied, but the original could not be moved to the Trash: \(error.localizedDescription)")
            }
        }

        progress(plan.count, plan.count)
        return report
    }

    // MARK: Helpers

    struct Footprint: Equatable {
        var bytes: Int64 = 0
        var files: Int = 0
    }

    /// Exact byte and file counts, which (unlike space used on disk) are the same on every kind of drive.
    static func footprint(of url: URL) -> Footprint {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        func single(_ file: URL) -> Footprint {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else {
                return Footprint()
            }
            return Footprint(bytes: Int64(values.fileSize ?? 0), files: 1)
        }

        let values = try? url.resourceValues(forKeys: keys)
        guard values?.isDirectory == true, values?.isSymbolicLink != true else { return single(url) }

        var total = Footprint()
        guard let walker = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true })
        else { return total }
        for case let file as URL in walker {
            let one = single(file)
            total.bytes += one.bytes
            total.files += one.files
        }
        return total
    }

    /// The URL itself if nothing is there, otherwise "name 2.ext", "name 3.ext", and so on.
    static func unused(_ url: URL) -> URL {
        guard Cleaner.exists(url) else { return url }
        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        var number = 2
        while true {
            let name = ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)"
            let candidate = folder.appendingPathComponent(name)
            if !Cleaner.exists(candidate) { return candidate }
            number += 1
        }
    }
}
