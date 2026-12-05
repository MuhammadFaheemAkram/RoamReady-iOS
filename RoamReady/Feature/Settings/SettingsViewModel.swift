//
//  SettingsViewModel.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// UI state for the Settings screen.
struct SettingsState: Equatable {
    var settings: AppSettings = .default
    var errorMessage: String? = nil
    /// Phase 7A: who is signed in, and how many changes haven't reached the server.
    var accountName = ""
    var accountEmail = ""
    var pendingChanges = 0
    var isSigningOut = false
    /// Phase 7B: the account's settings ON THE SERVER (cached for offline reading).
    var account = AccountSettings()
    var isSavingAccount = false
    /// Why the last account change didn't happen (shown in that section).
    var accountError: String? = nil
}

/// Drives Settings. Observes the persisted settings and applies changes through
/// the settings store (`@AppStorage`-backed), plus the cache clear and
/// (Phase 7A) the account: who is signed in, unsent changes, sign out.
@MainActor
@Observable
final class SettingsViewModel {
    private(set) var state = SettingsState()

    /// Selectable cache-expiration windows, in hours.
    static let cacheExpirationOptions = [1, 6, 12, 24, 48, 168]

    private var observeSettings: ObserveSettingsUseCase?
    private var updateTheme: UpdateThemeUseCase?
    private var updateAutoSync: UpdateAutoSyncUseCase?
    private var updateCacheExpiration: UpdateCacheExpirationUseCase?
    private var clearCache: ClearCacheUseCase?
    private var authRepository: (any AuthRepository)?
    private var syncRepository: SyncRepository?
    private var accountSettings: AccountSettingsRepository?
    private var isConfigured = false

    func observe(environment: AppEnvironment) async {
        configure(environment)
        state.accountName = environment.session.account?.name ?? ""
        state.accountEmail = environment.session.account?.email ?? ""
        guard let observeSettings else { return }
        for await settings in observeSettings() {
            state.settings = settings
        }
    }

    /// Phase 7A: the unsent changes, for the Account section and the sign-out warning.
    func observePendingChanges(environment: AppEnvironment) async {
        configure(environment)
        guard let syncRepository else { return }
        for await sync in syncRepository.observeSyncState() {
            state.pendingChanges = sync.pendingChangesCount
        }
    }

    /// Phase 7B: the server-side settings, as last fetched.
    func observeAccountSettings(environment: AppEnvironment) async {
        configure(environment)
        guard let accountSettings else { return }
        Task { try? await accountSettings.refresh() } // the freshest, when online
        for await value in accountSettings.observe() {
            state.account = value
        }
    }

    func setDistanceUnit(_ unit: String) { saveAccount { try await $0.setDistanceUnit(unit) } }
    func setCollaboratorAlerts(_ enabled: Bool) { saveAccount { try await $0.setCollaboratorAlerts(enabled) } }
    func setTripReminders(_ enabled: Bool) { saveAccount { try await $0.setTripReminders(enabled) } }

    /// ONE field PATCHed; done only when the server said so (offline: an error, the old value stays).
    private func saveAccount(_ change: @escaping @MainActor (AccountSettingsRepository) async throws -> Void) {
        guard let accountSettings else { return }
        state.isSavingAccount = true
        state.accountError = nil
        Task {
            do {
                try await change(accountSettings)
            } catch AppError.offline {
                state.accountError = "You're offline: these settings live on your account, so changing them needs a connection."
            } catch {
                state.accountError = (error as? AppError)?.errorDescription ?? error.localizedDescription
            }
            state.isSavingAccount = false
        }
    }

    func setTheme(_ theme: AppTheme) { updateTheme?(theme) }
    func setAutoSync(_ enabled: Bool) { updateAutoSync?(enabled) }
    func setCacheExpiration(hours: Int) { updateCacheExpiration?(hours: hours) }

    func clearCacheNow() {
        do { try clearCache?() }
        catch { state.errorMessage = (error as? AppError)?.errorDescription ?? "Couldn't clear cache." }
    }

    /// Phase 7A: one last push of the outbox (10 s at most), then this phone
    /// forgets the account. RootView then shows the sign-in screen.
    func signOut() async {
        state.isSigningOut = true
        defer { state.isSigningOut = false }
        await authRepository?.logout()
    }

    /// Human label for a cache-expiration option.
    static func expirationLabel(hours: Int) -> String {
        switch hours {
        case 1: "1 hour"
        case let h where h < 24: "\(h) hours"
        case 24: "1 day"
        case let h where h % 24 == 0: "\(h / 24) days"
        default: "\(hours) hours"
        }
    }

    /// Wires the use cases. Called by `observe`, and callable directly (e.g. by
    /// tests) so actions are safe to invoke before the observation loop starts.
    func configure(_ environment: AppEnvironment) {
        guard !isConfigured else { return }
        observeSettings = ObserveSettingsUseCase(repository: environment.settingsRepository)
        updateTheme = UpdateThemeUseCase(repository: environment.settingsRepository)
        updateAutoSync = UpdateAutoSyncUseCase(repository: environment.settingsRepository)
        updateCacheExpiration = UpdateCacheExpirationUseCase(repository: environment.settingsRepository)
        clearCache = ClearCacheUseCase(repository: environment.syncRepository)
        authRepository = environment.authRepository
        syncRepository = environment.syncRepository
        accountSettings = environment.accountSettingsRepository
        isConfigured = true
    }
}
