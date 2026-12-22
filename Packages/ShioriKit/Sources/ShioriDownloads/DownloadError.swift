import Foundation

/// Errors thrown by the download manager, file store, and offline page source.
public enum DownloadError: Error, Sendable, Equatable, LocalizedError {
    case chapterNotFound(Int64)
    case emptyPageList
    case missingPage(Int)
    case invalidImageData(Int)
    case insufficientStorage(availableBytes: Int64, requiredBytes: Int64)
    case chapterInUseByReader(Int64)
    case manifestCorrupted(String)
    case networkUnavailable
    case cellularRestricted
    case cancelled
    case sourceFailure(code: String, message: String)

    public var errorCode: String {
        switch self {
        case .chapterNotFound: "chapter_not_found"
        case .emptyPageList: "empty_page_list"
        case .missingPage: "missing_page"
        case .invalidImageData: "invalid_image_data"
        case .insufficientStorage: "insufficient_storage"
        case .chapterInUseByReader: "chapter_in_use"
        case .manifestCorrupted: "manifest_corrupted"
        case .networkUnavailable: "network_unavailable"
        case .cellularRestricted: "cellular_restricted"
        case .cancelled: "cancelled"
        case .sourceFailure(let code, _): code
        }
    }

    public var errorDescription: String? {
        switch self {
        case .chapterNotFound(let id):
            return "Chapter \(id) was not found."
        case .emptyPageList:
            return "Source returned no pages for this chapter."
        case .missingPage(let index):
            return "Downloaded page \(index + 1) is missing from disk."
        case .invalidImageData(let index):
            return "Page \(index + 1) did not contain a valid image."
        case .insufficientStorage(let available, let required):
            let formatter = ByteCountFormatter()
            formatter.allowedUnits = [.useMB, .useGB]
            formatter.countStyle = .file
            return "Insufficient storage (\(formatter.string(fromByteCount: available)) free; \(formatter.string(fromByteCount: required)) reserved)."
        case .chapterInUseByReader:
            return "Close this chapter in the reader before deleting its downloaded files."
        case .manifestCorrupted(let detail):
            return "Downloaded chapter manifest is unreadable: \(detail)"
        case .networkUnavailable:
            return "No internet connection is available."
        case .cellularRestricted:
            return "Downloads are restricted to Wi-Fi."
        case .cancelled:
            return "Download was cancelled."
        case .sourceFailure(_, let message):
            return message
        }
    }
}
