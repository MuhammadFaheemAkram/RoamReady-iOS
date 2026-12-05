//
//  SyncEngine.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation
import Observation
import SwiftData

/// How a sync ended: for the Sync all button and the Sync Center.
enum SyncOutcome: Equatable, Sendable {
    /// `refused`: changes the server refused (the reason is in the Sync Center).
    case synced(refused: Int)
    /// No network or no server: the outbox keeps everything for the next try.
    case offline
    /// No session (signed out, or the refresh token was refused).
    case notLoggedIn
    /// The server answered with an unexpected error (shown to the user).
    case failed(String)
}

/// THE SYNC (Phase 7A, a port of the Android app's SyncEngine.kt). One run:
///
///   1. PUSH   the outbox, oldest first, 100 operations per request
///   2. PULL   what changed on the server since our cursor (my other phones,
///             people I share a trip with), page by page
///   3. PACKS  the catalog: the manifest, then only the packs that changed
///
/// PUSH FIRST: the pull then brings the server's version of what we sent.
///
///   APPLIED   done: removed from the outbox
///   REJECTED  a rule said no (a place already in the trip, a trip someone
///             deleted): removed, the reason shown; our copy is now WRONG, so
///             this sync pulls EVERYTHING and the server's copy replaces ours
///   422       the whole push is malformed (an app bug): sent one by one, so
///             only the bad operation is dropped
///   offline / 5xx / 429: stop, try later. Nothing is lost.
///
/// THE PULL'S ONE RULE: a change for a row that still has an operation in
/// the outbox (edited during this sync) is not applied over it; the next
/// pull brings the merged result. Deletions always apply.
///
/// SINGLE-FLIGHT (from DevJourney iOS): a second call while one runs waits
/// for it, and the running one goes round once more.
@MainActor
@Observable
final class SyncEngine {
    static let batchSize = 100 // the API's limit per push

    private(set) var isSyncing = false
    private(set) var lastOutcome: SyncOutcome?

    @ObservationIgnored private let api: RoamReadyAPI
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let observer: PersistenceObserver
    @ObservationIgnored private let packSync: PackSync
    @ObservationIgnored private let isLoggedIn: () -> Bool
    @ObservationIgnored private let clock: DateProvider
    @ObservationIgnored private var running: Task<SyncOutcome, Never>?
    @ObservationIgnored private var runAgain = false

    init(
        api: RoamReadyAPI,
        context: ModelContext,
        observer: PersistenceObserver,
        packSync: PackSync,
        isLoggedIn: @escaping () -> Bool,
        clock: DateProvider
    ) {
        self.api = api
        self.context = context
        self.observer = observer
        self.packSync = packSync
        self.isLoggedIn = isLoggedIn
        self.clock = clock
    }

    @discardableResult
    func sync() async -> SyncOutcome {
        if let running {
            runAgain = true
            return await running.value
        }
        let task = Task { await self.runUntilQuiet() }
        running = task
        isSyncing = true
        observer.notifyChange() // the Sync Center shows the spinner
        let outcome = await task.value
        running = nil
        isSyncing = false
        lastOutcome = outcome
        observer.notifyChange()
        return outcome
    }

    private func runUntilQuiet() async -> SyncOutcome {
        var outcome: SyncOutcome
        repeat {
            runAgain = false
            outcome = await runOnce()
        } while runAgain && outcome != .offline && outcome != .notLoggedIn
        return outcome
    }

    private func runOnce() async -> SyncOutcome {
        // Both the tokens AND whose data this is (see AuthSession.isLoggedIn).
        guard isLoggedIn() else { return .notLoggedIn }
        var refused: [String] = []
        do {
            try await push(&refused)
            try await pull(fromStart: !refused.isEmpty)
            try await packSync.sync()
            let metadata = try SyncMetadata.load(in: context)
            metadata.lastSuccessfulSync = clock.now
            metadata.lastError = Self.summary(of: refused)
            try context.save()
            return .synced(refused: refused.count)
        } catch AppError.offline {
            // Not reported as an error: being offline isn't a problem.
            try? recordFailure(message: nil)
            return .offline
        } catch AppError.sessionExpired {
            return .notLoggedIn
        } catch AppError.server(_, _, let status) where status == 401 {
            return .notLoggedIn
        } catch {
            let message = Self.message(for: error)
            try? recordFailure(message: message)
            return .failed(message)
        }
    }

