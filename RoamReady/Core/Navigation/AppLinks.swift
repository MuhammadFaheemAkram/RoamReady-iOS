//
//  AppLinks.swift
//  RoamReady
//
//  Created by BitFuse on 05/12/2026.
//

import Foundation

/// Phase 7B: where the app should go when something from OUTSIDE opens it:
///
///   roamready://invite/<token>    a friend's invite link -> the invite sheet
///   a trip reminder's tap         -> the Itinerary tab, that trip's screen
///
/// One small observable object in the environment. `RootView` shows the
/// invite sheet once someone is signed in (a link opened at the sign-in
/// screen waits), and `ItineraryTab` pushes the trip. Android: DeepLinks.kt.
@MainActor
@Observable
final class AppLinks {
    /// The tab on screen (RootView's TabView selection).
    var selectedTab: AppTab = .explore
    /// An invite link waiting to be previewed.
    var pendingInviteToken: String?
    /// A trip to open on the Itinerary tab.
    var tripToOpen: String?
    /// The trip just joined from the invite sheet: opened once the sheet has
    /// fully closed (a navigation change made while a sheet is still closing
    /// is dropped by SwiftUI; found in the live check).
    var joinedTripId: String?

    /// Handles a URL the system gave the app. true if it was one of ours.
    @discardableResult
    func handle(_ url: URL) -> Bool {
        guard let token = Self.inviteToken(from: url.absoluteString) else { return false }
        pendingInviteToken = token
        return true
    }

    /// Shows a trip: the Itinerary tab, then its screen.
    func openTrip(_ tripId: String) {
        selectedTab = .itinerary
        tripToOpen = tripId
    }

    /// The token of an invite link, also when pasted with text around it
    /// ("Join my trip "Lisbon" on RoamReady: roamready://invite/abc"). nil if there's none.
    nonisolated static func inviteToken(from text: String) -> String? {
        guard let range = text.range(of: "roamready://invite/") else { return nil }
        let token = text[range.upperBound...].prefix { !$0.isWhitespace && $0 != "\"" && $0 != "'" }
        let clean = token.trimmingCharacters(in: CharacterSet(charactersIn: "/.,;!?)"))
        return clean.isEmpty ? nil : clean
    }
}
