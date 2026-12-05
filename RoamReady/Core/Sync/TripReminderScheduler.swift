//
//  TripReminderScheduler.swift
//  RoamReady
//
//  Created by BitFuse on 05/12/2026.
//

import Foundation
import UserNotifications

/// One trip reminder to schedule.
nonisolated struct TripReminder: Sendable, Equatable {
    let tripId: String
    let title: String
    let body: String
    let fireDate: Date

    var identifier: String { TripReminderScheduler.prefix + tripId }
}

/// The notification centre, behind a protocol so tests don't need the real one.
@MainActor
protocol ReminderCenter: AnyObject {
    func isAuthorized() async -> Bool
    func requestAuthorization() async -> Bool
    func pendingIdentifiers() async -> [String]
    func schedule(_ reminder: TripReminder) async
    func remove(identifiers: [String])
}

/// "Your trip starts tomorrow" (Phase 7B) as a LOCAL notification.
///
/// The server sends this reminder as a push, at 18:00 in the trip's city the
/// evening before (Android gets it through FCM). This app has no Firebase,
/// so it schedules the same moment itself, from the trips it already has:
///
///   after every change of my trips (dates set, a trip shared with me, a
///   trip deleted) and of the account's "Trip reminders" setting:
///       wanted  = my trips with a start date whose evening-before is ahead
///       pending = what the notification centre holds ("trip-reminder-<tripId>")
///       remove pending - wanted; (re)schedule wanted
///
/// Offline-first: it needs no network at all. The tap opens the trip (AppLinks).
@MainActor
final class TripReminderScheduler {
    nonisolated static let prefix = "trip-reminder-"

    private let center: ReminderCenter
    private let clock: DateProvider

    init(center: ReminderCenter, clock: DateProvider) {
        self.center = center
        self.clock = clock
    }

    /// The reminders these trips need (pure: the tests check it directly).
    nonisolated static func reminders(for trips: [Itinerary], cities: [City], enabled: Bool, now: Date) -> [TripReminder] {
        guard enabled else { return [] }
        let cityById = Dictionary(cities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return trips.compactMap { trip in
            let city = cityById[trip.cityId]
            guard let fire = TripReminders.fireDate(startDate: trip.startDate, cityTimeZone: city?.timeZone ?? "UTC", now: now) else {
                return nil
            }
            let stops = trip.places.count
            return TripReminder(
                tripId: trip.id,
                title: "Your trip starts tomorrow",
                body: "\(trip.title) in \(city?.name ?? "your city") · \(stops) stop\(stops == 1 ? "" : "s")",
                fireDate: fire
            )
        }
    }

    // The latest inputs, from three observed streams (RootView): a change to
    // any of them re-plans the reminders.
    private var trips: [Itinerary] = []
    private var cities: [City] = []
    private var enabled = true

    func tripsChanged(_ trips: [Itinerary]) async {
        self.trips = trips
        await update(trips: trips, cities: cities, enabled: enabled)
    }

    func citiesChanged(_ cities: [City]) async {
        self.cities = cities
        await update(trips: trips, cities: cities, enabled: enabled)
    }

    func settingChanged(enabled: Bool) async {
        self.enabled = enabled
        await update(trips: trips, cities: cities, enabled: enabled)
    }

    /// Makes the notification centre hold exactly the reminders these trips need.
    func update(trips: [Itinerary], cities: [City], enabled: Bool) async {
        let wanted = Self.reminders(for: trips, cities: cities, enabled: enabled, now: clock.now)
        let pending = await center.pendingIdentifiers().filter { $0.hasPrefix(Self.prefix) }
        let wantedIds = Set(wanted.map(\.identifier))
        let stale = pending.filter { !wantedIds.contains($0) }
        if !stale.isEmpty { center.remove(identifiers: stale) }
        guard !wanted.isEmpty, await center.isAuthorized() else { return }
        for reminder in wanted { await center.schedule(reminder) } // same id: replaced
    }

    /// Asked when the traveller first gives a trip dates: that's when a reminder starts to make sense.
    func requestPermission() async -> Bool {
        if await center.isAuthorized() { return true }
        return await center.requestAuthorization()
    }

    /// Sign-out: no reminders for the previous account's trips.
    func removeAll() async {
        let pending = await center.pendingIdentifiers().filter { $0.hasPrefix(Self.prefix) }
        center.remove(identifiers: pending)
    }
}

/// The real notification centre.
@MainActor
final class SystemReminderCenter: ReminderCenter {
    private var center: UNUserNotificationCenter { .current() }

    func isAuthorized() async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func pendingIdentifiers() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    func schedule(_ reminder: TripReminder) async {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.userInfo = ["tripId": reminder.tripId]
        let interval = max(1, reminder.fireDate.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger))
    }

    func remove(identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }
}

/// Previews and tests: notifications go nowhere.
@MainActor
final class SilentReminderCenter: ReminderCenter {
    func isAuthorized() async -> Bool { false }
    func requestAuthorization() async -> Bool { false }
    func pendingIdentifiers() async -> [String] { [] }
    func schedule(_ reminder: TripReminder) async {}
    func remove(identifiers: [String]) {}
}
