# Phase 7A — Accounts, Server Catalog, City Packs and My Data

## Phase Goal

Until Phase 6, RoamReady read a bundled JSON file through `FakeTravelService`, and every trip and saved place lived only on this iPhone. Phase 7A connects the app to the real **RoamReady API** (`~/BitFuse/Python/roamready-api`, port 8010) without giving up anything that made it offline-first:

- **Accounts:** sign in, sign up, and a session gate. Tokens live in the **Keychain** and are refreshed silently.
- **The catalog comes from city packs:** a sync checks one manifest (usually a 304) and downloads only the cities that changed. Each pack is verified with SHA-256 before it replaces a single row.
- **My data is synced:** saved places and trips are written to SwiftData first, with an **operation** in an outbox in the same save. A sync pushes the outbox and pulls what changed on my other devices.
- **v1's data is kept:** the store upgrades in place, and v1's trips and saved places are queued so the first sign-in uploads them.
- **Trips can be renamed and deleted, and stops dragged into a new order.** Reordering uses sort keys, so two people reordering offline never renumber each other's stops.

The Android app did the same in its Phase 7A; it is the spec, and both apps send the same operations. Shared trips, planning, "near me" and push notifications are Phase 7B.

## What Was Implemented

**Networking and accounts** (ported from DevJourney iOS):
- `APIClient` (URLSession + async/await): bearer token, one silent refresh on a 401 shared by every request waiting on it (single-flight), the API's one error shape decoded into `AppError.server(message:code:statusCode:)`.
  - `conditionalGet(_:etag:)` sends `If-None-Match` and returns `nil` data on a 304.
  - A path starting with `/` (a pack file, `/static/packs/…`) is resolved against the server root, not `/api/v1/`.
