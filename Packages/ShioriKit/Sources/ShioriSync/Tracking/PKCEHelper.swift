import CryptoKit
import Foundation

/// PKCE verifier and OAuth2 authorization URL builders for AniList and MyAnimeList.
public enum PKCEHelper {
    public static let anilistRedirectURI = "shiori://oauth/anilist"
    public static let malRedirectURI = "shiori://oauth/mal"

    public static func generateCodeVerifier(length: Int = 64) -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let targetLength = max(43, min(128, length))
        var result = String()
        result.reserveCapacity(targetLength)
        for _ in 0..<targetLength {
            result.append(chars[Int.random(in: 0..<chars.count)])
        }
        return result
    }

    /// MyAnimeList OAuth2 historically requires `code_challenge_method=plain`.
    public static func plainChallenge(for verifier: String) -> String {
        verifier
    }

    public static func s256Challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func anilistAuthorizeURL(clientID: String) -> URL? {
        var components = URLComponents(string: "https://anilist.co/api/v2/oauth/authorize")
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "token")
        ]
        return components?.url
    }

    public static func malAuthorizeURL(clientID: String, codeVerifier: String, state: String = UUID().uuidString) -> URL? {
        var components = URLComponents(string: "https://myanimelist.net/v1/oauth2/authorize")
        components?.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: malRedirectURI),
            URLQueryItem(name: "code_challenge", value: plainChallenge(for: codeVerifier)),
            URLQueryItem(name: "code_challenge_method", value: "plain"),
            URLQueryItem(name: "state", value: state)
        ]
        return components?.url
    }

    /// Extracts `access_token` from an AniList implicit-grant redirect fragment URL (`shiori://oauth/anilist#access_token=...`).
    public static func extractAniListToken(from callbackURL: URL) -> OAuthToken? {
        guard let fragment = callbackURL.fragment else { return nil }
        var components = URLComponents()
        components.query = fragment
        guard let items = components.queryItems,
              let accessToken = items.first(where: { $0.name == "access_token" })?.value,
              !accessToken.isEmpty else {
            return nil
        }
        let expiresIn = items.first(where: { $0.name == "expires_in" })?.value.flatMap(TimeInterval.init)
        return OAuthToken(
            accessToken: accessToken,
            refreshToken: nil,
            expiresAt: expiresIn.map { Date().addingTimeInterval($0) }
        )
    }

    /// Extracts `code` from a MyAnimeList redirect query URL (`shiori://oauth/mal?code=...`).
    public static func extractAuthorizationCode(from callbackURL: URL) -> String? {
        let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)
        return components?.queryItems?.first(where: { $0.name == "code" })?.value
    }
}
