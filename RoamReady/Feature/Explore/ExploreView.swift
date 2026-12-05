//
//  ExploreView.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import SwiftUI

/// The Explore screen: a searchable, refreshable list of cities read from the
/// local store, with offline/sync banners and explicit loading/empty/error
/// states. Errors never replace cached content.
struct ExploreView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model = ExploreViewModel()

    var body: some View {
        content
            .navigationTitle("Explore")
            .background(Theme.Color.background)
            .toolbar {
                // Phase 7B: places within a walk of me.
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: Route.nearMe) {
                        Label("Near me", systemImage: "location.circle")
                    }
                }
            }
            .searchable(text: $model.searchText, prompt: "Search cities or countries")
            .refreshable { await model.refresh() }
            .task { await model.observe(environment: environment) }
    }

    @ViewBuilder
    private var content: some View {
        let state = model.state
        if state.isLoading && state.cities.isEmpty {
            LoadingView(message: "Loading cities…")
        } else if state.cities.isEmpty, let error = state.errorMessage {
            ErrorView(message: error) { Task { await model.refresh() } }
        } else if state.cities.isEmpty && model.searchText.isEmpty {
            EmptyStateView(
                systemImage: "map",
                title: "No Cities Yet",
                message: "Pull down to refresh and load cities.",
                actionTitle: "Refresh",
                action: { Task { await model.refresh() } }
            )
        } else if state.cities.isEmpty {
            EmptyStateView(
                systemImage: "magnifyingglass",
                title: "No Matches",
                message: "No cities match \u{201C}\(model.searchText)\u{201D}."
            )
        } else {
            cityList(state)
        }
    }

    private func cityList(_ state: ExploreState) -> some View {
        ScrollView {
            LazyVStack(spacing: Theme.Spacing.md) {
                if !state.isOnline {
                    OfflineBanner()
                }
                SyncStatusBanner(
                    isSyncing: state.isRefreshing,
                    cacheStatus: state.cacheStatus,
                    lastSyncText: state.lastSyncText
                )
                if let error = state.errorMessage {
                    // Non-destructive error surface: cached cities remain below.
                    inlineError(error)
                }
                ForEach(state.cities) { city in
                    NavigationLink(value: Route.cityDetail(cityId: city.id)) {
                        CityCard(city: city)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Theme.Spacing.md)
        }
    }

    private func inlineError(_ message: String) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(message).font(Theme.Font.caption)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.Color.error)
        .padding(Theme.Spacing.md)
        .background(Theme.Color.error.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
    }
}

#Preview {
    NavigationStack {
        ExploreView()
            .environment(AppEnvironment.preview())
    }
}
