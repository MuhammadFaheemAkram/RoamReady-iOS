//
//  RouteDestination.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import SwiftUI

/// Resolves a `Route` to its destination screen. Centralised here so every tab's
/// `NavigationStack` shares one exhaustive, compile-checked mapping instead of
/// duplicating the switch.
struct RouteDestination: View {
    let route: Route

    var body: some View {
        switch route {
        case .cityDetail(let cityId):
            CityDetailView(cityId: cityId)
        case .places(let cityId):
            PlacesView(cityId: cityId)
        case .itineraryDetail(let itineraryId):
            ItineraryDetailView(itineraryId: itineraryId)
        case .nearMe:
            NearMeView()
        }
    }
}
