import Combine
import Foundation

/// The download folder on the phone (for audiobooks, the same folder the player app uses).
/// Remembers it with a security-scoped bookmark, reports free space and lists contents.
@MainActor
final class LocalStore: ObservableObject {
    @Published private(set) var rootURL: URL?
    @Published private(set) var freeBytes: Int64 = 0
    @Published var errorMessage: String?

    private let bookmarkKey = "rootFolderBookmark"

    init() {
        restoreRoot()
    }

    // MARK: Choosing the folder

    func setRoot(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() else {
            errorMessage = "iOS did not give this app access to that folder."
            return
        }
        saveBookmark(for: url)
        rootURL?.stopAccessingSecurityScopedResource()
        rootURL = url
        refreshFreeSpace()
    }

    private func saveBookmark(for url: URL) {
        do {
            let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: bookmarkKey)
        } catch {
            errorMessage = "Could not remember the folder: \(error.localizedDescription)"
        }
    }

    private func restoreRoot() {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else {
            errorMessage = "Could not reopen your download folder. Please choose it again."
            return
        }
        if stale { saveBookmark(for: url) }
        rootURL = url
        refreshFreeSpace()
    }

    // MARK: Free space

    func refreshFreeSpace() {
        let target = rootURL ?? URL(fileURLWithPath: NSHomeDirectory())
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        guard let values = try? target.resourceValues(forKeys: keys) else { return }
        if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
            freeBytes = important
        } else if let available = values.volumeAvailableCapacity {
            freeBytes = Int64(available)
        }
    }

    // MARK: Paths and listing

    /// Where a downloaded file goes, e.g. root/Author/Book/01.mp3. Nil for unsafe paths.
    func destination(for relativePath: String) -> URL? {
        guard let root = rootURL else { return nil }
        let parts = relativePath.split(separator: "/").map(String.init)
        guard !parts.isEmpty, !parts.contains(".."), !parts.contains(".") else { return nil }
        var url = root
        for part in parts { url.appendPathComponent(part) }
        return url
    }

    /// Everything directly inside `dir`, folders first.
    func list(_ dir: URL) -> [LocalEntry] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        let entries = items.map { url -> LocalEntry in
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            return LocalEntry(url: url, name: url.lastPathComponent, isFolder: isDir)
        }
        return entries.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

/// Adds up file sizes on a background thread (folders are measured recursively).
actor FileSizer {
    func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue { return fileSize(url) }

        var total: Int64 = 0
        guard let enumerator = fm.enumerator(at: url,
                                             includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                                             options: []) else { return 0 }
        while let item = enumerator.nextObject() as? URL {
            total += fileSize(item)
        }
        return total
    }

    private func fileSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values?.isRegularFile == true, let size = values?.fileSize else { return 0 }
        return Int64(size)
    }
}
