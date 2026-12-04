//
//  ItinerarySyncTests.swift
//  RoamReadyTests
//
//  Created by BitFuse on 05/08/2026.
//

import Testing
import Foundation
@testable import RoamReady

@Suite("Itinerary view models")
@MainActor
struct ItineraryViewModelTests {

    /// Seeds cities/places and saves two Paris places for itinerary building.
    private func seededEnvironment() async -> AppEnvironment {
        let env = AppEnvironment.preview()
        await env.bootstrap()
        try? env.placeRepository.setSaved(placeId: "paris-eiffel", isSaved: true)
        try? env.placeRepository.setSaved(placeId: "paris-louvre", isSaved: true)
        return env
    }

    @Test("create, add, mark visited, reorder, remove, delete")
    func fullItineraryFlow() async {
        let env = await seededEnvironment()

        let list = ItineraryListViewModel()
        let listTask = Task { await list.observe(environment: env) }
        defer { listTask.cancel() }

        await waitUntil { list.state.availableCities.contains { $0.id == "paris" } }
        list.createItinerary(title: "Weekend in Paris", cityId: "paris")
        await waitUntil { list.state.itineraries.count == 1 }
        let itineraryId = list.state.itineraries[0].id

        let detail = ItineraryDetailViewModel(itineraryId: itineraryId)
        let detailTask = Task { await detail.observe(environment: env) }
        defer { detailTask.cancel() }
        await waitUntil { detail.state.itinerary != nil }
        #expect(detail.state.addablePlaces.count == 2)   // two saved Paris places

        // Add a stop.
        detail.add(detail.state.addablePlaces[0])
        await waitUntil { detail.state.itinerary?.places.count == 1 }

        // Mark it visited.
        let stop = detail.state.itinerary!.places[0]
        detail.toggleVisited(stop)
        await waitUntil { detail.state.itinerary?.places.first?.isVisited == true }

        // Add the second stop, then reorder.
        detail.add(detail.state.addablePlaces[0])
        await waitUntil { detail.state.itinerary?.places.count == 2 }
        let ids = detail.state.itinerary!.places.map(\.id)
        detail.reorderStops([ids[1], ids[0]])
        await waitUntil { detail.state.itinerary?.places.map(\.id) == [ids[1], ids[0]] }

        // Remove one stop.
        detail.removeStop(detail.state.itinerary!.places[0])
        await waitUntil { detail.state.itinerary?.places.count == 1 }

        // Delete the itinerary.
        list.delete(list.state.itineraries[0])
        await waitUntil { list.state.itineraries.isEmpty }
        #expect(list.state.itineraries.isEmpty)
    }

    @Test("only cities with saved places are available for new itineraries")
    func availableCitiesReflectSaved() async {
        let env = AppEnvironment.preview()
        await env.bootstrap()   // nothing saved yet

        let list = ItineraryListViewModel()
        let task = Task { await list.observe(environment: env) }
        defer { task.cancel() }
        await waitUntil { list.state.isLoading == false }
        #expect(list.state.availableCities.isEmpty)

        try? env.placeRepository.setSaved(placeId: "tokyo-sensoji", isSaved: true)
        await waitUntil { !list.state.availableCities.isEmpty }
        #expect(list.state.availableCities.map(\.id) == ["tokyo"])
    }
}

@Suite("Sync Center view model")
@MainActor
struct SyncCenterViewModelTests {

    /// Builds a configured view model plus its running observation task.
    /// `configure` is called synchronously so actions (sync, clear) are safe to
    /// invoke immediately, without racing the observation task's setup.
    private func makeModel(_ env: AppEnvironment) -> (SyncCenterViewModel, Task<Void, Never>) {
        let model = SyncCenterViewModel()
        model.configure(env)
        let task = Task { await model.observe(environment: env) }
        return (model, task)
    }

    @Test("manual sync populates the store and records success")
    func syncSuccess() async {
        let env = AppEnvironment.preview(api: ScriptedAPI.bundled())   // empty
        let (model, task) = makeModel(env)
        defer { task.cancel() }

        await model.syncNow()

        await waitUntil { model.state.cachedCitiesCount == 5 && model.state.lastSuccessfulSyncText != "Never" }
        #expect(model.state.cachedCitiesCount == 5)
        #expect(model.state.cachedPlacesCount > 0)
        #expect(model.state.lastSuccessfulSyncText != "Never")
        #expect(model.state.log.contains { $0.message == "Sync completed" && !$0.isError })
    }

    @Test("sync while offline records a failure")
    func syncFailureOffline() async {
        let env = AppEnvironment.preview()
        env.demoNetworkControl?.setOnline(false)

        let (model, task) = makeModel(env)
        defer { task.cancel() }
        await waitUntil { model.state.isOnline == false }

        await model.syncNow()

        #expect(model.state.errorMessage != nil)
        await waitUntil { model.state.lastFailedSyncText != nil }
        #expect(model.state.log.contains { $0.isError })
    }

    @Test("clear cache keeps saved places, drops the rest")
    func clearCacheKeepsSaved() async {
        let env = AppEnvironment.preview()
        await env.bootstrap()
        try? env.placeRepository.setSaved(placeId: "paris-eiffel", isSaved: true)

        let (model, task) = makeModel(env)
        defer { task.cancel() }
        await waitUntil { model.state.cachedCitiesCount == 5 }

        model.clearCacheNow()

        await waitUntil { model.state.cachedCitiesCount == 0 }
        #expect(model.state.savedPlacesCount == 1)
        #expect(model.state.cachedPlacesCount == 1)   // only the saved place remains
    }

    @Test("offline toggle flips connectivity")
    func offlineToggle() async {
        let env = AppEnvironment.preview()
        let (model, task) = makeModel(env)
        defer { task.cancel() }
        await waitUntil { model.state.isOnline == true }

        #expect(model.state.canSimulateOffline)
        model.setOnline(false)
        await waitUntil { model.state.isOnline == false }
        #expect(model.state.isOnline == false)
    }

    @Test("the real app has no fake switch: its true connectivity, no 'simulated' log")
    func noSwitchWithoutDemoControl() async {
        let monitor = FakeNetworkMonitor()
        let env = AppEnvironment(
            modelContainer: PersistenceController.makeContainer(inMemory: true),
            api: OfflineRoamReadyAPI(),
            session: AuthSession(store: InMemoryTokenStore(nil), accountStore: InMemoryAccountStore(nil)),
            networkMonitor: monitor,
            demoNetworkControl: nil,   // like `live()`
            settingsDefaults: UserDefaults(suiteName: "roamready.test.\(UUID().uuidString)") ?? .standard,
            clock: SystemDateProvider(),
            seedsBundledCatalog: false
        )
        let (model, task) = makeModel(env)
        defer { task.cancel() }

        #expect(model.state.canSimulateOffline == false)
        model.setOnline(false)
        #expect(model.state.log.isEmpty)
        // It still follows the device's real connectivity.
        monitor.setOnline(false)
        await waitUntil { model.state.isOnline == false }
        #expect(model.state.isOnline == false)
    }
}
