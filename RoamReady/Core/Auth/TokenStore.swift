//
//  TokenStore.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation
import Security

/// The two tokens from POST /auth/login or /auth/refresh.
struct AuthTokens: Codable, Equatable, Sendable {
    /// Short-lived (60 min) JWT, sent as `Authorization: Bearer ...`.
    let accessToken: String
    /// Long-lived (30 days), used ONLY to get new tokens. It ROTATES: every
    /// refresh returns a new one and the old one stops working.
    let refreshToken: String
}

/// Where the tokens live. A protocol so tests can use memory instead of the Keychain.
protocol TokenStore: AnyObject {
    func load() -> AuthTokens?
    func save(_ tokens: AuthTokens)
    func clear()
}

/// Tokens in the iOS KEYCHAIN (Phase 7A, ported from DevJourney iOS).
///
/// The Keychain is the system's encrypted store for secrets; UserDefaults is
/// a plain file anyone with the phone's backup can read. The Android app does
/// the same job with an Android Keystore key + encrypted DataStore.
///
/// `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`: readable after the first
/// unlock (so background refreshes work), and never copied to another device
/// in a backup: a restored phone starts logged out.
final class KeychainTokenStore: TokenStore {
    private let service: String
    private let account = "auth-tokens"

    init(service: String = "BitFuse.RoamReady.auth") {
        self.service = service
    }

    func load() -> AuthTokens? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(AuthTokens.self, from: data)
    }

    func save(_ tokens: AuthTokens) {
        guard let data = try? JSONEncoder().encode(tokens) else { return }
        // Update if present, otherwise add.
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(baseQuery() as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = baseQuery()
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    func clear() {
        SecItemDelete(baseQuery() as CFDictionary)
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

/// For tests and previews.
final class InMemoryTokenStore: TokenStore {
    private var tokens: AuthTokens?

    init(_ tokens: AuthTokens? = nil) {
        self.tokens = tokens
    }

    func load() -> AuthTokens? { tokens }
    func save(_ tokens: AuthTokens) { self.tokens = tokens }
    func clear() { tokens = nil }
}
