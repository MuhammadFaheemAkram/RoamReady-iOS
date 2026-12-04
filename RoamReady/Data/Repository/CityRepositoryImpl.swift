//
//  CityRepositoryImpl.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Coordinates the city store (local source of truth) with the API and
/// settings (cache policy). Reads originate from SwiftData. Phase 7A: a
/// refresh checks the pack manifest and installs only the packs that changed
/// (PackSync), the same path as "Sync all".
@MainActor
final class CityRepositoryImpl: CityRepository {
    private let store: CityStore
    private let packSync: PackSync
    private let observer: PersistenceObserver
    private let settings: SettingsStore
    private let clock: DateProvider

    init(
        store: CityStore,
        packSync: PackSync,
        observer: PersistenceObserver,
        settings: SettingsStore,
        clock: DateProvider
    ) {
        self.store = store
        self.packSync = packSync
        self.observer = observer
        self.settings = settings
        self.clock = clock
    }

    func observeCities() -> AsyncStream<[City]> {
        makeObservedStream(observer: observer) { [store, settings, clock] in
            let now = clock.now
            let policy = settings.current.cachePolicy
            let entities = (try? store.fetchAll()) ?? []
            return entities.map { CityMapper.toDomain($0, now: now, policy: policy) }
        }
    }

    func observeCity(id: String) -> AsyncStream<City?> {
        makeObservedStream(observer: observer) { [store, settings, clock] in
            let now = clock.now
            let policy = settings.current.cachePolicy
            guard let entity = try? store.fetch(id: id) else { return nil }
            return CityMapper.toDomain(entity, now: now, policy: policy)
        }
    }

    func refreshCities() async throws {
        try await packSync.sync()
    }

    func refreshCity(id: String) async throws {
        try await packSync.sync(onlyCityId: id)
    }
}
