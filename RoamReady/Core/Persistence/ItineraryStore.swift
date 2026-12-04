//
//  ItineraryStore.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation
import SwiftData

/// Low-level SwiftData access for itineraries and their stops. Phase 7A: the
/// app's edits go through ItineraryRepositoryImpl + LocalWriter (one save with
/// the outbox operation); these helpers remain for reads and tests.
@MainActor
final class ItineraryStore {
    private let context: ModelContext
    private let observer: PersistenceObserver

    init(context: ModelContext, observer: PersistenceObserver) {
        self.context = context
        self.observer = observer
    }

    func fetchAll() throws -> [ItineraryEntity] {
        let descriptor = FetchDescriptor<ItineraryEntity>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return try context.fetch(descriptor)
    }

    func fetch(id: String) throws -> ItineraryEntity? {
        var descriptor = FetchDescriptor<ItineraryEntity>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @discardableResult
    func create(id: String, title: String, cityId: String, now: Date) throws -> ItineraryEntity {
        let entity = ItineraryEntity(id: id, title: title, cityId: cityId, createdAt: now)
        context.insert(entity)
        try commit()
        return entity
    }

    func addPlace(itineraryId: String, stopId: String, placeId: String, name: String) throws {
        guard let itinerary = try fetch(id: itineraryId) else { throw AppError.notFound }
        let nextOrder = (itinerary.places.map(\.order).max() ?? -1) + 1
        let stop = ItineraryPlaceEntity(id: stopId, placeId: placeId, name: name, isVisited: false, order: nextOrder)
        // Phase 7A: stops are shown by sort key: the key after the last one.
        let lastKey = ItineraryMapper.sortedStops(itinerary.places).last?.sortKey
        stop.sortKey = FractionalIndex.keyBetween(lastKey.flatMap { $0.isEmpty ? nil : $0 }, nil)
        stop.itinerary = itinerary
        itinerary.places.append(stop)
        try commit()
    }

    func removePlace(stopId: String) throws {
        guard let stop = try fetchStop(id: stopId) else { return }
        context.delete(stop)
        try commit()
    }

    func setVisited(stopId: String, isVisited: Bool) throws {
        guard let stop = try fetchStop(id: stopId) else { throw AppError.notFound }
        stop.isVisited = isVisited
        try commit()
    }

    func reorder(itineraryId: String, orderedStopIds: [String]) throws {
        guard let itinerary = try fetch(id: itineraryId) else { throw AppError.notFound }
        let lookup = Dictionary(uniqueKeysWithValues: orderedStopIds.enumerated().map { ($1, $0) })
        let keys = FractionalIndex.keysFor(orderedStopIds.count) // Phase 7A: fresh keys in the new order
        for stop in itinerary.places {
            if let newOrder = lookup[stop.id] {
                stop.order = newOrder
                stop.sortKey = keys[newOrder]
            }
        }
        try commit()
    }

    func delete(id: String) throws {
        guard let itinerary = try fetch(id: id) else { return }
        context.delete(itinerary)
        try commit()
    }

    /// Deletes every itinerary (and its stops, via cascade). Used by "reset demo
    /// data".
    func deleteAll() throws {
        for itinerary in try fetchAll() {
            context.delete(itinerary)
        }
        try commit()
    }

    private func fetchStop(id: String) throws -> ItineraryPlaceEntity? {
        var descriptor = FetchDescriptor<ItineraryPlaceEntity>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func commit() throws {
        do {
            try context.save()
        } catch {
            throw AppError.persistence(error.localizedDescription)
        }
        observer.notifyChange()
    }
}
