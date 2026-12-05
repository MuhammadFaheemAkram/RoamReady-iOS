# RoamReady 🧭

**An offline-first travel guide for iOS.** Browse cities and places, save them for offline access, and build a simple itinerary — all designed around one architectural principle: the UI reads from a **local database as the single source of truth**, and the network only ever writes into that database.

> Built with SwiftUI, SwiftData, `@Observable`, and async/await on iOS 17+ (Swift 6 language mode).

**This branch (`feature/api-binding`, Phases 7A and 7B)** connects the app to the real RoamReady API (`~/BitFuse/Python/roamready-api`): accounts, offline city packs, saved places and trips synced across devices (7A); shared trips, trip planning, Near me and trip reminders (7B). `main` keeps the original fake-service version. See [Backend integration](docs/BACKEND_INTEGRATION.md), [Phase 7A](docs/PHASE_7A_SUMMARY.md) and [Phase 7B](docs/PHASE_7B_SUMMARY.md).

---

## Why Offline-First?

Travelers frequently lose connectivity — planes, subways, foreign SIMs, dead zones. RoamReady is built so that **every screen works from cached data**, and the network is treated as an *enhancement* that keeps the cache fresh, never as a prerequisite for showing content.

### The One Rule That Defines This App

```
UI observes SwiftData (local) through an AsyncStream.
The remote API NEVER drives the UI directly.
Remote → Repository → write to SwiftData → SwiftData emits → UI updates.
```

Never bypass the store. Every screen renders from the local database; refresh/sync writes into the database.

### Data-Flow Diagram

```
User opens screen
  → View collects state from @Observable ViewModel
  → ViewModel observes a UseCase
  → UseCase observes the Repository
  → Repository observes SwiftData (AsyncStream)
  → SwiftData emits cached data immediately  → UI shows cached data
User refreshes / auto-sync fires
  → Repository calls the RoamReady API (sync engine / city packs)
  → Repository writes response into SwiftData
  → SwiftData emits updated data  → UI updates automatically
```

---

## Features

