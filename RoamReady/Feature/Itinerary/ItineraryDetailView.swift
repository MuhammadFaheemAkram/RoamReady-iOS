//
//  ItineraryDetailView.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import SwiftUI

/// Detail for a single itinerary: an ordered, reorderable list of stops that can
/// be marked visited or removed, plus a sheet to add saved places. All offline;
/// Phase 7A: synced, renamable, and read-only for a viewer.
struct ItineraryDetailView: View {
    let itineraryId: String
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ItineraryDetailViewModel
    @State private var showAdd = false
    @State private var showRename = false
    @State private var newTitle = ""

    init(itineraryId: String) {
        self.itineraryId = itineraryId
        _model = State(initialValue: ItineraryDetailViewModel(itineraryId: itineraryId))
    }

    var body: some View {
        Group {
            if let itinerary = model.state.itinerary {
                stopsList(itinerary)
            } else if model.state.isLoading {
                LoadingView(message: "Loading itinerary…")
            } else {
                EmptyStateView(systemImage: "questionmark.folder", title: "Itinerary Not Found")
            }
        }
        .navigationTitle(model.state.itinerary?.title ?? "Itinerary")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Phase 7A: a VIEWER (a trip shared with them) only looks.
            if model.state.itinerary?.canEdit ?? false {
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add place")
                        .disabled(model.state.addablePlaces.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newTitle = model.state.itinerary?.title ?? ""
                        showRename = true
                    } label: { Image(systemName: "pencil") }
                        .accessibilityLabel("Rename trip")
                }
            }
        }
        .alert("Rename trip", isPresented: $showRename) {
            TextField("Trip title", text: $newTitle)
            Button("Save") { model.renameTrip(to: newTitle) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Not saved", isPresented: Binding(get: { model.state.errorMessage != nil }, set: { if !$0 { model.dismissError() } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.state.errorMessage ?? "")
        }
        .task { await model.observe(environment: environment) }
        .sheet(isPresented: $showAdd) {
            AddPlaceSheet(places: model.state.addablePlaces) { place in model.add(place) }
        }
    }

    private func stopsList(_ itinerary: Itinerary) -> some View {
        List {
            if itinerary.places.isEmpty {
                Section {
                    Text("No stops yet. Tap + to add saved places from \(cityName(itinerary)).")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Color.secondaryText)
                }
            } else {
                if !itinerary.isOwner {
                    Section {
                        Text("Shared with you · \(itinerary.role.lowercased())")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Color.secondaryText)
                    }
                }
                Section {
                    ForEach(itinerary.places) { stop in
                        StopRow(stop: stop) { model.toggleVisited(stop) }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { model.removeStop(stop) } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                            }
                    }
                    .onMove(perform: itinerary.canEdit ? { offsets, destination in
                        var stops = itinerary.places
                        stops.move(fromOffsets: offsets, toOffset: destination)
                        model.reorderStops(stops.map(\.id))
                    } : nil)
                } footer: {
                    Text("Tap a stop to mark it visited. Use Edit to reorder or remove.")
                }
            }
        }
    }

    private func cityName(_ itinerary: Itinerary) -> String {
        model.state.addablePlaces.first?.cityName ?? "this city"
    }
}

/// A single itinerary stop with a visited toggle.
private struct StopRow: View {
    let stop: ItineraryPlace
    let onToggleVisited: () -> Void

    var body: some View {
        Button(action: onToggleVisited) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: stop.isVisited ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(stop.isVisited ? Theme.Color.online : Theme.Color.secondaryText)
                Text(stop.name)
                    .strikethrough(stop.isVisited)
                    .foregroundStyle(stop.isVisited ? Theme.Color.secondaryText : Theme.Color.primaryText)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Sheet listing saved places that can be added to the itinerary.
private struct AddPlaceSheet: View {
    let places: [Place]
    let onAdd: (Place) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if places.isEmpty {
                    EmptyStateView(
                        systemImage: "checkmark.circle",
                        title: "All Set",
                        message: "Every saved place for this city is already on the itinerary."
                    )
                } else {
                    List(places) { place in
                        Button {
                            onAdd(place)
                            dismiss()
                        } label: {
                            HStack(spacing: Theme.Spacing.md) {
                                Image(systemName: place.category.systemImage)
                                    .foregroundStyle(Theme.Color.accent)
                                    .frame(width: 28)
                                Text(place.name)
                                Spacer(minLength: 0)
                                Image(systemName: "plus.circle.fill").foregroundStyle(Theme.Color.accent)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Add a Place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        ItineraryDetailView(itineraryId: "preview")
            .environment(AppEnvironment.preview())
    }
}
