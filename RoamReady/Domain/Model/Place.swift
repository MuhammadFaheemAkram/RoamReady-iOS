//
//  Place.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Domain representation of a place within a city.
///
/// `isSaved` is `var` because saving/unsaving toggles it, but the value type
/// itself remains immutable from the UI's perspective — mutations flow through
/// the repository into SwiftData, which then re-emits an updated `Place`.
nonisolated struct Place: Identifiable, Sendable, Equatable {
    let id: String
    let cityId: String
    let name: String
    let description: String
    let category: PlaceCategory
    let imageURL: URL?
    let rating: Double
    var isSaved: Bool
    /// Denormalised city name, kept so saved places can be grouped by city and
    /// remain fully usable offline even after the parent city cache is cleared.
    let cityName: String
    /// Phase 7B: where it is (Near me, the trip's route). 0/0 = not known yet.
    var latitude: Double = 0
    var longitude: Double = 0
}
