//
//  AuthSession.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation
import Observation

/// Who is signed in (from GET /me), kept to show in Settings.
nonisolated struct Account: Codable, Equatable, Sendable {
    let id: String
    let email: String
    let name: String
}

/// Where the account is kept: UserDefaults (it's not a secret; the tokens are,
/// and live in the Keychain). A protocol so tests keep it in memory.
protocol AccountStore: AnyObject {
    func load() -> Account?
    func save(_ account: Account)
    func clear()
}

final class UserDefaultsAccountStore: AccountStore {
    private let defaults: UserDefaults
    private let key = "roamready.account"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> Account? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
    }

    func save(_ account: Account) {
        defaults.set(try? JSONEncoder().encode(account), forKey: key)
    }

    func clear() {
        defaults.removeObject(forKey: key)
    }
}

final class InMemoryAccountStore: AccountStore {
    private var account: Account?

    init(_ account: Account? = nil) {
        self.account = account
    }

    func load() -> Account? { account }
    func save(_ account: Account) { self.account = account }
    func clear() { account = nil }
}

/// Is someone signed in, and with which tokens? (Phase 7A, ported from DevJourney iOS)
///
/// `RootView` shows the sign-in screen while `isLoggedIn` is false, and the
/// app otherwise. Signing out, or a refresh token the server refuses, flips it,
/// and the whole app is replaced by the sign-in screen: no screen of the
/// previous user can stay on the back stack. (Android: TokenStore.session +
/// SessionGate.)
///
/// "Signed in" needs BOTH the tokens and the account: during sign-in the
/// tokens arrive first, then GET /me says whose data this is. Until then the
/// sync must not run (it would mix one user's notes into another's account).
@Observable
final class AuthSession {
    private(set) var tokens: AuthTokens?
    private(set) var account: Account?
    private let store: TokenStore
    private let accountStore: AccountStore

    var isLoggedIn: Bool { tokens != nil && account != nil }

    init(store: TokenStore, accountStore: AccountStore) {
        self.store = store
        self.accountStore = accountStore
        self.tokens = store.load()
        self.account = accountStore.load()
        if tokens == nil || account == nil {
            // Half signed in (the app was killed during sign-in): start over.
            store.clear()
            accountStore.clear()
            tokens = nil
            account = nil
        }
    }

    /// After sign-in and after every refresh (the refresh token rotates).
    func update(_ tokens: AuthTokens) {
        self.tokens = tokens
        store.save(tokens)
    }

    /// The last step of signing in: now the app knows whose data it holds.
    func setAccount(_ account: Account) {
        self.account = account
        accountStore.save(account)
    }

    func signOut() {
        tokens = nil
        account = nil
        store.clear()
        accountStore.clear()
    }
}

/// One random id per installation, sent at sign-in (`X-Installation-ID`): the
/// server keeps one session per installation, so signing in again on this
/// phone ends the previous session instead of piling them up.
nonisolated enum InstallationID {
    static func current(defaults: UserDefaults = .standard) -> String {
        let key = "roamready.installationId"
        if let existing = defaults.string(forKey: key) { return existing }
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: key)
        return id
    }
}
