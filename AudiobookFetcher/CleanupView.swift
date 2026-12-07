import SwiftUI

/// Browse the audiobook folder on the phone and choose items to delete
/// so the download will fit.
struct CleanupView: View {
    @EnvironmentObject var local: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var path: [URL] = []

    var body: some View {
        NavigationStack(path: $path) {
            if let root = local.rootURL {
                LocalBrowseView(dir: root, path: $path, isRoot: true, onClose: { dismiss() })
                    .navigationDestination(for: URL.self) { url in
                        LocalBrowseView(dir: url, path: $path, isRoot: false, onClose: { dismiss() })
                    }
            } else {
                ContentUnavailableView("No folder chosen", systemImage: "folder.badge.questionmark")
            }
        }
    }
}

struct LocalBrowseView: View {
    let dir: URL
    @Binding var path: [URL]
    let isRoot: Bool
    let onClose: () -> Void

    @EnvironmentObject var local: LocalStore
    @EnvironmentObject var cleanup: CleanupModel
    @EnvironmentObject var transfer: TransferModel

    @State private var entries: [LocalEntry] = []
    @State private var confirming = false
    @State private var errorText: String?
    @AppStorage("sortBySize") private var sortBySize = false

    /// Name order, or biggest first when "Largest First" is switched on.
    private var sortedEntries: [LocalEntry] {
        guard sortBySize else { return entries }
        return entries.sorted { a, b in
            (cleanup.sizes[a.url] ?? -1) > (cleanup.sizes[b.url] ?? -1)
        }
    }

    var body: some View {
        List {
            if let errorText {
                Text(errorText).font(.footnote).foregroundStyle(.red)
            }
            if entries.isEmpty {
                Text("This folder is empty.").foregroundStyle(.secondary)
            }
            ForEach(sortedEntries) { entry in
                row(entry)
            }
        }
        .refreshable { local.refreshFreeSpace() }
        .navigationTitle(isRoot ? "On This Phone" : dir.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Toggle("Largest First", isOn: $sortBySize)
                    Button("Select Everything Here", systemImage: "checkmark.circle") {
                        cleanup.selectAll(entries)
                    }
                    Button("Deselect Everything Here", systemImage: "circle") {
                        cleanup.deselectAll(entries)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                Button("Done") { onClose() }
            }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .confirmationDialog(deleteTitle,
                            isPresented: $confirming,
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { performDelete() }
        } message: {
            Text("They are permanently removed from this phone.")
        }
        .task {
            entries = local.list(dir)
            for entry in entries {
                await cleanup.loadSize(of: entry.url)
            }
        }
    }

    // MARK: Rows

    private func row(_ entry: LocalEntry) -> some View {
        let covered = cleanup.isCovered(entry)
        let selected = cleanup.isSelected(entry)
        return HStack(spacing: 12) {
            Button {
                cleanup.toggle(entry)
            } label: {
                Image(systemName: selected ? "checkmark.circle.fill" : (covered ? "checkmark.circle" : "circle"))
                    .font(.title2)
                    .foregroundStyle(selected ? Color.red : Color.secondary)
            }
            .buttonStyle(.borderless)
            .disabled(covered)

            if entry.isFolder {
                Button {
                    path.append(entry.url)
                } label: {
                    HStack {
                        Image(systemName: "folder.fill")
                        Text(entry.name)
                        Spacer()
                        sizeLabel(entry)
                        Image(systemName: "chevron.right")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.primary)
            } else {
                HStack {
                    Image(systemName: "doc")
                    Text(entry.name)
                    Spacer()
                    sizeLabel(entry)
                }
                .foregroundStyle(.primary)
            }
        }
    }

    @ViewBuilder
    private func sizeLabel(_ entry: LocalEntry) -> some View {
        if let size = cleanup.sizes[entry.url] {
            Text(formatBytes(size))
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            ProgressView().controlSize(.small)
        }
    }

    // MARK: Bottom bar

    private var deleteTitle: String {
        let count = cleanup.selection.count
        let noun = count == 1 ? "item" : "items"
        guard cleanup.selectedSizesKnown else { return "Delete \(count) \(noun)?" }
        return "Delete \(count) \(noun) (\(formatBytes(cleanup.selectedBytes)))?"
    }

    private var summary: String {
        // Line 1: free space, size of this folder, size of what is selected.
        var parts = ["Free now: \(formatBytes(local.freeBytes))"]
        if !entries.isEmpty, entries.allSatisfy({ cleanup.sizes[$0.url] != nil }) {
            let total = entries.reduce(Int64(0)) { $0 + (cleanup.sizes[$1.url] ?? 0) }
            parts.append("This folder: \(formatBytes(total))")
        }
        if !cleanup.selection.isEmpty {
            if cleanup.selectedSizesKnown {
                parts.append("Selected: \(formatBytes(cleanup.selectedBytes))")
            } else {
                parts.append("Calculating sizes…")
            }
        }
        var text = parts.joined(separator: " · ")

        // Line 2: only when a download is waiting for more space.
        let short = transfer.shortfall(freeBytes: local.freeBytes)
        if transfer.neededBytes > 0, short > 0 {
            let missing = formatBytes(short)
            if cleanup.selection.isEmpty {
                text += "\nTo fit the download, free up at least \(missing) more."
            } else if cleanup.selectedSizesKnown {
                let selectedBytes = cleanup.selectedBytes
                if selectedBytes >= short {
                    text += "\nEnough once deleted for the download to fit."
                } else {
                    text += "\nStill need \(formatBytes(short - selectedBytes)) more for the download."
                }
            }
        } else if transfer.neededBytes > 0 {
            text += "\nThere is enough space for the download."
        }
        return text
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            Text(summary)
                .font(.footnote)
                .multilineTextAlignment(.center)
            if !cleanup.selection.isEmpty {
                Button(role: .destructive) {
                    confirming = true
                } label: {
                    Label(cleanup.selectedSizesKnown
                          ? "Delete \(cleanup.selection.count) Selected (\(formatBytes(cleanup.selectedBytes)))"
                          : "Delete \(cleanup.selection.count) Selected",
                          systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
            }
        }
        .padding()
        .background(.bar)
    }

    // MARK: Deleting

    private func performDelete() {
        let errors = cleanup.deleteSelection()
        local.refreshFreeSpace()
        transfer.recheckLocal(local)
        errorText = errors.isEmpty ? nil : errors.joined(separator: "\n")
        // iOS can take a moment to report the freed space, so look again shortly.
        Task {
            try? await Task.sleep(for: .seconds(1))
            local.refreshFreeSpace()
        }
        if FileManager.default.fileExists(atPath: dir.path) {
            entries = local.list(dir)
            Task {
                for entry in entries {
                    await cleanup.loadSize(of: entry.url)
                }
            }
        } else {
            path = []   // this folder itself was deleted
        }
    }
}