- **Explore** — browse cities (works offline, shows "last synced"), search, pull to refresh.
- **City Detail** — overview, travel tips, popular places, offline availability.
- **Places** — browse places in a city, filter by category, save/unsave for offline use.
- **Saved Places** — fully offline, grouped by city.
- **Itinerary** — build a trip plan from saved places (reorder, mark visited), fully offline.
- **Sync Center** — online/offline status, last sync times, cached counts, cache freshness, manual sync, clear cache.
- **Settings** — appearance, auto-sync, cache expiration, account and sign out.
- (7A) **Accounts** — sign in or create an account; the app is behind a session gate.
- (7A) **City packs** — the catalog downloads as offline packs: one manifest check, only changed cities, each verified with SHA-256.
- (7A) **Synced trips** — saved places and trips sync across devices through an outbox (works offline, sends later) and a pull cursor.
- (7A) **Trip editing** — rename, delete and drag stops into a new order; trips shared with you show your role (a viewer can't edit).
- (7B) **Shared trips** — invite links for editors or viewers (share sheet, `roamready://invite`), preview and join, roles, leave, activity.
- (7B) **Trip planning** — dates in the city's calendar, a day and a note per stop, walking distances computed on the phone, Optimize route and Split into days (the server proposes, you apply), Open in Maps.
- (7B) **Near me** — places within a walk, from the server or (offline) from the downloaded cities.
- (7B) **Trip reminders** — "Your trip starts tomorrow", a local notification the evening before; the tap opens the trip.

---

## Tech Stack

| Area | Choice |
|---|---|
| Language | Swift 6 (Swift 6 language mode, strict concurrency) |
| Min deployment | iOS 17.0 · Xcode 16+ |
| UI | SwiftUI |
| State / observation | Observation framework (`@Observable`) |
| Concurrency | async/await, `Task`, `AsyncStream` |
| Persistence | **SwiftData** (single source of truth) |
| Preferences | `@AppStorage` behind a settings store |
| Dependency injection | Protocol-based constructor injection + `AppEnvironment` composition root |
| Networking | (7A) `URLSession` + async/await `APIClient`, Keychain tokens with single-flight refresh |
| Connectivity | `NetworkMonitor` abstraction (`NWPathMonitor` in the app, a togglable fake in previews and tests) |
| Navigation | `NavigationStack` + type-safe `Route` enum |
| Testing | Swift Testing (`@Test`, `#expect`) with protocol fakes |

---

## Architecture Summary

RoamReady uses a layered, unidirectional architecture:

- **View** (SwiftUI, mostly stateless) renders state and sends intents.
- **ViewModel** (`@Observable`, `@MainActor`) exposes read-only state.
- **UseCase** encodes a single unit of business logic.
- **Repository** (protocol) hides data sources: the API (through the sync engine), SwiftData, settings.
- **SwiftData** is the local single source of truth; it emits changes via `AsyncStream`.

DTO (Codable) ↔ persistence model (`@Model`) ↔ domain model (plain `struct`) are kept separate with mapper functions between them.

---

## Folder Structure

```
RoamReady/
├── App/            RoamReadyApp.swift, RootView.swift
├── Core/
│   ├── Common/         Result/AppError, Clock, RelativeTime, extensions
│   ├── DesignSystem/   Theme + reusable components
│   ├── Auth/           (7A) Keychain tokens, account, installation id
│   ├── Networking/     (7A) APIClient, RoamReadyAPI, DTOs; bundled JSON for previews
│   ├── Persistence/    ModelContainer, @Model types (incl. SyncMetadata), stores
│   ├── Storage/        SettingsStore
│   ├── Sync/           (7A) SyncEngine, LocalWriter, Operations, PackSync, LegacyDataQueue; NetworkMonitor
│   └── Navigation/     Route enum, Router
├── Domain/
│   ├── Model/          City, Place, PlaceCategory, Itinerary, SyncState, CacheStatus
│   ├── Order/          (7A) FractionalIndex (sort keys)
│   ├── Repository/     protocols
│   └── UseCase/
├── Data/               Mapper/, Repository/ implementations
├── Feature/            Auth/ Explore/ CityDetail/ Places/ Saved/ Itinerary/ SyncCenter/ Settings/
└── DI/                 AppEnvironment.swift
```

> Folders are added as each phase needs them. The Xcode project uses a file-system-synchronized group, so files added on disk are compiled automatically.

---

## How to Run

1. Open `RoamReady.xcodeproj` in Xcode 16 or later.
2. Select an iOS 17+ simulator (e.g. iPhone 17).
3. Start the RoamReady API on port 8010 (see [Backend integration](docs/BACKEND_INTEGRATION.md)).
4. Build & run (`⌘R`), then sign in (demo account: `demo@roamready.app`, password `DEMO_USER_PASSWORD` in the API's `.env`).

From the command line:

```bash
xcodebuild build -project RoamReady.xcodeproj -scheme RoamReady -destination 'platform=iOS Simulator,name=iPhone 17'
```

---

## The API (7A)

Up to Phase 6 a `FakeTravelService` decoded **bundled JSON** with a simulated delay. Phase 7A replaced it with `RoamReadyAPI` (`URLSession`) against the RoamReady API, without changing the central rule: repositories still write responses to SwiftData first, and the UI still only observes SwiftData. The catalog arrives as city packs; saved places and trips sync through an outbox of operations (push, then pull with a cursor). The bundled JSON is kept for SwiftUI previews only. Run the API and point the app at it as described in [Backend integration](docs/BACKEND_INTEGRATION.md).

## How Local Persistence Works

SwiftData `@Model` types are the on-device source of truth. Repositories write API responses into SwiftData and expose reads as `AsyncStream`s (via a `PersistenceObserver` change bus), so the UI updates automatically whenever the store changes.

## SwiftData → Core Data Note

SwiftData is a modern Swift-native wrapper built **on top of Core Data**. Each `@Model` class corresponds to a Core Data `NSManagedObject` entity, the `ModelContainer` wraps an `NSPersistentContainer`, and the `ModelContext` maps to an `NSManagedObjectContext`. Choosing SwiftData gives us Core Data's proven storage engine with type-safe, declarative Swift APIs. A team needing fine-grained control (custom migrations, `NSFetchedResultsController`, complex predicates) could drop down to Core Data without changing the persistence *concept* used here.

---

## Testing

Swift Testing with protocol-based fakes and an in-memory `ModelContainer` — **91 tests across 18 suites**. Coverage includes cache-status calculation, refresh-writes-to-store, save/unsave, search/filter, sync-state calculation, clear-cache, settings updates, SwiftData CRUD, and ViewModel behavior. 7A adds API contract tests on recorded answers, the sort-key port checked against the server's own outputs, the pack decoder, the sync engine against a scripted API, and the v1 upgrade. 7B adds the route checked against the server's recorded `/route` to the metre, trip days in the city's clock, the reminder's time, planning operations and proposals, shared trips, Near me (online and offline) and account settings. See [docs/TESTING.md](docs/TESTING.md).

---

## Documentation

**Offline-first deep-dives** — start here:
- [docs/OFFLINE_FIRST.md](docs/OFFLINE_FIRST.md) — the one rule, the read/write paths, how observation works.
- [docs/SYNC_STRATEGY.md](docs/SYNC_STRATEGY.md) — triggers, `syncAll` sequence, metadata, conflicts.
- [docs/CACHE_POLICY.md](docs/CACHE_POLICY.md) — fresh/stale/expired/empty and the freshness rule.
- [docs/DATA_MODEL.md](docs/DATA_MODEL.md) — DTO ↔ entity ↔ domain, entities, SwiftData→Core Data.

**Project**:
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/TESTING.md](docs/TESTING.md), [docs/LEARNING_NOTES.md](docs/LEARNING_NOTES.md), [docs/INTERVIEW_NOTES.md](docs/INTERVIEW_NOTES.md), [docs/ROADMAP.md](docs/ROADMAP.md).
- [docs/BACKEND_INTEGRATION.md](docs/BACKEND_INTEGRATION.md) — running the app against the RoamReady API.
- Per-phase learning summaries: [`docs/PHASE_1_SUMMARY.md`](docs/PHASE_1_SUMMARY.md) … [`docs/PHASE_6_SUMMARY.md`](docs/PHASE_6_SUMMARY.md), [`docs/PHASE_7A_SUMMARY.md`](docs/PHASE_7A_SUMMARY.md), [`docs/PHASE_7B_SUMMARY.md`](docs/PHASE_7B_SUMMARY.md).

---

## Screenshots

| Explore | City Detail | Places | Sync Center |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/explore.png" width="180" alt="Explore"> | <img src="docs/screenshots/city-detail.png" width="180" alt="City Detail"> | <img src="docs/screenshots/places.png" width="180" alt="Places"> | <img src="docs/screenshots/sync-center.png" width="180" alt="Sync Center"> |

See [docs/SCREENSHOTS.md](docs/SCREENSHOTS.md) for the full gallery (including Saved, Itinerary, Settings, and dark mode).

---

## Roadmap

Built in six strict phases: Foundation → Data/Offline foundation → Explore + City Detail → Places + Saved → Itinerary + Sync Center → Settings + Docs + CI. Phase 7A (this branch) connects the RoamReady API; Phase 7B adds shared trips, trip planning, "Near me" and trip reminders. See `docs/ROADMAP.md`.

---

## License

MIT — see [LICENSE](LICENSE).
