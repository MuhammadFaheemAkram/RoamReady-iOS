//
//  PlaceRepositoryImpl.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Coordinates the place store with the API. A refresh installs the city's
/// pack if it changed (it keeps the user-owned `isSaved` flag). Phase 7A:
/// saving is MY data: the flag + a SAVE_PLACE / UNSAVE_PLACE operation, in
/// one save (LocalWriter).
@MainActor
final class PlaceRepositoryImpl: PlaceRepository {
    private let store: PlaceStore
    private let cityStore: CityStore
    private let packSync: PackSync
    private let writer: LocalWriter
    private let observer: PersistenceObserver
    private let clock: DateProvider

    init(
        store: PlaceStore,
        cityStore: CityStore,
        packSync: PackSync,
        writer: LocalWriter,
        observer: PersistenceObserver,
        clock: DateProvider
    ) {
        self.store = store
        self.cityStore = cityStore
        self.packSync = packSync
        self.writer = writer
        self.observer = observer
        self.clock = clock
    }

    func observePlaces(cityId: String) -> AsyncStream<[Place]> {
        makeObservedStream(observer: observer) { [store] in
            let entities = (try? store.fetch(cityId: cityId)) ?? []
            return entities.map(PlaceMapper.toDomain)
        }
    }

    func refreshPlaces(cityId: String) async throws {
        try await packSync.sync(onlyCityId: cityId)
    }

    func setSaved(placeId: String, isSaved: Bool) throws {
        try SavedPlaces.set(placeId: placeId, isSaved: isSaved, store: store, writer: writer, now: clock.now)
    }
}

/// Saving and unsaving, shared by the Places and Saved screens (Phase 7A):
/// the flag and its operation, saved together.
@MainActor
enum SavedPlaces {
    static func set(placeId: String, isSaved: Bool, store: PlaceStore, writer: LocalWriter, now: Date) throws {
        guard let place = try store.fetch(id: placeId) else { throw AppError.notFound }
        guard place.isSaved != isSaved else { return } // already so: nothing to send
        place.isSaved = isSaved
        try writer.queue(isSaved ? .savePlace(placeId) : .unsavePlace(placeId), at: now)
        try writer.commit()
    }
}
