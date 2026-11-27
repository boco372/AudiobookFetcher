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

    var body: some View {
        List {
            if let errorText {
                Text(errorText).font(.footnote).foregroundStyle(.red)
            }
            if entries.isEmpty {
                Text("This folder is empty.").foregroundStyle(.secondary)
            }
            ForEach(entries) { entry in
                row(entry)
            }
        }
        .refreshable { local.refreshFreeSpace() }
        .navigationTitle(isRoot ? "On This Phone" : dir.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { onClose() }
            }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .confirmationDialog("Delete \(cleanup.selection.count) selected items?",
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

    private var summary: String {
        let free = "Free now: \(formatBytes(local.freeBytes)). "
        let short = transfer.shortfall(freeBytes: local.freeBytes)
        if short == 0 { return free + "There is enough space for the download." }
        let missing = formatBytes(short)
        if cleanup.selection.isEmpty { return free + "Free up at least \(missing) more." }
        guard cleanup.selectedSizesKnown else { return free + "Calculating sizes…" }
        let selectedBytes = cleanup.selectedBytes
        if selectedBytes >= short {
            return free + "Selected \(formatBytes(selectedBytes)), enough once deleted."
        }
        return free + "Selected \(formatBytes(selectedBytes)), still need \(formatBytes(short - selectedBytes)) more."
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
                    Label("Delete \(cleanup.selection.count) Selected", systemImage: "trash")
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
