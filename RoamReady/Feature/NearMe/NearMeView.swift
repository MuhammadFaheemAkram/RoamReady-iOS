//
//  NearMeView.swift
//  RoamReady
//
//  Created by BitFuse on 05/12/2026.
//

import SwiftUI

/// Phase 7B: places within a 5 km walk, nearest first. From the server
/// (PostGIS, the whole catalog) when online; from the downloaded cities when
/// not, and the screen says so. Android: NearMeScreen.
struct NearMeView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var result: NearbyResult?
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var unit = "KM"
    @State private var locations = LocationProvider()

    var body: some View {
        Group {
            if let result {
                list(result)
            } else if let errorMessage {
                ErrorView(message: errorMessage) { Task { await load() } }
            } else {
                LoadingView(message: "Finding where you are…")
            }
        }
        .navigationTitle("Near me")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .task {
            for await settings in environment.accountSettingsRepository.observe() { unit = settings.distanceUnit }
        }
    }

    private func list(_ result: NearbyResult) -> some View {
        List {
            if result.fromDownloads {
                Section {
                    Label("Offline: from your downloaded cities", systemImage: "arrow.down.circle")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Color.offline)
                }
            }
            if result.places.isEmpty {
                Text("Nothing within a 5 km walk of you.")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Color.secondaryText)
            }
            ForEach(result.places) { place in
                NavigationLink(value: Route.places(cityId: place.cityId)) {
                    HStack(spacing: Theme.Spacing.md) {
                        Image(systemName: place.category.systemImage)
                            .foregroundStyle(Theme.Color.accent)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name)
                            Text(place.cityName).font(Theme.Font.caption).foregroundStyle(Theme.Color.secondaryText)
                        }
                        Spacer()
                        Text(Distances.format(place.distanceM, unit: unit))
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Color.secondaryText)
                    }
                }
            }
        }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let here = try await locations.currentCoordinate()
            result = await environment.nearbyRepository.nearby(latitude: here.latitude, longitude: here.longitude)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
