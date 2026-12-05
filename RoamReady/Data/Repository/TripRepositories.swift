//
//  TripRepositories.swift
//  RoamReady
//
//  Created by BitFuse on 05/12/2026.
//

import Foundation
import SwiftData

/// Sharing a trip (Phase 7B). Members are READ from SwiftData (the pull keeps
/// them); every change goes to the server first (only it can make an invite,
/// and only the owner may change who is in), then a sync brings the result.
///
/// Why not the outbox, like trip edits? These are not offline edits of MY
/// data: they change what OTHER people may do, so they must be confirmed by
/// the server before the app shows them as done.
@MainActor
final class SharingRepositoryImpl: SharingRepository {
    private let api: RoamReadyAPI
    private let context: ModelContext
    private let observer: PersistenceObserver
    private let engine: SyncEngine

    init(api: RoamReadyAPI, context: ModelContext, observer: PersistenceObserver, engine: SyncEngine) {
        self.api = api
        self.context = context
        self.observer = observer
        self.engine = engine
    }

    func observeMembers(tripId: String) -> AsyncStream<[TripMember]> {
        makeObservedStream(observer: observer) { [context] in
            let descriptor = FetchDescriptor<TripMemberEntity>(
                predicate: #Predicate { $0.tripId == tripId },
                sortBy: [SortDescriptor(\.joinedAt)]
            )
            let rows = (try? context.fetch(descriptor)) ?? []
            // The owner first, then editors, then viewers; each in joining order.
            return rows
                .sorted { Self.rank($0.role) < Self.rank($1.role) }
                .map { TripMember(userId: $0.userId, name: $0.name, role: $0.role) }
        }
    }

    func createInvite(tripId: String, role: String) async throws -> String {
        try await api.createInvite(tripId: tripId, role: role).url
    }

    func previewInvite(token: String) async throws -> InvitePreview {
        let preview = try await api.previewInvite(token: token)
        return InvitePreview(
            token: token, tripId: preview.tripId, title: preview.title, cityName: preview.cityName,
            role: preview.role, invitedBy: preview.invitedBy, memberCount: preview.memberCount,
            alreadyMember: preview.alreadyMember
        )
    }

    func acceptInvite(token: String) async throws -> String {
        let accepted = try await api.acceptInvite(token: token)
        await engine.sync() // the trip, its stops and members arrive with this pull
        return accepted.tripId
    }

    func changeRole(tripId: String, userId: String, role: String) async throws {
        _ = try await api.changeMemberRole(tripId: tripId, userId: userId, role: role)
        await engine.sync()
    }

    func removeMember(tripId: String, userId: String) async throws {
        try await api.removeMember(tripId: tripId, userId: userId)
        await engine.sync()
    }

