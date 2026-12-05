//
//  Repositories.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Domain-layer repository contracts.
///
/// Each protocol hides its data sources (SwiftData store, fake service, settings)
/// behind a `read as AsyncStream` + `mutate via async/throwing methods` shape.
/// The read side always originates from SwiftData, so the UI observes local
/// state; the write side is the only place the network is touched. All are
/// `@MainActor` because they read/write `@Model` objects.

@MainActor
protocol CityRepository {
    /// Observe all cached cities (source of truth: SwiftData).
    func observeCities() -> AsyncStream<[City]>
    /// Observe a single cached city by id.
    func observeCity(id: String) -> AsyncStream<City?>
    /// Fetch cities from the remote service and write them into the store.
    func refreshCities() async throws
    /// Refresh a single city record from the remote service.
    func refreshCity(id: String) async throws
}

@MainActor
protocol PlaceRepository {
    /// Observe cached places for a city.
    func observePlaces(cityId: String) -> AsyncStream<[Place]>
    /// Fetch a city's places from the remote service and write them into the store.
    func refreshPlaces(cityId: String) async throws
    /// Toggle a place's saved (offline) state.
    func setSaved(placeId: String, isSaved: Bool) throws
}

@MainActor
protocol SavedPlaceRepository {
    /// Observe all saved places (fully offline).
    func observeSavedPlaces() -> AsyncStream<[Place]>
    /// Remove a place from the saved set.
    func removeSaved(placeId: String) throws
}

@MainActor
protocol ItineraryRepository {
    /// Observe all itineraries.
    func observeItineraries() -> AsyncStream<[Itinerary]>
    /// Observe itineraries for a specific city.
    func observeItineraries(cityId: String) -> AsyncStream<[Itinerary]>
    /// Create a new itinerary and return its id.
    @discardableResult
    func createItinerary(title: String, cityId: String) throws -> String
    /// Add a saved place as a stop on an itinerary.
    func addPlace(itineraryId: String, place: Place) throws
    /// Remove a stop.
    func removeStop(stopId: String) throws
    /// Mark a stop visited/unvisited.
    func setVisited(stopId: String, isVisited: Bool) throws
    /// Phase 7A: rename (RENAME_TRIP).
    func renameItinerary(id: String, title: String) throws
    /// Persist a new stop order.
    func reorder(itineraryId: String, orderedStopIds: [String]) throws
    /// Delete an itinerary.
    func deleteItinerary(id: String) throws
    /// Phase 7B: dates in the city ("2027-05-12"), both or neither (SET_TRIP_DATES).
    func setDates(itineraryId: String, startDate: String?, endDate: String?) throws
    /// Phase 7B: the day a stop is planned for, nil = not scheduled (SET_STOP_DAY).
    func setStopDay(stopId: String, dayIndex: Int?) throws
    /// Phase 7B: a stop's note, nil = none (SET_STOP_NOTE).
    func setStopNote(stopId: String, note: String?) throws
    /// Phase 7B: the server's Optimize / Split proposals, applied as our own edits.
    func applyProposals(itineraryId: String, proposals: [ProposedOperation]) throws
}

/// Phase 7B: sharing a trip. Members are READ from the store (the pull keeps
/// them); every change goes to the SERVER first, then a sync brings the
/// result. These change what OTHER people may do, so they wait for the
/// server instead of going through the outbox.
@MainActor
protocol SharingRepository {
    func observeMembers(tripId: String) -> AsyncStream<[TripMember]>
    /// A new link for EDITOR or VIEWER: "roamready://invite/<token>" (shown once).
    func createInvite(tripId: String, role: String) async throws -> String
    func previewInvite(token: String) async throws -> InvitePreview
    /// Joins, syncs (the trip arrives), and returns the trip's id.
    func acceptInvite(token: String) async throws -> String
    func changeRole(tripId: String, userId: String, role: String) async throws
    func removeMember(tripId: String, userId: String) async throws
    /// Left on the server, then gone from this device.
    func leave(tripId: String) async throws
    func activity(tripId: String) async throws -> [ActivityItem]
}

/// Phase 7B: the server's planner. It PROPOSES; the traveller decides.
@MainActor
protocol PlanningRepository {
    func optimize(tripId: String, dayIndex: Int?) async throws -> OptimizeProposal
    func splitDays(tripId: String) async throws -> SplitDaysProposal
}

/// Phase 7B: places within a walk, from the server or (offline) the downloaded cities.
@MainActor
protocol NearbyRepository {
    func nearby(latitude: Double, longitude: Double) async -> NearbyResult
}

/// Phase 7B: the account's settings that live on the SERVER (cached for offline reading).
@MainActor
protocol AccountSettingsRepository {
    func observe() -> AsyncStream<AccountSettings>
    var current: AccountSettings { get }
    func refresh() async throws
    func setDistanceUnit(_ unit: String) async throws
    func setCollaboratorAlerts(_ enabled: Bool) async throws
    func setTripReminders(_ enabled: Bool) async throws
}

@MainActor
protocol SyncRepository {
    /// Observe the combined sync/cache/connectivity state.
    func observeSyncState() -> AsyncStream<SyncState>
    /// Phase 7A: THE sync: push my changes, pull everyone else's, then the city packs.
    func syncAll() async throws
    /// Clear cached cities and unsaved places, preserving saved places.
    func clearCache() throws
}

@MainActor
protocol SettingsRepository {
    /// Observe user settings.
    func observeSettings() -> AsyncStream<AppSettings>
    func setTheme(_ theme: AppTheme)
    func setAutoSync(_ enabled: Bool)
    func setCacheExpirationHours(_ hours: Int)
}
