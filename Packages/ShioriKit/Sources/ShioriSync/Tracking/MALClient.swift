import Foundation
import ShioriCore

/// MyAnimeList REST v2 client with PKCE authorization code exchange and automatic token refresh on HTTP `401`.
public struct MALClient: TrackerClient, Sendable {
    public let serviceID: TrackerServiceID = .myanimelist
    public let apiBaseURL: URL
    public let tokenURL: URL
    private let clientIDProvider: @Sendable () -> String
    private let tokenStore: any TrackerTokenStore
    private let urlSession: URLSession

    public init(
        tokenStore: any TrackerTokenStore,
        clientIDProvider: @escaping @Sendable () -> String,
        apiBaseURL: URL = URL(string: "https://api.myanimelist.net/v2")!,
        tokenURL: URL = URL(string: "https://myanimelist.net/v1/oauth2/token")!,
        urlSession: URLSession = .shared
    ) {
        self.tokenStore = tokenStore
        self.clientIDProvider = clientIDProvider
        self.apiBaseURL = apiBaseURL
        self.tokenURL = tokenURL
        self.urlSession = urlSession
    }

    public func exchangeAuthorizationCode(
        code: String,
        codeVerifier: String,
        redirectURI: String = PKCEHelper.malRedirectURI
    ) async throws -> OAuthToken {
        let clientID = clientIDProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            throw TrackerError.clientNotConfigured(.myanimelist)
        }
        let body: [String: String] = [
            "client_id": clientID,
            "grant_type": "authorization_code",
            "code": code,
            "code_verifier": codeVerifier,
            "redirect_uri": redirectURI
        ]
        return try await requestToken(parameters: body)
    }

    public func fetchCurrentUser() async throws -> TrackerAccount {
        let url = apiBaseURL.appending(path: "users/@me")
        let data = try await performAuthenticatedRequest(url: url, method: "GET", formBody: nil)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = json["name"] as? String else {
            throw TrackerError.invalidResponse("Missing MAL user profile.")
        }
        return TrackerAccount(
            serviceID: .myanimelist,
            username: name,
            avatarURL: json["picture"] as? String,
            userRemoteID: (json["id"] as? Int).map(String.init)
        )
    }

    public func search(query: String) async throws -> [TrackerSearchResult] {
        var components = URLComponents(url: apiBaseURL.appending(path: "manga"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: "15"),
            URLQueryItem(name: "fields", value: "num_chapters,status,synopsis,main_picture")
        ]
        guard let url = components?.url else {
            throw TrackerError.invalidResponse("Malformed MAL search URL.")
        }
        let data = try await performAuthenticatedRequest(url: url, method: "GET", formBody: nil)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["data"] as? [[String: Any]] else {
            throw TrackerError.invalidResponse("Missing MAL search results.")
        }

        return items.compactMap { row in
            guard let node = row["node"] as? [String: Any],
                  let id = node["id"] as? Int else {
                return nil
            }
            let title = node["title"] as? String ?? "Untitled"
            let picture = (node["main_picture"] as? [String: Any])?["medium"] as? String
            return TrackerSearchResult(
                serviceID: .myanimelist,
                remoteMediaID: String(id),
                title: title,
                coverURL: picture,
                totalChapters: node["num_chapters"] as? Int,
                publishingStatus: node["status"] as? String,
                summary: node["synopsis"] as? String,
                remoteURL: "https://myanimelist.net/manga/\(id)"
            )
        }
    }

    public func fetchEntry(remoteMediaID: String) async throws -> TrackerRemoteEntry? {
        var components = URLComponents(url: apiBaseURL.appending(path: "manga/\(remoteMediaID)"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "fields", value: "num_chapters,my_list_status")]
        guard let url = components?.url else { return nil }

        let data = try await performAuthenticatedRequest(url: url, method: "GET", formBody: nil)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let statusObj = json["my_list_status"] as? [String: Any] else {
            return nil
        }

        let statusStr = statusObj["status"] as? String ?? "reading"
        let chaptersRead = Double(statusObj["num_chapters_read"] as? Int ?? 0)
        let score = Double(statusObj["score"] as? Int ?? 0)
        return TrackerRemoteEntry(
            serviceID: .myanimelist,
            remoteMediaID: remoteMediaID,
            status: Self.mapStatus(fromMAL: statusStr),
            lastChapterRead: chaptersRead,
            totalChapters: json["num_chapters"] as? Int,
            score: score
        )
    }

    public func updateEntry(_ update: TrackerEntryUpdate) async throws -> TrackerRemoteEntry {
        let url = apiBaseURL.appending(path: "manga/\(update.remoteMediaID)/my_list_status")
        var params: [String: String] = [
            "status": Self.mapStatus(toMAL: update.status),
            "num_chapters_read": String(Int(update.lastChapterRead.rounded(.down))),
            "score": String(Int(update.score.rounded()))
        ]
        if update.status == .rereading {
            params["is_rereading"] = "true"
        }
        let data = try await performAuthenticatedRequest(url: url, method: "PATCH", formBody: params)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TrackerError.invalidResponse("Invalid MAL PATCH response.")
        }

        let statusStr = json["status"] as? String ?? Self.mapStatus(toMAL: update.status)
        let chaptersRead = Double(json["num_chapters_read"] as? Int ?? Int(update.lastChapterRead))
        let score = Double(json["score"] as? Int ?? Int(update.score))
        return TrackerRemoteEntry(
            serviceID: .myanimelist,
            remoteMediaID: update.remoteMediaID,
            status: Self.mapStatus(fromMAL: statusStr),
            lastChapterRead: chaptersRead,
            totalChapters: nil,
            score: score
        )
    }

    public func refreshTokenIfNeeded() async throws {
        guard let current = try tokenStore.loadToken(for: .myanimelist) else {
            throw TrackerError.notAuthenticated(.myanimelist)
        }
        guard current.isExpired(), let refreshToken = current.refreshToken else {
            return
        }
        let clientID = clientIDProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            throw TrackerError.clientNotConfigured(.myanimelist)
        }
        let refreshed = try await requestToken(parameters: [
            "client_id": clientID,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken
        ])
        try tokenStore.saveToken(refreshed, for: .myanimelist)
    }

    private func performAuthenticatedRequest(
        url: URL,
        method: String,
        formBody: [String: String]?,
        didRetryRefresh: Bool = false
    ) async throws -> Data {
        try await refreshTokenIfNeeded()
        guard let token = try tokenStore.loadToken(for: .myanimelist) else {
            throw TrackerError.notAuthenticated(.myanimelist)
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20.0
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        if let formBody {
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(Self.encodeForm(formBody).utf8)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw TrackerError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw TrackerError.invalidResponse("Non-HTTP response from MyAnimeList.")
        }

        if http.statusCode == 401 {
            if !didRetryRefresh, let refresh = token.refreshToken, !refresh.isEmpty {
                let clientID = clientIDProvider().trimmingCharacters(in: .whitespacesAndNewlines)
                if !clientID.isEmpty {
                    let refreshed = try await requestToken(parameters: [
                        "client_id": clientID,
                        "grant_type": "refresh_token",
                        "refresh_token": refresh
                    ])
                    try tokenStore.saveToken(refreshed, for: .myanimelist)
                    return try await performAuthenticatedRequest(
                        url: url,
                        method: method,
                        formBody: formBody,
                        didRetryRefresh: true
                    )
                }
            }
            throw TrackerError.unauthorized
        }

        if http.statusCode == 429 { throw TrackerError.rateLimited }
        guard (200...299).contains(http.statusCode) else {
            throw TrackerError.networkFailure("MyAnimeList HTTP \(http.statusCode).")
        }
        return data
    }

    private func requestToken(parameters: [String: String]) async throws -> OAuthToken {
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20.0
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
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
              let accessToken = json["access_token"] as? String else {
            throw TrackerError.invalidResponse("Missing access_token from MAL.")
        }
        let refreshToken = json["refresh_token"] as? String
        let expiresIn = (json["expires_in"] as? Double) ?? Double(json["expires_in"] as? Int ?? 0)
        return OAuthToken(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: expiresIn > 0 ? Date().addingTimeInterval(expiresIn) : nil
        )
    }

    private static func encodeForm(_ dict: [String: String]) -> String {
        dict.sorted(by: { $0.key < $1.key }).map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }

    static func mapStatus(toMAL status: TrackerStatus) -> String {
        switch status {
        case .reading, .rereading: "reading"
        case .planToRead: "plan_to_read"
        case .completed: "completed"
        case .onHold: "on_hold"
        case .dropped: "dropped"
        }
    }

    static func mapStatus(fromMAL status: String) -> TrackerStatus {
        switch status.lowercased() {
        case "reading": .reading
        case "plan_to_read": .planToRead
        case "completed": .completed
        case "on_hold": .onHold
        case "dropped": .dropped
        default: .reading
        }
    }
}
