//
//  TestSupport.swift
//  RoamReadyTests
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation
import SwiftData
@testable import RoamReady

/// A scripted RoamReady API for tests (Phase 7A; replaces v1's StubTravelService).
///
/// - THE CATALOG: built from the test's cities and places as REAL city packs
///   (JSON, gzip, SHA-256 in a manifest), so tests go through the same
///   PackSync / PackDecoder path as the app. The manifest answers 304 to its own ETag.
/// - THE SYNC: records every pushed operation and answers APPLIED (or
///   REJECTED for `rejectTypes`); pulls answer the scripted `pullPages`.
/// - `error`: every call throws it (e.g. `.offline`).
@MainActor
final class ScriptedAPI: RoamReadyAPI {
    var cities: [CityDTO]
    var places: [PlaceDTO]
    var error: AppError?
    var rejectTypes: Set<String> = []
    var pullPages: [PullResponseDTO] = []
    /// Runs when a pull arrives: "the traveller edited something during the sync".
    var onPull: (() -> Void)?
    private(set) var pushed: [[String: Any]] = []
    private(set) var manifestRequests: [String?] = []
    private(set) var pullCursors: [String?] = []
    static let etag = "\"m-test\""

    init(cities: [CityDTO] = [], places: [PlaceDTO] = [], error: AppError? = nil) {
        self.cities = cities
        self.places = places
        self.error = error
    }

    var pushedTypes: [String] { pushed.compactMap { $0["type"] as? String } }

    /// v1's bundled catalog (5 cities, 20 places), served as packs.
    static func bundled() -> ScriptedAPI {
        func load<T: Decodable>(_ name: String) -> T {
            let url = Bundle.main.url(forResource: name, withExtension: "json")!
            return try! JSONDecoder().decode(T.self, from: Data(contentsOf: url))
        }
        return ScriptedAPI(cities: load("cities"), places: load("places"))
    }

    func login(email: String, password: String, installationId: String) async throws -> TokenResponseDTO { throw error ?? .offline }
    func register(_ body: RegisterRequestDTO) async throws { throw error ?? .offline }
    func logout(refreshToken: String) async throws {}
    func me() async throws -> MeDTO { throw error ?? .offline }

    func packManifest(etag: String?) async throws -> (manifest: PackManifestDTO?, etag: String?) {
        if let error { throw error }
        manifestRequests.append(etag)
        if etag == Self.etag { return (nil, etag) }
        let entries = try cities.map { city -> [String: Any] in
            let json = try packJSON(for: city)
            return ["cityId": city.id, "cityName": city.name, "version": city.version, "sha256": PackDecoder.sha256Hex(json),
                    "url": "/static/packs/\(city.id).json.gz", "gzipBytes": 0, "placeCount": places.filter { $0.cityId == city.id }.count]
        }
        let data = try JSONSerialization.data(withJSONObject: ["format": 2, "packs": entries])
        return (try JSONDecoder().decode(PackManifestDTO.self, from: data), Self.etag)
    }

    func downloadPack(path: String) async throws -> Data {
        if let error { throw error }
        let id = String(path.dropFirst("/static/packs/".count).dropLast(".json.gz".count))
        guard let city = cities.first(where: { $0.id == id }) else { throw AppError.notFound }
        return TestGzip.compress(try packJSON(for: city))
    }

    func push(operations: [Data]) async throws -> PushResponseDTO {
        if let error { throw error }
        var results: [[String: Any]] = []
        for data in operations {
            let operation = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            pushed.append(operation)
            let type = operation["type"] as! String
            var result: [String: Any] = ["opId": operation["opId"]!, "status": "APPLIED"]
            if rejectTypes.contains(type) {
                result = ["opId": operation["opId"]!, "status": "REJECTED", "reason": "TEST", "message": "Refused by the test."]
            }
            results.append(result)
        }
        return try JSONDecoder().decode(PushResponseDTO.self, from: JSONSerialization.data(withJSONObject: ["results": results]))
    }

