import Foundation

/// Metadata describing an installed, local, or built-in manga source.
public struct MangaSource: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: String
    public var name: String
    public var lang: String
    public var baseURL: String?
    public var isNSFW: Bool
    public var supportsLatest: Bool
    public var versionName: String
    public var versionCode: Int
    public var isEnabled: Bool
    public var isPinned: Bool

    public init(
        id: String,
        name: String,
        lang: String,
        baseURL: String? = nil,
        isNSFW: Bool = false,
        supportsLatest: Bool = false,
        versionName: String = "0.0.0",
        versionCode: Int = 0,
        isEnabled: Bool = true,
        isPinned: Bool = false
    ) {
        self.id = id
        self.name = name
        self.lang = lang
        self.baseURL = baseURL
        self.isNSFW = isNSFW
        self.supportsLatest = supportsLatest
        self.versionName = versionName
        self.versionCode = versionCode
        self.isEnabled = isEnabled
        self.isPinned = isPinned
    }
}
