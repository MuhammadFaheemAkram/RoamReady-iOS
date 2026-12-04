//
//  RootView.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import SwiftUI

/// Root of the app UI.
///
/// Phase 7A: a SESSION GATE first. Nobody signed in -> the sign-in screen;
/// otherwise the five-tab `TabView`. Signing out (or a refresh token the
/// server refuses) flips `isLoggedIn`, and the whole tab bar, with every back
/// stack, is replaced: no screen of the previous account stays visible.
/// (Android: SessionGate in MainActivity.)
///
/// WHEN TO SYNC: at sign-in (and at launch when already signed in), and each
/// time the app comes back to the foreground. Changes ask for a sync
/// themselves (LocalWriter, 2 s later).
///
/// Each tab owns its own `NavigationStack` driven by a per-tab `Router`, so that
/// deep navigation in one tab never affects another. Detail screens (City Detail,
/// Places) are pushed via the type-safe `Route` enum and are never tab roots.
struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    /// Mirrors the persisted appearance setting so the whole app follows it.
    @State private var theme: AppTheme = .system
    @State private var isBootstrapped = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if !isBootstrapped {
                LoadingView()
            } else if environment.session.isLoggedIn {
                tabs
            } else {
                LoginView()
            }
        }
        .tint(Theme.Color.accent)
        .preferredColorScheme(theme.colorScheme)
        .task {
            // Before any sync: v1's trips and saved places go into the outbox (once).
            await environment.bootstrap()
            isBootstrapped = true
        }
        .onChange(of: environment.session.isLoggedIn) { _, signedIn in
            // Just signed in: bring this account's trips and saved places (and
            // send v1's, queued at launch). Always, whatever Auto-sync says.
            if signedIn { Task { await environment.syncScheduler.syncNow() } }
        }
        .onChange(of: isBootstrapped) { _, ready in
            // Launch, already signed in: sync if Auto-sync is on (v1's meaning
            // of the toggle). Changes are always sent anyway (LocalWriter).
            guard ready, environment.session.isLoggedIn else { return }
            Task {
                if await autoSyncEnabled() { await environment.syncScheduler.syncNow() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, isBootstrapped, environment.session.isLoggedIn {
                environment.syncScheduler.requestSync()
            }
        }
        .task {
            // Follow the persisted appearance setting app-wide.
            for await settings in environment.settingsRepository.observeSettings() {
                theme = settings.theme
            }
        }
    }

    private func autoSyncEnabled() async -> Bool {
        for await settings in environment.settingsRepository.observeSettings() { return settings.autoSyncEnabled }
        return true
    }

    private var tabs: some View {
        TabView {
            ExploreTab()
                .tabItem { Label(AppTab.explore.title, systemImage: AppTab.explore.systemImage) }

            SavedTab()
                .tabItem { Label(AppTab.saved.title, systemImage: AppTab.saved.systemImage) }

            ItineraryTab()
                .tabItem { Label(AppTab.itinerary.title, systemImage: AppTab.itinerary.systemImage) }

            SyncCenterTab()
                .tabItem { Label(AppTab.syncCenter.title, systemImage: AppTab.syncCenter.systemImage) }

            SettingsTab()
                .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.systemImage) }
        }
    }
}

/// Describes the five root tabs and their SF Symbol / title metadata.
enum AppTab: Hashable, CaseIterable {
    case explore, saved, itinerary, syncCenter, settings

    var title: String {
        switch self {
        case .explore: "Explore"
        case .saved: "Saved"
        case .itinerary: "Itinerary"
        case .syncCenter: "Sync Center"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .explore: "map"
        case .saved: "bookmark"
        case .itinerary: "list.bullet.rectangle"
        case .syncCenter: "arrow.triangle.2.circlepath"
        case .settings: "gearshape"
        }
    }
}

#Preview {
    RootView()
        .environment(AppEnvironment.preview())
}