    func pull(cursor: String?) async throws -> PullResponseDTO {
        if let error { throw error }
        pullCursors.append(cursor)
        onPull?()
        if !pullPages.isEmpty { return pullPages.removeFirst() }
        return try JSONDecoder().decode(PullResponseDTO.self, from: Data(#"{"changes":[],"cursor":"1.0","hasMore":false}"#.utf8))
    }

    // MARK: Phase 7B: the API's recorded answers (Fixtures/, shared with Android)

    /// "createInvite EDITOR", "leave <tripId>", ...: what the app asked the server to do.
    private(set) var sharingCalls: [String] = []
    private(set) var settingsPatches: [[String: SettingValue]] = []
    var nearbyAnswer: [NearbyPlaceDTO]?
    private var accountSettings = AccountSettingsDTO(timeZone: "UTC", distanceUnit: "KM", collaboratorAlerts: true, tripReminders: true)

    func createInvite(tripId: String, role: String) async throws -> InviteCreatedDTO {
        if let error { throw error }
        sharingCalls.append("createInvite \(role)")
        return try Recorded.decode("invite_created.json")
    }

    func previewInvite(token: String) async throws -> InvitePreviewDTO {
        if let error { throw error }
        return try Recorded.decode("invite_preview.json")
    }

    func acceptInvite(token: String) async throws -> InviteAcceptedDTO {
        if let error { throw error }
        sharingCalls.append("accept \(token)")
        return try Recorded.decode("invite_accepted.json")
    }

    func changeMemberRole(tripId: String, userId: String, role: String) async throws -> MemberDTO {
        if let error { throw error }
        sharingCalls.append("role \(userId) \(role)")
        return try Recorded.decode("member_role_changed.json")
    }

    func removeMember(tripId: String, userId: String) async throws {
        if let error { throw error }
        sharingCalls.append("remove \(userId)")
    }

    func leaveTrip(tripId: String) async throws {
        if let error { throw error }
        sharingCalls.append("leave \(tripId)")
    }

    func activity(tripId: String) async throws -> ActivityPageDTO {
        if let error { throw error }
        return try Recorded.decode("activity.json")
    }

    func optimize(tripId: String, dayIndex: Int?) async throws -> OptimizeResponseDTO {
        if let error { throw error }
        return try Recorded.decode("optimize.json")
    }

    func splitDays(tripId: String) async throws -> SplitDaysResponseDTO {
        if let error { throw error }
        return try Recorded.decode("split_days.json")
    }

    func nearby(latitude: Double, longitude: Double, radiusM: Int, limit: Int) async throws -> [NearbyPlaceDTO] {
        if let error { throw error }
        return try nearbyAnswer ?? Recorded.decode("nearby.json")
    }

    func settings() async throws -> AccountSettingsDTO {
        if let error { throw error }
        return accountSettings
    }

    func patchSettings(_ fields: [String: SettingValue]) async throws -> AccountSettingsDTO {
        if let error { throw error }
        settingsPatches.append(fields)
        var unit = accountSettings.distanceUnit, alerts = accountSettings.collaboratorAlerts, reminders = accountSettings.tripReminders
        if case .string(let value)? = fields["distanceUnit"] { unit = value }
        if case .bool(let value)? = fields["collaboratorAlerts"] { alerts = value }
        if case .bool(let value)? = fields["tripReminders"] { reminders = value }
        accountSettings = AccountSettingsDTO(timeZone: "UTC", distanceUnit: unit, collaboratorAlerts: alerts, tripReminders: reminders)
        return accountSettings
    }

    private func packJSON(for city: CityDTO) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        struct Pack: Encodable { let format: Int; let city: CityDTO; let places: [PlaceDTO] }
        return try encoder.encode(Pack(format: 2, city: city, places: places.filter { $0.cityId == city.id }))
    }
}

/// GZIP for tests: the header, raw deflate (`NSData.compressed(using: .zlib)`),
/// and the CRC-32 + size trailer, so the app's Gunzip reads real gzip.
nonisolated enum TestGzip {
    static func compress(_ data: Data) -> Data {
        var out = Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 0xff])
        out.append(try! (data as NSData).compressed(using: .zlib) as Data)
        var crc = crc32(data).littleEndian
        var size = UInt32(truncatingIfNeeded: data.count).littleEndian
        out.append(Data(bytes: &crc, count: 4))
        out.append(Data(bytes: &size, count: 4))
        return out
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffffffff
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1 }
        }
        return ~crc
    }
}

/// Convenience factories for building test fixtures.
enum Fixtures {
    static func cityDTO(id: String, name: String = "City", country: String = "Country") -> CityDTO {
        CityDTO(id: id, name: name, country: country, description: "desc", imageURL: nil, travelTips: ["tip"])
    }

    static func placeDTO(id: String, cityId: String, name: String = "Place", category: String = "LANDMARK", rating: Double = 4.5) -> PlaceDTO {
        PlaceDTO(id: id, cityId: cityId, name: name, description: "desc", category: category, imageURL: nil, rating: rating)
    }
}

