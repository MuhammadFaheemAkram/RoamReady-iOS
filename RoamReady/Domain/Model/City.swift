//
//  City.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Domain representation of a city.
///
/// This is a plain, `Sendable` value type — deliberately decoupled from both the
/// `CityDTO` (network shape) and `CityEntity` (SwiftData shape). The UI only ever
/// sees this type. `cacheStatus` is *derived* at read time from `lastUpdated` and
/// the active `CachePolicy`, so it reflects freshness at the moment of display.
nonisolated struct City: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let country: String
    let description: String
    let imageURL: URL?
    let travelTips: [String]
    let lastUpdated: Date
    let cacheStatus: CacheStatus
    /// Phase 7B: the city's clock ("Europe/Lisbon"): trip days are counted in it.
    var timeZone: String = "UTC"
}
