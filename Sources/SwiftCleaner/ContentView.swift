import AppKit
import CleanerCore
import QuickLook
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmingClean = false

    private var showsActionBar: Bool {
        model.phase == .scanning || model.phase == .results
    }

    var body: some View {
        ZStack {
            BlueBackdrop()

            HStack(spacing: 14) {
                Sidebar()
                    .frame(width: 284)
                VStack(spacing: 14) {
                    detail
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .glassPanel(cornerRadius: 22)
                    if showsActionBar {
                        ActionBar(confirmingClean: $confirmingClean)
                            .glassPanel(cornerRadius: 22)
                    }
                }
            }
            .padding([.horizontal, .bottom], 14)
            .padding(.top, 4)
        }
        .frame(minWidth: 960, minHeight: 620)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .preferredColorScheme(.light)
        .quickLookPreview($model.previewURL)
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
        .alert(
            "That will not fit",
            isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.notice ?? "")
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
            BusyView()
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
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
                    .accessibilityHidden(true)
                Text("Swift")
                    .font(.title2.weight(.bold))
            }
            .padding(.leading, 2)

            StorageCard(disk: model.disk)

            VStack(spacing: 3) {
                ForEach(CategoryID.allCases) { category in
                    CategoryRow(category: category)
                }
            }

            Spacer(minLength: 0)

            scanButton
        }
        .padding(14)
        .frame(maxHeight: .infinity)
        .glassPanel(cornerRadius: 22)
    }

    @ViewBuilder
    private var scanButton: some View {
        switch model.phase {
        case .scanning:
            Button(action: model.stopScan) {
                Label("Stop Scanning", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .glassButton()
            .controlSize(.large)
        case .welcome:
            EmptyView()
        default:
            Button(action: model.scan) {
                Label("Scan Again", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
            }
            .glassButton()
            .controlSize(.large)
            .disabled(model.phase == .cleaning)
        }
    }
}

private struct StorageCard: View {
    let disk: DiskUsage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("STORAGE")
                .font(.caption2.weight(.semibold))
                .kerning(0.6)
                .foregroundStyle(Theme.secondaryText)
            if let disk {
                Text("\(ByteFormat.string(disk.available)) free")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                GlassBar(fraction: disk.fractionUsed, warning: disk.fractionUsed > 0.9)
                Text("\(ByteFormat.string(disk.used)) used of \(ByteFormat.string(disk.total))")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .monospacedDigit()
            } else {
                Text("Unavailable")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.9), lineWidth: 0.75)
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
        let isEmpty = result?.items.isEmpty ?? true

        HStack(spacing: 8) {
            CheckBox(state: model.checkState(of: category), label: "Select all \(info.title)") {
                model.toggle(category)
            }
            .disabled(isEmpty || model.phase == .cleaning)
            .opacity(isEmpty ? 0.4 : 1)

            SymbolTile(symbol: info.symbol, size: 26)

            Text(info.title)
                .lineLimit(1)

            Spacer(minLength: 4)

            trailing(result)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(isFocused ? 0.80 : 0))
                .shadow(color: Theme.ink.opacity(isFocused ? 0.10 : 0), radius: 6, y: 2)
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
                    .foregroundStyle(Theme.secondaryText)
                    .help("macOS did not allow Swift to look here")
            case .notPresent:
                Text("—").foregroundStyle(Theme.tertiaryText)
            case .ok:
                Text(result.items.isEmpty ? "None" : ByteFormat.string(result.totalSize))
                    .font(.callout)
                    .foregroundStyle(Theme.secondaryText)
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
        let selected = Cleaner.plan(model.selectedItems)
        let bytes = selected.reduce(0) { $0 + $1.size }
        let movable = model.movableSelection

        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(selected.isEmpty ? "Nothing selected" : "\(ByteFormat.string(bytes)) selected")
                    .font(.headline)
                    .monospacedDigit()
                Text(caption(count: selected.count))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()

            Button {
                model.showingMoveOptions = true
            } label: {
                Label("Move to…", systemImage: "externaldrive")
            }
            .glassButton()
            .controlSize(.large)
            .disabled(movable.isEmpty || model.phase != .results)
            .help("Copy the ticked photos, videos and files to a drive or cloud folder, then put the originals in the Trash")
            .popover(isPresented: $model.showingMoveOptions, arrowEdge: .top) {
                MoveOptions(model: model, items: movable)
            }

            Button {
                confirmingClean = true
            } label: {
                Text("Clean").frame(minWidth: 90)
            }
            .glassButton(prominent: true)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(selected.isEmpty || model.phase != .results)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func caption(count: Int) -> String {
        if model.phase == .scanning { return "Scanning… you can review results as they arrive." }
        if count == 0 { return "Tick the things you want to remove or move." }
        return count == 1 ? "1 item" : "\(count) items"
    }
}

/// The list of places the ticked files can go.
private struct MoveOptions: View {
    @ObservedObject var model: AppModel
    let items: [ScanItem]

    var body: some View {
        let bytes = items.reduce(0) { $0 + $1.size }

        VStack(alignment: .leading, spacing: 4) {
            Text("Move \(items.count == 1 ? "1 item" : "\(items.count) items") · \(ByteFormat.string(bytes))")
                .font(.headline)
                .padding(.horizontal, 8)
                .padding(.bottom, 4)

            ForEach(model.suggestedDestinations()) { destination in
                MoveOptionRow(symbol: destination.symbol, title: destination.name) {
                    model.chooseDestinationAndMove(startingAt: destination.url)
                }
            }
            MoveOptionRow(symbol: "folder", title: "Choose Folder…") {
                model.chooseDestinationAndMove()
            }

            Text("Each file is copied and checked first. Only then does the original go to the Trash.")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
                .padding(.top, 6)
        }
        .padding(12)
        .frame(width: 290)
        .foregroundStyle(Theme.ink)
        .background(Color(red: 0.93, green: 0.96, blue: 1.0))
        .preferredColorScheme(.light)
    }
}

private struct MoveOptionRow: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                SymbolTile(symbol: symbol, size: 26)
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(isHovered ? 0.95 : 0.55))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Detail panes

private struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "sparkles")
                .font(.system(size: 46, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 104, height: 104)
                .glassPanel(cornerRadius: 52)

            Text("See what is taking up space")
                .font(.largeTitle.weight(.semibold))

            Text("Swift looks for app caches, logs, old downloads, large files, photos and videos.\nNothing is removed until you choose Clean or Move.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondaryText)

            Button(action: model.scan) {
                Text("Scan My Mac").frame(minWidth: 140)
            }
            .glassButton(prominent: true)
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
                SymbolTile(symbol: info.symbol, size: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title).font(.title2.weight(.semibold))
                    Text(info.summary)
                        .font(.callout)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if let result, !result.items.isEmpty {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(ByteFormat.string(result.totalSize))
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                        Button(model.visibleCheckState(in: category) == .on ? "Deselect All" : "Select All") {
                            model.toggleVisible(in: category)
                        }
                        .buttonStyle(.plain)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Theme.accent)
                    }
                }
            }
            .padding(18)

            if category == .media, let result, !result.items.isEmpty {
                MediaFilterBar()
                    .padding(.horizontal, 18)
                    .padding(.bottom, 12)
            }

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)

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
                let visible = model.visibleItems(in: category)
                if visible.isEmpty {
                    Placeholder(
                        symbol: "line.3.horizontal.decrease.circle",
                        title: "Nothing matches",
                        message: filterEmptyMessage)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(visible) { item in
                                ItemRow(item: item)
                            }
                        }
                        .padding(10)
                    }
                }
            }
        } else if model.phase == .scanning {
            VStack(spacing: 10) {
                ProgressView()
                Text(model.scanningCategory == category ? "Scanning…" : "Waiting to scan…")
                    .foregroundStyle(Theme.secondaryText)
            }
        } else {
            Placeholder(symbol: "magnifyingglass", title: "Not scanned", message: "Run a scan to see what is here.")
        }
    }

    private var emptyMessage: String {
        switch category {
        case .oldDownloads: return "Nothing in Downloads has sat untouched for 90 days."
        case .largeFiles: return "No files over 100 MB in your personal folders."
        case .media: return "No photos or videos found in your personal folders."
        default: return "Nothing to remove."
        }
    }

    private var filterEmptyMessage: String {
        model.mediaFilter == .project
            ? "No photo or video has “\(MediaFilter.projectName)” in its name or folder."
            : "Try a different filter."
    }
}

/// All / Videos / Photos / Chase.
private struct MediaFilterBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(MediaFilter.allCases) { filter in
                let isOn = model.mediaFilter == filter
                Button {
                    model.mediaFilter = filter
                } label: {
                    HStack(spacing: 5) {
                        Text(filter.title)
                        Text("\(model.count(filter))")
                            .foregroundStyle(isOn ? Color.white.opacity(0.85) : Theme.tertiaryText)
                            .monospacedDigit()
                    }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(isOn ? Color.white : Theme.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.65))))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(isOn ? 0.35 : 0.95), lineWidth: 0.75))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(filter.title), \(model.count(filter)) items")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            Spacer()
        }
    }
}

private struct ItemRow: View {
    @EnvironmentObject private var model: AppModel
    let item: ScanItem
    @State private var isHovered = false

    private var isMedia: Bool { item.mediaKind != nil }

