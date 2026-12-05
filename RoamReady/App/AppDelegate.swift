//
//  AppDelegate.swift
//  RoamReady
//
//  Created by BitFuse on 05/12/2026.
//

import UIKit
import UserNotifications

/// Phase 7B: the notification centre's delegate, for the trip reminders.
///
///   tapped     -> open that trip (AppLinks: the Itinerary tab, the trip's screen)
///   in the app -> still shown as a banner (iOS hides it by default)
///
/// It must be set before the app finishes launching: a tap that LAUNCHES the
/// app is delivered right after, and would be lost otherwise.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Set by RoamReadyApp (the environment is created there).
    @MainActor var links: AppLinks?
    /// A tap that arrived before `links` was set.
    @MainActor private var pendingTripId: String?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    @MainActor
    func connect(_ links: AppLinks) {
        self.links = links
        if let tripId = pendingTripId {
            pendingTripId = nil
            links.openTrip(tripId)
        }
    }

    // The COMPLETION-HANDLER variants, finished on the main thread. (The
    // `async` variants on a nonisolated method made Swift call UIKit's
    // completion handler off the main thread, and UIKit aborted:
    // "_performBlockAfterCATransactionCommitSynchronizes", found in the live check.)

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let tripId = response.notification.request.content.userInfo["tripId"] as? String
        // UIKit's handler isn't Sendable; it is called exactly once, on the main thread.
        nonisolated(unsafe) let completionHandler = completionHandler
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let tripId {
                    if let links = self.links { links.openTrip(tripId) } else { self.pendingTripId = tripId }
                }
            }
            completionHandler()
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        nonisolated(unsafe) let completionHandler = completionHandler
        DispatchQueue.main.async { completionHandler([.banner, .sound]) }
    }
}
