import Foundation
import ShioriCore

/// MangaUpdates API v1 client conforming to `TrackerClient`.
public struct MangaUpdatesClient: TrackerClient, Sendable {
    public let serviceID: TrackerServiceID = .mangaupdates
    public let apiBaseURL: URL
    public let userAgent: String
    private let tokenStore: any TrackerTokenStore
    private let urlSession: URLSession

    public init(
        tokenStore: any TrackerTokenStore,
        apiBaseURL: URL = URL(string: "https://api.mangaupdates.com/v1")!,
        userAgent: String = "Shiori/1.0 (+https://github.com/mproyyan/Shiori)",
        urlSession: URLSession = .shared
    ) {
        self.tokenStore = tokenStore
        self.apiBaseURL = apiBaseURL
        self.userAgent = userAgent
        self.urlSession = urlSession
    }

    /// Exchanges MangaUpdates account credentials for a session bearer token.
    public func login(username: String, password: String) async throws -> OAuthToken {
        let url = apiBaseURL.appending(path: "account/login")
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.timeoutInterval = 20.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "username": username,
            "password": password
        ])

        let (data, http) = try await performRequest(request)
        if http.statusCode == 400 || http.statusCode == 401 {
            throw TrackerError.invalidCredentials
        }
        if http.statusCode == 412 || http.statusCode == 429 {
            throw TrackerError.rateLimited
        }
        guard (200...299).contains(http.statusCode) else {
            throw TrackerError.networkFailure("MangaUpdates login HTTP \(http.statusCode).")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let context = json["context"] as? [String: Any],
              let sessionToken = context["session_token"] as? String,
              !sessionToken.isEmpty else {
            throw TrackerError.invalidResponse("Missing MangaUpdates session_token.")
        }
        return OAuthToken(
            accessToken: sessionToken,
            refreshToken: nil,
            expiresAt: nil,
            tokenType: "Bearer"
        )
    }

    public func fetchCurrentUser() async throws -> TrackerAccount {
        let url = apiBaseURL.appending(path: "account/profile")
        let data = try await performAuthenticatedRequest(url: url, method: "GET", jsonObject: nil)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let username = json["username"] as? String else {
            throw TrackerError.invalidResponse("Missing MangaUpdates user profile.")
        }
        let userID = Self.extractInt64(json["user_id"]).map(String.init)
        let avatarURL = (json["avatar"] as? [String: Any])?["url"] as? String
        return TrackerAccount(
            serviceID: .mangaupdates,
            username: username,
            avatarURL: avatarURL,
            userRemoteID: userID
        )
    }

    public func search(query: String) async throws -> [TrackerSearchResult] {
        let url = apiBaseURL.appending(path: "series/search")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let token = try? tokenStore.loadToken(for: .mangaupdates) {
            request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "search": query,
            "perpage": 15,
            "stype": "title"
        ])

        let (data, http) = try await performRequest(request)
        if http.statusCode == 401 { throw TrackerError.unauthorized }
        if http.statusCode == 412 || http.statusCode == 429 { throw TrackerError.rateLimited }
        guard (200...299).contains(http.statusCode) else {
            throw TrackerError.networkFailure("MangaUpdates search HTTP \(http.statusCode).")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else {
            throw TrackerError.invalidResponse("Missing MangaUpdates search results.")
        }

        return results.compactMap { row in
            guard let record = row["record"] as? [String: Any],
                  let seriesID = Self.extractInt64(record["series_id"]) else {
                return nil
            }
            let title = record["title"] as? String ?? "Untitled"
            let imageURLs = (record["image"] as? [String: Any])?["url"] as? [String: Any]
            let coverURL = (imageURLs?["thumb"] as? String) ?? (imageURLs?["original"] as? String)
            let latestChapter = (record["latest_chapter"] as? Int).flatMap { $0 > 0 ? $0 : nil }
            let remoteURL = (record["url"] as? String)
                ?? "https://www.mangaupdates.com/series.html?id=\(seriesID)"
            return TrackerSearchResult(
                serviceID: .mangaupdates,
                remoteMediaID: String(seriesID),
                title: title,
                coverURL: coverURL,
                totalChapters: latestChapter,
                publishingStatus: record["type"] as? String,
                summary: record["description"] as? String,
                remoteURL: remoteURL
            )
        }
    }

    public func fetchEntry(remoteMediaID: String) async throws -> TrackerRemoteEntry? {
        guard let seriesID = Int64(remoteMediaID) else { return nil }
        guard let listJSON = try await fetchListSeriesJSON(seriesID: seriesID) else {
            return nil
        }

        let listID = listJSON["list_id"] as? Int ?? 0
        let chapter = (listJSON["status"] as? [String: Any])?["chapter"] as? Int ?? 0
        let score = try await fetchRating(seriesID: seriesID)

        return TrackerRemoteEntry(
            serviceID: .mangaupdates,
            remoteMediaID: remoteMediaID,
            status: Self.mapStatus(fromListID: listID),
            lastChapterRead: Double(chapter),
            totalChapters: nil,
            score: score
        )
    }

    public func updateEntry(_ update: TrackerEntryUpdate) async throws -> TrackerRemoteEntry {
        guard let seriesID = Int64(update.remoteMediaID) else {
            throw TrackerError.invalidResponse("Invalid MangaUpdates series ID '\(update.remoteMediaID)'.")
        }

        let existsOnList = (try await fetchListSeriesJSON(seriesID: seriesID)) != nil
        let listID = Self.mapStatus(toListID: update.status)
        let chapter = Int(update.lastChapterRead.rounded(.down))

        // MangaUpdates expects a top-level JSON array for both add and update endpoints.
        let item: [String: Any] = [
            "series": ["id": seriesID],
            "list_id": listID,
            "status": ["chapter": chapter]
        ]
        let path = existsOnList ? "lists/series/update" : "lists/series"
        let url = apiBaseURL.appending(path: path)
        _ = try await performAuthenticatedRequest(url: url, method: "POST", jsonObject: [item])

        var finalScore = 0.0
        if update.score > 0 {
            let clamped = min(10.0, max(1.0, (update.score * 10.0).rounded() / 10.0))
            let ratingURL = apiBaseURL.appending(path: "series/\(seriesID)/rating")
            _ = try await performAuthenticatedRequest(
                url: ratingURL,
                method: "PUT",
                jsonObject: ["rating": clamped]
            )
            finalScore = clamped
        }

        return TrackerRemoteEntry(
            serviceID: .mangaupdates,
            remoteMediaID: update.remoteMediaID,
            status: Self.mapStatus(fromListID: listID),
            lastChapterRead: Double(chapter),
            totalChapters: nil,
            score: finalScore
        )
    }

    public func refreshTokenIfNeeded() async throws {
        guard let token = try tokenStore.loadToken(for: .mangaupdates) else {
            throw TrackerError.notAuthenticated(.mangaupdates)
        }
        if token.isExpired() {
            throw TrackerError.unauthorized
        }
    }

    private func fetchListSeriesJSON(seriesID: Int64) async throws -> [String: Any]? {
        guard let token = try tokenStore.loadToken(for: .mangaupdates) else {
            throw TrackerError.notAuthenticated(.mangaupdates)
        }
        let url = apiBaseURL.appending(path: "lists/series/\(seriesID)")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20.0
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, http) = try await performRequest(request)
        if http.statusCode == 404 { return nil }
        if http.statusCode == 401 { throw TrackerError.unauthorized }
        if http.statusCode == 412 || http.statusCode == 429 { throw TrackerError.rateLimited }
        guard (200...299).contains(http.statusCode) else {
            throw TrackerError.networkFailure("MangaUpdates HTTP \(http.statusCode).")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TrackerError.invalidResponse("MangaUpdates list response is not a JSON object.")
        }
        return json
    }

    private func fetchRating(seriesID: Int64) async throws -> Double {
        guard let token = try tokenStore.loadToken(for: .mangaupdates) else {
            throw TrackerError.notAuthenticated(.mangaupdates)
        }
        let url = apiBaseURL.appending(path: "series/\(seriesID)/rating")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20.0
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, http) = try await performRequest(request)
        if http.statusCode == 404 { return 0.0 }
        if http.statusCode == 401 { throw TrackerError.unauthorized }
        if http.statusCode == 412 || http.statusCode == 429 { throw TrackerError.rateLimited }
        guard (200...299).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return 0.0
        }
        if let value = json["rating"] as? Double { return value }
        if let value = json["rating"] as? Int { return Double(value) }
        return 0.0
    }

    private func performAuthenticatedRequest(
        url: URL,
        method: String,
        jsonObject: Any?
    ) async throws -> Data {
        guard let token = try tokenStore.loadToken(for: .mangaupdates) else {
            throw TrackerError.notAuthenticated(.mangaupdates)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20.0
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let jsonObject {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: jsonObject)
        }

        let (data, http) = try await performRequest(request)
        if http.statusCode == 401 { throw TrackerError.unauthorized }
        if http.statusCode == 412 || http.statusCode == 429 { throw TrackerError.rateLimited }
        guard (200...299).contains(http.statusCode) else {
            throw TrackerError.networkFailure("MangaUpdates HTTP \(http.statusCode).")
        }
        return data
    }

    private func performRequest(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw TrackerError.networkFailure(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw TrackerError.invalidResponse("Non-HTTP response from MangaUpdates.")
        }
        return (data, http)
    }

    private static func extractInt64(_ raw: Any?) -> Int64? {
        if let int64 = raw as? Int64 { return int64 }
        if let int = raw as? Int { return Int64(int) }
        if let number = raw as? NSNumber { return number.int64Value }
        return nil
    }

    static func mapStatus(toListID status: TrackerStatus) -> Int {
        switch status {
        case .reading, .rereading: 0
        case .planToRead: 1
        case .completed: 2
        case .dropped: 3
        case .onHold: 4
        }
    }

    static func mapStatus(fromListID listID: Int) -> TrackerStatus {
        switch listID {
        case 0: .reading
        case 1: .planToRead
        case 2: .completed
        case 3: .dropped
        case 4: .onHold
        default: .reading
        }
    }
}