/// Wires an in-memory SwiftData stack plus stores and repositories, so each test
/// runs against a fresh, isolated source of truth. Main-actor isolated because
/// the SwiftData context and stores are.
@MainActor
final class TestWorld {
    let container: ModelContainer
    let context: ModelContext
    let observer: PersistenceObserver
    let clock: MutableDateProvider

    let cityStore: CityStore
    let placeStore: PlaceStore
    let itineraryStore: ItineraryStore
    let metadataStore: SyncMetadataStore
    let settingsStore: SettingsStore

    let api: ScriptedAPI
    let networkMonitor: FakeNetworkMonitor
    let session: AuthSession
    let writer: LocalWriter
    let packSync: PackSync
    let engine: SyncEngine

    let cityRepository: CityRepositoryImpl
    let placeRepository: PlaceRepositoryImpl
    let savedPlaceRepository: SavedPlaceRepositoryImpl
    let itineraryRepository: ItineraryRepositoryImpl
    let syncRepository: SyncRepositoryImpl
    let settingsRepository: SettingsRepositoryImpl

    init(
        cities: [CityDTO] = [],
        places: [PlaceDTO] = [],
        serviceError: AppError? = nil,
        now: Date = Date(timeIntervalSince1970: 1_000_000)
    ) {
        self.container = PersistenceController.makeContainer(inMemory: true)
        self.context = container.mainContext
        self.observer = PersistenceObserver()
        self.clock = MutableDateProvider(now: now)

        self.cityStore = CityStore(context: context, observer: observer)
        self.placeStore = PlaceStore(context: context, observer: observer)
        self.itineraryStore = ItineraryStore(context: context, observer: observer)
        self.metadataStore = SyncMetadataStore(context: context, observer: observer)
        // Unique suite per instance keeps settings tests isolated.
        self.settingsStore = SettingsStore(defaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!)

        self.api = ScriptedAPI(cities: cities, places: places, error: serviceError)
        self.networkMonitor = FakeNetworkMonitor()
        let session = AuthSession(
            store: InMemoryTokenStore(AuthTokens(accessToken: "a", refreshToken: "r")),
            accountStore: InMemoryAccountStore(Account(id: "u1", email: "t@example.com", name: "Tester"))
        )
        self.session = session
        // No scheduler: tests run the sync themselves (`engine.sync()`).
        self.writer = LocalWriter(context: context, observer: observer)
        self.packSync = PackSync(api: api, context: context, observer: observer, clock: clock)
        self.engine = SyncEngine(
            api: api, context: context, observer: observer, packSync: packSync,
            isLoggedIn: { session.isLoggedIn }, clock: clock
        )

        self.cityRepository = CityRepositoryImpl(
            store: cityStore, packSync: packSync, observer: observer, settings: settingsStore, clock: clock
        )
        self.placeRepository = PlaceRepositoryImpl(
            store: placeStore, cityStore: cityStore, packSync: packSync, writer: writer, observer: observer, clock: clock
        )
        self.savedPlaceRepository = SavedPlaceRepositoryImpl(store: placeStore, writer: writer, observer: observer, clock: clock)
        self.itineraryRepository = ItineraryRepositoryImpl(store: itineraryStore, writer: writer, observer: observer, clock: clock)
        self.settingsRepository = SettingsRepositoryImpl(store: settingsStore)
        self.syncRepository = SyncRepositoryImpl(
            cityStore: cityStore, placeStore: placeStore, itineraryStore: itineraryStore,
            metadataStore: metadataStore, engine: engine,
            networkMonitor: networkMonitor, settings: settingsStore, observer: observer, clock: clock
        )
    }
}

/// Returns the first value emitted by an `AsyncStream` (used to sample the
/// current snapshot of an observed stream).
func firstValue<T>(of stream: AsyncStream<T>) async -> T? {
    for await value in stream {
        return value
    }
    return nil
}

/// Polls `condition` on the main actor until it becomes true or the timeout
/// elapses. Used to await asynchronous view-model state without fixed sleeps.
@MainActor
func waitUntil(timeout: Duration = .seconds(2), _ condition: @MainActor () -> Bool) async {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while !condition() {
        if clock.now >= deadline { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
}

extension TestWorld {
    /// The outbox, oldest first: (type, entityId).
    func outbox() throws -> [(type: String, entityId: String)] {
        try context.fetch(FetchDescriptor<PendingOperationEntity>(sortBy: [SortDescriptor(\.sequence)])).map { ($0.type, $0.entityId) }
    }
}
