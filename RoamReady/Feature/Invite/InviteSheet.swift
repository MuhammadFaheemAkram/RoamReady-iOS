//
//  InviteSheet.swift
//  RoamReady
//
//  Created by BitFuse on 05/12/2026.
//

import SwiftUI

/// Phase 7B: an invite link was opened (or pasted). First the PREVIEW, so
/// nobody joins blindly ("Sara invites you to Lisbon weekend, as an editor"),
/// then Join: the server makes me a member, a sync brings the trip, and the
/// trip opens. Android: InviteDialog.
struct InviteSheet: View {
    let token: String
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var preview: InvitePreview?
    @State private var errorMessage: String?
    @State private var isJoining = false

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Spacing.lg) {
                if let preview {
                    content(preview)
                } else if let errorMessage {
                    EmptyStateView(systemImage: "link.badge.plus", title: "Can't open this invite", message: errorMessage)
                } else {
                    LoadingView(message: "Opening the invite…")
                }
            }
            .padding()
            .navigationTitle("Trip invite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
        .task { await load() }
    }

    private func content(_ preview: InvitePreview) -> some View {
        VStack(spacing: Theme.Spacing.lg) {
            Image(systemName: "person.2.circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(Theme.Color.accent)
            Text(headline(preview))
                .font(Theme.Font.headline)
                .multilineTextAlignment(.center)
            Text("\(preview.cityName) · \(preview.memberCount) \(preview.memberCount == 1 ? "person" : "people") so far · " +
                 (preview.alreadyMember ? "you're in it already" : "you'd join as \(roleText(preview.role))"))
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Color.secondaryText)
                .multilineTextAlignment(.center)
            if let errorMessage {
                Text(errorMessage).font(Theme.Font.caption).foregroundStyle(Theme.Color.error)
            }
            Button {
                Task { await join() }
            } label: {
                Group {
                    if isJoining { ProgressView() } else { Text(preview.alreadyMember ? "Open the trip" : "Join trip") }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isJoining)
            Spacer(minLength: 0)
        }
    }

    private func headline(_ preview: InvitePreview) -> String {
        if preview.alreadyMember { return "You're already in \u{201C}\(preview.title)\u{201D}" }
        if let inviter = preview.invitedBy { return "\(inviter) invites you to \u{201C}\(preview.title)\u{201D}" }
        return "You're invited to \u{201C}\(preview.title)\u{201D}"
    }

    private func roleText(_ role: String) -> String {
        role == "EDITOR" ? "an editor (you can change the plan)" : "a viewer (you can look)"
    }

    private func load() async {
        do {
            preview = try await environment.sharingRepository.previewInvite(token: token)
        } catch {
            errorMessage = Self.message(error)
        }
    }

    private func join() async {
        guard let preview else { return }
        isJoining = true
        defer { isJoining = false }
        do {
            let tripId = preview.alreadyMember ? preview.tripId : try await environment.sharingRepository.acceptInvite(token: token)
            environment.links.joinedTripId = tripId // opened by RootView once this sheet is gone
            dismiss()
        } catch {
            errorMessage = Self.message(error)
        }
    }

    private static func message(_ error: Error) -> String {
        if case AppError.offline = error { return "You're offline. Opening an invite needs a connection." }
        return (error as? AppError)?.errorDescription ?? error.localizedDescription
    }
}
