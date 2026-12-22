import Foundation
import ShioriCore

/// AniList GraphQL client conforming to `TrackerClient`.
public struct AniListClient: TrackerClient, Sendable {
    public let serviceID: TrackerServiceID = .anilist
    public let endpointURL: URL
    private let tokenStore: any TrackerTokenStore
    private let urlSession: URLSession

    public init(
        tokenStore: any TrackerTokenStore,
        endpointURL: URL = URL(string: "https://graphql.anilist.co")!,
        urlSession: URLSession = .shared
    ) {
        self.tokenStore = tokenStore
        self.endpointURL = endpointURL
        self.urlSession = urlSession
    }

    public func fetchCurrentUser() async throws -> TrackerAccount {
        let query = "query { Viewer { id name avatar { medium } } }"
        let json = try await executeGraphQL(query: query, variables: [:])
        guard let viewer = (json["data"] as? [String: Any])?["Viewer"] as? [String: Any],
              let name = viewer["name"] as? String else {
            throw TrackerError.invalidResponse("Missing AniList Viewer profile.")
        }
        let remoteID = (viewer["id"] as? Int).map(String.init)
        let avatarURL = (viewer["avatar"] as? [String: Any])?["medium"] as? String
        return TrackerAccount(
            serviceID: .anilist,
            username: name,
            avatarURL: avatarURL,
            userRemoteID: remoteID
        )
    }

    public func search(query searchText: String) async throws -> [TrackerSearchResult] {
        let query = """
        query ($search: String) {
          Page(perPage: 15) {
            media(search: $search, type: MANGA) {
              id
              title { romaji english userPreferred }
              coverImage { medium }
              chapters
              status
              siteUrl
              description
            }
          }
        }
        """
        let json = try await executeGraphQL(query: query, variables: ["search": searchText])
        guard let mediaList = ((json["data"] as? [String: Any])?["Page"] as? [String: Any])?["media"] as? [[String: Any]] else {
            throw TrackerError.invalidResponse("Missing AniList search results.")
        }

        return mediaList.compactMap { media in
            guard let id = media["id"] as? Int else { return nil }
            let titles = media["title"] as? [String: Any]
            let title = (titles?["userPreferred"] as? String)
                ?? (titles?["english"] as? String)
                ?? (titles?["romaji"] as? String)
                ?? "Untitled"
            let cover = (media["coverImage"] as? [String: Any])?["medium"] as? String
            return TrackerSearchResult(
                serviceID: .anilist,
                remoteMediaID: String(id),
                title: title,
                coverURL: cover,
                totalChapters: media["chapters"] as? Int,
                publishingStatus: media["status"] as? String,
                summary: media["description"] as? String,
                remoteURL: media["siteUrl"] as? String
            )
        }
    }

    public func fetchEntry(remoteMediaID: String) async throws -> TrackerRemoteEntry? {
        guard let mediaID = Int(remoteMediaID) else { return nil }
        let query = """
        query ($mediaId: Int) {
          Media(id: $mediaId, type: MANGA) {
            chapters
            mediaListEntry {
              status
              progress
              score(format: POINT_100)
            }
          }
        }
        """
        let json = try await executeGraphQL(query: query, variables: ["mediaId": mediaID])
        guard let media = (json["data"] as? [String: Any])?["Media"] as? [String: Any],
              let entry = media["mediaListEntry"] as? [String: Any] else {
            return nil
        }

        let statusStr = entry["status"] as? String ?? "CURRENT"
        let progress = Double(entry["progress"] as? Int ?? 0)
        let score = (entry["score"] as? Double) ?? Double(entry["score"] as? Int ?? 0)
        return TrackerRemoteEntry(
            serviceID: .anilist,
            remoteMediaID: remoteMediaID,
            status: Self.mapStatus(fromAniList: statusStr),
            lastChapterRead: progress,
            totalChapters: media["chapters"] as? Int,
            score: score / 10.0
        )
    }

    public func updateEntry(_ update: TrackerEntryUpdate) async throws -> TrackerRemoteEntry {
        guard let mediaID = Int(update.remoteMediaID) else {
            throw TrackerError.invalidResponse("Invalid AniList media ID '\(update.remoteMediaID)'.")
        }
        let query = """
        mutation ($mediaId: Int, $status: MediaListStatus, $progress: Int, $scoreRaw: Int) {
          SaveMediaListEntry(mediaId: $mediaId, status: $status, progress: $progress, scoreRaw: $scoreRaw) {
            status
            progress
            score(format: POINT_100)
          }
        }
        """
        let variables: [String: Any] = [
            "mediaId": mediaID,
            "status": Self.mapStatus(toAniList: update.status),
            "progress": Int(update.lastChapterRead.rounded(.down)),
            "scoreRaw": Int((update.score * 10.0).rounded())
        ]
        let json = try await executeGraphQL(query: query, variables: variables)
        guard let entry = (json["data"] as? [String: Any])?["SaveMediaListEntry"] as? [String: Any] else {
            throw TrackerError.invalidResponse("Missing AniList SaveMediaListEntry response.")
        }

        let statusStr = entry["status"] as? String ?? Self.mapStatus(toAniList: update.status)
        let progress = Double(entry["progress"] as? Int ?? Int(update.lastChapterRead))
        let score = (entry["score"] as? Double) ?? Double(entry["score"] as? Int ?? 0)
        return TrackerRemoteEntry(
            serviceID: .anilist,
            remoteMediaID: update.remoteMediaID,
            status: Self.mapStatus(fromAniList: statusStr),
            lastChapterRead: progress,
            totalChapters: nil,
            score: score / 10.0
        )
    }

    public func refreshTokenIfNeeded() async throws {
        guard let token = try tokenStore.loadToken(for: .anilist) else {
            throw TrackerError.notAuthenticated(.anilist)
        }
        if token.isExpired() {
            throw TrackerError.unauthorized
        }
    }

    private func executeGraphQL(query: String, variables: [String: Any]) async throws -> [String: Any] {
        guard let token = try tokenStore.loadToken(for: .anilist) else {
            throw TrackerError.notAuthenticated(.anilist)
        }

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "query": query,
            "variables": variables
        ])

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw TrackerError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw TrackerError.invalidResponse("Non-HTTP response from AniList.")
        }
        if http.statusCode == 401 { throw TrackerError.unauthorized }
        if http.statusCode == 429 { throw TrackerError.rateLimited }
        guard (200...299).contains(http.statusCode) else {
            throw TrackerError.networkFailure("AniList HTTP \(http.statusCode).")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TrackerError.invalidResponse("AniList response is not a JSON object.")
        }
        if let errors = json["errors"] as? [[String: Any]], let firstMsg = errors.first?["message"] as? String {
            throw TrackerError.invalidResponse(firstMsg)
        }
        return json
    }

    static func mapStatus(toAniList status: TrackerStatus) -> String {
        switch status {
        case .reading: "CURRENT"
        case .planToRead: "PLANNING"
        case .completed: "COMPLETED"
        case .onHold: "PAUSED"
        case .dropped: "DROPPED"
        case .rereading: "REPEATING"
        }
    }

    static func mapStatus(fromAniList status: String) -> TrackerStatus {
        switch status.uppercased() {
        case "CURRENT": .reading
        case "PLANNING": .planToRead
        case "COMPLETED": .completed
        case "PAUSED": .onHold
        case "DROPPED": .dropped
        case "REPEATING": .rereading
        default: .reading
        }
    }
}
