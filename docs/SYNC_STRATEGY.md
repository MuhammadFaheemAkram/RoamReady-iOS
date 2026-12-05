# Sync Strategy

RoamReady syncs with the **RoamReady API** (Phase 7A). Sync never blocks the UI: every change is saved locally first, and every server answer is written into SwiftData, which the UI observes.

## Principles

1. **Local first:** an edit changes the SwiftData row and queues an **operation** in the outbox, in one save. The screen updates at once; the network comes later.
2. **Write-through:** server answers (pulled changes, city packs) are written into SwiftData; the store re-emits and the UI updates. Callers never receive server results directly.
3. **Non-destructive:** a failed sync leaves the outbox and the cached data intact and records the failure.
4. **Idempotent:** each operation carries an `opId` made once and stored, so a retried push is answered "already done", never applied twice.
5. **Observable:** sync progress, the outbox size, the last refused change, and history are shown in the Sync Center.

## Sync triggers

| Trigger | What runs | Where |
|---|---|---|
| A change to my data | Full sync, 2 s after the last change (debounced) | `LocalWriter.commit()` → `SyncScheduler.requestSync()` |
| Sign-in | Full sync now | `RootView` / `APIAuthRepository` |
| Launch (Auto sync on) | Full sync now | `RootView` |
| App back in the foreground | Full sync (debounced) | `RootView` (`scenePhase == .active`) |
| Manual "Sync Now" | Full sync now | `SyncCenterViewModel.syncNow()` → `SyncAllUseCase` |
| Pull-to-refresh (Explore) | City packs only | `CityRepositoryImpl.refreshCities()` → `PackSync.sync()` |
| City / Places refresh | That city's pack only | `PackSync.sync(onlyCityId:)` |

> iOS has no WorkManager: syncs run while the app is open. Background sync with `BGTaskScheduler` is a documented future step (see `ROADMAP.md`); the outbox means nothing is lost meanwhile.

## One full sync (`SyncEngine.sync()`)

```
single-flight: if a sync is already running, return
not signed in → .notLoggedIn (no request at all)
1. PUSH   the outbox, oldest first, 100 operations per request
          APPLIED / already done → removed from the outbox
          REJECTED → removed, its message kept ("Not saved on the server: …"),
                     and the pull below starts from the beginning
          422 → the batch is sent one by one, so only the bad operation is dropped
2. PULL   GET /me/sync/pull?cursor=… page by page until hasMore is false
          each page's rows AND the new cursor in one SwiftData save
          a row with an operation still waiting is not overwritten; deletions always apply
          409 SYNC_RESET_REQUIRED → forget the cursor and pull everything
3. PACKS  GET /packs/manifest (If-None-Match) → usually 304
          changed cities: download, gunzip, SHA-256 check, install in one save
          the manifest's ETag is saved only after every pack installed
record success (or failure) in SyncMetadata → the Sync Center updates
```

## Sync metadata

`SyncMetadata` is a single SwiftData row: `lastSuccessfulSync`, `lastFailedSync`, the **pull cursor**, the **manifest ETag**, the last refused change (`lastError`), and `legacyQueued` (v1's data was queued). The cursor lives next to the data it describes, so a crash can re-deliver changes (harmless) but never skip them.

## Connectivity

`RealNetworkMonitor` (`NWPathMonitor`) feeds `SyncState.isOnline` and the offline banners. It is input, not a gate: an offline sync fails fast with `AppError.offline`, `lastFailedSync` updates, and the outbox waits ("Waiting to send" in the Sync Center).

Previews and tests use `FakeNetworkMonitor`, and only there does the Sync Center show an Online/Offline switch.

## Conflict handling

- **Operations, not snapshots:** each operation changes one thing (a title, a stop's visited flag, a stop's sort key), so two devices editing different fields offline both survive.
- **Order:** stops are ordered by fractional sort keys (`FractionalIndex`); a move writes one key between its neighbours, so concurrent reorders don't renumber each other.
- **Pending rows win locally** until their operation is sent; the next pull brings the merged result.
- **When the server refuses, its copy wins:** a rejection triggers a pull from the start.
- **The catalog is the server's:** packs replace cities and places, but `isSaved` (mine) is kept, and a saved place that left a pack is detached rather than deleted.

## Phase 7B additions

- **More operations:** `SET_TRIP_DATES`, `SET_STOP_DAY`, `SET_STOP_NOTE` (a nil is sent as `null`). The server's Optimize / Split proposals (MOVE_STOP, SET_STOP_DAY without an opId) become ordinary operations with a fresh opId, applied locally and queued in one save.
- **More records stored:** trip dates, stop days and notes, and MEMBER changes ("<tripId>:<userId>"). A full pull replaces the members; a deleted trip takes its members with it.
- **Pull everything once:** `SyncMetadata.storedFieldsVersion` below `currentFieldsVersion` means the cursor skipped fields this version keeps, so the next sync pulls from the start and then records the new version in the same save.
- **Not through the outbox:** sharing (invites, roles, remove, leave) goes to the server first and is followed by a sync: it changes what other people may do, so it is confirmed before it shows. Account settings are one-field PATCHes, also online only.
- **Activity** is the server's: re-fetched 4 s after a change to the trip (after the 2 s debounced push).

## Sign-out

`LocalUserData.clear` deletes my trips, their members (7B) and the outbox, unmarks saved places (deleting saved snapshots of places no longer in the catalog), and forgets the pull cursor. Settings warns first if changes are still waiting to send. The downloaded catalog is kept.
