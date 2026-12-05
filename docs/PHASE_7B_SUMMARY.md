# Phase 7B — Shared Trips, Planning, Near Me and Reminders

## Phase Goal

7A made trips sync across MY devices. 7B makes them a **plan made together**, the same scope as the Android app's Phase 7B (Android is the spec):

- **Shared trips:**
  - The owner creates an invite link (EDITOR or VIEWER) and shares it with the iOS share sheet.
  - A friend opens it (`roamready://invite/…`), sees who invites them to what, and joins.
  - Owners change roles, hand the trip over or remove people; others can leave.
  - Each trip has an activity feed.
- **Planning:**
  - trip dates (calendar days in the city), a day and a note per stop;
  - "Day 2 of 3 · Lisbon time", "Starts tomorrow";
  - the walking route and its distances, computed on the phone;
  - **Optimize route** and **Split into days** (the server proposes, the traveller applies);
  - **Open in Maps** (the whole trip or one day).
- **Near me:** places within a 5 km walk, from the server, or from the downloaded cities when offline.
- **Trip reminders:** "Your trip starts tomorrow", as a **local** notification at the same moment the server pushes it to Android (18:00 in the city, the evening before). A tap opens the trip.
- **Settings on the account:** kilometres or miles, trip reminders, shared-trip alerts.

**The one difference from Android: no Firebase on iOS** (the approved plan). The server's pushes (a collaborator's change, the trip reminder) go to Android phones. On the iPhone, the reminder is scheduled locally from the trips the app already has, and collaborators' changes appear in each trip's Activity.

## What Was Implemented

**SwiftData (lightweight migration again, every new property optional):**

| Model | Change |
| --- | --- |
| `ItineraryEntity` | + `startDate`, `endDate` ("2027-05-12", in the city) |
| `ItineraryPlaceEntity` | + `dayIndex` (nil = not scheduled), `note` |
| `TripMemberEntity` (new) | who is in a trip: `key` "tripId:userId" (unique), name, role, joinedAt |
| `SyncMetadata` | + `storedFieldsVersion` |

**Pull everything once after the upgrade.** 7A's pulls already carried trip dates, stop days, notes and MEMBER changes, but 7A had nowhere to keep them, and its cursor moved past them. `SyncMetadata.storedFieldsVersion` (0 in a 7A store) is below `currentFieldsVersion` (2), so the next sync ignores the cursor and pulls everything once, then records version 2 in the same save. Android does the same in `MIGRATION_2_3`; SwiftData has no migration step, so the check lives in the engine.

**Sync:**
- TRIP and STOP records store dates, days and notes.
- MEMBER changes are stored (a full pull replaces the members, who are never edited on the phone); a deleted trip takes its members with it.
- New operations `SET_TRIP_DATES`, `SET_STOP_DAY`, `SET_STOP_NOTE`. A nil is SENT as `null` (`NSNull`): "no dates" must reach the server.
- `SyncOperation.fromProposal(ProposedOperation)`: a MOVE_STOP / SET_STOP_DAY the server proposed gets a fresh `opId` and is pushed like ours; an unknown kind is neither applied nor sent.

**Repositories:**
- `ItineraryRepository`:
  - `setDates`: both or neither, at most 30 days; a shorter trip un-schedules the stops past its end, as the server does;
  - `setStopDay` (needs dates, a day that exists), `setStopNote` (trimmed, 500 characters, empty = none);
  - `applyProposals`: local and outbox, in one save.
  - `addPlace` now records the stop's coordinates (the route needs them).
- `SharingRepository` (server first, then a sync): invites (create, preview, accept), change role, remove, leave, activity; members observed from SwiftData, the owner first.
- `PlanningRepository`: the optimize and split-days proposals, with the stops' names.
- `NearbyRepository`: the API; offline, or when the API can't answer, haversine over the downloaded places.
- `AccountSettingsRepository`: GET/PATCH `/settings` (one field at a time), cached in UserDefaults; forgotten at sign-out.

