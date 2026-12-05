//
//  RoamReadyAPI.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation

/// The RoamReady API (Phase 7A), replacing v1's `TravelService` /
/// `FakeTravelService` (bundled JSON). A protocol so tests script the
/// answers (`ScriptedAPI`) and never touch the network.
///
/// THE CATALOG COMES ONLY FROM CITY PACKS: one gzipped file per city with
/// the city and all its places (`packManifest` + `downloadPack`). The API
/// also has GET /cities etc., but one way in means one way to get it right.
/// (The same choice as the Android app.)
@MainActor
protocol RoamReadyAPI: AnyObject {
    // Auth
    func login(email: String, password: String, installationId: String) async throws -> TokenResponseDTO
    func register(_ body: RegisterRequestDTO) async throws
    func logout(refreshToken: String) async throws
    func me() async throws -> MeDTO

    // City packs (public)
    /// nil manifest = 304 Not Modified (nothing changed since `etag`).
    func packManifest(etag: String?) async throws -> (manifest: PackManifestDTO?, etag: String?)
    /// The pack file's bytes (gzip). `path` is the manifest's url ("/static/packs/…").
    func downloadPack(path: String) async throws -> Data

    // My data
    /// `operations`: each one's JSON, exactly as stored in the outbox.
    func push(operations: [Data]) async throws -> PushResponseDTO
    func pull(cursor: String?) async throws -> PullResponseDTO

    // Phase 7B: shared trips. Owner: invites, roles, remove. Others: leave.
    func createInvite(tripId: String, role: String) async throws -> InviteCreatedDTO
    func previewInvite(token: String) async throws -> InvitePreviewDTO
    func acceptInvite(token: String) async throws -> InviteAcceptedDTO
    /// OWNER hands the trip over.
    func changeMemberRole(tripId: String, userId: String, role: String) async throws -> MemberDTO
    func removeMember(tripId: String, userId: String) async throws
    func leaveTrip(tripId: String) async throws
    func activity(tripId: String) async throws -> ActivityPageDTO

    // Phase 7B: the server's planner (owner / editors).
    func optimize(tripId: String, dayIndex: Int?) async throws -> OptimizeResponseDTO
    func splitDays(tripId: String) async throws -> SplitDaysResponseDTO

    // Phase 7B: near me, the account's settings.
    func nearby(latitude: Double, longitude: Double, radiusM: Int, limit: Int) async throws -> [NearbyPlaceDTO]
    func settings() async throws -> AccountSettingsDTO
    /// ONE field ({"distanceUnit": "MI"}): another device's change to another field survives.
    func patchSettings(_ fields: [String: SettingValue]) async throws -> AccountSettingsDTO
}

/// A value of PATCH /settings: the server's settings are strings and booleans.
nonisolated enum SettingValue: Encodable, Sendable, Equatable {
    case string(String)
    case bool(Bool)

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        }
    }
}

@MainActor
final class LiveRoamReadyAPI: RoamReadyAPI {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func login(email: String, password: String, installationId: String) async throws -> TokenResponseDTO {
        var request = APIRequest.form("auth/login", ["username": email, "password": password])
        request.headers["X-Installation-ID"] = installationId
        return try await client.send(request)
    }

    func register(_ body: RegisterRequestDTO) async throws {
        try await client.sendWithoutResponse(try .json("POST", "auth/register", body, isAuthenticated: false))
    }

    func logout(refreshToken: String) async throws {
        try await client.sendWithoutResponse(try .json("POST", "auth/logout", RefreshRequestDTO(refreshToken: refreshToken), isAuthenticated: false))
    }

    func me() async throws -> MeDTO {
        try await client.send(.get("me"))
    }

    func packManifest(etag: String?) async throws -> (manifest: PackManifestDTO?, etag: String?) {
        let (data, newEtag) = try await client.conditionalGet(.get("packs/manifest"), etag: etag)
        guard let data else { return (nil, newEtag) }
        do {
            return (try JSONDecoder().decode(PackManifestDTO.self, from: data), newEtag)
        } catch {
            throw AppError.decoding(String(describing: error))
        }
    }

    func downloadPack(path: String) async throws -> Data {
        try await client.sendRaw(.get(path))
    }

    func push(operations: [Data]) async throws -> PushResponseDTO {
        // {"operations": [<op>, <op>, ...]}: the stored JSON goes out byte for
        // byte, so a retried push is the SAME push (same opIds).
        var body = Data("{\"operations\":[".utf8)
        for (index, operation) in operations.enumerated() {
            if index > 0 { body.append(Data(",".utf8)) }
            body.append(operation)
        }
        body.append(Data("]}".utf8))
        let request = APIRequest(method: "POST", path: "me/sync/push", body: body, contentType: "application/json")
        return try await client.send(request)
    }

    func pull(cursor: String?) async throws -> PullResponseDTO {
        var query = [URLQueryItem(name: "limit", value: "200")]
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        return try await client.send(.get("me/sync/pull", query: query))
    }

    // MARK: Phase 7B

    func createInvite(tripId: String, role: String) async throws -> InviteCreatedDTO {
        try await client.send(try .json("POST", "me/trips/\(tripId)/invites", InviteCreateDTO(role: role)))
    }

    func previewInvite(token: String) async throws -> InvitePreviewDTO {
        // The token goes in the BODY, never in a path: paths end up in logs.
        try await client.send(try .json("POST", "invites/preview", InviteTokenDTO(token: token)))
    }

    func acceptInvite(token: String) async throws -> InviteAcceptedDTO {
        try await client.send(try .json("POST", "invites/accept", InviteTokenDTO(token: token)))
    }

    func changeMemberRole(tripId: String, userId: String, role: String) async throws -> MemberDTO {
        try await client.send(try .json("PATCH", "me/trips/\(tripId)/members/\(userId)", MemberRoleDTO(role: role)))
    }

    func removeMember(tripId: String, userId: String) async throws {
        try await client.sendWithoutResponse(.bodyless("DELETE", "me/trips/\(tripId)/members/\(userId)"))
    }

    func leaveTrip(tripId: String) async throws {
        try await client.sendWithoutResponse(.bodyless("POST", "me/trips/\(tripId)/leave"))
    }

    func activity(tripId: String) async throws -> ActivityPageDTO {
        try await client.send(.get("me/trips/\(tripId)/activity"))
    }

    func optimize(tripId: String, dayIndex: Int?) async throws -> OptimizeResponseDTO {
        try await client.send(try .json("POST", "me/trips/\(tripId)/optimize", OptimizeRequestDTO(dayIndex: dayIndex)))
    }

    func splitDays(tripId: String) async throws -> SplitDaysResponseDTO {
        try await client.send(try .json("POST", "me/trips/\(tripId)/split-days", [String: String]()))
    }

    func nearby(latitude: Double, longitude: Double, radiusM: Int, limit: Int) async throws -> [NearbyPlaceDTO] {
        let query = [
            URLQueryItem(name: "lat", value: String(latitude)),
            URLQueryItem(name: "lng", value: String(longitude)),
            URLQueryItem(name: "radiusM", value: String(radiusM)),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        return try await client.send(.get("places/nearby", query: query))
    }

    func settings() async throws -> AccountSettingsDTO {
        try await client.send(.get("settings"))
    }

    func patchSettings(_ fields: [String: SettingValue]) async throws -> AccountSettingsDTO {
        try await client.send(try .json("PATCH", "settings", fields))
    }
}
