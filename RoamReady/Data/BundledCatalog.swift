//
//  BundledCatalog.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation

/// v1's bundled catalog (5 cities, 20 places), kept ONLY for SwiftUI previews
/// and tests (Phase 7A). The app itself gets its catalog from the API's city
/// packs; this fills an in-memory store so previews and tests have something
/// to show without a server.
@MainActor
enum BundledCatalog {
    static func seedIfEmpty(cityStore: CityStore, placeStore: PlaceStore, now: Date) throws {
        guard try cityStore.count() == 0 else { return }
        let cities: [CityDTO] = try load("cities")
        let places: [PlaceDTO] = try load("places")
        try cityStore.upsert(cities, now: now)
        for city in cities {
            let entity = try cityStore.fetch(id: city.id)
            try placeStore.upsert(places.filter { $0.cityId == city.id }, cityName: city.name, city: entity, now: now)
        }
    }

    private static func load<T: Decodable>(_ resource: String) throws -> T {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "json") else {
            throw AppError.notFound
        }
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }
}

/// An API that is never reachable: previews and tests that don't script one
/// never touch the network.
@MainActor
final class OfflineRoamReadyAPI: RoamReadyAPI {
    func login(email: String, password: String, installationId: String) async throws -> TokenResponseDTO { throw AppError.offline }
    func register(_ body: RegisterRequestDTO) async throws { throw AppError.offline }
    func logout(refreshToken: String) async throws { throw AppError.offline }
    func me() async throws -> MeDTO { throw AppError.offline }
    func packManifest(etag: String?) async throws -> (manifest: PackManifestDTO?, etag: String?) { throw AppError.offline }
    func downloadPack(path: String) async throws -> Data { throw AppError.offline }
    func push(operations: [Data]) async throws -> PushResponseDTO { throw AppError.offline }
    func pull(cursor: String?) async throws -> PullResponseDTO { throw AppError.offline }
    func createInvite(tripId: String, role: String) async throws -> InviteCreatedDTO { throw AppError.offline }
    func previewInvite(token: String) async throws -> InvitePreviewDTO { throw AppError.offline }
    func acceptInvite(token: String) async throws -> InviteAcceptedDTO { throw AppError.offline }
    func changeMemberRole(tripId: String, userId: String, role: String) async throws -> MemberDTO { throw AppError.offline }
    func removeMember(tripId: String, userId: String) async throws { throw AppError.offline }
    func leaveTrip(tripId: String) async throws { throw AppError.offline }
    func activity(tripId: String) async throws -> ActivityPageDTO { throw AppError.offline }
    func optimize(tripId: String, dayIndex: Int?) async throws -> OptimizeResponseDTO { throw AppError.offline }
    func splitDays(tripId: String) async throws -> SplitDaysResponseDTO { throw AppError.offline }
    func nearby(latitude: Double, longitude: Double, radiusM: Int, limit: Int) async throws -> [NearbyPlaceDTO] { throw AppError.offline }
    func settings() async throws -> AccountSettingsDTO { throw AppError.offline }
    func patchSettings(_ fields: [String: SettingValue]) async throws -> AccountSettingsDTO { throw AppError.offline }
}
