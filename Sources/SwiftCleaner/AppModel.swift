import AppKit
import CleanerCore
import SwiftUI

enum CheckState {
    case off, mixed, on
}

struct DiskUsage: Equatable {
    let total: Int64
    let available: Int64

    var used: Int64 { max(0, total - available) }
    var fractionUsed: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func current(for url: URL) -> DiskUsage? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard
            let values = try? url.resourceValues(forKeys: keys),
            let total = values.volumeTotalCapacity,
            let available = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return DiskUsage(total: Int64(total), available: available)
    }
}

/// Narrows the Photos & Videos list.
enum MediaFilter: String, CaseIterable, Identifiable {
    case all, videos, photos, project

    var id: String { rawValue }

    /// The word that marks project files ("Chase").
    static let projectName = ScanOptions().projectKeywords.first ?? "Project"

    var title: String {
        switch self {
        case .all: return "All"
        case .videos: return "Videos"
        case .photos: return "Photos"
        case .project: return Self.projectName
        }
    }

    func includes(_ item: ScanItem) -> Bool {
        switch self {
        case .all: return true
        case .videos: return item.mediaKind == .video
        case .photos: return item.mediaKind == .photo
        case .project: return item.project != nil
        }
    }
}

/// A place files can be moved to.
struct Destination: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let url: URL
}

/// What the last Clean or Move did.
enum Outcome {
    case cleaned(CleanReport)
    case moved(TransferReport, destination: String)
}

@MainActor
final class AppModel: ObservableObject {
    enum Phase {
        case welcome, scanning, results, cleaning, finished
    }

    @Published private(set) var phase: Phase = .welcome
    @Published private(set) var results: [CategoryID: CategoryResult] = [:]
    @Published private(set) var scanningCategory: CategoryID?
    @Published private(set) var selection: Set<String> = []
    @Published var focus: CategoryID = .caches
    @Published var mediaFilter: MediaFilter = .all
    /// File shown in the Quick Look preview, if any.
    @Published var previewURL: URL?
    /// A problem to tell the user about.
    @Published var notice: String?
    /// Whether the list of places to move files to is open.
    @Published var showingMoveOptions = false
    @Published private(set) var cleanProgress: Double = 0
    @Published private(set) var busyTitle = "Cleaning…"
    @Published private(set) var outcome: Outcome?
    @Published private(set) var disk: DiskUsage?

    /// Folder treated as the home folder. Overridable with `-CleanerHome <path>` for demos and testing.
    let home: URL
    /// Start scanning as soon as the window opens (`-CleanerAutoScan YES`).
    /// `-CleanerFocus <category>` picks which category is shown first, `-CleanerFilter <filter>` the
    /// Photos & Videos filter, and `-CleanerPreviewFirst YES` opens the preview of the first item shown.
    let scansOnLaunch: Bool
    private let previewsFirstItem: Bool
    /// `-CleanerShowMove YES` ticks the items on screen after the scan and opens the Move list.
    private let showsMoveAfterScan: Bool
    /// `-CleanerDemoMoveTo <folder>` ticks the items on screen after the scan and moves them there
    /// without asking. Only honoured together with `-CleanerHome`, so it can never touch real files.
    private let demoMoveDestination: URL?

