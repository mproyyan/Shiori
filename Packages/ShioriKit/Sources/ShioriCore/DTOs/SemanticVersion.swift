import Foundation

/// Semantic version helper used for extension API negotiation and `versionCode` calculation.
public struct SemanticVersion: Sendable, Equatable, Hashable, Comparable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public var versionCode: Int {
        major * 10_000 + minor * 100 + patch
    }

    public var description: String {
        if let prerelease {
            "\(major).\(minor).\(patch)-\(prerelease)"
        } else {
            "\(major).\(minor).\(patch)"
        }
    }

    public init(major: Int, minor: Int, patch: Int = 0, prerelease: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    /// Parses `"MAJOR.MINOR"` or `"MAJOR.MINOR.PATCH"` (with optional `-prerelease`).
    public static func parse(_ string: String) -> SemanticVersion? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let segments = trimmed.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let coreParts = segments[0].split(separator: ".", omittingEmptySubsequences: false)
        guard coreParts.count == 2 || coreParts.count == 3 else { return nil }

        guard let major = Int(coreParts[0]), major >= 0,
              let minor = Int(coreParts[1]), minor >= 0 else {
            return nil
        }

        let patch: Int
        if coreParts.count == 3 {
            guard let parsedPatch = Int(coreParts[2]), parsedPatch >= 0 else { return nil }
            patch = parsedPatch
        } else {
            patch = 0
        }

        let prerelease: String?
        if segments.count == 2 {
            guard !segments[1].isEmpty else { return nil }
            prerelease = String(segments[1])
        } else {
            prerelease = nil
        }

        return SemanticVersion(major: major, minor: minor, patch: patch, prerelease: prerelease)
    }

    /// Returns true when an extension requiring `self` can execute on `host`.
    public func isAPICompatible(withHost host: SemanticVersion) -> Bool {
        major == host.major && minor <= host.minor
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (.none, .none): return false
        case (.some, .none): return true
        case (.none, .some): return false
        case (.some(let l), .some(let r)): return l < r
        }
    }
}
