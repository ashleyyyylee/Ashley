import DustpanCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmingClean = false

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: 280)
            Divider()
            VStack(spacing: 0) {
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if model.phase == .scanning || model.phase == .results {
                    Divider()
                    ActionBar(confirmingClean: $confirmingClean)
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
        .frame(minWidth: 900, minHeight: 580)
        .confirmationDialog(
            "Clean \(ByteFormat.string(Cleaner.plannedBytes(model.selectedItems)))?",
            isPresented: $confirmingClean,
            titleVisibility: .visible
        ) {
            Button("Clean", role: .destructive) { model.clean() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmationMessage)
        }
        .task {
            if model.scansOnLaunch { model.scan() }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch model.phase {
        case .welcome:
            WelcomeView()
        case .scanning, .results:
            CategoryDetail(category: model.focus)
        case .cleaning:
            CleaningView()
        case .finished:
            FinishedView()
        }
    }

    private var confirmationMessage: String {
        let plan = Cleaner.plan(model.selectedItems)
        let deleted = plan.filter { $0.category.info.removal == .deletePermanently }.reduce(0) { $0 + $1.size }
        let trashed = plan.filter { $0.category.info.removal == .moveToTrash }.reduce(0) { $0 + $1.size }
        var lines: [String] = []
        if deleted > 0 {
            lines.append("\(ByteFormat.string(deleted)) of junk will be deleted permanently.")
        }
        if trashed > 0 {
            lines.append("\(ByteFormat.string(trashed)) of your own files will be moved to the Trash, where you can still put them back.")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StorageCard(disk: model.disk)

            VStack(spacing: 2) {
                ForEach(CategoryID.allCases) { category in
                    CategoryRow(category: category)
                }
            }

            Spacer(minLength: 0)

            scanButton
        }
        .padding(14)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private var scanButton: some View {
        switch model.phase {
        case .scanning:
            Button(action: model.stopScan) {
                Label("Stop Scanning", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
        case .welcome:
            EmptyView()
        default:
            Button(action: model.scan) {
                Label("Scan Again", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .disabled(model.phase == .cleaning)
        }
    }
}

private struct StorageCard: View {
    let disk: DiskUsage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Storage")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if let disk {
                Text("\(ByteFormat.string(disk.available)) free")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                ProgressView(value: disk.fractionUsed)
                    .tint(disk.fractionUsed > 0.9 ? .red : .accentColor)
                Text("\(ByteFormat.string(disk.used)) used of \(ByteFormat.string(disk.total))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else {
                Text("Unavailable")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        )
    }
}

private struct CategoryRow: View {
    @EnvironmentObject private var model: AppModel
    let category: CategoryID

    private var isFocused: Bool {
        model.focus == category && (model.phase == .scanning || model.phase == .results)
    }

    var body: some View {
        let info = category.info
        let result = model.results[category]

        HStack(spacing: 8) {
            CheckBox(state: model.checkState(of: category), label: "Select all \(info.title)") {
                model.toggle(category)
            }
            .disabled(result?.items.isEmpty ?? true || model.phase == .cleaning)
            .opacity(result?.items.isEmpty ?? true ? 0.35 : 1)

            SymbolTile(symbol: info.symbol, tint: category.tint, size: 26)

            Text(info.title)
                .lineLimit(1)

            Spacer(minLength: 4)

            trailing(result)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isFocused ? Color.accentColor.opacity(0.16) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.focus = category
            model.dismissReport()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isFocused ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private func trailing(_ result: CategoryResult?) -> some View {
        if let result {
            switch result.status {
            case .permissionDenied:
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                    .help("macOS did not allow Dustpan to look here")
            case .notPresent:
                Text("—").foregroundStyle(.tertiary)
            case .ok:
                Text(result.items.isEmpty ? "Clean" : ByteFormat.string(result.totalSize))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        } else if model.scanningCategory == category {
            ProgressView().controlSize(.small)
        }
    }
}

// MARK: - Bottom bar

private struct ActionBar: View {
    @EnvironmentObject private var model: AppModel
    @Binding var confirmingClean: Bool

    var body: some View {
        let selected = model.selectedItems
        let bytes = Cleaner.plannedBytes(selected)

        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(selected.isEmpty ? "Nothing selected" : "\(ByteFormat.string(bytes)) selected")
                    .font(.headline)
                    .monospacedDigit()
                Text(caption(count: selected.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                confirmingClean = true
            } label: {
                Text("Clean").frame(minWidth: 90)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(selected.isEmpty || model.phase != .results)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func caption(count: Int) -> String {
        if model.phase == .scanning { return "Scanning… you can review results as they arrive." }
        if count == 0 { return "Tick the things you want to remove." }
        return count == 1 ? "1 item" : "\(count) items"
    }
}

// MARK: - Detail panes

private struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            Circle()
                .fill(Color.accentColor.gradient)
                .frame(width: 96, height: 96)
                .overlay(
                    Image(systemName: "sparkles")
                        .font(.system(size: 44, weight: .medium))
                        .foregroundStyle(.white)
                )
                .shadow(color: Color.accentColor.opacity(0.35), radius: 16, y: 8)

            Text("See what is taking up space")
                .font(.largeTitle.weight(.semibold))

            Text("Dustpan looks for app caches, logs, old downloads and large files.\nNothing is removed until you choose Clean.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            Button(action: model.scan) {
                Text("Scan My Mac").frame(minWidth: 140)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .padding(.top, 6)
        }
        .padding(40)
    }
}

private struct CategoryDetail: View {
    @EnvironmentObject private var model: AppModel
    let category: CategoryID

    var body: some View {
        let info = category.info
        let result = model.results[category]

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                SymbolTile(symbol: info.symbol, tint: category.tint, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title).font(.title2.weight(.semibold))
                    Text(info.summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if let result, !result.items.isEmpty {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(ByteFormat.string(result.totalSize))
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                        Button(model.checkState(of: category) == .on ? "Deselect All" : "Select All") {
                            model.toggle(category)
                        }
                        .buttonStyle(.link)
                    }
                }
            }
            .padding(18)

            Divider()

            content(result)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func content(_ result: CategoryResult?) -> some View {
        if let result {
            switch result.status {
            case .permissionDenied:
                PermissionNotice(category: category)
            case .notPresent:
                Placeholder(symbol: "checkmark.circle", title: "Nothing here", message: "This Mac has none of these files.")
            case .ok where result.items.isEmpty:
                Placeholder(symbol: "checkmark.circle", title: "All clean", message: emptyMessage)
            case .ok:
                List(result.items) { item in
                    ItemRow(item: item)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        } else if model.phase == .scanning {
            VStack(spacing: 10) {
                ProgressView()
                Text(model.scanningCategory == category ? "Scanning…" : "Waiting to scan…")
                    .foregroundStyle(.secondary)
            }
        } else {
            Placeholder(symbol: "magnifyingglass", title: "Not scanned", message: "Run a scan to see what is here.")
        }
    }

    private var emptyMessage: String {
        switch category {
        case .oldDownloads: return "Nothing in Downloads has sat untouched for 90 days."
        case .largeFiles: return "No files over 100 MB in your personal folders."
        default: return "Nothing to remove."
        }
    }
}

private struct ItemRow: View {
    @EnvironmentObject private var model: AppModel
    let item: ScanItem

    var body: some View {
        HStack(spacing: 10) {
            CheckBox(state: model.isSelected(item) ? .on : .off, label: "Select \(item.name)") {
                model.toggle(item)
            }
            Image(nsImage: Finder.icon(for: item))
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(Finder.title(for: item))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(Finder.subtitle(for: item))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(ByteFormat.string(item.size))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Button {
                Finder.reveal(item)
            } label: {
                Image(systemName: "magnifyingglass.circle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Show in Finder")
            .accessibilityLabel("Show \(item.name) in Finder")
        }
        .padding(.vertical, 3)
        .contextMenu {
            Button("Show in Finder") { Finder.reveal(item) }
            Button(model.isSelected(item) ? "Deselect" : "Select") { model.toggle(item) }
        }
    }
}

private struct Placeholder: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.tertiary)
            Text(title).font(.title3.weight(.semibold))
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(30)
    }
}

private struct PermissionNotice: View {
    let category: CategoryID

    private var needsFullDiskAccess: Bool { category == .trash }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.shield")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
            Text("Dustpan is not allowed to look here")
                .font(.title3.weight(.semibold))
            Text(needsFullDiskAccess
                ? "macOS keeps the Trash private. To include it, turn on Dustpan under Privacy & Security → Full Disk Access, then scan again."
                : "Allow Dustpan to use this folder under Privacy & Security → Files and Folders, then scan again.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button("Open Privacy Settings") {
                Finder.openPrivacySettings(fullDiskAccess: needsFullDiskAccess)
            }
            .padding(.top, 4)
        }
        .padding(30)
    }
}

private struct CleaningView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            Text("Cleaning…").font(.title2.weight(.semibold))
            ProgressView(value: model.cleanProgress)
                .frame(width: 280)
            Text("\(Int(model.cleanProgress * 100))%")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(40)
    }
}

private struct FinishedView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let report = model.report ?? CleanReport()

        VStack(spacing: 14) {
            Image(systemName: report.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 60))
                .foregroundStyle(report.failures.isEmpty ? Color.green : Color.orange)

            Text(headline(report))
                .font(.largeTitle.weight(.semibold))
                .monospacedDigit()

            if report.trashedBytes > 0 {
                Text("\(ByteFormat.string(report.trashedBytes)) was moved to the Trash. Empty the Trash to get that space back.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if !report.failures.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(report.failures.count == 1
                        ? "1 item could not be removed"
                        : "\(report.failures.count) items could not be removed")
                        .font(.headline)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(report.failures, id: \.item.id) { failure in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(failure.item.name).lineLimit(1).truncationMode(.middle)
                                    Text(failure.reason)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                }
                .padding(12)
                .frame(maxWidth: 440)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
            }

            Button("Done", action: model.dismissReport)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 6)
        }
        .padding(40)
    }

    private func headline(_ report: CleanReport) -> String {
        if report.deletedBytes > 0 { return "\(ByteFormat.string(report.deletedBytes)) freed" }
        if report.trashedBytes > 0 { return "Moved to the Trash" }
        return report.failures.isEmpty ? "All done" : "Nothing was removed"
    }
}