**Pure planning code** (`Domain/Planning/Planning.swift`, unit-tested):
- `RoutePlanner`: the server's formulas (haversine on 6,371,008.8 m, ×1.3, 80 m/min, minutes rounded up from the total, metres rounded half-to-even like Python's `round`). It matches the recorded `/route` answer to the metre.
- `CivilDate` + `TripDays`: status, day count, current day and days until start, in the CITY's time zone (an unknown zone falls back to UTC).
- `TripReminders.fireDate`: 18:00 in the city, the day before the trip; nil once it has passed.
- `Distances` (KM / MI) and `MapsLinks` (Google Maps walking directions, ≤ 9 waypoints; Apple Maps URLs take only a start and an end).

**Screens:**
- **Trip** (the itinerary detail, grown):
  - the timing ("Day 1 of 2 · Lisbon time"), the dates and the whole route;
  - a Plan section: Add / Change dates (two date pickers in UTC, so a picked day is the stored day), Optimize route, Split into days, Open in Maps;
  - the stops grouped by day, each with its walk from the previous stop, its note, and a ⋯ menu (day, note); drag to reorder within a day;
  - People (invite links, roles, remove, hand over, leave) and Activity (refreshed a few seconds after each change, once the sync has pushed it).
  - Viewers see no edit controls.
