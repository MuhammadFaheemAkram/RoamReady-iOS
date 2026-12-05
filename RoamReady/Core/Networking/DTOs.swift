//
//  DTOs.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

// MARK: - Catalog (inside a city pack)

/// Wire model for a city. Phase 7A: the RoamReady API's shape (it kept the
/// fields v1's bundled JSON had, as `imageUrl`), plus coordinates, time zone
/// and version. New fields are optional / defaulted, so an older server or a
/// field added later never breaks decoding.
nonisolated struct CityDTO: Codable, Sendable, Equatable {
    let id: String
    let name: String
    let country: String
    let description: String
    let imageURL: String?
    let travelTips: [String]
    var latitude: Double = 0
    var longitude: Double = 0
    /// The city's clock ("Europe/Lisbon"): trip days are counted in it (7B).
    var timeZone: String = "UTC"
    var placeCount: Int = 0
    /// Goes up by one whenever the city or one of its places changes.
    var version: Int = 0

    enum CodingKeys: String, CodingKey {
        case id, name, country, description, travelTips, latitude, longitude, timeZone, placeCount, version
        case imageURL = "imageUrl"
    }

    init(
        id: String, name: String, country: String, description: String, imageURL: String?, travelTips: [String],
        latitude: Double = 0, longitude: Double = 0, timeZone: String = "UTC", placeCount: Int = 0, version: Int = 0
    ) {
        self.id = id
        self.name = name
        self.country = country
        self.description = description
        self.imageURL = imageURL
        self.travelTips = travelTips
        self.latitude = latitude
        self.longitude = longitude
        self.timeZone = timeZone
        self.placeCount = placeCount
        self.version = version
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        country = try c.decode(String.self, forKey: .country)
        description = try c.decode(String.self, forKey: .description)
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL)
        travelTips = try c.decodeIfPresent([String].self, forKey: .travelTips) ?? []
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude) ?? 0
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude) ?? 0
        timeZone = try c.decodeIfPresent(String.self, forKey: .timeZone) ?? "UTC"
        placeCount = try c.decodeIfPresent(Int.self, forKey: .placeCount) ?? 0
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 0
    }
}

/// Wire model for a place (Phase 7A: + coordinates and attribution).
nonisolated struct PlaceDTO: Codable, Sendable, Equatable {
    let id: String
    let cityId: String
    let name: String
    let description: String
    /// LANDMARK, MUSEUM, FOOD, ... (the app lowercases it into PlaceCategory).
    let category: String
    let imageURL: String?
    let rating: Double
    var latitude: Double = 0
    var longitude: Double = 0
    /// "© OpenStreetMap contributors" for imported places (the ODbL asks for it).
    var attribution: String?

    enum CodingKeys: String, CodingKey {
        case id, cityId, name, description, category, rating, latitude, longitude, attribution
        case imageURL = "imageUrl"
    }

    init(
        id: String, cityId: String, name: String, description: String, category: String, imageURL: String?, rating: Double,
        latitude: Double = 0, longitude: Double = 0, attribution: String? = nil
    ) {
        self.id = id
        self.cityId = cityId
        self.name = name
        self.description = description
        self.category = category
        self.imageURL = imageURL
        self.rating = rating
        self.latitude = latitude
        self.longitude = longitude
        self.attribution = attribution
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        cityId = try c.decode(String.self, forKey: .cityId)
        name = try c.decode(String.self, forKey: .name)
        description = try c.decode(String.self, forKey: .description)
        category = try c.decode(String.self, forKey: .category)
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL)
        rating = try c.decode(Double.self, forKey: .rating)
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude) ?? 0
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude) ?? 0
        attribution = try c.decodeIfPresent(String.self, forKey: .attribution)
    }
}

// MARK: - City packs (GET /packs/manifest, then each pack file)

/// Which pack of each city is current. `format` is the pack's JSON layout:
/// this version reads 2 (`supportedPackFormat`); a newer one means "update the app".
nonisolated struct PackManifestDTO: Decodable, Sendable {
    let format: Int
    let packs: [PackEntryDTO]
}

nonisolated struct PackEntryDTO: Decodable, Sendable, Equatable {
    let cityId: String
    let cityName: String
    let version: Int
    /// SHA-256 (hex) of the UNCOMPRESSED JSON: checked after gunzip.
    let sha256: String
    /// Immutable; an absolute PATH on the server ("/static/packs/lisbon.3f9c….json.gz").
    let url: String
    let gzipBytes: Int
    let placeCount: Int
}

/// One pack, after gunzip: the city and ALL its places, as the API returns them.
nonisolated struct CityPackDTO: Decodable, Sendable {
    let format: Int
    let city: CityDTO
    let places: [PlaceDTO]
}

nonisolated let supportedPackFormat = 2

// MARK: - Sync (POST /me/sync/push, GET /me/sync/pull)

nonisolated struct PushResponseDTO: Decodable, Sendable {
    let results: [PushResultDTO]
}

