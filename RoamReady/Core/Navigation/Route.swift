//
//  Route.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Type-safe navigation destinations for pushed (non-root) screens.
///
/// Using an enum instead of stringly-typed navigation gives us exhaustive,
/// compile-checked routing and lets a `NavigationStack` restore its path from a
/// value type. Tab roots are *not* represented here — only detail screens that
/// are pushed onto a stack.
enum Route: Hashable {
    /// City Detail screen for the given city id.
    case cityDetail(cityId: String)
    /// Places list for the given city id.
    case places(cityId: String)
    /// Detail screen for a single itinerary.
    case itineraryDetail(itineraryId: String)
    /// Phase 7B: places within a walk of me.
    case nearMe
}
