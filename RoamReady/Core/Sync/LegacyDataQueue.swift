//
//  LegacyDataQueue.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation
import SwiftData

/// THE UPGRADE FROM v1 (Phase 7A), run once at launch, before any sync.
///
/// SwiftData already kept v1's rows (a lightweight migration: the new
/// properties have defaults). What it can't know is that they have never
/// been on a server. This turns them into outbox operations, in order:
///
///   saved places         SAVE_PLACE ...
///   each trip            CREATE_TRIP, then ADD_STOP for each stop (v1's
///                        `order` 0, 1, 2 -> sort keys V, W, X), and
///                        SET_STOP_VISITED for the ticked ones
///
/// AND THE IDS ARE LOWERCASED. v1 made them with `UUID().uuidString`
/// (uppercase); the server stores UUIDs lowercase and the pull sends them
/// back that way, so an uppercase id here would come back as a stranger.
///
/// The first account that signs in on this phone receives them (as on
/// Android). A fresh install has nothing to queue: it only sets the flag.
/// (Android does this inside its Room migration, MIGRATION_1_2.)
@MainActor
enum LegacyDataQueue {
    static func run(context: ModelContext, writer: LocalWriter, now: Date) throws {
        let metadata = try SyncMetadata.load(in: context)
        guard !metadata.legacyQueued else { return }

        let saved = try context.fetch(FetchDescriptor<PlaceEntity>(
            predicate: #Predicate { $0.isSaved },
            sortBy: [SortDescriptor(\.name)]
        ))
        for place in saved {
            try writer.queue(.savePlace(place.id), at: now)
        }

        let trips = try context.fetch(FetchDescriptor<ItineraryEntity>(sortBy: [SortDescriptor(\.createdAt)]))
        for trip in trips {
            trip.id = trip.id.lowercased()
            let title = SyncOperation.cleanTitle(trip.title)
            trip.title = title
            try writer.queue(.createTrip(tripId: trip.id, cityId: trip.cityId, title: title), at: now)

            let stops = trip.places.sorted { $0.order < $1.order }
            let keys = FractionalIndex.keysFor(stops.count)
            for (index, stop) in stops.enumerated() {
                stop.id = stop.id.lowercased()
                stop.sortKey = keys[index]
                try writer.queue(.addStop(stopId: stop.id, tripId: trip.id, placeId: stop.placeId, sortKey: keys[index]), at: now)
                if stop.isVisited {
                    try writer.queue(.setStopVisited(stopId: stop.id, visited: true, visitedAt: nil), at: now)
                }
            }
        }
        metadata.legacyQueued = true
        try writer.commit()
    }
}

/// Sign-out (Phase 7A): forget everything that belongs to the ACCOUNT, keep
/// what belongs to everyone.
///
///   deleted  trips and stops, the saved flags, the outbox, the pull cursor
///   kept     the catalog and its packs: the next person to sign in on this
///            phone doesn't download them again
///
/// Unsent changes are lost: Settings warns before signing out.
@MainActor
enum LocalUserData {
    static func clear(_ context: ModelContext, observer: PersistenceObserver) throws {
        try context.delete(model: ItineraryEntity.self) // stops cascade
        try context.delete(model: ItineraryPlaceEntity.self)
        try context.delete(model: PendingOperationEntity.self)
        try context.delete(model: TripMemberEntity.self) // 7B
        for place in try context.fetch(FetchDescriptor<PlaceEntity>(predicate: #Predicate { $0.isSaved })) {
            if place.city == nil {
                context.delete(place) // a snapshot of a place no longer in the catalog
            } else {
                place.isSaved = false
            }
        }
        let metadata = try SyncMetadata.load(in: context)
        metadata.pullCursor = nil
        metadata.lastError = nil
        metadata.lastSuccessfulSync = nil
        metadata.lastFailedSync = nil
        try context.save()
        observer.notifyChange()
    }
}
