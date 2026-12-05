//
//  Itinerary.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// A single planned stop within an itinerary.
nonisolated struct ItineraryPlace: Identifiable, Sendable, Equatable {
    let id: String
    let placeId: String
    let name: String
    var isVisited: Bool
    /// Its position in the trip (0, 1, 2...), for display.
    var order: Int
    /// Phase 7A: the fractional sort key that gives that position (the server's order).
    var sortKey: String = ""
    /// Phase 7B: the day of the trip it's planned for (1 = the first; nil = not scheduled), a note, and where it is.
    var dayIndex: Int? = nil
    var note: String? = nil
    var latitude: Double = 0
    var longitude: Double = 0
}

/// A simple trip plan built from saved places. Phase 7A: still edited fully
/// offline, and synced with the server (and the Android app) through the outbox.
nonisolated struct Itinerary: Identifiable, Sendable, Equatable {
    let id: String
    var title: String
    let cityId: String
    var places: [ItineraryPlace]
    /// Phase 7A: MY role in it: OWNER, EDITOR or VIEWER.
    var role: String = "OWNER"
    /// Phase 7B: calendar days in the city ("2027-05-12"), both or neither.
    var startDate: String? = nil
    var endDate: String? = nil

    /// Owners and editors change the trip; viewers only look.
    var canEdit: Bool { role != "VIEWER" }
    /// Only the owner deletes it.
    var isOwner: Bool { role == "OWNER" }
}