- **Invite sheet:** the preview ("Demo Friend invites you to …, as a viewer"), then Join; the trip opens once the sheet has closed. A link opened at the sign-in screen waits for sign-in.
- **Itinerary:** + menu → "Join a friend's trip" (paste a link, or a whole message containing one); shared trips show the role.
- **Near me** (Explore's toolbar): one position (`CLLocationManager.requestLocation`, 100 m accuracy), nearest first; "Offline: from your downloaded cities" when it came from the phone.
- **Settings:** "Trips and notifications" (Distances, Trip reminders, Shared-trip alerts), saved on the account; offline, the switch stays and says why.

**Plumbing:**
- `AppLinks` (observable, in the environment): the selected tab, a pending invite token, the trip to open, the trip just joined.
- `Info.plist`: the `roamready` URL scheme and `NSLocationWhenInUseUsageDescription`.
- `AppDelegate` (`UIApplicationDelegateAdaptor`): the notification centre's delegate; a reminder's tap opens the trip, even when it launched the app.
- `TripReminderScheduler` + `ReminderCenter` (protocol; `SystemReminderCenter` in the app, `SilentReminderCenter` in previews, a fake in tests): re-plans the reminders whenever trips, cities or the setting change. Permission is asked the first time a trip gets dates.

## Live Check (2026-12-05, iPhone 17 Pro simulator, dev API)

The 7B build was installed over the signed-in 7A install.

1. **Upgrade:** the next sync pulled from the start (`storedFieldsVersion` 0 → 2). "Lisbon weekend" showed 12–13 May 2027, "Starts in 159 days", Day 1 / Day 2, the note "Closed on Tuesdays", members Demo Traveller (Owner) and Demo Friend (Editor).
2. **The route:** the phone said **12.7 km · ~159 min** for the whole trip and **8.2 km · ~103 min** for the first leg; the server's `/route` said 12,700 m / 159 min and 8,212 m / 103 min.
3. **A test trip** ("7B check", Time Out → Belém → Gulbenkian, a bad order):
   - **17.8 km · ~223 min**, as on Android.
   - **Optimize:** "Saves 3.7 km of walking · ~176 min (14.0 km)", Apply: one MOVE_STOP (Belém → `Y`), the server has the same order.
   - **Dates** 5–6 Dec: the phone's date was 5 Dec, Lisbon's still the 4th, so "Starts tomorrow" (the city's clock); the notification permission was asked on this first date. After midnight in Lisbon: "Day 1 of 2 · Lisbon time".
   - **Split into days:** Day 1 Time Out + Gulbenkian (4.5 km · ~57 min, the server's own total), Day 2 Belém; the server has the same `day_index` values.
   - **A note** ("Go early") saved, and the activity line appeared on its own seconds later.
4. **Invites:**
   - "Invite people › Link for editors" showed the link once, and Share link opened the share sheet with "Join my trip "7B check" on RoamReady: roamready://invite/…".
   - A VIEWER link from Demo Friend (made through the API), opened with `xcrun simctl openurl`: the preview ("Demo Friend invites you to "Friend's Paris (iOS 7B check)" · Paris · you'd join as a viewer"), Join, and the trip opened on the Itinerary tab, read-only, with "Demo Traveller joined as viewer" in its activity.
   - Leave trip: gone from the phone; the server set the membership's `removed_at`.
5. **Near me** at Rossio (`xcrun simctl location … set 38.7139,-9.1394`): Time Out Market **961 m**, Gulbenkian Museum **2.9 km**. With the API stopped: the same answer, "Offline: from your downloaded cities".
6. **Settings:** Miles offline → refused with the reason, Kilometres kept; online → PATCH, the server has `MI`, the trip showed "8.7 mi" (as on Android); back to KM.
7. **Open in Maps** (Day 1): Safari opened Google Maps' walking directions Time Out → Gulbenkian.
8. **A reminder's tap** (delivered with `xcrun simctl push`, the same `tripId` payload the local reminder carries) with the app in the background: the trip opened.
9. **Clean-up:** both test trips deleted, the demo account back to "Lisbon weekend" and its 4 saves, KM, the simulated location cleared.

**Found and fixed during the check:**
- **A crash on a notification's tap.** The delegate used the `async` `didReceive` on a `nonisolated` method; Swift then called UIKit's completion handler off the main thread, and UIKit aborted (`_performBlockAfterCATransactionCommitSynchronizes`). Now the completion-handler variants, finished on the main thread.
- **Join didn't open the trip.** The navigation change was made while the invite sheet was still closing, and SwiftUI dropped it. The trip now opens from the sheet's `onDismiss`.
- **The activity was stale.** It was fetched once, when the screen opened, and its "just now" never aged: an unchanged row isn't redrawn by SwiftUI, so a time read inside it is frozen. Now it is re-fetched 4 s after any change to the trip, and each row reads the clock from a `TimelineView` (one per row: around the `ForEach` it turned the lines into one centred row).
- **Account settings' errors were out of sight** (shown at the bottom of Settings with Clear Cache's). They now show in their own section.
- "You're already in …" said "you'd join as a viewer"; it now says "you're in it already".

**Not checked live:** a reminder firing on its own (it fires at 18:00 in the city the evening before a trip). Its time and its scheduling are unit-tested; the tap was checked live.

## iOS / Swift Concepts Demonstrated

- **Custom URL schemes** (`CFBundleURLTypes`) and `.onOpenURL`; iOS asks "Open in RoamReady?" for a link from another app.
- **`ShareLink`** for the share sheet; `openURL` for Maps.
- **CoreLocation, one shot:** `requestWhenInUseAuthorization`, `requestLocation`, a delegate bridged to `async` with checked continuations.
- **UserNotifications:** authorization, `UNTimeIntervalNotificationTrigger`, pending requests by identifier (re-planned, never duplicated), the delegate for taps and foreground banners — and why its completion handlers must run on the main thread.
- **`UIApplicationDelegateAdaptor`** in a SwiftUI app.
- **Time zones done right:** `CivilDate` for "a day with no time", `Calendar` with the city's `TimeZone`; date pickers and formatters in UTC for plain dates.
- **`TimelineView`** for text that must change with the clock.
- **SwiftUI sheet timing:** act after a sheet has closed (`onDismiss`), not while it closes.

## Offline-First Concepts Demonstrated

- **Compute what you can locally:** route distances, trip days and the reminder's time are pure functions of synced data; tests prove they equal the server's answers.
- **Server proposes, client applies:** the optimizer's output is just operations, applied through the same outbox as any edit.
- **Confirmed actions vs optimistic edits:** sharing changes what OTHER people may do, so it waits for the server; trip edits don't.
- **Schema growth with a cursor:** an app that starts storing fields it used to drop pulls from the start once.
- **A graceful offline fallback:** Near me answers from the downloads, and says so; account settings say why they can't change offline.
- **Local where push isn't available:** the reminder is computed and scheduled on the device, from the same data and rule as the server's push.

## Data Flow

**An invite, end to end:**

```text
Owner: Trip › People › Invite people › "Link for editors"
  POST /me/trips/{id}/invites {role} -> {url: "roamready://invite/<token>"} (shown once)
  -> ShareLink -> a chat app
Friend opens the link -> .onOpenURL -> AppLinks.pendingInviteToken
  -> RootView's sheet (after sign-in): POST /invites/preview {token}
     "Demo Friend invites you to Friend's Paris, as a viewer"
  Join -> POST /invites/accept -> SyncEngine.sync(): the pull brings TRIP, STOPs, MEMBERs
  -> AppLinks.joinedTripId -> sheet closes -> onDismiss -> openTrip -> Itinerary tab -> the trip
```

**The trip reminder:**

```text
Trip dates set (or a shared trip arrives with dates) -> SwiftData -> observed by RootView
  -> TripReminderScheduler: wanted = trips whose 18:00-the-evening-before (city clock) is ahead
     pending "trip-reminder-*" not wanted -> removed; wanted -> (re)scheduled
18:00 in Lisbon, 11 May -> "Your trip starts tomorrow · Lisbon weekend in Lisbon · 3 stops"
  tap -> AppDelegate (main thread) -> AppLinks.openTrip(tripId)
```

## Important Files Added

| File | Purpose |
| --- | --- |
| `Domain/Planning/Planning.swift` | route, trip days, reminder time, distances, Maps links |
| `Domain/Model/Sharing.swift` | members, invite preview, activity, proposals, nearby, account settings |
| `Data/Repository/TripRepositories.swift` | sharing, planning, nearby, account settings |
| `Core/Sync/TripReminderScheduler.swift` | local trip reminders |
| `Core/Location/LocationProvider.swift` | one position for Near me |
| `Core/Navigation/AppLinks.swift` | invite links and notification taps → the right screen |
| `App/AppDelegate.swift` | the notification centre's delegate |
| `Feature/Invite/InviteSheet.swift` | preview and join |
| `Feature/NearMe/NearMeView.swift` | Near me |
| `RoamReadyTests/Phase7BTests.swift` | 26 tests; 15 more recorded answers in `Fixtures/` |

## Interview Notes

- **"How do two people plan a trip together offline?"** Each edit is an operation on one field of one row; the server applies them in arrival order and logs a change per row; every member's pull brings the others'. Ordering uses fractional keys, so two moves never collide.
- **"Where should a route optimizer run?"** On the server, so every member gets the same answer and the phone ships no solver. Distances, cheap and deterministic, are computed on the phone with the same formulas, verified against the server.
- **"How do you remind without push?"** The reminder is a pure function of data the device already has (the trip's start date and the city's zone), so the app schedules a local notification at the exact moment the server would push, and re-plans whenever the data changes.
- **"Your app starts storing a field it used to ignore."** Pull from the start once. With Room that's the migration; with SwiftData, a version number next to the cursor.
- **"A crash only on a notification tap?"** UIKit's completion handler called off the main thread — what an `async` delegate method on a nonisolated function does.

## Learning Checklist

- [ ] I can explain why the 7B app pulls everything once, and how `storedFieldsVersion` decides it.
- [ ] I can explain why trip days and the reminder time use the city's time zone.
- [ ] I can trace an invite link from the share sheet to the friend's trip screen.
- [ ] I can explain why sharing actions wait for the server but trip edits don't.
- [ ] I can explain why the notification delegate must finish on the main thread.
- [ ] I can explain why a row's "5 minutes ago" froze, and how `TimelineView` fixes it.

## Future Improvements

- Push on iOS (APNs through Firebase): collaborators' changes as notifications, and a server-sent reminder instead of the local one.
- https universal links for invites once there is a domain.
- A map of the day's route (MapKit) instead of an external link.
- Revoking an invite link from the app (`DELETE /me/trips/{id}/invites/{inviteId}`).
- Members' activity cached for offline reading.

## Build & Test Status

✅ `xcodebuild build` succeeds. ✅ `xcodebuild test`: 91/91 passing across 18 suites. ✅ Live-checked on the iPhone 17 Pro simulator against the dev API (above).
