//
//  ItineraryView.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import SwiftUI

/// The Itinerary list: trip plans built from saved places. Fully offline.
/// Phase 7B: trips shared with me too, and "Join a friend's trip" (a pasted invite link).
struct ItineraryView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model = ItineraryListViewModel()
    @State private var showCreate = false
    @State private var showJoin = false
    @State private var joinText = ""
    @State private var joinError: String?

    var body: some View {
        content
            .navigationTitle("Itinerary")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("New itinerary", systemImage: "plus") { showCreate = true }
                        Button("Join a friend's trip", systemImage: "person.2") {
                            joinText = ""
                            showJoin = true
                        }
                    } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New itinerary")
                }
            }
            .alert("Join a friend's trip", isPresented: $showJoin) {
                TextField("roamready://invite/…", text: $joinText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Continue") {
                    // The invite sheet (RootView) previews it: who, what, which role; then Join.
                    if let token = AppLinks.inviteToken(from: joinText) {
                        environment.links.pendingInviteToken = token
                    } else {
                        joinError = "That isn't a RoamReady invite link. It starts with roamready://invite/"
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Paste the invite link your friend sent you.")
            }
            .alert("Not an invite link", isPresented: Binding(get: { joinError != nil }, set: { if !$0 { joinError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(joinError ?? "")
            }
            .task { await model.observe(environment: environment) }
            .sheet(isPresented: $showCreate) {
                CreateItinerarySheet(cities: model.state.availableCities) { title, cityId in
                    model.createItinerary(title: title, cityId: cityId)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        let state = model.state
        if state.isLoading && state.itineraries.isEmpty {
            LoadingView(message: "Loading itineraries…")
        } else if state.itineraries.isEmpty {
            EmptyStateView(
                systemImage: "list.bullet.rectangle",
                title: "No Itineraries Yet",
                message: "Plan a trip from your saved places. Tap + to create one.",
                actionTitle: state.availableCities.isEmpty ? nil : "New Itinerary",
                action: state.availableCities.isEmpty ? nil : { showCreate = true }
            )
        } else {
            List {
                ForEach(state.itineraries) { itinerary in
                    NavigationLink(value: Route.itineraryDetail(itineraryId: itinerary.id)) {
                        ItineraryRow(itinerary: itinerary)
                    }
                    .swipeActions(edge: .trailing) {
                        // Phase 7A: only the owner deletes a trip (the server says so too).
                        if itinerary.isOwner {
                            Button(role: .destructive) { model.delete(itinerary) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Summary row for an itinerary: title, city, and progress (visited/total).
private struct ItineraryRow: View {
    let itinerary: Itinerary

    private var visitedCount: Int { itinerary.places.filter(\.isVisited).count }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(itinerary.title).font(Theme.Font.headline)
            HStack(spacing: Theme.Spacing.sm) {
                Label("\(itinerary.places.count) stops", systemImage: "mappin")
                if !itinerary.places.isEmpty {
                    Label("\(visitedCount) visited", systemImage: "checkmark.circle")
                }
                if !itinerary.isOwner {
                    // Phase 7B: shared with me.
                    Label(itinerary.role == "EDITOR" ? "Editor" : "Viewer", systemImage: "person.2")
                }
            }
            .font(Theme.Font.caption)
            .foregroundStyle(Theme.Color.secondaryText)
        }
    }
}

/// Sheet to create an itinerary: a title and a city that has saved places.
private struct CreateItinerarySheet: View {
    let cities: [CityRef]
    let onCreate: (_ title: String, _ cityId: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var selectedCityId: String = ""

    var body: some View {
        NavigationStack {
            Group {
                if cities.isEmpty {
                    EmptyStateView(
                        systemImage: "bookmark",
                        title: "No Saved Places",
                        message: "Save a few places first — itineraries are built from your saved places."
                    )
                } else {
                    Form {
                        Section("Name") {
                            RoamTextField(title: "e.g. Weekend in Paris", text: $title, systemImage: "pencil")
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                        }
                        Section("City") {
                            Picker("City", selection: $selectedCityId) {
                                ForEach(cities) { city in
                                    Text(city.name).tag(city.id)
                                }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                        }
                    }
                }
            }
            .navigationTitle("New Itinerary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(title, selectedCityId)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || selectedCityId.isEmpty)
                }
            }
            .onAppear {
                if selectedCityId.isEmpty { selectedCityId = cities.first?.id ?? "" }
            }
        }
    }
}

#Preview {
    NavigationStack {
        ItineraryView()
            .environment(AppEnvironment.preview())
    }
}
