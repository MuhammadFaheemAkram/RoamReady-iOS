//
//  Sharing.swift
//  RoamReady
//
//  Created by BitFuse on 05/12/2026.
//

import Foundation

/// Phase 7B: one person in a trip.
nonisolated struct TripMember: Identifiable, Sendable, Equatable {
    let userId: String
    let name: String
    /// OWNER, EDITOR or VIEWER.
    let role: String

    var id: String { userId }
}

/// Phase 7B: what an invite link opens: "Sara invites you to Lisbon weekend, as an editor".
nonisolated struct InvitePreview: Sendable, Equatable {
    let token: String
    let tripId: String
    let title: String
    let cityName: String
    let role: String
    let invitedBy: String?
    let memberCount: Int
    let alreadyMember: Bool
}

/// Phase 7B: one line of a trip's activity, ready to show ("Ali visited Gulbenkian Museum").
nonisolated struct ActivityItem: Identifiable, Sendable, Equatable {
    let id: Int
    let text: String
    let createdAt: Date
}

/// Phase 7B: the server's shorter order, and what applying it would save.
nonisolated struct OptimizeProposal: Sendable, Equatable {
    let beforeWalkingM: Int
    let afterWalkingM: Int
    let afterMinutes: Int
    let savedM: Int
    /// The stops' names in the proposed order.
    let orderNames: [String]
    let operations: [ProposedOperation]
}

/// Phase 7B: the server's split into days.
nonisolated struct SplitDaysProposal: Sendable, Equatable {
    /// Day 1, 2, ...: the stops' names in walking order.
    let days: [[String]]
    let operations: [ProposedOperation]
}

/// Phase 7B: a place near me, and how far.
nonisolated struct NearbyPlace: Identifiable, Sendable, Equatable {
    let placeId: String
    let name: String
    let cityId: String
    let cityName: String
    let category: PlaceCategory
    let distanceM: Int

    var id: String { placeId }
}

nonisolated struct NearbyResult: Sendable, Equatable {
    let places: [NearbyPlace]
    /// true: computed on the phone from the downloaded cities (offline).
    let fromDownloads: Bool
}

/// Phase 7B: the account's settings that live on the server.
nonisolated struct AccountSettings: Codable, Sendable, Equatable {
    var distanceUnit = "KM"
    var collaboratorAlerts = true
    var tripReminders = true
}
