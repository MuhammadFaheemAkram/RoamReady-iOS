//
//  SyncRepositoryImpl.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Computes the combined `SyncState` and orchestrates full syncs and cache
/// clears. This is the brain of the Sync Center: it reads counts and freshness
/// from the local stores, connectivity from the network monitor, and history
/// from sync metadata — never letting the network directly drive the UI.
@MainActor
final class SyncRepositoryImpl: SyncRepository {
    private let cityStore: CityStore
    private let placeStore: PlaceStore
    private let itineraryStore: ItineraryStore
    private let metadataStore: SyncMetadataStore
    private let engine: SyncEngine
    private let networkMonitor: NetworkMonitor
    private let settings: SettingsStore
    private let observer: PersistenceObserver
    private let clock: DateProvider

    init(
        cityStore: CityStore,
        placeStore: PlaceStore,
        itineraryStore: ItineraryStore,
        metadataStore: SyncMetadataStore,
        engine: SyncEngine,
        networkMonitor: NetworkMonitor,
        settings: SettingsStore,
        observer: PersistenceObserver,
        clock: DateProvider
    ) {
        self.cityStore = cityStore
        self.placeStore = placeStore
        self.itineraryStore = itineraryStore
        self.metadataStore = metadataStore
        self.engine = engine
        self.networkMonitor = networkMonitor
        self.settings = settings
        self.observer = observer
        self.clock = clock
    }

    /// Sync state is derived from the local stores, sync metadata, and the
    /// current connectivity snapshot — all read inside the observed fetch. It
    /// re-emits on any store change. Live connectivity toggles are observed
    /// separately by view models (via `ObserveConnectivityUseCase`) so this
    /// stream stays purely store-driven and free of long-lived tasks.
    func observeSyncState() -> AsyncStream<SyncState> {
        makeObservedStream(observer: observer) { [weak self] in
            self?.currentState() ?? .empty
        }
    }

    /// Phase 7A: "Sync all now" runs THE sync (push my changes, pull everyone
    /// else's, then the city packs), the same one the app runs by itself.
    func syncAll() async throws {
        switch await engine.sync() {
        case .synced: return
        case .offline: throw AppError.offline
        case .notLoggedIn: throw AppError.sessionExpired
        case .failed(let message): throw AppError.server(message: message, code: "SYNC_FAILED", statusCode: 0)
        }
    }

    /// Forget the downloaded catalog (cities, unsaved places, which packs we
    /// hold, the manifest's ETag): the next sync downloads every pack again.
    /// Saved places and trips are MY data and stay.
    func clearCache() throws {
        // Protect saved places from the cascade delete, drop everything else.
        try placeStore.detachSavedFromCities()
        try placeStore.deleteUnsaved()
        try cityStore.deleteAll()
        try metadataStore.forgetCatalog()
    }

    // MARK: - State

    private func currentState() -> SyncState {
        let now = clock.now
        let policy = settings.current.cachePolicy
        let cities = (try? cityStore.fetchAll()) ?? []
        let oldestUpdate = cities.map(\.lastUpdated).min()
        let cacheStatus: CacheStatus = cities.isEmpty ? .empty : policy.status(lastUpdated: oldestUpdate, now: now)
        let metadata = (try? metadataStore.fetch()) ?? nil

        return SyncState(
            isOnline: networkMonitor.isCurrentlyOnline,
            isSyncing: engine.isSyncing,
            lastSuccessfulSync: metadata?.lastSuccessfulSync,
            lastFailedSync: metadata?.lastFailedSync,
            cacheStatus: cacheStatus,
            cachedCitiesCount: cities.count,
            cachedPlacesCount: (try? placeStore.count()) ?? 0,
            savedPlacesCount: (try? placeStore.savedCount()) ?? 0,
            pendingChangesCount: (try? metadataStore.pendingCount()) ?? 0,
            lastError: metadata?.lastError
        )
    }
}
