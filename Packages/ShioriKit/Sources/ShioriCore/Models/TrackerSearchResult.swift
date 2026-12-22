import Foundation

/// Search result returned by an external manga tracker.
public struct TrackerSearchResult: Identifiable, Sendable, Equatable, Hashable, Codable {
    public var id: String { "\(serviceID.rawValue):\(remoteMediaID)" }
    public let serviceID: TrackerServiceID
    public let remoteMediaID: String
    public let title: String
    public let coverURL: String?
    public let totalChapters: Int?
    public let publishingStatus: String?
    public let summary: String?
    public let remoteURL: String?

    public init(
        serviceID: TrackerServiceID,
        remoteMediaID: String,
        title: String,
        coverURL: String? = nil,
        totalChapters: Int? = nil,
        publishingStatus: String? = nil,
        summary: String? = nil,
        remoteURL: String? = nil
    ) {
        self.serviceID = serviceID
        self.remoteMediaID = remoteMediaID
        self.title = title
        self.coverURL = coverURL
        self.totalChapters = totalChapters
        self.publishingStatus = publishingStatus
        self.summary = summary
        self.remoteURL = remoteURL
    }
}
