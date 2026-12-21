import Foundation
import ShioriCore
import ShioriJSRuntime

/// Builds sanitized Markdown diagnostic reports for extension bug reports.
public enum DiagnosticReportBuilder {
    public static func buildReport(
        appVersion: String,
        osVersion: String,
        extensionInfo: InstalledExtension,
        repoName: String?,
        lastError: String?,
        runtimeLogs: [ExtensionLogEntry],
        persistedLogs: [PersistedExtensionLog],
        redactedSearchTerms: [String] = []
    ) -> String {
        var lines: [String] = [
            "App: Shiori \(appVersion) (\(osVersion))",
            "Extension: \(extensionInfo.id) v\(extensionInfo.versionName) (code \(extensionInfo.versionCode), api \(extensionInfo.apiVersion))",
            "Repo: \(repoName ?? "Local / Unmanaged")",
            "Enabled: \(extensionInfo.isEnabled ? "yes" : "no")"
        ]

        if let lastError, !lastError.isEmpty {
            lines.append("Last Error: \(redact(lastError, searchTerms: redactedSearchTerms))")
        }

        lines.append("Recent Logs (redacted):")

        let combinedLogs = formatLogs(runtimeLogs: runtimeLogs, persistedLogs: persistedLogs)
        if combinedLogs.isEmpty {
            lines.append("- (no logs recorded)")
        } else {
            for entry in combinedLogs.suffix(50) {
                lines.append("- \(redact(entry, searchTerms: redactedSearchTerms))")
            }
        }

        return lines.joined(separator: "\n")
    }

    public static func redact(_ input: String, searchTerms: [String] = []) -> String {
        var output = input

        // Redact sensitive HTTP header values (Cookie, Set-Cookie, Authorization, X-Api-Key).
        output = replaceRegex(
            in: output,
            pattern: #"(?i)\b(cookie|set-cookie|authorization|x-api-key)\s*:\s*[^\r\n]+"#,
            template: "$1: [REDACTED]"
        )

        // Redact sensitive query parameter values.
        output = replaceRegex(
            in: output,
            pattern: #"(?i)([?&])(token|key|sig|auth|apikey|api_key|access_token|session|password|secret)=([^&\s"']+)"#,
            template: "$1$2=[REDACTED]"
        )

        // Redact explicit user search terms if provided.
        for term in searchTerms {
            let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            output = output.replacingOccurrences(of: trimmed, with: "[REDACTED]", options: .caseInsensitive)
        }

        return output
    }

    private static func formatLogs(
        runtimeLogs: [ExtensionLogEntry],
        persistedLogs: [PersistedExtensionLog]
    ) -> [String] {
        var items: [(Date, String)] = []
        for entry in persistedLogs {
            var line = "[\(entry.level.uppercased())] \(entry.message)"
            if let stack = entry.stackTrace, !stack.isEmpty {
                line += " | \(stack)"
            }
            items.append((entry.createdAt, line))
        }
        for entry in runtimeLogs {
            items.append((entry.timestamp, "[\(entry.level.rawValue.uppercased())] \(entry.message)"))
        }
        return items.sorted { $0.0 < $1.0 }.map(\.1)
    }

    private static func replaceRegex(in text: String, pattern: String, template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }
}