nonisolated struct PushResultDTO: Decodable, Sendable, Equatable {
    let opId: String
    /// APPLIED or REJECTED.
    let status: String
    /// Why it was rejected: a code (TRIP_NOT_FOUND, DUPLICATE_PLACE, ...).
    let reason: String?
    /// The same, for a person (shown in the Sync Center).
    let message: String?
}

nonisolated struct PullResponseDTO: Decodable, Sendable {
    let changes: [ChangeDTO]
    /// Opaque: sent back as ?cursor= next time.
    let cursor: String
    let hasMore: Bool
}

/// "This row is now like this" (or "this row is gone"). The record's shape
/// depends on `entity`, so it is decoded after reading `entity`.
nonisolated struct ChangeDTO: Decodable, Sendable {
    enum Record: Sendable {
        case savedPlace(SavedPlaceRecordDTO)
        case trip(TripRecordDTO)
        case stop(StopRecordDTO)
        /// Phase 7B: who is in a trip.
        case member(MemberRecordDTO)
        /// A kind from a newer server: ignored.
        case other
    }

    /// SAVED_PLACE, TRIP, STOP or MEMBER.
    let entity: String
    /// placeId for SAVED_PLACE, a UUID for TRIP and STOP, "<tripId>:<userId>" for MEMBER.
    let id: String
    let deleted: Bool
    let record: Record?

    enum CodingKeys: String, CodingKey { case entity, id, deleted, record }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entity = try c.decode(String.self, forKey: .entity)
        id = try c.decode(String.self, forKey: .id)
        deleted = try c.decode(Bool.self, forKey: .deleted)
        guard !deleted, try c.decodeNil(forKey: .record) == false else {
            record = nil
            return
        }
        switch entity {
        case "SAVED_PLACE": record = .savedPlace(try c.decode(SavedPlaceRecordDTO.self, forKey: .record))
        case "TRIP": record = .trip(try c.decode(TripRecordDTO.self, forKey: .record))
        case "STOP": record = .stop(try c.decode(StopRecordDTO.self, forKey: .record))
        case "MEMBER": record = .member(try c.decode(MemberRecordDTO.self, forKey: .record))
        default: record = .other
        }
    }
}

/// A saved place: a SNAPSHOT of the place, so it stays readable if the catalog drops it.
nonisolated struct SavedPlaceRecordDTO: Decodable, Sendable {
    let placeId: String
    let cityId: String
    let cityName: String
    let name: String
    let description: String
    let category: String
    let imageUrl: String?
    let rating: Double
    let latitude: Double
    let longitude: Double
    let savedAt: String
}

nonisolated struct TripRecordDTO: Decodable, Sendable {
    let id: String
    let cityId: String
    let title: String
    /// MY role in this trip: OWNER, EDITOR or VIEWER.
    let role: String
    /// 7B: plain dates in the city ("2027-05-12").
    let startDate: String?
    let endDate: String?
    let createdAt: String
}

nonisolated struct StopRecordDTO: Decodable, Sendable {
    let id: String
    let tripId: String
    let placeId: String
    let name: String
    let latitude: Double
    let longitude: Double
    /// Order the stops by sortKey, then id, in byte order.
    let sortKey: String
    let visited: Bool
    let visitedAt: String?
    /// 7B: the day of the trip and a note.
    let dayIndex: Int?
    let note: String?
}

// MARK: - Phase 7B: who is in a trip (a MEMBER change of the pull)

/// One person in a trip. The change's id is "<tripId>:<userId>".
nonisolated struct MemberRecordDTO: Decodable, Sendable {
    let tripId: String
    let userId: String
    let name: String
    /// OWNER, EDITOR or VIEWER.
    let role: String
    let joinedAt: String
}

// MARK: - Phase 7B: shared trips (Phase 4 of the API)
//
//   owner:   POST /me/trips/{id}/invites  -> {token, url: "roamready://invite/<token>"}  (shown once)
//   friend:  opens the link -> POST /invites/preview {token} -> "Sara invites you to Lisbon weekend"
//            -> POST /invites/accept {token} -> a member; the next pull brings the trip

nonisolated struct InviteCreateDTO: Encodable, Sendable {
    /// EDITOR or VIEWER: what people who join with this link can do.
    let role: String
    var maxUses = 5
    var expiresInDays = 7
}

nonisolated struct InviteCreatedDTO: Decodable, Sendable {
    let id: String
    let tripId: String
    let role: String
    let maxUses: Int
    let uses: Int
    let expiresAt: String
    /// The link to share. Only its hash is kept on the server: this is the only chance to see it.
    let url: String
}

nonisolated struct InviteTokenDTO: Encodable, Sendable {
    let token: String
}

nonisolated struct InvitePreviewDTO: Decodable, Sendable {
    let tripId: String
    let title: String
    let cityId: String
    let cityName: String
    let role: String
    /// The inviter's name; nil if their account was deleted.
    let invitedBy: String?
    let memberCount: Int
    let expiresAt: String
    let alreadyMember: Bool
}

