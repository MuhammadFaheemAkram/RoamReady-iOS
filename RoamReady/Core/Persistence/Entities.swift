//
//  Entities.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation
import SwiftData

/// SwiftData persistence model for a city.
///
/// Note the property is named `summary` rather than `description`: SwiftData
/// models bridge onto `NSManagedObject`, whose `NSObject.description` would clash
/// with a stored `description` property. Mappers translate `summary` ↔ the domain
/// `City.description`.
@Model
final class CityEntity {
    @Attribute(.unique) var id: String
    var name: String
    var country: String
    var summary: String
    var imageURLString: String?
    var travelTips: [String]
    /// When this record was last written from the remote service — the basis for
    /// all cache-freshness calculations. Phase 7A: when the server last
    /// CONFIRMED it (a pack download, or a manifest check that said "unchanged").
    var lastUpdated: Date

    // Phase 7A (from the city's pack). Defaults: what a v1 row gets in the
    // lightweight migration, until the first pack download replaces it.
    var latitude: Double = 0
    var longitude: Double = 0
    var timeZone: String = "UTC"
    var placeCount: Int = 0
    /// The server's content version of this city.
    var version: Int = 0

    @Relationship(deleteRule: .cascade, inverse: \PlaceEntity.city)
    var places: [PlaceEntity]

    init(
        id: String,
        name: String,
        country: String,
        summary: String,
        imageURLString: String?,
        travelTips: [String],
        lastUpdated: Date,
        places: [PlaceEntity] = []
    ) {
        self.id = id
        self.name = name
        self.country = country
        self.summary = summary
        self.imageURLString = imageURLString
        self.travelTips = travelTips
        self.lastUpdated = lastUpdated
        self.places = places
    }
}

/// SwiftData persistence model for a place. `cityName` is denormalised so saved
/// places survive a city-cache clear and remain groupable offline.
@Model
final class PlaceEntity {
    @Attribute(.unique) var id: String
    var cityId: String
    var cityName: String
    var name: String
    var summary: String
    var categoryRaw: String
    var imageURLString: String?
    var rating: Double
    /// Phase 7A: MY data, synced (SAVE_PLACE / UNSAVE_PLACE through the outbox).
    var isSaved: Bool
    var lastUpdated: Date

    // Phase 7A.
    var latitude: Double = 0
    var longitude: Double = 0
    /// "© OpenStreetMap contributors" for imported places.
    var attribution: String?

    var city: CityEntity?

    init(
        id: String,
        cityId: String,
        cityName: String,
        name: String,
        summary: String,
        categoryRaw: String,
        imageURLString: String?,
        rating: Double,
        isSaved: Bool,
        lastUpdated: Date,
        city: CityEntity? = nil
    ) {
        self.id = id
        self.cityId = cityId
        self.cityName = cityName
        self.name = name
        self.summary = summary
        self.categoryRaw = categoryRaw
        self.imageURLString = imageURLString
        self.rating = rating
        self.isSaved = isSaved
        self.lastUpdated = lastUpdated
        self.city = city
    }
}

/// SwiftData model for an itinerary and its ordered stops.
///
/// Phase 7A: synced with the server's trips. `id` is a lowercase UUID, the
/// SAME id on the server. `role` is MY role in it (OWNER, EDITOR, VIEWER).
@Model
final class ItineraryEntity {
    @Attribute(.unique) var id: String
    var title: String
    var cityId: String
    var createdAt: Date
    var role: String = "OWNER"
    /// Phase 7B: calendar days IN THE CITY ("2027-05-12"), both or neither.
    var startDate: String?
    var endDate: String?

    @Relationship(deleteRule: .cascade, inverse: \ItineraryPlaceEntity.itinerary)
    var places: [ItineraryPlaceEntity]

    init(id: String, title: String, cityId: String, createdAt: Date, places: [ItineraryPlaceEntity] = []) {
        self.id = id
        self.title = title
        self.cityId = cityId
        self.createdAt = createdAt
        self.places = places
    }
}

/// One stop. Phase 7A: ordered by `sortKey` (a fractional index, the
/// server's order) instead of `order`; v1's `order` is turned into keys once
/// (`LegacyDataQueue`) and then no longer read.
@Model
final class ItineraryPlaceEntity {
    @Attribute(.unique) var id: String
    var placeId: String
    var name: String
    var isVisited: Bool
    var order: Int
    var sortKey: String = ""
    var visitedAt: Date?
    var latitude: Double = 0
    var longitude: Double = 0
    /// Phase 7B: the day of the trip (1 = the first), nil = not scheduled; a short note.
    var dayIndex: Int?
    var note: String?

