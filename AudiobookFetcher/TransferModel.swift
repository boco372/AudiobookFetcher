import Combine
import Foundation
import UIKit

/// Holds what you have ticked on the server, works out the total size,
/// and downloads the files into the audiobook folder.
@MainActor
final class TransferModel: ObservableObject {
    enum Phase { case idle, planning, ready, downloading, finished }

    /// Space always kept free on the phone so it never runs completely full.
    static let reserveBytes: Int64 = 200_000_000

    @Published var showingReview = false
    @Published private(set) var selected: [URL: RemoteEntry] = [:]
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var files: [PlannedFile] = []
    @Published private(set) var unknownSizes = 0
    @Published private(set) var statusText = ""

    // Download progress
    @Published private(set) var bytesDone: Int64 = 0
    @Published private(set) var filesDone = 0
    @Published private(set) var currentFile = ""
    @Published private(set) var currentFraction = 0.0
    @Published private(set) var failures: [String] = []

    private var currentFileSize: Int64 = 0
    private var planTask: Task<Void, Never>?
    private var downloadTask: Task<Void, Never>?
    private let downloader = FileDownloader()

    // MARK: - Derived numbers

    var toDownload: [PlannedFile] { files.filter { !$0.alreadyHave } }
    var neededBytes: Int64 { toDownload.reduce(0) { $0 + ($1.size ?? 0) } }
    var alreadyHaveCount: Int { files.count - toDownload.count }

    /// How much more space must be freed before the download fits (0 = it fits).
    func shortfall(freeBytes: Int64) -> Int64 {
        max(0, neededBytes + Self.reserveBytes - freeBytes)
    }

    var progressFraction: Double {
        guard neededBytes > 0 else { return 0 }
        let partial = currentFraction * Double(currentFileSize)
        return min(1, (Double(bytesDone) + partial) / Double(neededBytes))
    }

    // MARK: - Selection

    func isSelected(_ entry: RemoteEntry) -> Bool {
        selected[entry.url] != nil
    }

    /// True when a ticked parent folder already includes this item.
    func isCovered(_ entry: RemoteEntry) -> Bool {
        let path = entry.url.path
        return selected.values.contains {
            $0.isFolder && $0.url.path != path && path.hasPrefix(ServerClient.directoryPath($0.url))
        }
    }

    func toggle(_ entry: RemoteEntry) {
        guard phase != .downloading, !isCovered(entry) else { return }
        if selected[entry.url] != nil {
            selected[entry.url] = nil
        } else {
            add(entry)
        }
        selectionChanged()
    }

    func selectAll(_ entries: [RemoteEntry]) {
        guard phase != .downloading else { return }
        for entry in entries where selected[entry.url] == nil && !isCovered(entry) {
            add(entry)
        }
        selectionChanged()
    }

    func deselectAll(_ entries: [RemoteEntry]) {
        guard phase != .downloading else { return }
        for entry in entries { selected[entry.url] = nil }
        selectionChanged()
    }

    private func add(_ entry: RemoteEntry) {
        if entry.isFolder {
            // Anything inside this folder is now included automatically.
            let prefix = ServerClient.directoryPath(entry.url)
            selected = selected.filter { !$0.key.path.hasPrefix(prefix) }
        }
        selected[entry.url] = entry
    }

    /// Throw away the size calculation, e.g. because the file-type filter changed.
    func invalidatePlan() {
        guard phase != .downloading else { return }
        selectionChanged()
    }

    private func selectionChanged() {
        planTask?.cancel()
        planTask = nil
        phase = .idle
        files = []
        unknownSizes = 0
        statusText = ""
        failures = []
    }

    /// Forget the selection and any plan, e.g. after finishing.
    func reset() {
        planTask?.cancel()
        downloadTask?.cancel()
        selected = [:]
        phase = .idle
        files = []
        unknownSizes = 0
        statusText = ""
        failures = []
        bytesDone = 0
        filesDone = 0
        currentFile = ""
        currentFraction = 0
        showingReview = false
    }

    // MARK: - Planning (find files, get sizes)

    func preparePlan(client: ServerClient, local: LocalStore) {
        guard phase == .idle, !selected.isEmpty else { return }
        phase = .planning
        statusText = "Looking through the selected folders…"
        planTask = Task { await buildPlan(client: client, local: local) }
    }

    func cancelPlanning() {
        planTask?.cancel()
    }

    private func buildPlan(client: ServerClient, local: LocalStore) async {
        do {
            // 1. Every matching file inside the ticked folders, plus the files you ticked yourself.
            let filter = FileFilter.current
            var urls: [URL] = []
            var seen = Set<URL>()
            for entry in selected.values.sorted(by: { $0.url.path < $1.url.path }) {
                statusText = "Looking through \(entry.name)…"
                let found: [URL]
                if entry.isFolder {
                    found = try await client.files(under: entry.url, filter: filter)
                } else {
                    found = [entry.url]
                }
                for url in found where seen.insert(url).inserted {
                    urls.append(url)
                }
            }
            guard !urls.isEmpty else {
                statusText = "No matching files were found in the selection."
                phase = .idle
                planTask = nil
                return
            }

            // 2. Ask the server for each file's size, a few at a time.
            var sizes: [URL: Int64] = [:]
            var next = 0
            var finished = 0
            let limit = 6
            await withTaskGroup(of: (URL, Int64?).self) { group in
                while next < min(limit, urls.count) {
                    let url = urls[next]
                    next += 1
                    group.addTask { (url, await client.size(of: url)) }
                }
                while let result = await group.next() {
                    if let size = result.1 { sizes[result.0] = size }
                    finished += 1
                    statusText = "Checking sizes… \(finished) of \(urls.count)"
                    if next < urls.count, !Task.isCancelled {
                        let url = urls[next]
                        next += 1
                        group.addTask { (url, await client.size(of: url)) }
                    }
                }
            }
            try Task.checkCancellation()

            // 3. Compare with what is already on the phone.
            let planned = urls.map { url -> PlannedFile in
                var file = PlannedFile(url: url,
                                       relativePath: client.relativePath(of: url),
                                       size: sizes[url],
                                       alreadyHave: false)
                file.alreadyHave = Self.hasLocalCopy(file, local: local)
                return file
            }
            files = planned.sorted {
                $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending
            }
            unknownSizes = urls.count - sizes.count
            statusText = ""
            phase = .ready
        } catch is CancellationError {
            statusText = ""
            phase = .idle
        } catch let error as URLError where error.code == .cancelled {
            statusText = ""
            phase = .idle
        } catch {
            statusText = describeNetworkError(error)
            phase = .idle
        }
        planTask = nil
    }

