import Foundation

/// A folder or audio file listed by the web server.
struct RemoteEntry: Identifiable, Hashable {
    let url: URL
    let name: String
    let isFolder: Bool
    var id: URL { url }
}

/// A file or folder on the phone.
struct LocalEntry: Identifiable, Hashable {
    let url: URL
    let name: String
    let isFolder: Bool
    var id: URL { url }
}

/// One audio file that is part of the download.
struct PlannedFile: Identifiable {
    let url: URL
    let relativePath: String   // e.g. "Author/Series/Book/01 Chapter.mp3"
    let size: Int64?           // nil if the server did not say
    var alreadyHave: Bool      // already on the phone with the same size
    var id: URL { url }
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func describeNetworkError(_ error: Error) -> String {
    if let e = error as? URLError {
        switch e.code {
        case .notConnectedToInternet, .cannotConnectToHost, .timedOut, .networkConnectionLost, .cannotFindHost:
            return "Could not reach the server. Check that the phone is on the same Wi-Fi as the server, that the server is running, and that Local Network access is allowed for this app in Settings ▸ Privacy & Security ▸ Local Network."
        default:
            break
        }
    }
    return error.localizedDescription
}
