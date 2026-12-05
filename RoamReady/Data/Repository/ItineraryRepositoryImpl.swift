//
//  ItineraryRepositoryImpl.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation
import SwiftData

/// Trips and stops (Phase 7A: synced). Each change = the SwiftData rows + ONE
/// operation, saved together (LocalWriter). The screens observe the store,
/// so they update at once, online or not; the sync sends the operations later.
///
///   create   CREATE_TRIP      (a lowercase UUID made here: the server keeps it)
///   rename   RENAME_TRIP
///   delete   DELETE_TRIP      (owner only; the stops go with it)
///   add      ADD_STOP         (a new stop id, the key after the last stop)
///   remove   REMOVE_STOP
///   visited  SET_STOP_VISITED (with the time it was ticked)
///   reorder  MOVE_STOP        (only the stops that really moved: usually ONE)
///   dates    SET_TRIP_DATES   (7B; both or neither, <= 30 days)
///   day      SET_STOP_DAY     (7B)
///   note     SET_STOP_NOTE    (7B)
///   apply    the server's proposals (Optimize, Split into days) as MOVE_STOP / SET_STOP_DAY
@MainActor
final class ItineraryRepositoryImpl: ItineraryRepository {
    private let store: ItineraryStore
    private let writer: LocalWriter
    private let observer: PersistenceObserver
    private let clock: DateProvider
    private let makeID: @Sendable () -> String

    init(
        store: ItineraryStore,
        writer: LocalWriter,
        observer: PersistenceObserver,
        clock: DateProvider,
        makeID: @escaping @Sendable () -> String = { newEntityID() }
    ) {
        self.store = store
        self.writer = writer
        self.observer = observer
        self.clock = clock
        self.makeID = makeID
    }

    func observeItineraries() -> AsyncStream<[Itinerary]> {
        makeObservedStream(observer: observer) { [store] in
            let entities = (try? store.fetchAll()) ?? []
            return entities.map(ItineraryMapper.toDomain)
        }
    }

    func observeItineraries(cityId: String) -> AsyncStream<[Itinerary]> {
        makeObservedStream(observer: observer) { [store] in
            let entities = (try? store.fetchAll()) ?? []
            return entities.filter { $0.cityId == cityId }.map(ItineraryMapper.toDomain)
        }
    }

    @discardableResult
    func createItinerary(title: String, cityId: String) throws -> String {
        let clean = SyncOperation.cleanTitle(title)
        guard !clean.isEmpty else { throw AppError.server(message: "Give the trip a title.", code: "TITLE", statusCode: 0) }
        let id = makeID()
        let now = clock.now
        writer.context.insert(ItineraryEntity(id: id, title: clean, cityId: cityId, createdAt: now))
        try writer.queue(.createTrip(tripId: id, cityId: cityId, title: clean), at: now)
        try writer.commit()
        return id
    }

    func renameItinerary(id: String, title: String) throws {
        let clean = SyncOperation.cleanTitle(title)
        guard !clean.isEmpty else { return }
        let trip = try editableTrip(id)
        trip.title = clean
        try writer.queue(.renameTrip(tripId: id, title: clean), at: clock.now)
        try writer.commit()
    }

    func addPlace(itineraryId: String, place: Place) throws {
        let trip = try editableTrip(itineraryId)
        let stops = ItineraryMapper.sortedStops(trip.places)
        guard !stops.contains(where: { $0.placeId == place.id }) else { return } // already in the trip
        let stopId = makeID()
        let sortKey = FractionalIndex.keyBetween(stops.last?.sortKey.nilIfEmpty, nil) // at the end
        let stop = ItineraryPlaceEntity(id: stopId, placeId: place.id, name: place.name, isVisited: false, order: stops.count)
        stop.sortKey = sortKey
        stop.latitude = place.latitude // 7B: the route is computed here
        stop.longitude = place.longitude
        stop.itinerary = trip
        trip.places.append(stop)
        try writer.queue(.addStop(stopId: stopId, tripId: itineraryId, placeId: place.id, sortKey: sortKey), at: clock.now)
        try writer.commit()
    }

    func removeStop(stopId: String) throws {
        guard let stop = try fetchStop(stopId) else { return }
        if let trip = stop.itinerary { _ = try editableTrip(trip.id) }
        writer.context.delete(stop)
        try writer.queue(.removeStop(stopId), at: clock.now)
        try writer.commit()
    }

    func setVisited(stopId: String, isVisited: Bool) throws {
        guard let stop = try fetchStop(stopId) else { throw AppError.notFound }
        if let trip = stop.itinerary { _ = try editableTrip(trip.id) }
        let now = clock.now
        stop.isVisited = isVisited
        stop.visitedAt = isVisited ? now : nil
        try writer.queue(.setStopVisited(stopId: stopId, visited: isVisited, visitedAt: stop.visitedAt), at: now)
        try writer.commit()
    }

