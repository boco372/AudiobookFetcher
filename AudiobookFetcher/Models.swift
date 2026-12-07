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

/// Which kinds of files to show and download. The choice is remembered until changed.
enum FileFilter: String, CaseIterable, Identifiable {
    case all, audio, video, documents, images, archives

    var id: String { rawValue }

    /// Where the picker stores the choice (UserDefaults, via @AppStorage).
    static let storageKey = "fileFilter"

    /// The filter currently chosen.
    static var current: FileFilter {
        FileFilter(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .all
    }

    var title: String {
        switch self {
        case .all: return "All Files"
        case .audio: return "Audio"
        case .video: return "Video"
        case .documents: return "Documents"
        case .images: return "Images"
        case .archives: return "Archives"
        }
    }

    private var extensions: Set<String> {
        switch self {
        case .all:
            return []
        case .audio:
            return ["mp3", "m4a", "m4b", "aac", "wav", "flac", "ogg", "opus", "aiff", "wma"]
        case .video:
            return ["mp4", "m4v", "mov", "mkv", "avi", "webm", "wmv"]
        case .documents:
            return ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "rtf", "md", "csv",
                    "epub", "pages", "numbers", "key"]
        case .images:
            return ["jpg", "jpeg", "png", "gif", "heic", "tiff", "bmp", "webp"]
        case .archives:
            return ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz"]
        }
    }

    func allows(_ fileExtension: String) -> Bool {
        self == .all || extensions.contains(fileExtension.lowercased())
    }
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