    var itinerary: ItineraryEntity?

    init(id: String, placeId: String, name: String, isVisited: Bool, order: Int, itinerary: ItineraryEntity? = nil) {
        self.id = id
        self.placeId = placeId
        self.name = name
        self.isVisited = isVisited
        self.order = order
        self.itinerary = itinerary
    }
}

/// Single-row model recording the outcome of sync operations. Persisting this in
/// SwiftData (rather than `UserDefaults`) keeps sync history alongside the data
/// it describes and lets the Sync Center observe it as part of the store.
@Model
final class SyncMetadata {
    /// Stable identifier for the single metadata row.
    @Attribute(.unique) var id: String
    var lastSuccessfulSync: Date?
    var lastFailedSync: Date?

    // Phase 7A: the sync's bookmarks. In the store, not UserDefaults, so the
    // cursor is saved by the SAME save() as the changes it covers.
    /// Where the last pull stopped (opaque, from the server).
    var pullCursor: String?
    /// The pack manifest's ETag, for If-None-Match (a 304 = nothing new).
    var manifestEtag: String?
    /// The last thing the server refused (shown in the Sync Center).
    var lastError: String?
    /// v1's trips and saved places were put in the outbox (once, after the upgrade).
    var legacyQueued: Bool = false
    /// Phase 7B: which version of the app's stored fields the pulls so far
    /// filled. 7A's pulls already carried trip dates, stop days, notes and
    /// members, but 7A had nowhere to keep them, and its cursor moved past
    /// them. Below `SyncMetadata.currentFieldsVersion`, the next sync pulls
    /// everything once (Android: MIGRATION_2_3 resets the cursor).
    var storedFieldsVersion: Int = 0

    /// Phase 7B stores trip dates, stop days and notes, and members: version 2.
    nonisolated static let currentFieldsVersion = 2

    init(id: String = "singleton", lastSuccessfulSync: Date? = nil, lastFailedSync: Date? = nil) {
        self.id = id
        self.lastSuccessfulSync = lastSuccessfulSync
        self.lastFailedSync = lastFailedSync
    }
}

/// THE OUTBOX (Phase 7A): every change the server hasn't accepted yet, as the
/// OPERATION the API expects, in the order it happened (`sequence`).
/// Written by the SAME save() as the change itself (LocalWriter).
@Model
final class PendingOperationEntity {
    @Attribute(.unique) var opId: String
    var type: String
    /// The trip / stop / place it's about. (Not `entity`: that name clashes
    /// with NSManagedObject.entity and crashes save().)
    var entityId: String
    /// The operation's JSON, exactly as it will be pushed.
    var payload: Data
    var createdAt: Date
    var sequence: Int

    init(opId: String, type: String, entityId: String, payload: Data, createdAt: Date, sequence: Int) {
        self.opId = opId
        self.type = type
        self.entityId = entityId
        self.payload = payload
        self.createdAt = createdAt
        self.sequence = sequence
    }
}

/// Phase 7B: one person in a trip, as the server says (MEMBER changes of
/// the pull). Never edited here, so never in the outbox: sharing actions go
/// to the server first, and the pull brings the result.
@Model
final class TripMemberEntity {
    /// "<tripId>:<userId>", the change's id in the pull.
    @Attribute(.unique) var key: String
    var tripId: String
    var userId: String
    var name: String
    /// OWNER, EDITOR or VIEWER.
    var role: String
    var joinedAt: Date

    init(tripId: String, userId: String, name: String, role: String, joinedAt: Date) {
        self.key = "\(tripId):\(userId)"
        self.tripId = tripId
        self.userId = userId
        self.name = name
        self.role = role
        self.joinedAt = joinedAt
    }
}

/// Which pack (SHA-256) of each city is installed (Phase 7A).
@Model
final class CityPackEntity {
    @Attribute(.unique) var cityId: String
    var sha256: String
    var version: Int
    var installedAt: Date

    init(cityId: String, sha256: String, version: Int, installedAt: Date) {
        self.cityId = cityId
        self.sha256 = sha256
        self.version = version
        self.installedAt = installedAt
    }
}
