//
//  SyncState.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// A snapshot of everything the Sync Center needs to render: connectivity, sync
/// progress/history, cache freshness, and cached-item counts. Computed from the
/// network monitor, the local stores, and the persisted sync metadata.
nonisolated struct SyncState: Sendable, Equatable {
    var isOnline: Bool
    var isSyncing: Bool
    var lastSuccessfulSync: Date?
    var lastFailedSync: Date?
    var cacheStatus: CacheStatus
    var cachedCitiesCount: Int
    var cachedPlacesCount: Int
    var savedPlacesCount: Int
    /// Phase 7A: changes in the outbox, not yet accepted by the server.
    var pendingChangesCount: Int = 0
    /// Phase 7A: the last thing the server refused, or the last sync error.
    var lastError: String?

    static let empty = SyncState(
        isOnline: true,
        isSyncing: false,
        lastSuccessfulSync: nil,
        lastFailedSync: nil,
        cacheStatus: .empty,
        cachedCitiesCount: 0,
        cachedPlacesCount: 0,
        savedPlacesCount: 0
    )
}

/// The user's chosen appearance, persisted in settings and applied app-wide.
nonisolated enum AppTheme: String, CaseIterable, Sendable, Equatable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// User-configurable settings, observed as a value type by the UI.
nonisolated struct AppSettings: Sendable, Equatable {
    var theme: AppTheme
    var autoSyncEnabled: Bool
    /// Cache-expiration window in hours; converted to a `CachePolicy` when read.
    var cacheExpirationHours: Int

    static let `default` = AppSettings(theme: .system, autoSyncEnabled: true, cacheExpirationHours: 24)

    var cachePolicy: CachePolicy {
        CachePolicy(expiration: .seconds(cacheExpirationHours * 60 * 60))
    }
}