nonisolated struct InviteAcceptedDTO: Decodable, Sendable {
    let tripId: String
    let role: String
    let alreadyMember: Bool
}

nonisolated struct MemberDTO: Decodable, Sendable {
    let tripId: String
    let userId: String
    let name: String
    let role: String
    let joinedAt: String
}

nonisolated struct MemberRoleDTO: Encodable, Sendable {
    let role: String
}

nonisolated struct ActivityItemDTO: Decodable, Sendable {
    nonisolated struct Actor: Decodable, Sendable {
        let userId: String
        let name: String
    }

    let id: Int
    let kind: String
    /// nil when the account was deleted.
    let actor: Actor?
    /// Ready to show: "Ali visited Gulbenkian Museum".
    let text: String
    let createdAt: String
}

nonisolated struct ActivityPageDTO: Decodable, Sendable {
    /// Newest first.
    let items: [ActivityItemDTO]
    /// ?before= for older items; nil at the end.
    let nextBefore: Int?
}

// MARK: - Phase 7B: planning (Phase 5 of the API)

nonisolated struct RouteTotalsDTO: Decodable, Sendable, Equatable {
    let distanceM: Int
    let walkingM: Int
    let walkingMinutes: Int
}

/// What /optimize and /split-days propose: MOVE_STOP {stopId, sortKey} and
/// SET_STOP_DAY {stopId, dayIndex}, without an opId (the app adds one to each
/// if the traveller applies them).
nonisolated struct ProposedOperation: Decodable, Sendable, Equatable {
    let type: String
    let stopId: String
    var sortKey: String? = nil
    var dayIndex: Int? = nil
}

nonisolated struct OptimizeRequestDTO: Encodable, Sendable {
    /// One day (1 = the first), or nil for the whole trip (sent as null).
    let dayIndex: Int?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(dayIndex, forKey: .dayIndex) // null, not left out
    }

    private enum CodingKeys: String, CodingKey { case dayIndex }
}

/// /optimize: a shorter order, as ready-made MOVE_STOP operations.
nonisolated struct OptimizeResponseDTO: Decodable, Sendable {
    let tripId: String
    let dayIndex: Int?
    let order: [String]
    let before: RouteTotalsDTO
    let after: RouteTotalsDTO
    /// 0: the current order is already the best found.
    let savedM: Int
    let operations: [ProposedOperation]
}

nonisolated struct ProposedDayDTO: Decodable, Sendable {
    let dayIndex: Int
    let stopIds: [String]
    let totals: RouteTotalsDTO
}

/// /split-days: nearby stops on the same day, as SET_STOP_DAY (+ MOVE_STOP) operations.
/// 409 TRIP_HAS_NO_DATES before the trip has dates.
nonisolated struct SplitDaysResponseDTO: Decodable, Sendable {
    let tripId: String
    let dayCount: Int
    let days: [ProposedDayDTO]
    let operations: [ProposedOperation]
}

// MARK: - Phase 7B: near me, account settings

/// GET /places/nearby: a place and how far it is from the point sent.
nonisolated struct NearbyPlaceDTO: Decodable, Sendable {
    let id: String
    let cityId: String
    let cityName: String
    let name: String
    let category: String
    let latitude: Double
    let longitude: Double
    let distanceM: Int
}

/// The account's settings on the SERVER (they drive what the server does:
/// which pushes it sends). GET /settings; PATCH /settings with ONE field.
nonisolated struct AccountSettingsDTO: Decodable, Sendable, Equatable {
    let timeZone: String
    /// KM or MI: how distances are SHOWN. The API always sends metres.
    let distanceUnit: String
    /// Push me when someone else changes a trip I share.
    let collaboratorAlerts: Bool
    /// "Your trip starts tomorrow", at 18:00 in the trip's city.
    let tripReminders: Bool
}

// MARK: - Auth (from DevJourney iOS)

/// POST /auth/login and /auth/refresh. snake_case: the OAuth2 standard names these fields.
nonisolated struct TokenResponseDTO: Decodable, Sendable {
    let accessToken: String
    let refreshToken: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
    }
}

nonisolated struct RefreshRequestDTO: Encodable, Sendable {
    let refreshToken: String

    enum CodingKeys: String, CodingKey {
        case refreshToken = "refresh_token"
    }
}

/// POST /auth/register. The server answers with the account (no tokens): the app then signs in.
nonisolated struct RegisterRequestDTO: Encodable, Sendable {
    let name: String
    let email: String
    let password: String
}

/// GET /me: who is signed in. `role` is TRAVELLER, EDITOR or ADMIN.
nonisolated struct MeDTO: Decodable, Sendable, Equatable {
    let id: String
    let email: String
    let name: String
    let role: String
}

/// The API's ONE error shape for every 4xx / 5xx.
nonisolated struct APIErrorDTO: Decodable, Sendable {
    struct FieldError: Decodable, Sendable {
        let field: String?
        let message: String
    }

    let detail: String
    let code: String
    let requestId: String?
    let errors: [FieldError]?
}
