import Foundation

/// Formats `DecodingError` instances into readable dot/bracket field paths for extension diagnostics.
enum DecodingErrorFormatter {
    static func describe(_ error: Error) -> String {
        guard let decodingError = error as? DecodingError else {
            return error.localizedDescription
        }

        switch decodingError {
        case .keyNotFound(let key, let context):
            let path = formatPath(context.codingPath + [key])
            return "\(path): keyNotFound (\(context.debugDescription))"
        case .valueNotFound(let type, let context):
            let path = formatPath(context.codingPath)
            return "\(path): valueNotFound(\(type)) (\(context.debugDescription))"
        case .typeMismatch(let type, let context):
            let path = formatPath(context.codingPath)
            return "\(path): typeMismatch(\(type)) (\(context.debugDescription))"
        case .dataCorrupted(let context):
            let path = formatPath(context.codingPath)
            return "\(path): dataCorrupted (\(context.debugDescription))"
        @unknown default:
            return decodingError.localizedDescription
        }
    }

    private static func formatPath(_ codingPath: [any CodingKey]) -> String {
        guard !codingPath.isEmpty else { return "<root>" }
        var result = ""
        for key in codingPath {
            if let index = key.intValue {
                result += "[\(index)]"
            } else if result.isEmpty {
                result += key.stringValue
            } else {
                result += ".\(key.stringValue)"
            }
        }
        return result
    }
}
