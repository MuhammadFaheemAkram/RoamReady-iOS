//
//  ItineraryTab.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import SwiftUI

/// Itinerary tab root. Phase 7B: opens a trip asked for from outside (a
/// joined invite, a reminder's tap) through `AppLinks.tripToOpen`.
struct ItineraryTab: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var router = Router()

    var body: some View {
        NavigationStack(path: $router.path) {
            ItineraryView()
                .navigationDestination(for: Route.self) { RouteDestination(route: $0) }
        }
        .environment(router)
        .onChange(of: environment.links.tripToOpen, initial: true) { _, tripId in
            guard let tripId else { return }
            router.path = [.itineraryDetail(itineraryId: tripId)]
            environment.links.tripToOpen = nil
        }
    }
}

#Preview {
    ItineraryTab()
        .environment(AppEnvironment.preview())
}