    private func recordFailure(message: String?) throws {
        let metadata = try SyncMetadata.load(in: context)
        metadata.lastFailedSync = clock.now
        if let message { metadata.lastError = message }
        try context.save()
    }

    private static func message(for error: Error) -> String {
        switch error {
        case let error as AppError: error.errorDescription ?? "Sync failed."
        case PackDecoder.Failure.unsupportedFormat(let format):
            "The server sends city packs of format \(format); this app reads format \(supportedPackFormat). Please update the app."
        case is PackDecoder.Failure:
            "A city pack failed its check. It was not installed; the next sync downloads it again."
        default: error.localizedDescription
        }
    }

    /// "first problem (and 2 more)": one line for the Sync Center.
    private static func summary(of refused: [String]) -> String? {
        guard let first = refused.first else { return nil }
        return refused.count == 1 ? first : "\(first) (and \(refused.count - 1) more)"
    }

    // MARK: - 1. Push

    private func push(_ refused: inout [String]) async throws {
        while true {
            var descriptor = FetchDescriptor<PendingOperationEntity>(sortBy: [SortDescriptor(\.sequence)])
            descriptor.fetchLimit = Self.batchSize
            let batch = try context.fetch(descriptor).map(Outgoing.init)
            if batch.isEmpty { return }
            do {
                let response = try await api.push(operations: batch.map(\.payload))
                try handle(response.results, &refused)
            } catch AppError.server(_, _, let status) where status == 422 {
                // Malformed (an app bug): one at a time, so only the bad one goes.
                for operation in batch {
                    do {
                        let response = try await api.push(operations: [operation.payload])
                        try handle(response.results, &refused)
                    } catch AppError.server(_, _, let status) where status == 422 {
                        try delete(opIds: [operation.opId])
                        refused.append("A change the server can't read was dropped (\(operation.type)).")
                    }
                }
            }
        }
    }

    private func handle(_ results: [PushResultDTO], _ refused: inout [String]) throws {
        guard !results.isEmpty else { throw AppError.decoding("The server answered no operation") }
        for result in results where result.status != "APPLIED" {
            refused.append(result.message ?? result.reason ?? "A change was refused.")
        }
        try delete(opIds: results.map(\.opId))
    }