    private var task: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        var isDemoHome = false
        if let override = defaults.string(forKey: "CleanerHome"), !override.isEmpty {
            home = URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
            isDemoHome = true
        } else {
            home = FileManager.default.homeDirectoryForCurrentUser
        }
        showsMoveAfterScan = defaults.bool(forKey: "CleanerShowMove")
        if isDemoHome, let path = defaults.string(forKey: "CleanerDemoMoveTo"), !path.isEmpty {
            demoMoveDestination = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        } else {
            demoMoveDestination = nil
        }
        scansOnLaunch = defaults.bool(forKey: "CleanerAutoScan")
        previewsFirstItem = defaults.bool(forKey: "CleanerPreviewFirst")
        if let raw = defaults.string(forKey: "CleanerFocus"), let category = CategoryID(rawValue: raw) {
            focus = category
        }
        if let raw = defaults.string(forKey: "CleanerFilter"), let filter = MediaFilter(rawValue: raw) {
            mediaFilter = filter
        }
        disk = DiskUsage.current(for: home)
    }

    var isBusy: Bool { phase == .scanning || phase == .cleaning }

    private func makeScanner() -> DiskScanner {
        var options = ScanOptions()
        options.ownBundleID = Bundle.main.bundleIdentifier
        return DiskScanner(home: home, options: options)
    }

    // MARK: Scanning

    func scan() {
        guard phase != .cleaning else { return }
        task?.cancel()
        results = [:]
        selection = []
        outcome = nil
        scanningCategory = nil
        phase = .scanning

        let scanner = makeScanner()
        task = Task.detached(priority: .userInitiated) { [weak self] in
            for category in CategoryID.allCases {
                if Task.isCancelled { return }
                await self?.willScan(category)
                let result = scanner.scan(category, isCancelled: { Task.isCancelled })
                if Task.isCancelled { return }
                await self?.didScan(result)
            }
            if Task.isCancelled { return }
            await self?.finishScan()
        }
    }

    func stopScan() {
        guard phase == .scanning else { return }
        task?.cancel()
        scanningCategory = nil
        phase = results.isEmpty ? .welcome : .results
    }

    private func willScan(_ category: CategoryID) {
        scanningCategory = category
    }

    private func didScan(_ result: CategoryResult) {
        results[result.category] = result
        if result.category.info.selectedByDefault {
            selection.formUnion(result.items.map(\.id))
        }
    }

    private func finishScan() {
        scanningCategory = nil
        phase = .results
        // Land on the first category that actually has something in it.
        if (results[focus]?.items.isEmpty ?? true),
           let firstWithItems = CategoryID.allCases.first(where: { !(results[$0]?.items.isEmpty ?? true) }) {
            focus = firstWithItems
        }
        if previewsFirstItem {
            previewURL = visibleItems(in: focus).first?.url
        }
        if showsMoveAfterScan || demoMoveDestination != nil {
            selection.formUnion(visibleItems(in: focus).map(\.id))
        }
        if let demoMoveDestination {
            move(movableSelection, to: demoMoveDestination)
        } else if showsMoveAfterScan {
            showingMoveOptions = !movableSelection.isEmpty
        }
    }

    // MARK: Selection

    func items(in category: CategoryID) -> [ScanItem] {
        results[category]?.items ?? []
    }

    var selectedItems: [ScanItem] {
        CategoryID.allCases.flatMap { items(in: $0) }.filter { selection.contains($0.id) }
    }

    func isSelected(_ item: ScanItem) -> Bool {
        selection.contains(item.id)
    }

    func toggle(_ item: ScanItem) {
        guard phase != .cleaning else { return }
        if selection.contains(item.id) {
            selection.remove(item.id)
        } else {
            selection.insert(item.id)
        }
    }

    func checkState(of category: CategoryID) -> CheckState {
        let ids = items(in: category).map(\.id)
        guard !ids.isEmpty else { return .off }
        let picked = ids.filter { selection.contains($0) }.count
        if picked == 0 { return .off }
        return picked == ids.count ? .on : .mixed
    }

    func toggle(_ category: CategoryID) {
        let ids = items(in: category).map(\.id)
        if checkState(of: category) == .on {
            selection.subtract(ids)
        } else {
            selection.formUnion(ids)
        }
    }

    /// The items on screen for a category: everything, or the filtered photos and videos.
    func visibleItems(in category: CategoryID) -> [ScanItem] {
        let all = items(in: category)
        return category == .media ? all.filter(mediaFilter.includes) : all
    }

    func visibleCheckState(in category: CategoryID) -> CheckState {
        let ids = visibleItems(in: category).map(\.id)
        guard !ids.isEmpty else { return .off }
        let picked = ids.filter { selection.contains($0) }.count
        if picked == 0 { return .off }
        return picked == ids.count ? .on : .mixed
    }

    func toggleVisible(in category: CategoryID) {
        let ids = visibleItems(in: category).map(\.id)
        if visibleCheckState(in: category) == .on {
            selection.subtract(ids)
        } else {
            selection.formUnion(ids)
        }
    }

    func count(_ filter: MediaFilter) -> Int {
        items(in: .media).filter(filter.includes).count
    }

    func preview(_ item: ScanItem) {
        previewURL = item.url
    }

    // MARK: Cleaning

    func clean() {
        let items = selectedItems
        guard phase == .results, !items.isEmpty else { return }
        phase = .cleaning
        busyTitle = "Cleaning…"
        cleanProgress = 0

        let everything = CategoryID.allCases.flatMap { self.items(in: $0) }
        let cleaner = Cleaner(allowedRoots: makeScanner().removableRoots)
        task = Task.detached(priority: .userInitiated) { [weak self] in
            let report = cleaner.clean(items, progress: { done, total in
                let step = max(1, total / 100)
                guard done % step == 0 || done == total else { return }
                self?.reportProgress(total == 0 ? 1 : Double(done) / Double(total))
            })
            // Anything no longer on disk (including files inside a removed folder) leaves the lists.
            let gone = Set(everything.filter { !Cleaner.exists($0.url) }.map(\.id))
            await self?.finish(.cleaned(report), gone: gone)
        }
    }

    // MARK: Moving to a drive or cloud folder

    /// Selected personal files. Junk is never moved, only deleted.
    var movableSelection: [ScanItem] {
        Cleaner.plan(selectedItems.filter(Transferrer.isTransferable))
    }

    /// External drives and Google Drive folders that are connected right now.
    func suggestedDestinations() -> [Destination] {
        let fm = FileManager.default
        var found: [Destination] = []

        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeIsInternalKey, .volumeIsRootFileSystemKey, .volumeIsReadOnlyKey,
        ]
        let volumes = fm.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
        for volume in volumes {
            guard let values = try? volume.resourceValues(forKeys: keys) else { continue }
            if values.volumeIsRootFileSystem == true || values.volumeIsInternal == true { continue }
            if values.volumeIsReadOnly == true { continue }
            found.append(Destination(
                id: volume.path,
                name: values.volumeName ?? volume.lastPathComponent,
                symbol: "externaldrive",
                url: volume))
        }

        let cloud = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/CloudStorage")
        let accounts = ((try? fm.contentsOfDirectory(at: cloud, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("GoogleDrive") }
            .sorted { $0.path < $1.path }
        for (index, account) in accounts.enumerated() {
            let myDrive = account.appendingPathComponent("My Drive")
            let url = fm.fileExists(atPath: myDrive.path) ? myDrive : account
            found.append(Destination(
                id: url.path,
                name: accounts.count > 1 ? "Google Drive \(index + 1)" : "Google Drive",
                symbol: "cloud",
                url: url))
        }
        // Drives named after the project ("Chase ...") come first.
        let project = MediaFilter.projectName
        let (named, others) = (
            found.filter { $0.name.localizedCaseInsensitiveContains(project) },
            found.filter { !$0.name.localizedCaseInsensitiveContains(project) })
        return named + others
    }

    /// Asks where to put the selected files (starting at `start` if given), then moves them there.
    func chooseDestinationAndMove(startingAt start: URL? = nil) {
        let items = movableSelection
        guard phase == .results, !items.isEmpty else { return }
        let bytes = items.reduce(0) { $0 + $1.size }
        showingMoveOptions = false

        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Move Here"
        panel.message = "Choose where to move \(items.count == 1 ? "1 item" : "\(items.count) items") (\(ByteFormat.string(bytes))). "
            + "Each one is copied and checked before the original goes to the Trash."
        if let start { panel.directoryURL = start }
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        if let free = Transferrer.freeSpace(at: destination), free < bytes {
            let name = FileManager.default.displayName(atPath: destination.path)
            notice = "\(name) has \(ByteFormat.string(free)) free, but the selected files need \(ByteFormat.string(bytes))."
            return
        }
        move(items, to: destination)
    }

    private func move(_ items: [ScanItem], to destination: URL) {
        guard phase == .results, !items.isEmpty else { return }
        phase = .cleaning
        busyTitle = "Moving…"
        cleanProgress = 0

        let everything = CategoryID.allCases.flatMap { self.items(in: $0) }
        let mover = Transferrer(home: home, allowedRoots: makeScanner().removableRoots)
        let name = FileManager.default.displayName(atPath: destination.path)
        task = Task.detached(priority: .userInitiated) { [weak self] in
            let report = mover.transfer(items, to: destination, progress: { done, total in
                self?.reportProgress(total == 0 ? 1 : Double(done) / Double(total))
            })
            let gone = Set(everything.filter { !Cleaner.exists($0.url) }.map(\.id))
            await self?.finish(.moved(report, destination: name), gone: gone)
        }
    }

    nonisolated private func reportProgress(_ fraction: Double) {
        Task { @MainActor in self.cleanProgress = fraction }
    }

    private func finish(_ outcome: Outcome, gone: Set<String>) {
        for category in CategoryID.allCases {
            results[category]?.items.removeAll { gone.contains($0.id) }
        }
        selection.subtract(gone)
        self.outcome = outcome
        cleanProgress = 1
        disk = DiskUsage.current(for: home)
        phase = .finished
    }

    func dismissReport() {
        guard phase == .finished else { return }
        phase = .results
    }
}
