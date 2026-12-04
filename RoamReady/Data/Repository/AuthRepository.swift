//
//  AuthRepository.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation
import SwiftData

/// Signing in, signing up and signing out (Phase 7A).
@MainActor
protocol AuthRepository: AnyObject {
    func login(email: String, password: String) async throws
    /// Creates the account, then signs in (POST /auth/register returns no tokens).
    func register(name: String, email: String, password: String) async throws
    /// A last push of the outbox (10 s at most), then forgets the account.
    func logout() async
}

@MainActor
final class APIAuthRepository: AuthRepository {
    private let api: RoamReadyAPI
    private let session: AuthSession
    private let context: ModelContext
    private let observer: PersistenceObserver
    private let scheduler: SyncScheduler
    private let installationId: () -> String

    init(
        api: RoamReadyAPI,
        session: AuthSession,
        context: ModelContext,
        observer: PersistenceObserver,
        scheduler: SyncScheduler,
        installationId: @escaping () -> String = { InstallationID.current() }
    ) {
        self.api = api
        self.session = session
        self.context = context
        self.observer = observer
        self.scheduler = scheduler
        self.installationId = installationId
    }

    /// Tokens first, then GET /me: only then does the app know whose data
    /// this is, and `isLoggedIn` flips (RootView shows the app and
    /// starts the first sync).
    ///
    /// Nothing local is wiped here: sign-out already did, and on an upgrade
    /// from v1 the trips and saved places made before accounts existed are
    /// queued for upload (LegacyDataQueue), so they join this account at the
    /// first sync (as on Android).
    func login(email: String, password: String) async throws {
        let normalized = email.trimmingCharacters(in: .whitespaces).lowercased()
        let tokens = try await api.login(email: normalized, password: password, installationId: installationId())
        session.update(AuthTokens(accessToken: tokens.accessToken, refreshToken: tokens.refreshToken))
        do {
            let me = try await api.me()
            session.setAccount(Account(id: me.id, email: me.email, name: me.name))
        } catch {
            // Half signed in is not signed in: start over next time.
            session.signOut()
            throw error
        }
    }

    func register(name: String, email: String, password: String) async throws {
        _ = try await api.register(RegisterRequestDTO(
            name: name.trimmingCharacters(in: .whitespaces),
            email: email.trimmingCharacters(in: .whitespaces).lowercased(),
            password: password
        ))
        try await login(email: email, password: password)
    }

    func logout() async {
        // One last push of the outbox, 10 s at most (offline: it fails fast).
        // Two tasks, the second cancels the first after 10 s (from Momentum:
        // a task group hit a Swift 6 region-isolation limitation).
        let lastSync = Task { await scheduler.syncNow() }
        let timeout = Task {
            try? await Task.sleep(for: .seconds(10))
            lastSync.cancel()
        }
        _ = await lastSync.value
        timeout.cancel()
        if let refreshToken = session.tokens?.refreshToken {
            // Tell the server, so this refresh token can never be used again.
            // Offline: sign out locally anyway (the token expires in 30 days).
            try? await api.logout(refreshToken: refreshToken)
        }
        forgetAccount()
    }

    /// Signed out HERE: the session, my trips and saved places.
    private func forgetAccount() {
        scheduler.cancel()
        session.signOut()
        try? LocalUserData.clear(context, observer: observer)
    }
}
