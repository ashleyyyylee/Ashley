import Foundation
import XCTest
@testable import CleanerCore

final class CleanerCoreTests: XCTestCase {
    private var home: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        home = fm.temporaryDirectory
            .appendingPathComponent("swift-cleaner-tests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        // Resolve /var -> /private/var so paths compare equal on macOS.
        home = home.resolvingSymlinksInPath()
    }

    override func tearDownWithError() throws {
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home.appendingPathComponent(".Trash").path)
        try? fm.removeItem(at: home)
    }

    // MARK: Fixtures

    @discardableResult
    private func write(_ relativePath: String, bytes: Int) throws -> URL {
        let url = home.appendingPathComponent(relativePath)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: bytes).write(to: url)
        return url
    }

    private func item(_ relativePath: String, _ category: CategoryID, size: Int64 = 0) -> ScanItem {
        let url = home.appendingPathComponent(relativePath)
        return ScanItem(
            url: url, category: category, name: url.lastPathComponent, detail: "",
            size: size, modified: nil, isDirectory: false)
    }

    private func scanner(daysFromNow: Double = 0, configure: (inout ScanOptions) -> Void = { _ in }) -> DiskScanner {
        var options = ScanOptions()
        configure(&options)
        return DiskScanner(home: home, options: options, now: Date().addingTimeInterval(daysFromNow * 86_400))
    }

    // MARK: DiskScanner

    func testCachesAreListedPerAppWithRecursiveSize() throws {
        try write("Library/Caches/com.example.big/a/b/one.bin", bytes: 30_000)
        try write("Library/Caches/com.example.big/two.bin", bytes: 20_000)
        try write("Library/Caches/com.example.small/x.bin", bytes: 5_000)

        let result = scanner().scan(.caches)

        XCTAssertEqual(result.status, .ok)
        XCTAssertEqual(result.items.map(\.name), ["com.example.big", "com.example.small"])
        XCTAssertGreaterThanOrEqual(result.items[0].size, 50_000)
        XCTAssertGreaterThanOrEqual(result.items[1].size, 5_000)
        XCTAssertTrue(result.items[0].isDirectory)
        XCTAssertEqual(result.totalSize, result.items[0].size + result.items[1].size)
    }

    func testCachesSkipSystemOwnAndEmptyEntries() throws {
        try write("Library/Caches/com.apple.Safari/data.bin", bytes: 9_000)
        try write("Library/Caches/app.swiftcleaner.mac/data.bin", bytes: 9_000)
        try write("Library/Caches/com.example.app/data.bin", bytes: 9_000)
        try fm.createDirectory(
            at: home.appendingPathComponent("Library/Caches/com.example.empty"),
            withIntermediateDirectories: true)

        let result = scanner { $0.ownBundleID = "app.swiftcleaner.mac" }.scan(.caches)

        XCTAssertEqual(result.items.map(\.name), ["com.example.app"])
    }

    func testSymbolicLinksAreNotFollowed() throws {
        let outside = try write("Outside/precious.bin", bytes: 80_000)
        try write("Library/Caches/com.example.app/real.bin", bytes: 4_000)
        try fm.createSymbolicLink(
            at: home.appendingPathComponent("Library/Caches/com.example.app/link"),
            withDestinationURL: outside.deletingLastPathComponent())

        let result = scanner().scan(.caches)

        XCTAssertEqual(result.items.count, 1)
        XCTAssertLessThan(result.items[0].size, 80_000, "the link target must not be counted")

        let report = Cleaner(allowedRoots: scanner().removableRoots).clean(result.items)
        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: home.appendingPathComponent("Library/Caches/com.example.app").path))
        XCTAssertTrue(fm.fileExists(atPath: outside.path), "the link target must survive cleaning")
    }

    func testMissingFoldersReportNotPresent() {
        for category in CategoryID.allCases {
            let result = scanner().scan(category)
            XCTAssertEqual(result.status, .notPresent, "\(category)")
            XCTAssertTrue(result.items.isEmpty)
        }
    }

    func testUnreadableFolderReportsPermissionDenied() throws {
        try XCTSkipIf(getuid() == 0, "root can read anything")
        try write(".Trash/old.bin", bytes: 1_000)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: home.appendingPathComponent(".Trash").path)

        let result = scanner().scan(.trash)

        XCTAssertEqual(result.status, .permissionDenied)
        XCTAssertTrue(result.items.isEmpty)
    }

    func testTrashListsEverythingIncludingEmptyFiles() throws {
        try write(".Trash/movie.mov", bytes: 12_000)
        try write(".Trash/empty.txt", bytes: 0)
        try write(".Trash/.DS_Store", bytes: 100)

        let result = scanner().scan(.trash)

        XCTAssertEqual(Set(result.items.map(\.name)), ["movie.mov", "empty.txt"])
    }

    func testOldDownloadsOnlyAppearAfterTheAgeLimit() throws {
        try write("Downloads/installer.dmg", bytes: 7_000)
        try write("Downloads/folder/inner.zip", bytes: 3_000)
        try write("Downloads/.hidden", bytes: 3_000)

        XCTAssertTrue(scanner().scan(.oldDownloads).items.isEmpty)
        XCTAssertTrue(scanner(daysFromNow: 89).scan(.oldDownloads).items.isEmpty)

        let aged = scanner(daysFromNow: 91).scan(.oldDownloads)
        XCTAssertEqual(aged.items.map(\.name), ["installer.dmg", "folder"])
        XCTAssertEqual(aged.status, .ok)

        let stricter = scanner(daysFromNow: 91) { $0.oldDownloadAgeDays = 180 }.scan(.oldDownloads)
        XCTAssertTrue(stricter.items.isEmpty)
    }

    func testLargeFilesFindsBigFilesAnywhereInPersonalFolders() throws {
        try write("Movies/Exports/2024/final.mov", bytes: 400_000)
        try write("Documents/deck.key", bytes: 250_000)
        try write("Documents/notes.txt", bytes: 10)
        try write("Desktop/.hidden-big", bytes: 400_000)
        try write("Library/Caches/com.example.app/big.bin", bytes: 400_000)
        try write("Pictures/Photos Library.photoslibrary/originals/huge.heic", bytes: 400_000)

        let result = scanner { $0.largeFileThreshold = 100_000 }.scan(.largeFiles)

        #if canImport(Darwin)
        XCTAssertEqual(result.items.map(\.name), ["final.mov", "deck.key"])
        #else
        // Packages are a macOS concept; elsewhere the library's contents are ordinary files.
        XCTAssertEqual(Set(result.items.map(\.name)), ["final.mov", "deck.key", "huge.heic"])
        #endif
        XCTAssertEqual(result.items.first?.detail, "Movies/Exports/2024")
        XCTAssertEqual(result.items.first?.category.info.removal, .moveToTrash)
    }

    func testLargeFilesKeepsOnlyTheBiggest() throws {
        try write("Documents/a.bin", bytes: 300_000)
        try write("Documents/b.bin", bytes: 500_000)
        try write("Documents/c.bin", bytes: 400_000)

        let result = scanner {
            $0.largeFileThreshold = 100_000
            $0.largeFileLimit = 2
        }.scan(.largeFiles)

        XCTAssertEqual(result.items.map(\.name), ["b.bin", "c.bin"])
    }

    func testScanAllCoversEveryCategoryInOrder() throws {
        try write("Library/Logs/app.log", bytes: 2_000)
        var started: [CategoryID] = []

        let results = scanner().scanAll(onStart: { started.append($0) })

        XCTAssertEqual(started, CategoryID.allCases)
        XCTAssertEqual(results.map(\.category), CategoryID.allCases)
        XCTAssertEqual(results.first { $0.category == .logs }?.items.map(\.name), ["app.log"])
    }

    func testScanStopsWhenCancelled() throws {
        try write("Library/Logs/app.log", bytes: 2_000)
        XCTAssertTrue(scanner().scanAll(isCancelled: { true }).isEmpty)
    }

    // MARK: Cleaner

    func testCleanerDeletesJunkAndTrashesPersonalFiles() throws {
        try write("Library/Caches/com.example.app/data.bin", bytes: 6_000)
        try write("Library/Logs/app.log", bytes: 2_000)
        let download = try write("Downloads/old.zip", bytes: 9_000)

        let scan = scanner(daysFromNow: 200)
        let items = [CategoryID.caches, .logs, .oldDownloads].flatMap { scan.scan($0).items }
        XCTAssertEqual(items.count, 3)

        let trashed = Box<[URL]>([])
        let cleaner = Cleaner(allowedRoots: scan.removableRoots) { url in
            trashed.value.append(url)
            try FileManager.default.removeItem(at: url)
        }
        var ticks: [Int] = []
        let report = cleaner.clean(items, progress: { done, _ in ticks.append(done) })

        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertEqual(report.removed.count, 3)
        // Compare names: macOS reports the temp folder as both /var and /private/var.
        XCTAssertEqual(trashed.value.map(\.lastPathComponent), [download.lastPathComponent])
        XCTAssertGreaterThanOrEqual(report.deletedBytes, 8_000)
        XCTAssertGreaterThanOrEqual(report.trashedBytes, 9_000)
        XCTAssertEqual(ticks.last, 3)
        XCTAssertFalse(fm.fileExists(atPath: home.appendingPathComponent("Library/Caches/com.example.app").path))
        XCTAssertFalse(fm.fileExists(atPath: home.appendingPathComponent("Library/Logs/app.log").path))
        XCTAssertTrue(fm.fileExists(atPath: home.appendingPathComponent("Library/Caches").path))
    }

    func testCleanerRefusesAnythingOutsideItsFolders() throws {
        let keep = try write("Documents/thesis.pages", bytes: 1_000)
        try write("Library/Caches/com.example.app/data.bin", bytes: 1_000)
        let cleaner = Cleaner(allowedRoots: [home.appendingPathComponent("Library/Caches")])

        XCTAssertFalse(cleaner.isRemovable(keep))
        XCTAssertFalse(cleaner.isRemovable(home))
        XCTAssertFalse(cleaner.isRemovable(home.appendingPathComponent("Library/Caches")), "never the folder itself")
        XCTAssertFalse(cleaner.isRemovable(home.appendingPathComponent("Library/Caches/../../Documents/thesis.pages")))
        XCTAssertFalse(cleaner.isRemovable(home.appendingPathComponent("Library/CachesOther/x")))
        XCTAssertTrue(cleaner.isRemovable(home.appendingPathComponent("Library/Caches/com.example.app")))

        let report = cleaner.clean([
            item("Documents/thesis.pages", .caches, size: 1_000),
            item("Library/Caches/../../Documents/thesis.pages", .caches, size: 1_000),
        ])

        // Both spellings name the same file, so it is refused once.
        XCTAssertEqual(report.failures.count, 1)
        XCTAssertTrue(report.removed.isEmpty)
        XCTAssertEqual(report.deletedBytes, 0)
        XCTAssertTrue(fm.fileExists(atPath: keep.path))
    }

    func testRootFolderIsNeverAnAllowedRoot() {
        let cleaner = Cleaner(allowedRoots: [URL(fileURLWithPath: "/")])
        XCTAssertFalse(cleaner.isRemovable(URL(fileURLWithPath: "/etc/hosts")))
    }

    func testCleanerReportsFailuresAndKeepsGoing() throws {
        try write("Downloads/a.zip", bytes: 1_000)
        try write("Downloads/b.zip", bytes: 1_000)
        struct Nope: Error {}
        let cleaner = Cleaner(allowedRoots: scanner().removableRoots) { url in
            if url.lastPathComponent == "a.zip" { throw Nope() }
            try FileManager.default.removeItem(at: url)
        }

        let report = cleaner.clean([
            item("Downloads/a.zip", .oldDownloads, size: 1_000),
            item("Downloads/b.zip", .oldDownloads, size: 1_000),
            item("Downloads/already-gone.zip", .oldDownloads, size: 1_000),
        ])

        XCTAssertEqual(report.failures.map(\.item.name), ["a.zip"])
        XCTAssertEqual(report.removed.map(\.name), ["b.zip", "already-gone.zip"])
        XCTAssertEqual(report.trashedBytes, 1_000)
        XCTAssertTrue(fm.fileExists(atPath: home.appendingPathComponent("Downloads/a.zip").path))
    }

    #if canImport(Darwin)
    func testPersonalFilesGoToTheRealTrash() throws {
        let name = "swift-cleaner-test-\(UUID().uuidString).zip"
        let file = try write("Downloads/\(name)", bytes: 1_000)
        let cleaner = Cleaner(allowedRoots: scanner().removableRoots)

        let report = cleaner.clean([item("Downloads/\(name)", .oldDownloads, size: 1_000)])

        XCTAssertTrue(report.failures.isEmpty, "\(report.failures.map(\.reason))")
        XCTAssertEqual(report.trashedBytes, 1_000)
        XCTAssertFalse(fm.fileExists(atPath: file.path))

        // Tidy up the Trash if macOS lets us see it.
        if let trash = fm.urls(for: .trashDirectory, in: .userDomainMask).first {
            try? fm.removeItem(at: trash.appendingPathComponent(name))
        }
    }
    #endif

    func testPlanRemovesDuplicatesAndNestedSelections() {
        let folder = item("Downloads/project", .oldDownloads, size: 900)
        let inside = item("Downloads/project/render.mov", .largeFiles, size: 800)
        let sameAgain = item("Downloads/project", .largeFiles, size: 900)
        let sibling = item("Downloads/project-notes.txt", .oldDownloads, size: 50)

        let plan = Cleaner.plan([inside, folder, sameAgain, sibling])

        XCTAssertEqual(plan.map(\.name), ["project", "project-notes.txt"])
        XCTAssertEqual(Cleaner.plannedBytes([inside, folder, sameAgain, sibling]), 950)
    }

    func testCancelledCleanRemovesNothing() throws {
        let file = try write("Library/Logs/app.log", bytes: 2_000)
        let cleaner = Cleaner(allowedRoots: scanner().removableRoots)

        let report = cleaner.clean([item("Library/Logs/app.log", .logs, size: 2_000)], isCancelled: { true })

        XCTAssertTrue(report.removed.isEmpty)
        XCTAssertTrue(fm.fileExists(atPath: file.path))
    }

    // MARK: Photos and videos

    func testMediaFindsPhotosAndVideosAndTagsProjects() throws {
        try write("Movies/Exports/holiday.MOV", bytes: 50_000)
        try write("Pictures/Trip/beach.heic", bytes: 30_000)
        try write("Pictures/icon.png", bytes: 100)
        try write("Documents/notes.txt", bytes: 50_000)
        try write("Desktop/Chase Launch/tiny.png", bytes: 100)
        try write("Movies/reels/CHASE reel.mp4", bytes: 20_000)
        try write("Pictures/.hidden.jpg", bytes: 50_000)
        try write("Library/Caches/com.example.app/thumb.jpg", bytes: 50_000)

        let result = scanner { $0.mediaMinimumSize = 10_000 }.scan(.media)

        XCTAssertEqual(result.status, .ok)
        XCTAssertEqual(
            Set(result.items.map(\.name)),
            ["holiday.MOV", "beach.heic", "tiny.png", "CHASE reel.mp4"])
        let byName = Dictionary(uniqueKeysWithValues: result.items.map { ($0.name, $0) })
        XCTAssertEqual(byName["holiday.MOV"]?.mediaKind, .video)
        XCTAssertEqual(byName["beach.heic"]?.mediaKind, .photo)
        XCTAssertNil(byName["holiday.MOV"]?.project)
        XCTAssertEqual(byName["tiny.png"]?.project, "Chase", "matched by folder name, kept despite its size")
        XCTAssertEqual(byName["CHASE reel.mp4"]?.project, "Chase", "matched by file name, any letter case")
        XCTAssertEqual(byName["beach.heic"]?.detail, "Pictures/Trip")
        XCTAssertEqual(result.items.first?.name, "holiday.MOV", "biggest first")
        XCTAssertEqual(CategoryID.media.info.removal, .moveToTrash)
        XCTAssertFalse(CategoryID.media.info.selectedByDefault)
    }

    func testMediaKeepsTheBiggestOfEachKindPlusProjectFiles() throws {
        try write("Pictures/a.jpg", bytes: 30_000)
        try write("Pictures/b.jpg", bytes: 50_000)
        try write("Pictures/c.jpg", bytes: 40_000)
        try write("Pictures/chase/d.jpg", bytes: 12_000)
        try write("Movies/one.mp4", bytes: 60_000)
        try write("Movies/two.mp4", bytes: 20_000)

        let result = scanner {
            $0.mediaMinimumSize = 10_000
            $0.mediaLimitPerKind = 1
        }.scan(.media)

        XCTAssertEqual(result.items.map(\.name), ["one.mp4", "b.jpg", "d.jpg"])
    }

    // MARK: Moving to another folder

    private func transferrer(_ scan: DiskScanner) -> Transferrer {
        Transferrer(home: home, allowedRoots: scan.removableRoots) { url in
            try FileManager.default.removeItem(at: url)
        }
    }

    func testTransferCopiesChecksThenRemovesTheOriginal() throws {
        let video = try write("Movies/Chase/class.mov", bytes: 40_000)
        try write("Downloads/Shoot/raw/001.jpg", bytes: 7_000)
        try write("Downloads/Shoot/raw/002.jpg", bytes: 8_000)
        try write("Library/Caches/com.example.app/data.bin", bytes: 5_000)
        let drive = home.appendingPathComponent("Volumes/Chase Drive")
        try fm.createDirectory(at: drive, withIntermediateDirectories: true)

        let scan = scanner { $0.mediaMinimumSize = 1_000 }
        let media = scan.scan(.media).items.filter { $0.name == "class.mov" }
        let folder = item("Downloads/Shoot", .oldDownloads, size: 15_000)
        let junk = scan.scan(.caches).items
        XCTAssertEqual(media.count, 1)
        XCTAssertEqual(junk.count, 1)

        var ticks: [Int] = []
        let report = transferrer(scan).transfer(
            media + [folder] + junk, to: drive, progress: { done, _ in ticks.append(done) })

        XCTAssertTrue(report.failures.isEmpty, "\(report.failures.map(\.reason))")
        XCTAssertEqual(Set(report.moved.map(\.name)), ["class.mov", "Shoot"])
        XCTAssertEqual(report.movedBytes, 55_000)
        XCTAssertEqual(ticks.last, 2, "junk is not moved")

        let copiedVideo = drive.appendingPathComponent("Movies/Chase/class.mov")
        XCTAssertEqual(try Data(contentsOf: copiedVideo).count, 40_000)
        XCTAssertTrue(fm.fileExists(atPath: drive.appendingPathComponent("Downloads/Shoot/raw/001.jpg").path))
        XCTAssertTrue(fm.fileExists(atPath: drive.appendingPathComponent("Downloads/Shoot/raw/002.jpg").path))
        XCTAssertFalse(fm.fileExists(atPath: video.path))
        XCTAssertFalse(fm.fileExists(atPath: home.appendingPathComponent("Downloads/Shoot").path))
        XCTAssertTrue(
            fm.fileExists(atPath: home.appendingPathComponent("Library/Caches/com.example.app/data.bin").path))
    }

    func testTransferNeverOverwritesWhatIsAlreadyThere() throws {
        try write("Movies/clip.mov", bytes: 9_000)
        let existing = try write("Drive/Movies/clip.mov", bytes: 123)
        let drive = home.appendingPathComponent("Drive")

        let report = transferrer(scanner()).transfer([item("Movies/clip.mov", .media, size: 9_000)], to: drive)

        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertEqual(try Data(contentsOf: existing).count, 123, "the file already on the drive is untouched")
        XCTAssertEqual(try Data(contentsOf: drive.appendingPathComponent("Movies/clip 2.mov")).count, 9_000)
    }

    func testTransferKeepsTheOriginalWhenTheCopyFails() throws {
        try XCTSkipIf(getuid() == 0, "root can write anywhere")
        let video = try write("Movies/clip.mov", bytes: 9_000)
        let drive = home.appendingPathComponent("Locked")
        try fm.createDirectory(at: drive, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: drive.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: drive.path) }

        let report = transferrer(scanner()).transfer([item("Movies/clip.mov", .media, size: 9_000)], to: drive)

        XCTAssertEqual(report.failures.count, 1)
        XCTAssertTrue(report.moved.isEmpty)
        XCTAssertEqual(report.movedBytes, 0)
        XCTAssertTrue(fm.fileExists(atPath: video.path))
    }

    func testTransferKeepsTheOriginalWhenItCannotBeTrashed() throws {
        let video = try write("Movies/clip.mov", bytes: 9_000)
        let drive = home.appendingPathComponent("Drive")
        struct Nope: Error {}
        let stubborn = Transferrer(home: home, allowedRoots: scanner().removableRoots) { _ in throw Nope() }

        let report = stubborn.transfer([item("Movies/clip.mov", .media, size: 9_000)], to: drive)

        XCTAssertEqual(report.failures.count, 1)
        XCTAssertEqual(report.movedBytes, 9_000, "the copy is safely on the drive")
        XCTAssertTrue(fm.fileExists(atPath: video.path))
        XCTAssertTrue(fm.fileExists(atPath: drive.appendingPathComponent("Movies/clip.mov").path))
    }

    func testTransferRefusesBadSourcesAndDestinations() throws {
        let outside = try write("Elsewhere/keep.mov", bytes: 1_000)
        try write("Downloads/Shoot/a.jpg", bytes: 1_000)
        let mover = transferrer(scanner())

        let outsideReport = mover.transfer(
            [item("Elsewhere/keep.mov", .media, size: 1_000)], to: home.appendingPathComponent("Drive"))
        XCTAssertEqual(outsideReport.failures.count, 1)
        XCTAssertTrue(fm.fileExists(atPath: outside.path))

        let insideItself = mover.transfer(
            [item("Downloads/Shoot", .oldDownloads, size: 1_000)],
            to: home.appendingPathComponent("Downloads/Shoot/backup"))
        XCTAssertEqual(insideItself.failures.count, 1)
        XCTAssertTrue(fm.fileExists(atPath: home.appendingPathComponent("Downloads/Shoot/a.jpg").path))
    }

    // MARK: Formatting

    func testByteFormatting() {
        XCTAssertEqual(ByteFormat.string(1_500_000_000), "1.5 GB")
        XCTAssertEqual(ByteFormat.string(250_000_000), "250 MB")
        XCTAssertFalse(ByteFormat.string(-5).contains("-"))
    }
}

/// Lets a `@Sendable` closure record what it was called with.
private final class Box<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}
