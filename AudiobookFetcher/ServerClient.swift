import Foundation

/// Reads a web server's directory listing ("Index of /...") and asks for file sizes.
struct ServerClient {
    /// The server folder that holds the Author folders (always ends with "/").
    let root: URL
    private let session: URLSession

    static let audioExtensions: Set<String> = ["mp3", "m4a", "m4b"]
    private static let maxDepth = 8
    private static let hrefPattern = #"href\s*=\s*["']([^"']+)["']"#

    /// One shared connection setup, so building a ServerClient is cheap.
    private static let sharedSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        return URLSession(configuration: config)
    }()

    init?(address: String) {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        if !text.hasSuffix("/") { text += "/" }
        guard let url = URL(string: text), url.host != nil else { return nil }
        root = url
        session = Self.sharedSession
    }

    static func directoryPath(_ url: URL) -> String {
        var p = url.path
        if !p.hasSuffix("/") { p += "/" }
        return p
    }

    /// Path of a file below the server root, e.g. "Author/Book/01.mp3".
    func relativePath(of url: URL) -> String {
        String(url.path.dropFirst(Self.directoryPath(root).count))
    }

    // MARK: Listing

    /// The folders and audio files directly inside `dir`.
    func list(_ dir: URL) async throws -> [RemoteEntry] {
        let (data, response) = try await session.data(from: dir)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse, userInfo: [
                NSLocalizedDescriptionKey: "The server replied \(http.statusCode) for \(dir.absoluteString)"
            ])
        }
        let html = String(decoding: data, as: UTF8.self)
        let ns = html as NSString
        let regex = try NSRegularExpression(pattern: Self.hrefPattern, options: [.caseInsensitive])
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        let dirPath = Self.directoryPath(dir)

        var seen = Set<URL>()
        var entries: [RemoteEntry] = []
        for match in matches {
            let href = ns.substring(with: match.range(at: 1))
            guard let link = URL(string: href, relativeTo: dir)?.absoluteURL else { continue }
            // Same server only; ignore sort links (?C=N;O=D) and anchors.
            guard link.scheme == dir.scheme, link.host == dir.host, link.port == dir.port else { continue }
            guard link.query == nil, link.fragment == nil else { continue }
            guard seen.insert(link).inserted else { continue }

            let isFolder = link.hasDirectoryPath
            let linkPath = isFolder ? Self.directoryPath(link) : link.path
            // Only direct children, never the parent folder.
            guard linkPath.hasPrefix(dirPath), linkPath != dirPath else { continue }
            let remainder = linkPath.dropFirst(dirPath.count).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !remainder.isEmpty, !remainder.contains("/") else { continue }
            if !isFolder && !Self.audioExtensions.contains(link.pathExtension.lowercased()) { continue }

            entries.append(RemoteEntry(url: link, name: remainder, isFolder: isFolder))
        }
        return entries.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Every audio file anywhere below `dir`.
    func audioFiles(under dir: URL, depth: Int = 0) async throws -> [URL] {
        try Task.checkCancellation()
        guard depth <= Self.maxDepth else { return [] }
        var result: [URL] = []
        for entry in try await list(dir) {
            if entry.isFolder {
                result += try await audioFiles(under: entry.url, depth: depth + 1)
            } else {
                result.append(entry.url)
            }
        }
        return result
    }

    // MARK: Sizes

    /// File size in bytes from a HEAD request, or nil if the server doesn't say.
    func size(of file: URL) async -> Int64? {
        var request = URLRequest(url: file)
        request.httpMethod = "HEAD"
        guard let result = try? await session.data(for: request),
              let http = result.1 as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        let length = http.expectedContentLength
        return length >= 0 ? length : nil
    }
}
