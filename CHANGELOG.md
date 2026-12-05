# Changelog

All notable changes to RoamReady are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project uses
Conventional Commits.

## [1.2.0] - 2026-12-05 (Phase 7B, `feature/api-binding`)

### Added
- Shared trips: invite links (editors or viewers) through the share sheet, `roamready://invite` links with a preview and Join, role changes, hand-over, remove, leave, and an activity feed per trip.
- Trip planning: dates in the city's calendar, a day and a note per stop, "Day 2 of 3 · Lisbon time", walking distances computed on the phone (equal to the server's `/route`), Optimize route and Split into days applied as outbox operations, Open in Maps.
- Near me: places within a 5 km walk, from the server, or from the downloaded cities when offline.
- Trip reminders as local notifications (18:00 in the city, the evening before); a tap opens the trip.
- Account settings on the server: kilometres or miles, trip reminders, shared-trip alerts.
- "Join a friend's trip" from a pasted link.

### Changed
- After the upgrade, the first sync pulls everything once, so trip dates, stop days, notes and members already on the server are stored.
- A trip's activity refreshes a few seconds after each change, and its times keep ageing.

### Fixed
- A crash when tapping a notification (the delegate's completion handler ran off the main thread).
- Joining from an invite now opens the trip (the navigation waited for the sheet to close).

## [1.1.0] - 2026-12-05 (Phase 7A, `feature/api-binding`)

### Added
- Connected to the RoamReady API: sign in, sign up, sign out, and a session gate; tokens in the Keychain, refreshed silently (single-flight).
- The catalog now comes from offline city packs: one manifest check (usually a 304), only changed cities downloaded, each verified with SHA-256.
- Saved places and trips sync across devices: each change is saved locally with an operation in an outbox, then pushed; changes from other devices are pulled with a cursor.
- v1's trips and saved places are kept (SwiftData lightweight migration) and uploaded at the first sign-in, with ids lowercased to match the server.
- Trips can be renamed, deleted (owner only) and reordered by drag (fractional sort keys); trips shared as viewer are read-only.
- Settings shows the account and warns about unsent changes on sign-out; the Sync Center shows changes waiting to send and the last refused change.

### Removed
- `FakeTravelService`, `ConnectivityAwareTravelService`, demo seeding and "Reset demo data". The Sync Center's Online switch now exists only in previews and tests.

### Fixed
- A sync that had just finished read "in 0 seconds"; it now reads "just now".

## [1.0.0] - 2026-08-05

Initial release — a complete offline-first travel guide, built in six phases.

### Added
- **Foundation**: iOS 17 / Swift 6 project, layered architecture, design system, `AppEnvironment` composition root, type-safe navigation, five-tab shell.
- **Offline data layer**: SwiftData `@Model` entities (+ `SyncMetadata`), DTOs, mappers, stores, `FakeTravelService` (delay + offline/error toggles), `NetworkMonitor` (real + fake), `CachePolicy`/`CacheStatus`, six repositories, demo seed.
- **Explore + City Detail**: observe cities from the store, refresh into the store, search, sync/offline/stale banners, loading/empty/error preserving cache.
- **Places + Saved**: category filter, search, save/unsave, fully-offline Saved screen grouped by city.
- **Itinerary + Sync Center**: offline itinerary CRUD (add/remove/mark-visited/reorder); Sync Center with sync-state, manual sync, clear cache, activity log, and a demo connectivity toggle.
- **Settings**: appearance (System/Light/Dark, applied app-wide), auto-sync toggle, cache-expiration selector, clear cache, reset demo data, About.
- **Docs & CI**: offline-first / sync / cache / data-model docs, architecture/testing/learning/interview notes, GitHub issue & PR templates, and an iOS CI workflow.
- **Tests**: 52 Swift Testing cases across 11 suites (cache policy, stores, repositories, view models).

### Notable fixes
- Marked shared value types `nonisolated` for Swift 6 cross-module use.
- Per-object deletes to satisfy SwiftData's mandatory inverse-relationship nullify.
- Replaced an unstructured observation task with structured `async let` loops (fixed a test-host exit hang).
