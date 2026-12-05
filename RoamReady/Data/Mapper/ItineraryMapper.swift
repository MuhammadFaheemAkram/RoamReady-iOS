//
//  ItineraryMapper.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Translation from `ItineraryEntity` → domain `Itinerary`.
enum ItineraryMapper {
    static func toDomain(_ entity: ItineraryEntity) -> Itinerary {
        // Phase 7A: the server's order: sortKey, then id, in byte order.
        let stops = sortedStops(entity.places)
            .enumerated()
            .map { index, stop in
                ItineraryPlace(
                    id: stop.id, placeId: stop.placeId, name: stop.name, isVisited: stop.isVisited, order: index,
                    sortKey: stop.sortKey, dayIndex: stop.dayIndex, note: stop.note,
                    latitude: stop.latitude, longitude: stop.longitude
                )
            }
        return Itinerary(
            id: entity.id, title: entity.title, cityId: entity.cityId, places: stops, role: entity.role,
            startDate: entity.startDate, endDate: entity.endDate
        )
    }

    /// Byte order (Swift's `<` on these ASCII keys), like SQLite and the server's COLLATE "C".
    static func sortedStops(_ stops: [ItineraryPlaceEntity]) -> [ItineraryPlaceEntity] {
        stops.sorted { ($0.sortKey, $0.id) < ($1.sortKey, $1.id) }
    }
}
