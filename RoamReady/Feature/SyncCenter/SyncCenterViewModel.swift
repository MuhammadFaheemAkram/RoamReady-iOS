//
//  SyncCenterViewModel.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// A single entry in the (session-only) sync activity log.
struct SyncLogEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    let time: String
    let message: String
    let isError: Bool
}

/// UI state for the Sync Center.
struct SyncCenterState: Equatable {
    var isOnline = true
    var isSyncing = false
    var lastSuccessfulSyncText = "Never"
    var lastFailedSyncText: String? = nil
    var cacheStatus: CacheStatus = .empty
    var cachedCitiesCount = 0
    var cachedPlacesCount = 0
    var savedPlacesCount = 0
    /// Phase 7A: changes waiting in the outbox, and the last thing the server refused.
    var pendingChangesCount = 0
    var lastSyncError: String? = nil
    /// Only previews and tests have a fake network to switch off. The real app
    /// shows its true connectivity and no switch (a switch that did nothing
    /// would be a lie).
    var canSimulateOffline = false
    var errorMessage: String? = nil
    var log: [SyncLogEntry] = []
}

/// Drives the Sync Center — the screen that makes the offline-first machinery
/// visible. It observes the computed `SyncState`, triggers a manual sync-all and
/// cache-clear, and lets the demo toggle connectivity to watch the app fall back
/// to cached data (and syncs fail) on demand.
@MainActor
@Observable
final class SyncCenterViewModel {
    private(set) var state = SyncCenterState()

    private var observeSync: ObserveSyncStateUseCase?
    private var observeConnectivity: ObserveConnectivityUseCase?
    private var syncAll: SyncAllUseCase?
    private var clearCache: ClearCacheUseCase?
    private var networkControl: FakeNetworkMonitor?
    private var isConfigured = false

    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    func observe(environment: AppEnvironment) async {
        configure(environment)
        async let syncLoop: Void = runSyncLoop()
        async let connectivityLoop: Void = runConnectivityLoop()
        _ = await (syncLoop, connectivityLoop)
    }

    private func runSyncLoop() async {
        guard let observeSync else { return }
        for await sync in observeSync() {
            state.isOnline = sync.isOnline
            state.isSyncing = sync.isSyncing
            state.cacheStatus = sync.cacheStatus
            state.cachedCitiesCount = sync.cachedCitiesCount
            state.cachedPlacesCount = sync.cachedPlacesCount
            state.savedPlacesCount = sync.savedPlacesCount
            state.pendingChangesCount = sync.pendingChangesCount
            state.lastSyncError = sync.lastError
            state.lastSuccessfulSyncText = RelativeTime.string(for: sync.lastSuccessfulSync, relativeTo: Date())
            state.lastFailedSyncText = sync.lastFailedSync.map { RelativeTime.string(for: $0, relativeTo: Date()) }
        }
    }

    /// Reflects live connectivity toggles immediately (the store-driven sync
    /// stream only re-emits on store changes).
    private func runConnectivityLoop() async {
        guard let observeConnectivity else { return }
        for await online in observeConnectivity() {
            state.isOnline = online
        }
    }

    func syncNow() async {
        state.errorMessage = nil
        appendLog("Sync started", isError: false)
        do {
            try await syncAll?()
            appendLog("Sync completed", isError: false)
        } catch {
            let message = (error as? AppError)?.errorDescription ?? "Sync failed."
            state.errorMessage = message
            appendLog(message, isError: true)
        }
    }

    func clearCacheNow() {
        do {
            try clearCache?()
            appendLog("Cache cleared (saved places kept)", isError: false)
        } catch {
            let message = (error as? AppError)?.errorDescription ?? "Couldn't clear cache."
            state.errorMessage = message
            appendLog(message, isError: true)
        }
    }

    /// Demo control: flip simulated connectivity. Drives the offline experience
    /// across the whole app via the shared network monitor.
    func setOnline(_ online: Bool) {
        guard let networkControl else { return }
        networkControl.setOnline(online)
        appendLog(online ? "Went online (simulated)" : "Went offline (simulated)", isError: false)
    }

    /// Wires the use cases. Called by `observe`, and callable directly (e.g. by
    /// tests) so actions are safe to invoke before the observation loop starts.
    func configure(_ environment: AppEnvironment) {
        guard !isConfigured else { return }
        observeSync = ObserveSyncStateUseCase(repository: environment.syncRepository)
        observeConnectivity = ObserveConnectivityUseCase(monitor: environment.networkMonitor)
        syncAll = SyncAllUseCase(repository: environment.syncRepository)
        clearCache = ClearCacheUseCase(repository: environment.syncRepository)
        networkControl = environment.demoNetworkControl
        state.canSimulateOffline = networkControl != nil
        isConfigured = true
    }

    private func appendLog(_ message: String, isError: Bool) {
        let entry = SyncLogEntry(id: UUID(), time: timeFormatter.string(from: Date()), message: message, isError: isError)
        state.log.insert(entry, at: 0)   // newest first
        if state.log.count > 20 { state.log.removeLast(state.log.count - 20) }
    }
}
