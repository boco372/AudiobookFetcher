import SwiftUI

/// One folder on the server. Tick the circle to select an item (folders are
/// downloaded with everything inside); tap a folder's name to open it.
struct BrowseView: View {
    let dir: URL
    let client: ServerClient
    @Binding var path: [URL]
    let isRoot: Bool

    @EnvironmentObject var transfer: TransferModel

    @State private var entries: [RemoteEntry] = []
    @State private var loaded = false
    @State private var errorText: String?
    /// The file-type filter is remembered until you change it (shared with the main screen).
    @AppStorage(FileFilter.storageKey) private var filterRaw = FileFilter.all.rawValue

    private var filter: FileFilter { FileFilter(rawValue: filterRaw) ?? .all }

    /// Folders always show; files show if the filter allows their type.
    private var visibleEntries: [RemoteEntry] {
        entries.filter { $0.isFolder || filter.allows($0.url.pathExtension) }
    }

    var body: some View {
        List {
            if let errorText {
                Text(errorText)
                    .font(.footnote)
                    .foregroundStyle(.red)
                Button("Try Again") { Task { await load(force: true) } }
            } else if loaded && visibleEntries.isEmpty {
                Text(filter == .all ? "Nothing here." : "No folders or \(filter.title.lowercased()) files here.")
                    .foregroundStyle(.secondary)
            }
            ForEach(visibleEntries) { entry in
                row(entry)
            }
        }
        .overlay {
            if !loaded && errorText == nil { ProgressView() }
        }
        .navigationTitle(isRoot ? "Server" : dir.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Picker("Show", selection: $filterRaw) {
                        ForEach(FileFilter.allCases) { option in
                            Text(option.title).tag(option.rawValue)
                        }
                    }
                } label: {
                    Image(systemName: filter == .all
                          ? "line.3.horizontal.decrease.circle"
                          : "line.3.horizontal.decrease.circle.fill")
                }

                Menu {
                    Button("Select Everything Here", systemImage: "checkmark.circle") {
                        transfer.selectAll(visibleEntries)
                    }
                    Button("Deselect Everything Here", systemImage: "circle") {
                        transfer.deselectAll(visibleEntries)
                    }
                } label: {
                    Image(systemName: "checklist")
                }
                .disabled(visibleEntries.isEmpty)
            }
        }
        .onChange(of: filterRaw) {
            // A different filter changes what a folder download would include.
            transfer.invalidatePlan()
        }
        .safeAreaInset(edge: .bottom) { reviewBar }
        .task { await load(force: false) }
    }

    // MARK: Rows

    private func row(_ entry: RemoteEntry) -> some View {
        let covered = transfer.isCovered(entry)
        let selected = transfer.isSelected(entry)
        return HStack(spacing: 12) {
            Button {
                transfer.toggle(entry)
            } label: {
                Image(systemName: selected ? "checkmark.circle.fill" : (covered ? "checkmark.circle" : "circle"))
                    .font(.title2)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.borderless)
            .disabled(covered || transfer.phase == .downloading)

            if entry.isFolder {
                Button {
                    path.append(entry.url)
                } label: {
                    HStack {
                        Image(systemName: "folder.fill")
                        Text(entry.name)
                        Spacer()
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
                    Image(systemName: FileFilter.audio.allows(entry.url.pathExtension) ? "music.note" : "doc")
                    Text(entry.name)
                    Spacer()
                }
                .foregroundStyle(.primary)
            }
        }
    }

    @ViewBuilder
    private var reviewBar: some View {
        if !transfer.selected.isEmpty {
            Button {
                transfer.showingReview = true
            } label: {
                Label("Review \(transfer.selected.count) selected", systemImage: "arrow.down.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding()
            .background(.bar)
        }
    }

    // MARK: Loading

    private func load(force: Bool) async {
        if loaded && !force { return }
        errorText = nil
        loaded = false
        do {
            entries = try await client.list(dir)
            loaded = true
        } catch is CancellationError {
            // Left the screen before it finished; it loads again when you come back.
        } catch let error as URLError where error.code == .cancelled {
            // Same as above.
        } catch {
            errorText = describeNetworkError(error)
        }
    }
}
