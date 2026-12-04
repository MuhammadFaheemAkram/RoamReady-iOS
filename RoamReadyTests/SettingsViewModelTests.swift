//
//  SettingsViewModelTests.swift
//  RoamReadyTests
//
//  Created by BitFuse on 05/08/2026.
//

import Testing
import Foundation
@testable import RoamReady

@Suite("Settings view model")
@MainActor
struct SettingsViewModelTests {

    @Test("observes defaults, then reflects updates")
    func updatesSettings() async {
        let env = AppEnvironment.preview()
        let model = SettingsViewModel()
        model.configure(env)
        let task = Task { await model.observe(environment: env) }
        defer { task.cancel() }

        await waitUntil { model.state.settings == .default }
        #expect(model.state.settings.theme == .system)

        model.setTheme(.dark)
        model.setAutoSync(false)
        model.setCacheExpiration(hours: 48)

        await waitUntil {
            model.state.settings.theme == .dark
                && model.state.settings.autoSyncEnabled == false
                && model.state.settings.cacheExpirationHours == 48
        }
        #expect(model.state.settings.theme == .dark)
        #expect(model.state.settings.cacheExpirationHours == 48)
    }

    /// Phase 7A (replaces "reset demo data"): signing out forgets the
    /// ACCOUNT's data (saved flags, trips, the outbox) and keeps the catalog.
    @Test("sign out forgets my trips and saved places, keeps the downloaded cities")
    func signOutForgetsMyData() async {
        let env = AppEnvironment.preview()
        await env.bootstrap()
        try? env.placeRepository.setSaved(placeId: "paris-eiffel", isSaved: true)
        try? env.itineraryRepository.createItinerary(title: "Trip", cityId: "paris")

        let model = SettingsViewModel()
        model.configure(env)
        await model.signOut()

        #expect(env.session.isLoggedIn == false)
        let saved = await firstValue(of: env.savedPlaceRepository.observeSavedPlaces())
        #expect(saved?.isEmpty == true)
        let itineraries = await firstValue(of: env.itineraryRepository.observeItineraries())
        #expect(itineraries?.isEmpty == true)
        let cities = await firstValue(of: env.cityRepository.observeCities())
        #expect(cities?.count == 5)
        let sync = await firstValue(of: env.syncRepository.observeSyncState())
        #expect(sync?.pendingChangesCount == 0)
    }

    @Test("expiration labels format hours, days")
    func expirationLabels() {
        #expect(SettingsViewModel.expirationLabel(hours: 1) == "1 hour")
        #expect(SettingsViewModel.expirationLabel(hours: 6) == "6 hours")
        #expect(SettingsViewModel.expirationLabel(hours: 24) == "1 day")
        #expect(SettingsViewModel.expirationLabel(hours: 48) == "2 days")
        #expect(SettingsViewModel.expirationLabel(hours: 168) == "7 days")
    }
}
