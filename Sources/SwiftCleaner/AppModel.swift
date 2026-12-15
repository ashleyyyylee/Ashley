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
    @Published private(set) var cleanProgress: Double = 0
    @Published private(set) var report: CleanReport?
    @Published private(set) var disk: DiskUsage?

    /// Folder treated as the home folder. Overridable with `-CleanerHome <path>` for demos and testing.
    let home: URL
    /// Start scanning as soon as the window opens (`-CleanerAutoScan YES`).
    /// `-CleanerFocus <category>` picks which category is shown first.
    let scansOnLaunch: Bool

    private var task: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        if let override = defaults.string(forKey: "CleanerHome"), !override.isEmpty {
            home = URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        } else {
            home = FileManager.default.homeDirectoryForCurrentUser
        }
        scansOnLaunch = defaults.bool(forKey: "CleanerAutoScan")
        if let raw = defaults.string(forKey: "CleanerFocus"), let category = CategoryID(rawValue: raw) {
            focus = category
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
        report = nil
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

    func selectedBytes(in category: CategoryID) -> Int64 {
        Cleaner.plannedBytes(items(in: category).filter { selection.contains($0.id) })
    }

    // MARK: Cleaning

    func clean() {
        let items = selectedItems
        guard phase == .results, !items.isEmpty else { return }
        phase = .cleaning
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
            await self?.didClean(report, gone: gone)
        }
    }

    nonisolated private func reportProgress(_ fraction: Double) {
        Task { @MainActor in self.cleanProgress = fraction }
    }

    private func didClean(_ report: CleanReport, gone: Set<String>) {
        for category in CategoryID.allCases {
            results[category]?.items.removeAll { gone.contains($0.id) }
        }
        selection.subtract(gone)
        self.report = report
        cleanProgress = 1
        disk = DiskUsage.current(for: home)
        phase = .finished
    }

    func dismissReport() {
        guard phase == .finished else { return }
        phase = .results
    }
}
