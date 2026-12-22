import Foundation
import ShioriCore

/// Kitsu JSON:API client with OAuth2 password grant and automatic token refresh on HTTP `401`.
public struct KitsuClient: TrackerClient, Sendable {
    public let serviceID: TrackerServiceID = .kitsu
    public let apiBaseURL: URL
    public let tokenURL: URL
    private let tokenStore: any TrackerTokenStore
    private let urlSession: URLSession

    public init(
        tokenStore: any TrackerTokenStore,
        apiBaseURL: URL = URL(string: "https://kitsu.app/api/edge")!,
        tokenURL: URL = URL(string: "https://kitsu.app/api/oauth/token")!,
        urlSession: URLSession = .shared
    ) {
        self.tokenStore = tokenStore
        self.apiBaseURL = apiBaseURL
        self.tokenURL = tokenURL
        self.urlSession = urlSession
    }

    /// Exchanges Kitsu account credentials for an OAuth2 bearer token via password grant.
    public func login(username: String, password: String) async throws -> OAuthToken {
        try await requestToken(parameters: [
            "grant_type": "password",
            "username": username,
            "password": password
        ])
    }

    public func fetchCurrentUser() async throws -> TrackerAccount {
        var components = URLComponents(url: apiBaseURL.appending(path: "users"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "filter[self]", value: "true")]
        guard let url = components?.url else {
            throw TrackerError.invalidResponse("Malformed Kitsu users URL.")
        }

        let data = try await performAuthenticatedRequest(url: url, method: "GET", jsonObject: nil)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]],
              let first = list.first,
              let id = first["id"] as? String,
              let attrs = first["attributes"] as? [String: Any],
              let name = attrs["name"] as? String else {
            throw TrackerError.invalidResponse("Missing Kitsu user profile.")
        }
        let avatar = attrs["avatar"] as? [String: Any]
        let avatarURL = (avatar?["medium"] as? String)
            ?? (avatar?["small"] as? String)
            ?? (avatar?["original"] as? String)
        return TrackerAccount(
            serviceID: .kitsu,
            username: name,
            avatarURL: avatarURL,
            userRemoteID: id
        )
    }

    public func search(query: String) async throws -> [TrackerSearchResult] {
        var components = URLComponents(url: apiBaseURL.appending(path: "manga"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "filter[text]", value: query),
            URLQueryItem(name: "page[limit]", value: "15")
        ]
        guard let url = components?.url else {
            throw TrackerError.invalidResponse("Malformed Kitsu search URL.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20.0
        request.setValue("application/vnd.api+json", forHTTPHeaderField: "Accept")
        if let token = try? tokenStore.loadToken(for: .kitsu) {
            request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw TrackerError.networkFailure(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw TrackerError.invalidResponse("Non-HTTP response from Kitsu.")
        }
        if http.statusCode == 401 { throw TrackerError.unauthorized }
        if http.statusCode == 429 { throw TrackerError.rateLimited }
        guard (200...299).contains(http.statusCode) else {
            throw TrackerError.networkFailure("Kitsu search HTTP \(http.statusCode).")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["data"] as? [[String: Any]] else {
            throw TrackerError.invalidResponse("Missing Kitsu search results.")
        }

        return items.compactMap { item in
            guard let id = item["id"] as? String,
                  let attrs = item["attributes"] as? [String: Any] else {
                return nil
            }
            let titles = attrs["titles"] as? [String: Any]
            let title = (attrs["canonicalTitle"] as? String)
                ?? (titles?["en"] as? String)
                ?? "Untitled"
            let poster = attrs["posterImage"] as? [String: Any]
            let coverURL = (poster?["medium"] as? String)
                ?? (poster?["small"] as? String)
                ?? (poster?["original"] as? String)
            let slug = attrs["slug"] as? String
            let remoteURL = slug.map { "https://kitsu.app/manga/\($0)" } ?? "https://kitsu.app/manga/\(id)"
            return TrackerSearchResult(
                serviceID: .kitsu,
                remoteMediaID: id,
                title: title,
                coverURL: coverURL,
                totalChapters: attrs["chapterCount"] as? Int,
                publishingStatus: attrs["status"] as? String,
                summary: (attrs["synopsis"] as? String) ?? (attrs["description"] as? String),
                remoteURL: remoteURL
            )
        }
    }

    public func fetchEntry(remoteMediaID: String) async throws -> TrackerRemoteEntry? {
        guard let userID = try await fetchCurrentUser().userRemoteID else {
            throw TrackerError.invalidResponse("Missing Kitsu user ID.")
        }
        return try await fetchLibraryEntryRaw(userID: userID, remoteMediaID: remoteMediaID)?.entry
    }

    public func updateEntry(_ update: TrackerEntryUpdate) async throws -> TrackerRemoteEntry {
        guard let userID = try await fetchCurrentUser().userRemoteID else {
            throw TrackerError.invalidResponse("Missing Kitsu user ID.")
        }
        let existing = try await fetchLibraryEntryRaw(userID: userID, remoteMediaID: update.remoteMediaID)

        let ratingTwenty: Any = update.score > 0
            ? max(2, min(20, Int((update.score * 2.0).rounded())))
            : NSNull()
        let attributes: [String: Any] = [
            "status": Self.mapStatus(toKitsu: update.status),
            "progress": Int(update.lastChapterRead.rounded(.down)),
            "reconsuming": update.status == .rereading,
            "ratingTwenty": ratingTwenty
        ]

        let data: Data
        if let existing {
            let url = apiBaseURL.appending(path: "library-entries/\(existing.entryID)")
            let payload: [String: Any] = [
                "data": [
                    "id": existing.entryID,
                    "type": "libraryEntries",
                    "attributes": attributes
                ]
            ]
            data = try await performAuthenticatedRequest(url: url, method: "PATCH", jsonObject: payload)
        } else {
            let url = apiBaseURL.appending(path: "library-entries")
            let payload: [String: Any] = [
                "data": [
                    "type": "libraryEntries",
                    "attributes": attributes,
                    "relationships": [
                        "user": ["data": ["type": "users", "id": userID]],
                        "manga": ["data": ["type": "manga", "id": update.remoteMediaID]]
                    ]
                ]
            ]
            data = try await performAuthenticatedRequest(url: url, method: "POST", jsonObject: payload)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let obj = json["data"] as? [String: Any],
              let attrs = obj["attributes"] as? [String: Any] else {
            throw TrackerError.invalidResponse("Invalid Kitsu library-entries response.")
        }

        return Self.parseEntryAttributes(
            attrs,
            remoteMediaID: update.remoteMediaID,
            totalChapters: existing?.entry.totalChapters
        )
    }

    public func refreshTokenIfNeeded() async throws {
        guard let current = try tokenStore.loadToken(for: .kitsu) else {
            throw TrackerError.notAuthenticated(.kitsu)
        }
        guard current.isExpired(), let refreshToken = current.refreshToken, !refreshToken.isEmpty else {
            return
        }
        let refreshed = try await requestToken(parameters: [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken
        ])
        try tokenStore.saveToken(refreshed, for: .kitsu)
    }

    private func fetchLibraryEntryRaw(
        userID: String,
        remoteMediaID: String
    ) async throws -> (entryID: String, entry: TrackerRemoteEntry)? {
        var components = URLComponents(url: apiBaseURL.appending(path: "library-entries"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "filter[userId]", value: userID),
            URLQueryItem(name: "filter[mangaId]", value: remoteMediaID),
            URLQueryItem(name: "include", value: "manga")
        ]
        guard let url = components?.url else { return nil }

        let data = try await performAuthenticatedRequest(url: url, method: "GET", jsonObject: nil)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]],
              let first = list.first,
              let entryID = first["id"] as? String,
              let attrs = first["attributes"] as? [String: Any] else {
            return nil
        }

        let included = json["included"] as? [[String: Any]] ?? []
        let mangaIncluded = included.first {
            ($0["type"] as? String) == "manga" && ($0["id"] as? String) == remoteMediaID
        }
        let totalChapters = (mangaIncluded?["attributes"] as? [String: Any])?["chapterCount"] as? Int

        let entry = Self.parseEntryAttributes(
            attrs,
            remoteMediaID: remoteMediaID,
            totalChapters: totalChapters
        )
        return (entryID: entryID, entry: entry)
    }

    private func performAuthenticatedRequest(
        url: URL,
        method: String,
        jsonObject: [String: Any]?,
        didRetryRefresh: Bool = false
    ) async throws -> Data {
        try await refreshTokenIfNeeded()
        guard let token = try tokenStore.loadToken(for: .kitsu) else {
            throw TrackerError.notAuthenticated(.kitsu)
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20.0
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.api+json", forHTTPHeaderField: "Accept")
        if let jsonObject {
            request.setValue("application/vnd.api+json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: jsonObject)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw TrackerError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw TrackerError.invalidResponse("Non-HTTP response from Kitsu.")
        }

        if http.statusCode == 401 {
            if !didRetryRefresh, let refresh = token.refreshToken, !refresh.isEmpty {
                let refreshed = try await requestToken(parameters: [
                    "grant_type": "refresh_token",
                    "refresh_token": refresh
                ])
                try tokenStore.saveToken(refreshed, for: .kitsu)
                return try await performAuthenticatedRequest(
                    url: url,
                    method: method,
                    jsonObject: jsonObject,
                    didRetryRefresh: true
                )
            }
            throw TrackerError.unauthorized
        }

        if http.statusCode == 429 { throw TrackerError.rateLimited }
        guard (200...299).contains(http.statusCode) else {
            throw TrackerError.networkFailure("Kitsu HTTP \(http.statusCode).")
        }
        return data
    }

    private func requestToken(parameters: [String: String]) async throws -> OAuthToken {
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20.0
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Data(Self.encodeForm(parameters).utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw TrackerError.networkFailure(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw TrackerError.invalidCredentials
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String,
              !accessToken.isEmpty else {
            throw TrackerError.invalidResponse("Missing access_token from Kitsu.")
        }
        let refreshToken = json["refresh_token"] as? String
        let tokenType = json["token_type"] as? String ?? "Bearer"
        let expiresIn = (json["expires_in"] as? Double) ?? Double(json["expires_in"] as? Int ?? 0)
        return OAuthToken(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: expiresIn > 0 ? Date().addingTimeInterval(expiresIn) : nil,
            tokenType: tokenType
        )
    }

    private static let rfc3986Unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    static func encodeForm(_ dict: [String: String]) -> String {
        dict.sorted(by: { $0.key < $1.key }).map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: rfc3986Unreserved) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: rfc3986Unreserved) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }

    private static func parseEntryAttributes(
        _ attrs: [String: Any],
        remoteMediaID: String,
        totalChapters: Int?
    ) -> TrackerRemoteEntry {
        let statusStr = attrs["status"] as? String ?? "current"
        let reconsuming = attrs["reconsuming"] as? Bool ?? false
        let progress = Double(attrs["progress"] as? Int ?? 0)
        let ratingTwenty = attrs["ratingTwenty"] as? Int
        let score = ratingTwenty.map { Double($0) / 2.0 } ?? 0.0
        let mappedStatus: TrackerStatus = (reconsuming && statusStr.lowercased() == "current")
            ? .rereading
            : mapStatus(fromKitsu: statusStr)
        return TrackerRemoteEntry(
            serviceID: .kitsu,
            remoteMediaID: remoteMediaID,
            status: mappedStatus,
            lastChapterRead: progress,
            totalChapters: totalChapters,
            score: score
        )
    }

    static func mapStatus(toKitsu status: TrackerStatus) -> String {
        switch status {
        case .reading, .rereading: "current"
        case .planToRead: "planned"
        case .completed: "completed"
        case .onHold: "on_hold"
        case .dropped: "dropped"
        }
    }

    static func mapStatus(fromKitsu status: String) -> TrackerStatus {
        switch status.lowercased() {
        case "current": .reading
        case "planned": .planToRead
        case "completed": .completed
        case "on_hold": .onHold
        case "dropped": .dropped
        default: .reading
        }
    }
}
