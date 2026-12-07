import Combine
import Foundation

/// Which items on the phone are marked for deletion, and how big they are.
@MainActor
final class CleanupModel: ObservableObject {
    @Published private(set) var selection: Set<URL> = []
    @Published private(set) var sizes: [URL: Int64] = [:]

    private let sizer = FileSizer()

    func isSelected(_ entry: LocalEntry) -> Bool {
        selection.contains(entry.url)
    }

    /// True when a parent folder is already marked, which covers this item too.
    func isCovered(_ entry: LocalEntry) -> Bool {
        let path = entry.url.path
        return selection.contains { $0.path != path && path.hasPrefix($0.path + "/") }
    }

    func toggle(_ entry: LocalEntry) {
        guard !isCovered(entry) else { return }
        if selection.contains(entry.url) {
            selection.remove(entry.url)
        } else {
            if entry.isFolder {
                let prefix = entry.url.path + "/"
                selection = selection.filter { !$0.path.hasPrefix(prefix) }
            }
            selection.insert(entry.url)
        }
    }

    func selectAll(_ entries: [LocalEntry]) {
        for entry in entries where !selection.contains(entry.url) && !isCovered(entry) {
            if entry.isFolder {
                let prefix = entry.url.path + "/"
                selection = selection.filter { !$0.path.hasPrefix(prefix) }
            }
            selection.insert(entry.url)
        }
    }

    func deselectAll(_ entries: [LocalEntry]) {
        for entry in entries { selection.remove(entry.url) }
    }

    func loadSize(of url: URL) async {
        if sizes[url] != nil { return }
        let size = await sizer.size(of: url)
        sizes[url] = size
    }

    var selectedBytes: Int64 {
        selection.reduce(0) { $0 + (sizes[$1] ?? 0) }
    }

    var selectedSizesKnown: Bool {
        selection.allSatisfy { sizes[$0] != nil }
    }

    /// Deletes everything marked. Returns a message for each item that could not be deleted.
    func deleteSelection() -> [String] {
        var errors: [String] = []
        for url in selection {
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        selection = []
        sizes = [:]
        return errors
    }
}
