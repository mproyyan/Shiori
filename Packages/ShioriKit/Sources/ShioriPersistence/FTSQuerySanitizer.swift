import Foundation

/// Converts raw user search input into a safe FTS5 prefix `MATCH` expression.
public enum FTSQuerySanitizer {
    public static func sanitize(_ rawQuery: String) -> String? {
        let cleanedScalars = rawQuery.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "_" {
                Character(scalar)
            } else {
                " "
            }
        }
        let tokens = String(cleanedScalars)
            .split(whereSeparator: { $0.isWhitespace })
            .map { "\"\($0)\"*" }

        guard !tokens.isEmpty else { return nil }
        return tokens.joined(separator: " ")
    }
}
