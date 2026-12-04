//
//  SyncCenterView.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import SwiftUI

/// The Sync Center: a dashboard over the offline-first state. Shows connectivity,
/// sync history, cached counts, and cache freshness, and offers manual sync,
/// cache-clear, and a demo connectivity toggle.
struct SyncCenterView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model = SyncCenterViewModel()
    @State private var showClearConfirmation = false

    var body: some View {
        List {
            statusSection
            lastSyncSection
            cacheSection
            actionsSection
            if !model.state.log.isEmpty {
                activitySection
            }
        }
        .navigationTitle("Sync Center")
        .task { await model.observe(environment: environment) }
        .confirmationDialog(
            "Clear cached cities and places? Saved places will be kept.",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear Cache", role: .destructive) { model.clearCacheNow() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var onlineBinding: Binding<Bool> {
        Binding(get: { model.state.isOnline }, set: { model.setOnline($0) })
    }

    private var connectivityIcon: some View {
        Image(systemName: model.state.isOnline ? "wifi" : "wifi.slash")
            .foregroundStyle(model.state.isOnline ? Theme.Color.online : Theme.Color.offline)
    }

    private var statusSection: some View {
        Section("Status") {
            if model.state.canSimulateOffline {
                Toggle(isOn: onlineBinding) {
                    Label {
                        Text(model.state.isOnline ? "Online" : "Offline (simulated)")
                    } icon: { connectivityIcon }
                }
            } else {
                // The real app: the device's actual connectivity (NWPathMonitor).
                Label {
                    Text(model.state.isOnline ? "Online" : "Offline")
                } icon: { connectivityIcon }
            }
            HStack {
                Label("Cache freshness", systemImage: "clock.arrow.circlepath")
                Spacer()
                CacheStatusChip(status: model.state.cacheStatus)
            }
            if model.state.isSyncing {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Syncing…").foregroundStyle(Theme.Color.secondaryText)
                }
            }
        }
    }

    private var lastSyncSection: some View {
        Section("Last Sync") {
            StatRow(label: "Last successful", value: model.state.lastSuccessfulSyncText, systemImage: "checkmark.circle")
            if let failed = model.state.lastFailedSyncText {
                StatRow(label: "Last failed", value: failed, systemImage: "xmark.circle", tint: Theme.Color.error)
            }
            // Phase 7A: the outbox, and what the server refused last time.
            StatRow(label: "Waiting to send", value: "\(model.state.pendingChangesCount)", systemImage: "tray.and.arrow.up")
            if let refused = model.state.lastSyncError {
                Text("Not saved on the server: \(refused)")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Color.error)
            }
        }
    }

    private var cacheSection: some View {
        Section("Cache") {
            StatRow(label: "Cached cities", value: "\(model.state.cachedCitiesCount)", systemImage: "building.2")
            StatRow(label: "Cached places", value: "\(model.state.cachedPlacesCount)", systemImage: "mappin.and.ellipse")
            StatRow(label: "Saved places", value: "\(model.state.savedPlacesCount)", systemImage: "bookmark")
        }
    }

    private var actionsSection: some View {
        Section {
            Button {
                Task { await model.syncNow() }
            } label: {
                Label("Sync Now", systemImage: "arrow.clockwise")
            }
            .disabled(model.state.isSyncing)

            Button(role: .destructive) {
                showClearConfirmation = true
            } label: {
                Label("Clear Cache", systemImage: "trash")
            }
        } footer: {
            Text("Sync sends your changes, brings in changes from your other devices, and downloads only the city packs that changed. Clearing the cache keeps your saved places and trips.")
        }
    }

    private var activitySection: some View {
        Section("Activity") {
            ForEach(model.state.log) { entry in
                HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                    Image(systemName: entry.isError ? "exclamationmark.circle.fill" : "circle.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(entry.isError ? Theme.Color.error : Theme.Color.online)
                        .padding(.top, 6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.message).font(Theme.Font.caption)
                        Text(entry.time).font(.caption2).foregroundStyle(Theme.Color.secondaryText)
                    }
                }
            }
        }
    }
}

/// Simple label/value row used throughout the Sync Center.
private struct StatRow: View {
    let label: String
    let value: String
    let systemImage: String
    var tint: Color = Theme.Color.secondaryText

    var body: some View {
        HStack {
            Label(label, systemImage: systemImage)
            Spacer()
            Text(value).foregroundStyle(tint)
        }
    }
}

#Preview {
    NavigationStack {
        SyncCenterView()
            .environment(AppEnvironment.preview())
    }
}
