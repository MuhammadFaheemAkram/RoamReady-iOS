//
//  SavedPlaceRepositoryImpl.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Observes and mutates the saved-places set. Reads come straight from SwiftData,
/// so the Saved tab works with no network at all.
@MainActor
final class SavedPlaceRepositoryImpl: SavedPlaceRepository {
    private let store: PlaceStore
    private let writer: LocalWriter
    private let observer: PersistenceObserver
    private let clock: DateProvider

    init(store: PlaceStore, writer: LocalWriter, observer: PersistenceObserver, clock: DateProvider) {
        self.store = store
        self.writer = writer
        self.observer = observer
        self.clock = clock
    }

    func observeSavedPlaces() -> AsyncStream<[Place]> {
        makeObservedStream(observer: observer) { [store] in
            let entities = (try? store.fetchSaved()) ?? []
            return entities.map(PlaceMapper.toDomain)
        }
    }

    func removeSaved(placeId: String) throws {
        try SavedPlaces.set(placeId: placeId, isSaved: false, store: store, writer: writer, now: clock.now)
    }
}