    private static func hasLocalCopy(_ file: PlannedFile, local: LocalStore) -> Bool {
        guard let destination = local.destination(for: file.relativePath),
              let attributes = try? FileManager.default.attributesOfItem(atPath: destination.path),
              let localSize = (attributes[.size] as? NSNumber)?.int64Value else { return false }
        if let remoteSize = file.size { return localSize == remoteSize }
        return true
    }

    /// Re-check which files are already on the phone, e.g. after deleting things.
    func recheckLocal(_ local: LocalStore) {
        guard phase == .ready || phase == .finished else { return }
        files = files.map { file in
            var copy = file
            copy.alreadyHave = Self.hasLocalCopy(file, local: local)
            return copy
        }
    }

    // MARK: - Downloading

    func startDownload(local: LocalStore) {
        guard phase == .ready, local.rootURL != nil else { return }
        local.refreshFreeSpace()
        if shortfall(freeBytes: local.freeBytes) > 0 {
            statusText = "There is not enough free space on the phone."
            return
        }
        let queue = toDownload
        guard !queue.isEmpty else { return }

        failures = []
        bytesDone = 0
        filesDone = 0
        currentFraction = 0
        statusText = ""
        phase = .downloading
        UIApplication.shared.isIdleTimerDisabled = true   // keep the screen awake while downloading
        downloadTask = Task { await runDownload(queue, local: local) }
    }

    func cancelDownload() {
        downloadTask?.cancel()
    }

    private func runDownload(_ queue: [PlannedFile], local: LocalStore) async {
        for file in queue {
            if Task.isCancelled { break }
            currentFile = file.relativePath
            currentFileSize = file.size ?? 0
            currentFraction = 0

            guard let destination = local.destination(for: file.relativePath) else {
                failures.append("\(file.relativePath): unsafe path, skipped")
                continue
            }
            do {
                try await downloader.download(from: file.url, to: destination) { [weak self] fraction in
                    Task { @MainActor [weak self] in self?.currentFraction = fraction }
                }
                bytesDone += file.size ?? 0
                filesDone += 1
            } catch is CancellationError {
                break
            } catch let error as URLError where error.code == .cancelled {
                break
            } catch {
                failures.append("\(file.relativePath): \(error.localizedDescription)")
            }
        }

        let wasCancelled = Task.isCancelled
        UIApplication.shared.isIdleTimerDisabled = false
        downloadTask = nil
        currentFile = ""
        currentFraction = 0
        // If something is left over (cancelled or failed), go back to "ready" so it can be retried.
        phase = (wasCancelled || !failures.isEmpty) ? .ready : .finished
        local.refreshFreeSpace()
        recheckLocal(local)
        let summary = "\(filesDone) downloaded, \(failures.count) failed."
        statusText = (wasCancelled ? "Cancelled. " : "Done. ") + summary
    }
}

// MARK: - Downloader

/// Downloads one file to a temporary place, then moves it into position,
/// so a half-finished download never shows up in your library.
actor FileDownloader {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        session = URLSession(configuration: config)
    }

    func download(from url: URL,
                  to destination: URL,
                  onProgress: @escaping @Sendable (Double) -> Void) async throws {
        let box = TaskBox()
        let session = self.session
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let task = session.downloadTask(with: url) { temp, response, error in
                    box.release()
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    guard let temp,
                          let http = response as? HTTPURLResponse,
                          (200..<300).contains(http.statusCode) else {
                        continuation.resume(throwing: URLError(.badServerResponse))
                        return
                    }
                    do {
                        let fm = FileManager.default
                        try fm.createDirectory(at: destination.deletingLastPathComponent(),
                                               withIntermediateDirectories: true)
                        if fm.fileExists(atPath: destination.path) {
                            try fm.removeItem(at: destination)
                        }
                        try fm.moveItem(at: temp, to: destination)
                        continuation.resume()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
                let observation = task.progress.observe(\.fractionCompleted) { progress, _ in
                    onProgress(progress.fractionCompleted)
                }
                box.set(task: task, observation: observation)
                task.resume()
            }
        } onCancel: {
            box.cancel()
        }
    }
}

/// Lets a cancelled Swift task stop the underlying network download.
nonisolated final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionTask?
    private var observation: NSKeyValueObservation?
    private var cancelled = false

    func set(task: URLSessionTask, observation: NSKeyValueObservation) {
        lock.lock()
        defer { lock.unlock() }
        self.task = task
        self.observation = observation
        if cancelled { task.cancel() }
    }

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        task?.cancel()
    }

    func release() {
        lock.lock()
        defer { lock.unlock() }
        observation?.invalidate()
        observation = nil
        task = nil
    }
}
