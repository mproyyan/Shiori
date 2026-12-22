import Foundation
import Security
import ShioriCore

/// Abstraction over secure storage for tracker OAuth2 tokens.
public protocol TrackerTokenStore: Sendable {
    func saveToken(_ token: OAuthToken, for serviceID: TrackerServiceID) throws
    func loadToken(for serviceID: TrackerServiceID) throws -> OAuthToken?
    func deleteToken(for serviceID: TrackerServiceID) throws
}

/// Hardware-backed Keychain store using `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
public final class KeychainTrackerTokenStore: TrackerTokenStore, Sendable {
    private let service: String

    public init(service: String = "com.mproyyan.Shiori.trackers") {
        self.service = service
    }

    public func saveToken(_ token: OAuthToken, for serviceID: TrackerServiceID) throws {
        let data = try JSONEncoder().encode(token)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serviceID.rawValue
        ]

        SecItemDelete(baseQuery as CFDictionary)

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw TrackerError.networkFailure("Keychain save failed (OSStatus \(status)).")
        }
    }

    public func loadToken(for serviceID: TrackerServiceID) throws -> OAuthToken? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serviceID.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = item as? Data else {
            throw TrackerError.networkFailure("Keychain read failed (OSStatus \(status)).")
        }
        return try JSONDecoder().decode(OAuthToken.self, from: data)
    }

    public func deleteToken(for serviceID: TrackerServiceID) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serviceID.rawValue
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw TrackerError.networkFailure("Keychain delete failed (OSStatus \(status)).")
        }
    }
}

/// Deterministic in-memory token store used in unit tests and UI test launches.
public final class InMemoryTrackerTokenStore: TrackerTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [TrackerServiceID: OAuthToken] = [:]

    public init() {}

    public func saveToken(_ token: OAuthToken, for serviceID: TrackerServiceID) throws {
        lock.lock()
        tokens[serviceID] = token
        lock.unlock()
    }

    public func loadToken(for serviceID: TrackerServiceID) throws -> OAuthToken? {
        lock.lock()
        defer { lock.unlock() }
        return tokens[serviceID]
    }

    public func deleteToken(for serviceID: TrackerServiceID) throws {
        lock.lock()
        tokens.removeValue(forKey: serviceID)
        lock.unlock()
    }
}
