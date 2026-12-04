# Interview Notes

Q&A tailored to RoamReady's design.

### Q: What does "offline-first" mean here, concretely?
The UI only ever reads from SwiftData; the network only writes into SwiftData. Reads are reachable through `observe…()` (backed by the store), writes through `refresh…()`/`syncAll()` (which upsert and let the store re-emit). There's no code path from a service response to a view, so the app fully works offline from cache.

### Q: How do you observe SwiftData changes without a first-party stream API on iOS 17?
Every write goes through a store, so I publish a change on a main-actor `PersistenceObserver`. `makeObservedStream` emits an initial snapshot, registers a listener, and re-emits on `notifyChange()`. Snapshots are idempotent, so extra emits are harmless.

### Q: Why keep DTO, `@Model`, and domain types separate?
They change for different reasons — wire format, storage schema, UI needs. Mappers isolate those changes. Example: `PlaceEntity.summary` sidesteps the `NSObject.description` clash without leaking into the domain `Place.description`, and `cacheStatus` is derived only on the domain type.

### Q: How does a failed refresh avoid wiping the screen?
The list is bound to the SwiftData stream, not to the refresh result. `refresh()` writes only on success; on failure it sets `errorMessage`. Verified by `failedRefreshPreservesCache`.

### Q: How does Swift 6 strict concurrency shape the code?
UI-facing types (`@MainActor` stores/VMs), `nonisolated Sendable` value types, `nonisolated` services/monitors that run off the main actor, and a lock-guarded `@unchecked Sendable` broadcaster. Observation loops are structured (`async let`) so they cancel with the view.

### Q: You mentioned a bug — what was it?
Sync Center tests passed but the test host hung on exit. An unstructured `Task` inside an `AsyncStream` builder (watching connectivity) wasn't torn down when its consumer was cancelled, leaking a live task. Fix: observe connectivity with a structured `async let` loop tied to the view's task. Lesson: prefer scoped/structured concurrency over detached `Task {}` for long-lived observation.

### Q: How is connectivity handled?
`NetworkMonitor` is a protocol with a real `NWPathMonitor` impl and a togglable fake for previews and tests. It's observable input, not a gate: offline shows the banner, a sync fails fast, and my changes wait in the outbox (Phase 7A).

### Q: How does the cache know it's stale?
`CachePolicy` turns `lastUpdated` + `now` into `CacheStatus` (fresh → stale at the halfway point → expired past the window). It's pure and time-injected, so transitions are unit-tested exactly. Freshness is computed at read time.

### Q: What happens to saved data when the cache is cleared?
Clear-cache deletes cached cities and unsaved places but detaches and preserves saved places, so the Saved tab keeps working offline. Trips are kept as well; signing out is what removes my data from the device.

### Q: Why SwiftData over Core Data?
Same proven storage engine (SwiftData wraps Core Data), with type-safe declarative APIs. If we needed custom migrations or `NSFetchedResultsController`, we could drop to Core Data without changing the persistence concept.

### Q: How is navigation structured?
Each tab owns a `NavigationStack` + `Router`; detail screens are pushed via a type-safe `Route` enum resolved by one shared `RouteDestination`. Detail screens are never tab roots.

### Q: How would you make this production-ready?
Swap in a real `URLSession` service (no caller changes), add background sync via `BGTaskScheduler`, server-side versioning for multi-device conflicts, image pre-download for saved places, and a persisted sync log.