    /// Drag and drop gives the whole new order; only the stops that really
    /// moved get a new key between their neighbours (usually ONE MOVE_STOP).
    func reorder(itineraryId: String, orderedStopIds: [String]) throws {
        let trip = try editableTrip(itineraryId)
        let byId = Dictionary(trip.places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let newOrder = orderedStopIds.compactMap { byId[$0] }.map { (id: $0.id, key: $0.sortKey) }
        let moves = FractionalIndex.movesFor(newOrder: newOrder)
        guard !moves.isEmpty else { return }
        let now = clock.now
        for move in moves {
            byId[move.id]?.sortKey = move.key
            try writer.queue(.moveStop(stopId: move.id, sortKey: move.key), at: now)
        }
        try writer.commit()
    }

    func deleteItinerary(id: String) throws {
        guard let trip = try store.fetch(id: id) else { return }
        guard trip.role == "OWNER" else {
            throw AppError.server(message: "Only the trip's owner can delete it.", code: "INSUFFICIENT_ROLE", statusCode: 0)
        }
        writer.context.delete(trip)
        try writer.queue(.deleteTrip(id), at: clock.now)
        try writer.commit()
    }

    // MARK: Phase 7B: dates, days, notes, proposals

    /// Calendar dates in the trip's city, both or neither. Shortening the trip
    /// un-schedules the stops on days that no longer exist (the server does
    /// the same, so phone and server agree before the next pull).
    func setDates(itineraryId: String, startDate: String?, endDate: String?) throws {
        guard (startDate == nil) == (endDate == nil) else { throw Self.refused("Choose both a first and a last day.") }
        var days = 0
        if let startDate, let endDate {
            guard let start = CivilDate(startDate), let end = CivilDate(endDate) else { throw Self.refused("Those aren't dates.") }
            guard !(end < start) else { throw Self.refused("The last day is before the first.") }
            days = TripDays.dayCount(start, end)
            guard days <= TripDays.maxTripDays else { throw Self.refused("A trip can be up to \(TripDays.maxTripDays) days long.") }
        }
        let trip = try editableTrip(itineraryId)
        trip.startDate = startDate
        trip.endDate = endDate
        for stop in trip.places {
            if let day = stop.dayIndex, day > days { stop.dayIndex = nil }
        }
        try writer.queue(.setTripDates(tripId: itineraryId, startDate: startDate, endDate: endDate), at: clock.now)
        try writer.commit()
    }

    func setStopDay(stopId: String, dayIndex: Int?) throws {
        guard let stop = try fetchStop(stopId), let tripId = stop.itinerary?.id else { throw AppError.notFound }
        let trip = try editableTrip(tripId)
        if let dayIndex {
            guard let start = trip.startDate.flatMap(CivilDate.init), let end = trip.endDate.flatMap(CivilDate.init) else {
                throw Self.refused("Give the trip dates before planning its days.")
            }
            let days = TripDays.dayCount(start, end)
            guard (1...days).contains(dayIndex) else { throw Self.refused("This trip has \(days) day(s).") }
        }
        stop.dayIndex = dayIndex
        try writer.queue(.setStopDay(stopId: stopId, dayIndex: dayIndex), at: clock.now)
        try writer.commit()
    }

    func setStopNote(stopId: String, note: String?) throws {
        guard let stop = try fetchStop(stopId), let tripId = stop.itinerary?.id else { throw AppError.notFound }
        _ = try editableTrip(tripId)
        let clean = SyncOperation.cleanNote(note)
        stop.note = clean
        try writer.queue(.setStopNote(stopId: stopId, note: clean), at: clock.now)
        try writer.commit()
    }

    /// The server's proposals (Optimize route, Split into days), APPLIED like
    /// the traveller's own edits: locally at once, and each pushed with a new
    /// opId. One save: never half an optimization.
    func applyProposals(itineraryId: String, proposals: [ProposedOperation]) throws {
        let trip = try editableTrip(itineraryId)
        let stops = Dictionary(trip.places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let now = clock.now
        for proposal in proposals {
            guard let stop = stops[proposal.stopId], let operation = SyncOperation.fromProposal(proposal) else { continue }
            switch proposal.type {
            case "MOVE_STOP": stop.sortKey = proposal.sortKey ?? stop.sortKey
            case "SET_STOP_DAY": stop.dayIndex = proposal.dayIndex
            default: continue
            }
            try writer.queue(operation, at: now)
        }
        try writer.commit()
    }

    private static func refused(_ message: String) -> AppError {
        AppError.server(message: message, code: "INVALID", statusCode: 0)
    }

    /// A trip I may change: it exists, and I'm its owner or an editor.
    private func editableTrip(_ id: String) throws -> ItineraryEntity {
        guard let trip = try store.fetch(id: id) else { throw AppError.notFound }
        guard trip.role != "VIEWER" else {
            throw AppError.server(message: "You can view this trip, but not change it.", code: "INSUFFICIENT_ROLE", statusCode: 0)
        }
        return trip
    }

    private func fetchStop(_ id: String) throws -> ItineraryPlaceEntity? {
        var descriptor = FetchDescriptor<ItineraryPlaceEntity>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try writer.context.fetch(descriptor).first
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
