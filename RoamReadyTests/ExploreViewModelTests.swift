//
//  ExploreViewModelTests.swift
//  RoamReadyTests
//
//  Created by BitFuse on 05/08/2026.
//

import Testing
import Foundation
@testable import RoamReady

@Suite("Explore & City Detail view models")
@MainActor
struct ExploreViewModelTests {

    @Test("shows cached cities from the store")
    func showsCachedCities() async {
        let env = AppEnvironment.preview()
        await env.bootstrap()

        let model = ExploreViewModel()
        let task = Task { await model.observe(environment: env) }
        defer { task.cancel() }

        await waitUntil { model.state.cities.count == 5 }
        #expect(model.state.cities.count == 5)
        #expect(model.state.isLoading == false)
        #expect(model.state.cities.contains { $0.name == "Paris" })
    }

    @Test("refresh loads cities into an empty store")
    func refreshLoadsCities() async {
        let env = AppEnvironment.preview(api: ScriptedAPI.bundled())   // empty store, not bootstrapped

        let model = ExploreViewModel()
        let task = Task { await model.observe(environment: env) }
        defer { task.cancel() }

        await waitUntil { model.state.isLoading == false }
        #expect(model.state.cities.isEmpty)

        await model.refresh()
        // Phase 7A: packs install one city at a time (the list grows as they arrive).
        await waitUntil { model.state.cities.count == 5 }
        #expect(model.state.cities.count == 5)
        #expect(model.state.errorMessage == nil)
    }

    @Test("reflects offline connectivity in state")
    func reflectsOffline() async {
        let env = AppEnvironment.preview()
        await env.bootstrap()
        env.demoNetworkControl?.setOnline(false)

        let model = ExploreViewModel()
        let task = Task { await model.observe(environment: env) }
        defer { task.cancel() }

        await waitUntil { model.state.isOnline == false }
        #expect(model.state.isOnline == false)
        // Cached cities remain available while offline.
        await waitUntil { model.state.cities.count == 5 }
        #expect(model.state.cities.count == 5)
    }

    @Test("search filters the observed cities")
    func searchFilters() async {
        let env = AppEnvironment.preview()
        await env.bootstrap()

        let model = ExploreViewModel()
        let task = Task { await model.observe(environment: env) }
        defer { task.cancel() }

        await waitUntil { model.state.cities.count == 5 }
        model.searchText = "par"
        #expect(model.state.cities.map(\.name) == ["Paris"])

        model.searchText = ""
        #expect(model.state.cities.count == 5)
    }

    @Test("failed refresh preserves cached cities")
    func failedRefreshPreservesCache() async {
        // Build an environment whose service always fails, but seed the store first.
        let env = AppEnvironment.preview()
        await env.bootstrap()

        let model = ExploreViewModel()
        let task = Task { await model.observe(environment: env) }
        defer { task.cancel() }
        await waitUntil { model.state.cities.count == 5 }

        // Go offline so the refresh fails, then refresh.
        env.demoNetworkControl?.setOnline(false)
        await model.refresh()

        // The error is surfaced but cached cities are preserved.
        #expect(model.state.errorMessage != nil)
        #expect(model.state.cities.count == 5)
    }

    @Test("city detail shows the city and its places")
    func cityDetailShowsCityAndPlaces() async {
        let env = AppEnvironment.preview()
        await env.bootstrap()

        let model = CityDetailViewModel(cityId: "paris")
        let task = Task { await model.observe(environment: env) }
        defer { task.cancel() }

        await waitUntil { model.state.city != nil && !model.state.places.isEmpty }
        #expect(model.state.city?.name == "Paris")
        #expect(model.state.places.allSatisfy { $0.cityId == "paris" })
    }
}
