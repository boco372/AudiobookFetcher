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

    var body: some View {
        List {
            if let errorText {
                Text(errorText)
                    .font(.footnote)
                    .foregroundStyle(.red)
                Button("Try Again") { Task { await load(force: true) } }
            } else if loaded && entries.isEmpty {
                Text("No folders or audio files here.")
                    .foregroundStyle(.secondary)
            }
            ForEach(entries) { entry in
                row(entry)
            }
        }
        .overlay {
            if !loaded && errorText == nil { ProgressView() }
        }
        .navigationTitle(isRoot ? "Server" : dir.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Select Everything Here", systemImage: "checkmark.circle") {
                        transfer.selectAll(entries)
                    }
                    Button("Deselect Everything Here", systemImage: "circle") {
                        transfer.deselectAll(entries)
                    }
                } label: {
                    Image(systemName: "checklist")
                }
                .disabled(entries.isEmpty)
            }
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
                    Image(systemName: "music.note")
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
