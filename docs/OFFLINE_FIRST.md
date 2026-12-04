# Offline-First Architecture

RoamReady is built around one rule:

```
The UI observes SwiftData (the local store) through an AsyncStream.
The remote API NEVER drives the UI directly.
Remote → Repository → write to SwiftData → SwiftData emits → UI updates.
```

Every screen renders from the local database. The network is an *enhancement* that keeps the database fresh — never a prerequisite for showing content.

## Why offline-first?

Travelers routinely lose connectivity (planes, metros, foreign SIMs, dead zones). An app that blanks out or spins forever offline is useless exactly when it's needed most. Offline-first flips the default: **cached data is the product**, and the network quietly improves it when available.

## The two paths

The architecture physically separates reading from writing so the network can't leak into the UI.

### Read path (observe)

```
View (.task)
  → @Observable ViewModel.observe()
    → UseCase (Observe…)
      → Repository.observe…()  →  makeObservedStream(PersistenceObserver)
        → Store.fetch (SwiftData)  → Mapper.toDomain
        → AsyncStream yields domain values
  → ViewModel updates its Equatable state
  → View renders
```

Reads are reachable *only* through `observe…()` methods, which come from SwiftData. There is no code path from a service response straight to a view.

### Write path (refresh / sync)

```
ViewModel.refresh() / syncNow()
  → UseCase (Refresh… / SyncAll)
    → Repository.refresh…()
      → PackSync / SyncEngine → RoamReady API (city packs; push + pull)
      → Store.upsert (SwiftData save)
      → PersistenceObserver.notifyChange()
  → every active observed stream re-fetches & re-emits
  → the read path above updates the UI
```

The service is reachable *only* through `refresh…()` / `syncAll()`, and those write into SwiftData. Nothing hands a DTO to a view.

## How observation works on iOS 17

SwiftData on iOS 17 has no first-party "observe this query as an `AsyncStream`" API. Because **every write in the app goes through a store**, we model observation explicitly:

- `PersistenceObserver` is a tiny main-actor change bus.
- `makeObservedStream(observer:fetch:)` builds an `AsyncStream` that emits an initial snapshot, registers a listener, and re-emits whenever any store commits a change (`notifyChange()`).
- Emissions are idempotent snapshots, so an extra emit is harmless.

Everything runs on the main actor, so `@Model` objects never cross actors — they're mapped to `Sendable` domain values before being yielded.

## Non-destructive errors

A failed refresh must never wipe the screen. Because the list is bound to the SwiftData stream (not to the refresh result), `refresh()` only writes on success. On failure it sets an `errorMessage` shown as a banner/inline strip while cached content stays visible. See `ExploreViewModel.refresh()` and the `failedRefreshPreservesCache` test.

## Connectivity as input, not a gate

`NetworkMonitor` is an abstraction with a real `NWPathMonitor` implementation and a togglable fake used in previews and tests. Connectivity flows *into* the UI as observable state (`SyncState.isOnline`, the offline banner) — it never blocks reads. Offline, a sync fails fast with `AppError.offline`; my changes wait in the outbox and go out at the next sync (Phase 7A).

## User-owned data survives everything

`isSaved` is user-owned local state. It is:
- never overwritten by a refresh (the place mapper preserves it), and
- protected from the cache-clear cascade (saved places are detached before cached data is deleted).

So the Saved tab and any itineraries built from saved places keep working with no network at all.

## State model

Every async surface models: **loading / success / empty / error**, plus **stale / offline** where relevant. See `CacheStatus` (fresh/stale/expired/empty) and the banner components (`SyncStatusBanner`, `OfflineBanner`, `CacheStatusChip`).

## Where to look in the code

| Concern | Type(s) |
|---|---|
| Change bus + observed streams | `PersistenceObserver`, `makeObservedStream` |
| Local source of truth | `*Store`, `*Entity` (SwiftData `@Model`) |
| Remote (7A) | `APIClient`, `RoamReadyAPI`, `SyncEngine`, `PackSync` |
| My changes (7A) | `LocalWriter`, `SyncOperation`, `PendingOperationEntity` (the outbox) |
| Coordination | `*RepositoryImpl` |
| Connectivity | `NetworkMonitor`, `AsyncValueBroadcaster` |
| Freshness | `CachePolicy`, `CacheStatus` |
