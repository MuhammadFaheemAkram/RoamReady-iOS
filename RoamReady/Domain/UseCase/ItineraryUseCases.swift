//
//  ItineraryUseCases.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Observe all itineraries from the store (fully offline).
struct ObserveItinerariesUseCase {
    let repository: ItineraryRepository
    func callAsFunction() -> AsyncStream<[Itinerary]> { repository.observeItineraries() }
}

/// Create a new itinerary and return its id.
struct CreateItineraryUseCase {
    let repository: ItineraryRepository
    @discardableResult
    func callAsFunction(title: String, cityId: String) throws -> String {
        try repository.createItinerary(title: title, cityId: cityId)
    }
}

/// Delete an itinerary.
/// Phase 7A: rename a trip (RENAME_TRIP). A blank title is ignored.
struct RenameItineraryUseCase {
    let repository: ItineraryRepository
    func callAsFunction(id: String, title: String) throws { try repository.renameItinerary(id: id, title: title) }
}

struct DeleteItineraryUseCase {
    let repository: ItineraryRepository
    func callAsFunction(id: String) throws { try repository.deleteItinerary(id: id) }
}

/// Add a saved place as a stop on an itinerary.
struct AddPlaceToItineraryUseCase {
    let repository: ItineraryRepository
    func callAsFunction(itineraryId: String, place: Place) throws {
        try repository.addPlace(itineraryId: itineraryId, place: place)
    }
}

/// Remove a stop from an itinerary.
struct RemovePlaceFromItineraryUseCase {
    let repository: ItineraryRepository
    func callAsFunction(stopId: String) throws { try repository.removeStop(stopId: stopId) }
}

/// Toggle a stop's visited flag.
struct MarkPlaceVisitedUseCase {
    let repository: ItineraryRepository
    func callAsFunction(stopId: String, isVisited: Bool) throws {
        try repository.setVisited(stopId: stopId, isVisited: isVisited)
    }
}

/// Persist a new ordering of an itinerary's stops.
struct ReorderItineraryUseCase {
    let repository: ItineraryRepository
    func callAsFunction(itineraryId: String, orderedStopIds: [String]) throws {
        try repository.reorder(itineraryId: itineraryId, orderedStopIds: orderedStopIds)
    }
}
