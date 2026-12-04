//
//  SettingsUseCases.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Observe user settings from the settings store.
struct ObserveSettingsUseCase {
    let repository: SettingsRepository
    func callAsFunction() -> AsyncStream<AppSettings> { repository.observeSettings() }
}

/// Update the appearance theme.
struct UpdateThemeUseCase {
    let repository: SettingsRepository
    func callAsFunction(_ theme: AppTheme) { repository.setTheme(theme) }
}

/// Toggle automatic syncing.
struct UpdateAutoSyncUseCase {
    let repository: SettingsRepository
    func callAsFunction(_ enabled: Bool) { repository.setAutoSync(enabled) }
}

/// Update the cache-expiration window (in hours).
struct UpdateCacheExpirationUseCase {
    let repository: SettingsRepository
    func callAsFunction(hours: Int) { repository.setCacheExpirationHours(hours) }
}