    private func delete(opIds: [String]) throws {
        for opId in opIds {
            var descriptor = FetchDescriptor<PendingOperationEntity>(predicate: #Predicate { $0.opId == opId })
            descriptor.fetchLimit = 1
            if let row = try context.fetch(descriptor).first { context.delete(row) }
        }
        try context.save()
    }

    // MARK: - 2. Pull

    private func pull(fromStart: Bool) async throws {
        let metadata = try SyncMetadata.load(in: context)
        // 7B: an app that stores more fields than the pulls so far filled pulls everything once.
        let outdated = metadata.storedFieldsVersion < SyncMetadata.currentFieldsVersion
        let cursor = fromStart || outdated ? nil : metadata.pullCursor
        guard let cursor else {
            try await pullEverything()
            return
        }
        do {
            try await pullDelta(from: cursor)
        } catch AppError.server(_, let code, _) where code == "SYNC_RESET_REQUIRED" {
            // The server doesn't know our cursor (its database was restored): start over.
            try await pullEverything()
        }
    }

    /// Page by page; each page and its cursor are saved by ONE save().
    private func pullDelta(from start: String) async throws {
        var cursor = start
        var hasMore = true
        while hasMore {
            let page = try await api.pull(cursor: cursor)
            let pending = try pendingEntityIds()
            for change in page.changes { try apply(change, pending: pending) }
            try SyncMetadata.load(in: context).pullCursor = page.cursor
            try context.save()
            observer.notifyChange()
            cursor = page.cursor
            hasMore = page.hasMore
        }
    }

    /// Every page first, then ONE save: delete what the server doesn't have
    /// (unless it's still in our outbox), apply what it has, save the cursor.
    private func pullEverything() async throws {
        var changes: [ChangeDTO] = []
        var cursor: String?
        var hasMore = true
        while hasMore {
            let page = try await api.pull(cursor: cursor)
            changes += page.changes
            cursor = page.cursor
            hasMore = page.hasMore
        }
        var serverTrips = Set<String>(), serverStops = Set<String>(), serverSaved = Set<String>()
        for change in changes where !change.deleted {
            switch change.entity {
            case "TRIP": serverTrips.insert(change.id)
            case "STOP": serverStops.insert(change.id)
            case "SAVED_PLACE": serverSaved.insert(change.id)
            default: break
            }
        }
        let pending = try pendingEntityIds()
        for trip in try context.fetch(FetchDescriptor<ItineraryEntity>()) where !serverTrips.contains(trip.id) && !pending.contains(trip.id) {
            context.delete(trip) // its stops go with it (cascade)
        }
        for stop in try context.fetch(FetchDescriptor<ItineraryPlaceEntity>()) {
            let tripId = stop.itinerary?.id ?? ""
            if !serverStops.contains(stop.id) && !pending.contains(stop.id) && !pending.contains(tripId) {
                context.delete(stop)
            }
        }
        for place in try context.fetch(FetchDescriptor<PlaceEntity>(predicate: #Predicate { $0.isSaved })) {
            if !serverSaved.contains(place.id) && !pending.contains(place.id) { place.isSaved = false }
        }
        // 7B: members are never edited here (no outbox): the server's list replaces ours.
        try context.delete(model: TripMemberEntity.self)
        for change in changes { try apply(change, pending: pending) }
        let metadata = try SyncMetadata.load(in: context)
        metadata.pullCursor = cursor
        metadata.storedFieldsVersion = SyncMetadata.currentFieldsVersion
        try context.save()
        observer.notifyChange()
    }

    /// The trips / stops / places that still have an operation waiting.
    private func pendingEntityIds() throws -> Set<String> {
        Set(try context.fetch(FetchDescriptor<PendingOperationEntity>()).map(\.entityId))
    }

    private func apply(_ change: ChangeDTO, pending: Set<String>) throws {
        if !change.deleted && pending.contains(change.id) { return } // ours is newer
        switch change.entity {
        case "SAVED_PLACE":
            if change.deleted {
                try fetchPlace(change.id)?.isSaved = false
            } else if case .savedPlace(let record)? = change.record {
                try storeSaved(record)
            }
        case "TRIP":
            if change.deleted {
                // Deleted, or I'm no longer in it: the trip, its stops and its members go.
                if let trip = try fetchTrip(change.id) { context.delete(trip) }
                try deleteMembers(tripId: change.id)
            } else if case .trip(let record)? = change.record {
                try storeTrip(record)
            }
        case "STOP":
            if change.deleted {
                if let stop = try fetchStop(change.id) { context.delete(stop) }
            } else if case .stop(let record)? = change.record {
                try storeStop(record)
            }
        case "MEMBER":
            // 7B: who is in a trip. The id is "<tripId>:<userId>".
            if change.deleted {
                if let member = try fetchMember(change.id) { context.delete(member) }
            } else if case .member(let record)? = change.record {
                try storeMember(record)
            }
        default:
            break // a kind from a newer server: ignored
        }
    }

    private func storeMember(_ record: MemberRecordDTO) throws {
        let joinedAt = ISODate.parse(record.joinedAt) ?? clock.now
        if let member = try fetchMember("\(record.tripId):\(record.userId)") {
            member.name = record.name
            member.role = record.role
            member.joinedAt = joinedAt
        } else {
            context.insert(TripMemberEntity(tripId: record.tripId, userId: record.userId, name: record.name, role: record.role, joinedAt: joinedAt))
        }
    }

    private func deleteMembers(tripId: String) throws {
        for member in try context.fetch(FetchDescriptor<TripMemberEntity>(predicate: #Predicate { $0.tripId == tripId })) {
            context.delete(member)
        }
    }

    private func fetchMember(_ key: String) throws -> TripMemberEntity? {
        var descriptor = FetchDescriptor<TripMemberEntity>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// The place's saved flag; when its city isn't downloaded yet, a row
    /// from the record's snapshot (the pack replaces it later, keeping the flag).
    private func storeSaved(_ record: SavedPlaceRecordDTO) throws {
        if let place = try fetchPlace(record.placeId) {
            place.isSaved = true
            return
        }
        let dto = PlaceDTO(
            id: record.placeId, cityId: record.cityId, name: record.name, description: record.description,
            category: record.category, imageURL: record.imageUrl, rating: record.rating,
            latitude: record.latitude, longitude: record.longitude
        )
        context.insert(PlaceMapper.makeEntity(from: dto, cityName: record.cityName, now: clock.now, isSaved: true))
    }

    private func storeTrip(_ record: TripRecordDTO) throws {
        let trip: ItineraryEntity
        if let existing = try fetchTrip(record.id) {
            trip = existing
        } else {
            trip = ItineraryEntity(id: record.id, title: record.title, cityId: record.cityId, createdAt: ISODate.parse(record.createdAt) ?? clock.now)
            context.insert(trip)
        }
        trip.title = record.title
        trip.role = record.role
        trip.startDate = record.startDate // 7B
        trip.endDate = record.endDate
    }

    private func storeStop(_ record: StopRecordDTO) throws {
        let stop: ItineraryPlaceEntity
        if let existing = try fetchStop(record.id) {
            stop = existing
        } else {
            guard let trip = try fetchTrip(record.tripId) else { return } // its trip arrives first
            stop = ItineraryPlaceEntity(id: record.id, placeId: record.placeId, name: record.name, isVisited: record.visited, order: 0)
            stop.itinerary = trip
            context.insert(stop)
        }
        stop.name = record.name
        stop.isVisited = record.visited
        stop.visitedAt = record.visitedAt.flatMap(ISODate.parse)
        stop.sortKey = record.sortKey
        stop.latitude = record.latitude
        stop.longitude = record.longitude
        stop.dayIndex = record.dayIndex // 7B
        stop.note = record.note
    }

    private func fetchPlace(_ id: String) throws -> PlaceEntity? {
        var descriptor = FetchDescriptor<PlaceEntity>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchTrip(_ id: String) throws -> ItineraryEntity? {
        var descriptor = FetchDescriptor<ItineraryEntity>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchStop(_ id: String) throws -> ItineraryPlaceEntity? {
        var descriptor = FetchDescriptor<ItineraryPlaceEntity>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}

/// An outbox row copied into a value (the entity may be deleted mid-push).
private struct Outgoing {
    let opId: String
    let type: String
    let payload: Data

    init(_ row: PendingOperationEntity) {
        opId = row.opId
        type = row.type
        payload = row.payload
    }
}

/// The API's ISO-8601 UTC times ("2026-12-04T17:14:46.252Z", fractions optional).
nonisolated enum ISODate {
    static func parse(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}

// MARK: - Scheduling

@MainActor
protocol SyncScheduling: AnyObject {
    /// "Something changed": sync soon (debounced).
    func requestSync()
}

/// When to sync (Phase 7A, from DevJourney iOS): 2 s after the last change
/// (ten quick taps = one sync), at sign-in and launch, when the app comes
/// back to the foreground, and on "Sync all now".
///
/// Android uses WorkManager (it can wait for a network even when the app is
/// closed). iOS has no such guarantee for ordinary apps, so this app syncs
/// when it's opened and after every change; the outbox keeps everything meanwhile.
@MainActor
final class SyncScheduler: SyncScheduling {
    static let debounce: Duration = .seconds(2)

    /// Set after creation (the engine and the writer need each other).
    var engine: SyncEngine?
    private var pending: Task<Void, Never>?

    func requestSync() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            await self?.engine?.sync()
        }
    }

    @discardableResult
    func syncNow() async -> SyncOutcome {
        pending?.cancel()
        return await engine?.sync() ?? .notLoggedIn
    }

    func cancel() {
        pending?.cancel()
    }
}
