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

    /// Owners and editors change the trip; viewers only look.
    var canEdit: Bool { role != "VIEWER" }
    /// Only the owner deletes it.
    var isOwner: Bool { role == "OWNER" }
}
