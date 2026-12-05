//
//  SettingsView.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import SwiftUI

/// The Settings screen: appearance, auto-sync, cache expiration, destructive data
/// actions, and an About section. All preferences are `@AppStorage`-backed via
/// the settings store.
struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model = SettingsViewModel()
    @State private var showClearConfirmation = false
    @State private var showSignOutConfirmation = false

    var body: some View {
        Form {
            accountSection
            tripsSection
            appearanceSection
            syncSection
            dataSection
            aboutSection
        }
        .navigationTitle("Settings")
        .task { await model.observe(environment: environment) }
        .task { await model.observePendingChanges(environment: environment) }
        .task { await model.observeAccountSettings(environment: environment) }
        .confirmationDialog(
            "Clear cached cities and places? Saved places are kept.",
            isPresented: $showClearConfirmation, titleVisibility: .visible
        ) {
            Button("Clear Cache", role: .destructive) { model.clearCacheNow() }
            Button("Cancel", role: .cancel) {}
        }
        // An alert, not a confirmationDialog: on iOS 26 a dialog is a popover
        // anchored to its view (DevJourney iOS's lesson).
        .alert("Sign out?", isPresented: $showSignOutConfirmation) {
            Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(signOutMessage)
        }
    }

    // MARK: - Sections

    private var themeBinding: Binding<AppTheme> {
        Binding(get: { model.state.settings.theme }, set: { model.setTheme($0) })
    }

    private var autoSyncBinding: Binding<Bool> {
        Binding(get: { model.state.settings.autoSyncEnabled }, set: { model.setAutoSync($0) })
    }

    private var cacheExpirationBinding: Binding<Int> {
        Binding(get: { model.state.settings.cacheExpirationHours }, set: { model.setCacheExpiration(hours: $0) })
    }

    /// Phase 7A: unsent changes are lost on sign-out; say so, with the number.
    private var signOutMessage: String {
        let pending = model.state.pendingChanges
        if pending == 0 {
            return "Your saved places and trips are on the server; they come back when you sign in again. Downloaded cities stay on this phone."
        }
        return "\(pending) change\(pending == 1 ? "" : "s") haven't reached the server yet and will be lost. Go online and sync first to keep \(pending == 1 ? "it" : "them")."
    }

    private var accountSection: some View {
        Section {
            LabeledContent("Name", value: model.state.accountName)
            LabeledContent("Email", value: model.state.accountEmail)
            Text(model.state.pendingChanges == 0
                 ? "Everything is synced."
                 : "\(model.state.pendingChanges) change\(model.state.pendingChanges == 1 ? "" : "s") waiting to sync.")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Color.secondaryText)
            Button(role: .destructive) {
                showSignOutConfirmation = true
            } label: {
                HStack {
                    Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                    if model.state.isSigningOut {
                        Spacer()
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .disabled(model.state.isSigningOut)
        } header: {
            Text("Account")
        }
    }

    /// Phase 7B: settings stored on the ACCOUNT (every device of it follows them).
    private var tripsSection: some View {
        Section {
            Picker("Distances", selection: Binding(get: { model.state.account.distanceUnit }, set: { model.setDistanceUnit($0) })) {
                Text("Kilometres").tag("KM")
                Text("Miles").tag("MI")
            }
            Toggle("Trip reminders", isOn: Binding(get: { model.state.account.tripReminders }, set: { model.setTripReminders($0) }))
            Toggle("Shared-trip alerts", isOn: Binding(get: { model.state.account.collaboratorAlerts }, set: { model.setCollaboratorAlerts($0) }))
            if let error = model.state.accountError {
                Text(error).font(Theme.Font.caption).foregroundStyle(Theme.Color.error)
            }
        } header: {
            HStack {
                Text("Trips and notifications")
                if model.state.isSavingAccount { ProgressView().controlSize(.mini) }
            }
        } footer: {
            Text("Saved on your account. Trip reminders: \u{201C}Your trip starts tomorrow\u{201D}, the evening before (on this iPhone too). Shared-trip alerts are push notifications to your Android devices; on iPhone, see each trip's Activity.")
        }
        .disabled(model.state.isSavingAccount)
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Theme", selection: themeBinding) {
                ForEach(AppTheme.allCases) { theme in
                    Text(theme.title).tag(theme)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var syncSection: some View {
        Section {
            Toggle("Auto-sync", isOn: autoSyncBinding)
            Picker("Cache expiration", selection: cacheExpirationBinding) {
                ForEach(SettingsViewModel.cacheExpirationOptions, id: \.self) { hours in
                    Text(SettingsViewModel.expirationLabel(hours: hours)).tag(hours)
                }
            }
        } header: {
            Text("Sync")
        } footer: {
            Text("Auto-sync syncs when the app opens. Your changes are always sent a couple of seconds after you make them. Cache expiration controls when a city counts as stale.")
        }
    }

    private var dataSection: some View {
        Section {
            Button {
                showClearConfirmation = true
            } label: {
                Label("Clear Cache", systemImage: "trash")
            }
            if let error = model.state.errorMessage {
                Text(error).font(Theme.Font.caption).foregroundStyle(Theme.Color.error)
            }
        } header: {
            Text("Data")
        } footer: {
            Text("Clearing removes the downloaded cities (the next sync downloads them again). Saved places and trips stay.")
        }
    }

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("App", value: "RoamReady")
            LabeledContent("Version", value: Self.appVersion)
            Text("An offline-first travel guide. The UI always reads from a local SwiftData store; your changes are saved there first and synced with the RoamReady API; cities arrive as offline packs.")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Color.secondaryText)
        }
    }

    private static var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

#Preview {
    NavigationStack {
        SettingsView()
            .environment(AppEnvironment.preview())
    }
}