    /// Left on the server first; then the trip goes from this device at once (the pull would say so too).
    func leave(tripId: String) async throws {
        try await api.leaveTrip(tripId: tripId)
        var trips = FetchDescriptor<ItineraryEntity>(predicate: #Predicate { $0.id == tripId })
        trips.fetchLimit = 1
        if let trip = try context.fetch(trips).first { context.delete(trip) } // stops cascade
        for member in try context.fetch(FetchDescriptor<TripMemberEntity>(predicate: #Predicate { $0.tripId == tripId })) {
            context.delete(member)
        }
        try context.save()
        observer.notifyChange()
        await engine.sync()
    }

    func activity(tripId: String) async throws -> [ActivityItem] {
        try await api.activity(tripId: tripId).items.map {
            ActivityItem(id: $0.id, text: $0.text, createdAt: ISODate.parse($0.createdAt) ?? Date())
        }
    }

    private nonisolated static func rank(_ role: String) -> Int {
        switch role {
        case "OWNER": 0
        case "EDITOR": 1
        default: 2
        }
    }
}

/// The server's planning (Phase 7B). It PROPOSES operations; the traveller
/// looks at the saving and decides (ItineraryRepository.applyProposals). The
/// optimizer is on the server so every member gets the same answer, and the
/// app never carries a travelling-salesman solver.
@MainActor
final class PlanningRepositoryImpl: PlanningRepository {
    private let api: RoamReadyAPI
    private let context: ModelContext

    init(api: RoamReadyAPI, context: ModelContext) {
        self.api = api
        self.context = context
    }

    func optimize(tripId: String, dayIndex: Int?) async throws -> OptimizeProposal {
        let answer = try await api.optimize(tripId: tripId, dayIndex: dayIndex)
        let names = try stopNames(tripId)
        return OptimizeProposal(
            beforeWalkingM: answer.before.walkingM,
            afterWalkingM: answer.after.walkingM,
            afterMinutes: answer.after.walkingMinutes,
            savedM: answer.savedM,
            orderNames: answer.order.map { names[$0] ?? "?" },
            operations: answer.operations
        )
    }

    func splitDays(tripId: String) async throws -> SplitDaysProposal {
        let answer = try await api.splitDays(tripId: tripId)
        let names = try stopNames(tripId)
        return SplitDaysProposal(
            days: answer.days.sorted { $0.dayIndex < $1.dayIndex }.map { day in day.stopIds.map { names[$0] ?? "?" } },
            operations: answer.operations
        )
    }

    private func stopNames(_ tripId: String) throws -> [String: String] {
        var descriptor = FetchDescriptor<ItineraryEntity>(predicate: #Predicate { $0.id == tripId })
        descriptor.fetchLimit = 1
        let stops = try context.fetch(descriptor).first?.places ?? []
        return Dictionary(stops.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }
}

/// "Near me" (Phase 7B).
///
///   online   GET /places/nearby: PostGIS on the server, every place of the
///            catalog (a GiST index: ~2 ms at a million places)
///   offline  the same question asked of the DOWNLOADED cities, here: the
///            haversine distance to each cached place. Fine for a few hundred
///            places; the screen says the answer came from the downloads.
@MainActor
final class NearbyRepositoryImpl: NearbyRepository {
    static let radiusM = 5_000 // a walk
    static let limit = 20

    private let api: RoamReadyAPI
    private let context: ModelContext
    private let networkMonitor: NetworkMonitor

    init(api: RoamReadyAPI, context: ModelContext, networkMonitor: NetworkMonitor) {
        self.api = api
        self.context = context
        self.networkMonitor = networkMonitor
    }

    func nearby(latitude: Double, longitude: Double) async -> NearbyResult {
        if networkMonitor.isCurrentlyOnline {
            do {
                let places = try await api.nearby(latitude: latitude, longitude: longitude, radiusM: Self.radiusM, limit: Self.limit)
                return NearbyResult(
                    places: places.map {
                        NearbyPlace(placeId: $0.id, name: $0.name, cityId: $0.cityId, cityName: $0.cityName, category: PlaceCategory.from($0.category), distanceM: $0.distanceM)
                    },
                    fromDownloads: false
                )
            } catch {
                // "Online", but the API can't answer: the downloads still know the way.
            }
        }
        return NearbyResult(places: fromDownloads(latitude: latitude, longitude: longitude), fromDownloads: true)
    }

    private func fromDownloads(latitude: Double, longitude: Double) -> [NearbyPlace] {
        let places = (try? context.fetch(FetchDescriptor<PlaceEntity>())) ?? []
        var found: [NearbyPlace] = []
        for place in places where !(place.latitude == 0 && place.longitude == 0) { // 0/0: no position yet
            let metres = RoutePlanner.haversineM(latitude, longitude, place.latitude, place.longitude)
            if metres <= Double(Self.radiusM) {
                found.append(NearbyPlace(
                    placeId: place.id, name: place.name, cityId: place.cityId, cityName: place.cityName,
                    category: PlaceCategory.from(place.categoryRaw), distanceM: RoutePlanner.metres(metres)
                ))
            }
        }
        return Array(found.sorted { $0.distanceM < $1.distanceM }.prefix(Self.limit))
    }
}

/// The account's settings that the SERVER acts on (Phase 7B): which pushes it
/// sends, and the distance unit every device of the account shows.
///
/// Cached in UserDefaults so the screens have them offline. A change is a
/// PATCH of ONE field (another device's change to another field survives),
/// and needs a connection: it changes what the server does, so the app says
/// it's done only when the server said so.
@MainActor
final class AccountSettingsRepositoryImpl: AccountSettingsRepository {
    static let defaultsKey = "roamready.accountSettings"

    private let api: RoamReadyAPI
    private let defaults: UserDefaults
    private let broadcaster: AsyncValueBroadcaster<AccountSettings>

    init(api: RoamReadyAPI, defaults: UserDefaults) {
        self.api = api
        self.defaults = defaults
        let cached = defaults.data(forKey: Self.defaultsKey).flatMap { try? JSONDecoder().decode(AccountSettings.self, from: $0) }
        broadcaster = AsyncValueBroadcaster(cached ?? AccountSettings())
    }

    var current: AccountSettings { broadcaster.current }

    func observe() -> AsyncStream<AccountSettings> { broadcaster.stream() }

    func refresh() async throws { store(try await api.settings()) }

    func setDistanceUnit(_ unit: String) async throws { try await patch(["distanceUnit": .string(unit)]) }

    func setCollaboratorAlerts(_ enabled: Bool) async throws { try await patch(["collaboratorAlerts": .bool(enabled)]) }

    func setTripReminders(_ enabled: Bool) async throws { try await patch(["tripReminders": .bool(enabled)]) }

    /// Sign-out: the next account starts from the defaults.
    func forget() {
        defaults.removeObject(forKey: Self.defaultsKey)
        broadcaster.send(AccountSettings())
    }

    private func patch(_ fields: [String: SettingValue]) async throws { store(try await api.patchSettings(fields)) }

    private func store(_ dto: AccountSettingsDTO) {
        let settings = AccountSettings(distanceUnit: dto.distanceUnit, collaboratorAlerts: dto.collaboratorAlerts, tripReminders: dto.tripReminders)
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.defaultsKey) }
        broadcaster.send(settings)
    }
}