- `RoamReadyAPI` (protocol) + `LiveRoamReadyAPI`: login, register, logout, me, pack manifest, pack download, push, pull. Tests use `ScriptedAPI`; previews use `OfflineRoamReadyAPI` (the bundled catalog, no network).
- `KeychainTokenStore`, `UserDefaultsAccountStore`, `InstallationID` (sent as `X-Installation-ID` at login), `AuthSession`.
- `LoginView` + `AuthViewModel`: sign in and sign up on one screen. `RootView` is the session gate: loading → tabs if signed in, otherwise sign-in. No navigation calls on sign-in or sign-out.
- `APIConfiguration`: `http://127.0.0.1:8010/api/v1/` by default (the simulator shares the Mac's network), overridable with the `ROAMREADY_API_BASE_URL` environment variable. `Info.plist` allows plain HTTP to local hosts only (`NSAllowsLocalNetworking`).

**SwiftData, upgraded in place** (lightweight migration: every new property has a default):

| Model | Change |
| --- | --- |
| `CityEntity` | + latitude, longitude, time zone, place count, version |
| `PlaceEntity` | + latitude, longitude, attribution |
| `ItineraryEntity` | + `role` (OWNER / EDITOR / VIEWER), default OWNER |
| `ItineraryPlaceEntity` | + `sortKey`, `visitedAt`, latitude, longitude |
| `SyncMetadata` | + pull cursor, manifest ETag, last error, `legacyQueued` |
| `PendingOperationEntity` (new) | the outbox: one row per operation, as the JSON the API expects, with a sequence number |
| `CityPackEntity` (new) | which pack (SHA-256) of each city is installed |

SwiftData has no hand-written migration step like Room's, so the upload of v1's data runs once at start-up instead: **`LegacyDataQueue`** (when `legacyQueued` is false) queues `SAVE_PLACE`…, then each trip's `CREATE_TRIP`, `ADD_STOP`… and `SET_STOP_VISITED`. It also **lowercases ids**: v1 made them with `UUID().uuidString` (uppercase), and the server stores UUIDs lowercase, so an uppercase id would come back from a pull as a different row. Stops get sort keys `V`, `W`, `X`… from their v1 order.

**The sync** (`Core/Sync/`):
- `Operations`: the 9 operations as JSON, each with a new lowercase `opId`.
- `LocalWriter`: queue the operation next to the row change, `commit()` saves both, notifies the `PersistenceObserver`, then calls `requestSync()`.
- `SyncEngine` (`@Observable`, single-flight: the button, sign-in and a debounced request never overlap): push, then pull, then packs.
  - pushes in batches of 100;
  - on a 422, sends one operation at a time and drops only the bad one;
  - pulls page by page (200), with the cursor saved in the same SwiftData save as the rows;
  - a row with an operation still waiting is not overwritten by a pull; deletions always apply;
  - after a REJECTED operation, pulls from the start and lets the server's copy replace ours;
  - after `409 SYNC_RESET_REQUIRED`, starts over;
  - a MEMBER change is ignored until 7B.
- `PackSync` + `PackDecoder`: manifest with `If-None-Match`; downloads only changed packs; gunzip; SHA-256 check; installs each city in one save (keeping `isSaved`, detaching saved places that left the pack); removes retired cities. The new ETag is saved only when every pack is installed.
  - `Gunzip` is hand-written: it reads the gzip header and inflates the raw deflate stream with Foundation's `NSData.decompressed(using: .zlib)`. `CryptoKit.SHA256` hashes the result.
- `SyncScheduler`: `requestSync()` (2 s debounce, so a burst of edits is one push), `syncNow()`, `cancel()`. iOS has no WorkManager, so syncs run while the app is open: after each change, at sign-in, at launch (if Auto sync is on) and whenever the app comes back to the foreground.
- `LocalUserData.clear` on sign-out: deletes my data and the outbox, keeps the catalog.

**Screens:**
- **Itinerary:**
  - Rename (pencil button + alert) and Delete (owner only).
  - Drag stops into a new order (Edit). `FractionalIndex.movesFor(newOrder:)` finds the longest run of stops already in order (an LIS), so only the stops that really moved get new keys.
  - A trip shared as VIEWER is read-only: no edit, add, rename or delete controls.
- **Settings:** an Account section (name, email) and Sign out, which warns with the number of unsent changes. "Reset demo data" is gone.
- **Sync Center:** "Waiting to send" (the outbox) and "Not saved on the server: …" (the last thing the server refused). The Online/Offline switch only exists in previews and tests; the real app shows its true connectivity.

**Removed:** `TravelService`, `FakeTravelService`, `ConnectivityAwareTravelService`, `DemoDataSeeder`, `ResetDemoDataUseCase`, `FakeTravelServiceTests`.

## Live Check (2026-12-05, iPhone 17 Pro simulator against the dev API)

The real upgrade path, start to finish:

1. **v1 data:**
   - Built and installed v1 from `main`.
   - Saved La Boqueria Market and Park Güell (Barcelona).
   - Created a trip with both as stops and ticked La Boqueria as visited.
2. **Upgrade:**
   - Installed 7A over it: the store upgraded with no crash, and the sign-in screen appeared.
   - Signed in as `demo@roamready.app`.
3. **First sync:**
   - The server got the trip under its **lowercase** id, with stops `V` (La Boqueria, visited, with its time) and `W` (Park Güell), and both saves.
   - All 8 city packs were installed, matching the manifest city by city (Lisbon has 3 places because the server has one place that isn't ACTIVE).
   - The pull also brought the demo account's own trip, "Lisbon weekend".
   - The outbox was empty and `legacyQueued` was set, so v1's data is never queued twice.
4. **Rename, tick and drag** each reached the server within about 2 s (`RENAME_TRIP`, `SET_STOP_VISITED`, `MOVE_STOP`, all APPLIED):
   - the new title;
   - Park Güell visited;
   - Park Güell dragged above La Boqueria: one `MOVE_STOP` gave La Boqueria key `X`, after Park Güell's `W`; no other stop changed.
5. **Offline:**
   - With the API stopped, unticked Park Güell: the tick changed at once, and the Sync Center showed "Waiting to send 1" and the failed attempt.
   - API back, Sync Now: push, pull, then the manifest answered 304. "Waiting to send 0"; the server had the stop unvisited.
6. **Clean-up, through the app:** swipe-deleted the trip (`DELETE_TRIP`) and removed both saves (`UNSAVE_PLACE` ×2), so the demo account is back to its own data.

**Found and fixed during the check:**
- A sync that had just finished read "Last synced **in 0 seconds**": the screen took `now` a moment before the sync was stamped. `RelativeTime` now says "just now" for anything under 5 s old (or a hair in the future). Test: `justNow`.
- The Sync Center still showed v1's demo **Online switch** in the real app, where nothing was behind it: flipping it would log "Went offline (simulated)" and change nothing. It now shows only in previews and tests. Test: `noSwitchWithoutDemoControl`.

## iOS / Swift Concepts Demonstrated

- **URLSession + async/await** with a single-flight token refresh: the first 401 starts one refresh `Task`; every other request awaits the same task, so the refresh token is never rotated twice.
- **Keychain** (`SecItemAdd`/`SecItemCopyMatching`) for tokens, behind a `TokenStore` protocol with an in-memory twin for tests.
- **SwiftData lightweight migration:** new stored properties with default values, no `VersionedSchema` needed. Its limit (no place for custom code) is why `LegacyDataQueue` runs at start-up.
- **`@Observable` + `@MainActor` everywhere (Swift 6 default isolation):** the engine, the writer and the scheduler share one actor, so "one sync at a time" is a flag, not a lock.
- **`NWPathMonitor`** as an `AsyncStream` of connectivity (`RealNetworkMonitor`).
- **CryptoKit** `SHA256`, and **Compression via `NSData.decompressed(using: .zlib)`** for raw deflate.
- **`List` + `.onMove`** feeding a repository that turns a new order into the fewest moves.
- **Swift Testing:** `@Suite`, `@Test`, `#expect(throws:)`, recorded API answers as fixtures (shared with Android).

## Offline-First Concepts Demonstrated

- **Optimistic writes + an outbox:** the screen never waits for the network; the change and its operation are saved together.
- **Operations, not snapshots:** two devices renaming a trip and ticking a stop offline both survive, because each operation touches one field.
- **Idempotency keys:** an `opId` made once and stored. A retried push is answered "already done", never applied twice.
- **A cursor saved atomically with the data it covers:** a crash can re-deliver changes (harmless), never skip them.
- **Pending rows win locally:** a pulled change is not applied over a row with an operation still waiting. The next pull brings the merged result. Deletions always apply.
- **When the server refuses, its copy wins:** a rejection triggers a pull from the start, so the app never keeps a "ghost" change.
- **Content-addressed packs:** immutable files, a tiny manifest, `If-None-Match`, and a hash check before install.
- **Fractional indexing:** a move changes one row; there is no renumbering to collide.
- **One id format on both sides:** the client makes ids exactly as the server stores them (lowercase UUIDs).

## Data Flow

**Tick a stop as visited, on a plane:**

```text
Tap the stop -> ItineraryDetailViewModel.toggleVisited
  -> ItineraryRepositoryImpl -> LocalWriter
       stop.isVisited = true, visitedAt = now
       queue SET_STOP_VISITED {opId, stopId, visited, visitedAt}
       commit(): one SwiftData save -> PersistenceObserver -> the screen updates
  -> SyncScheduler.requestSync(): 2 s later, SyncEngine.sync() -> offline: kept, nothing lost
... landing, app in the foreground ...
RootView (scene active) -> requestSync() -> SyncEngine.sync()
  1. POST /me/sync/push  {"operations": [...]}  -> APPLIED -> removed from the outbox
  2. GET  /me/sync/pull?cursor=…                -> my other devices' changes, saved with the new cursor
  3. GET  /packs/manifest (If-None-Match)       -> 304: the catalog is current
```

**Upgrade from v1:**

```text
App launch -> SwiftData opens the v1 store, adds the new properties (defaults)
AppEnvironment.bootstrap() -> LegacyDataQueue.run (legacyQueued == false):
  ids lowercased, stops get keys V/W/X,
  outbox = SAVE_PLACE xN, CREATE_TRIP, ADD_STOP xN, SET_STOP_VISITED
  legacyQueued = true
First sign-in -> syncNow() -> the server has v1's trip; the pull brings it back with the server's fields
```

## Important Files Added

| File | Purpose |
| --- | --- |
| `Core/Networking/APIClient.swift` | URLSession client: tokens, refresh, errors, ETags |
| `Core/Networking/APIConfiguration.swift` | the base URL (+ `ROAMREADY_API_BASE_URL`) |
| `Core/Networking/RoamReadyAPI.swift` | the API: auth, me, pack manifest + files, push, pull |
| `Core/Networking/DTOs.swift` | the API's shapes (contract-tested against recorded answers) |
| `Core/Auth/TokenStore.swift`, `AuthSession.swift` | Keychain tokens, account, installation id |
| `Core/Sync/Operations.swift` | the API's operations, built in one place |
| `Core/Sync/LocalWriter.swift` | row + operation in one save |
| `Core/Sync/SyncEngine.swift` | push → pull → packs; `SyncScheduler` |
| `Core/Sync/PackSync.swift`, `PackDecoder.swift` | manifest, download, gunzip, verify, install |
| `Core/Sync/LegacyDataQueue.swift` | queue v1's data once; `LocalUserData` (sign-out cleanup) |
| `Domain/Order/FractionalIndex.swift` | sort keys, ported from the API (311 vectors) |
| `Data/Repository/AuthRepository.swift` | sign in / up / out |
| `Data/BundledCatalog.swift` | previews: the bundled catalog and an API that never goes online |
| `Feature/Auth/LoginView.swift`, `AuthViewModel.swift` | sign-in and sign-up |
| `Info.plist` | `NSAllowsLocalNetworking` |
| `RoamReadyTests/Phase7ATests.swift`, `Fixtures/` | 7A tests + the API's recorded answers |
| `docs/BACKEND_INTEGRATION.md` | running the app against the API |

## Important Types Added

| Type | Role |
| --- | --- |
| `SyncEngine` | THE sync; single-flight |
| `PackSync` | the catalog: one manifest, only changed packs |
| `LocalWriter` | the only way to change my data |
| `SyncOperation` | `savePlace`, `createTrip`, `addStop`, `moveStop`, … as JSON with an `opId` |
| `FractionalIndex` | `keyBetween`, `keysFor`, `movesFor(newOrder:)`: the same answers as the server |
| `APIClient` | silent refresh on 401, single-flight |
| `KeychainTokenStore` | tokens in the Keychain |
| `LegacyDataQueue` | v1 → server, once |

## Folder Structure Changes

```text
Core/
├── Auth/            NEW  tokens, account, installation id
├── Networking/      APIClient, APIConfiguration, RoamReadyAPI, DTOs
│                    (TravelService, FakeTravelService, ConnectivityAwareTravelService removed)
└── Sync/            + Operations, LocalWriter, SyncEngine, PackSync, PackDecoder, LegacyDataQueue
Domain/Order/        NEW  FractionalIndex
Feature/Auth/        NEW  sign-in, sign-up
Info.plist           NEW  local networking
RoamReadyTests/Fixtures/  NEW  the API's recorded answers (shared with Android)
```

## Interview Notes

- **"How does your app sync offline edits?"**
  - Every edit changes the row AND queues an operation, saved together in one SwiftData save.
  - A debounced sync pushes the outbox when online; operations carry a client-made `opId`, so retries are idempotent.
  - Then the app pulls changes since a cursor, saved in the same save as the rows.
- **"What if the server rejects an offline change?"**
  - The operation is dropped and the reason shown in the Sync Center.
  - The app pulls from the start and lets the server's copy replace its own, so there is no ghost state.
- **"How do you order a list that several devices edit offline?"**
  - Fractional sort keys: a move writes one key between its neighbours. Integer positions renumber every row and collide.
  - For a drag, `movesFor` keeps the longest already-ordered run and moves only the rest.
- **"How did you migrate existing users with SwiftData?"**
  - New properties with defaults (lightweight migration), then a one-time start-up step that queues v1's data, lowercases its ids and gives stops sort keys. A flag in `SyncMetadata` makes it run once.
- **"No WorkManager on iOS: when does it sync?"**
  - After each change (2 s debounce), at sign-in, at launch and when the app comes to the foreground. Background sync with `BGTaskScheduler` is a later step; the outbox means nothing is lost meanwhile.

## Learning Checklist

- [ ] I can explain why the outbox entry and the row change must be one save.
- [ ] I can explain why the pull cursor lives in SwiftData and not `UserDefaults`.
- [ ] I can trace a push retried after a timeout and say why it isn't applied twice.
- [ ] I can compute `keyBetween("V", "W")` and explain why a move changes one row.
- [ ] I can explain the 304 path of a sync, and why the ETag is saved last.
- [ ] I can explain why v1's uppercase ids had to be lowercased before the first push.
- [ ] I can explain why one refresh `Task` is shared by every request that got a 401.

## Future Improvements

- **7B:** shared trips (invites, members, activity); trip dates and days, route, optimize, split into days; "Near me"; push notifications.
- Background sync with `BGTaskScheduler` / `BGAppRefreshTask`, honouring Auto sync.
- Download only the cities a traveller marks for offline use, once the catalog has hundreds of cities.
- A "conflicts" list in the Sync Center that keeps the refused change's details, not only its message.

## Build & Test Status

✅ `xcodebuild build` succeeds. ✅ `xcodebuild test`: 65/65 passing across 14 suites. ✅ Live-checked on the iPhone 17 Pro simulator against the dev API (above).
