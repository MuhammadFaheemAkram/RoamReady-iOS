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
        /// MEMBER (stored from 7B) or a kind from a newer server.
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