    var body: some View {
        HStack(spacing: 10) {
            CheckBox(state: model.isSelected(item) ? .on : .off, label: "Select \(item.name)") {
                model.toggle(item)
            }
            Thumbnail(item: item, size: isMedia ? 44 : 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(Finder.title(for: item))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let project = item.project {
                        Tag(text: project, strong: true)
                    }
                    if let kind = item.mediaKind {
                        Tag(text: kind == .video ? "Video" : "Photo")
                    }
                }
                Text(Finder.subtitle(for: item))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(ByteFormat.string(item.size))
                .foregroundStyle(Theme.secondaryText)
                .monospacedDigit()
            Button {
                model.preview(item)
            } label: {
                Label("Preview", systemImage: "eye")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.85)))
                    .overlay(Capsule().strokeBorder(Color.white, lineWidth: 0.75))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("See what this file is")
            .accessibilityLabel("Preview \(item.name)")
            Button {
                Finder.reveal(item)
            } label: {
                Image(systemName: "folder")
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Show in Finder")
            .accessibilityLabel("Show \(item.name) in Finder")
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(isHovered ? 0.80 : 0.45))
        )
        .onHover { isHovered = $0 }
        // Rows can be dragged out, for example onto an upload page in a browser.
        .onDrag { NSItemProvider(object: item.url as NSURL) }
        .contextMenu {
            Button("Preview") { model.preview(item) }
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
                .foregroundStyle(Theme.tertiaryText)
            Text(title).font(.title3.weight(.semibold))
            Text(message)
                .foregroundStyle(Theme.secondaryText)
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
                .foregroundStyle(Theme.secondaryText)
            Text("Swift is not allowed to look here")
                .font(.title3.weight(.semibold))
            Text(needsFullDiskAccess
                ? "macOS keeps the Trash private. To include it, turn on Swift under Privacy & Security → Full Disk Access, then scan again."
                : "Allow Swift to use this folder under Privacy & Security → Files and Folders, then scan again.")
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button("Open Privacy Settings") {
                Finder.openPrivacySettings(fullDiskAccess: needsFullDiskAccess)
            }
            .glassButton()
            .padding(.top, 4)
        }
        .padding(30)
    }
}

private struct BusyView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            Text(model.busyTitle).font(.title2.weight(.semibold))
            GlassBar(fraction: model.cleanProgress)
                .frame(width: 280)
            Text("\(Int(model.cleanProgress * 100))%")
                .foregroundStyle(Theme.secondaryText)
                .monospacedDigit()
        }
        .padding(40)
    }
}

private struct FinishedView: View {
    @EnvironmentObject private var model: AppModel

    private struct Summary {
        var headline = "All done"
        var note: String?
        var failures: [CleanFailure] = []
    }

    private var summary: Summary {
        switch model.outcome {
        case .cleaned(let report):
            var summary = Summary(failures: report.failures)
            if report.deletedBytes > 0 {
                summary.headline = "\(ByteFormat.string(report.deletedBytes)) freed"
            } else if report.trashedBytes > 0 {
                summary.headline = "Moved to the Trash"
            } else if !report.failures.isEmpty {
                summary.headline = "Nothing was removed"
            }
            if report.trashedBytes > 0 {
                summary.note = "\(ByteFormat.string(report.trashedBytes)) was moved to the Trash. Empty the Trash to get that space back."
            }
            return summary
        case .moved(let report, let destination):
            var summary = Summary(failures: report.failures)
            if report.movedBytes > 0 {
                summary.headline = "\(ByteFormat.string(report.movedBytes)) moved to \(destination)"
                summary.note = "Each copy was checked. The originals are in the Trash; empty it to get the space back."
            } else {
                summary.headline = "Nothing was moved"
            }
            return summary
        case nil:
            return Summary()
        }
    }

    var body: some View {
        let summary = summary

        VStack(spacing: 14) {
            Image(systemName: summary.failures.isEmpty ? "checkmark" : "exclamationmark")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(summary.failures.isEmpty ? Theme.accent : Color.orange)
                .frame(width: 92, height: 92)
                .glassPanel(cornerRadius: 46)

            Text(summary.headline)
                .font(.largeTitle.weight(.semibold))
                .monospacedDigit()
                .multilineTextAlignment(.center)

            if let note = summary.note {
                Text(note)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
            }

            if !summary.failures.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(summary.failures.count == 1
                        ? "1 item was left where it is"
                        : "\(summary.failures.count) items were left where they are")
                        .font(.headline)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(summary.failures, id: \.item.id) { failure in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(failure.item.name).lineLimit(1).truncationMode(.middle)
                                    Text(failure.reason)
                                        .font(.caption)
                                        .foregroundStyle(Theme.secondaryText)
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
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.55))
                )
            }

            Button(action: model.dismissReport) {
                Text("Done").frame(minWidth: 90)
            }
            .glassButton(prominent: true)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .padding(.top, 6)
        }
        .padding(40)
    }
}
