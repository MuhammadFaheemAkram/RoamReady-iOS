# Architecture

RoamReady is a layered, unidirectional SwiftUI app. Data flows down as state; intents flow up as method calls.

```
SwiftUI View  →  @Observable ViewModel  →  UseCase  →  Repository  →  { SwiftData store | RoamReady API (via the sync engine) | Settings }
      ▲                                                                          │
      └──────────────────  observed AsyncStream (SwiftData is the source)  ◀─────┘
```

## Layers

| Layer | Folder | Responsibility |
|---|---|---|
| **App** | `App/`, `DI/` | Entry point, tab shell, route resolution, composition root (`AppEnvironment`) |
| **Feature** | `Feature/*` | Screens: `@Observable` view models + stateless-ish views |
| **Domain** | `Domain/*` | Value-type models, repository protocols, use cases |
| **Data** | `Data/*` | Mappers + repository implementations, demo seeder |
| **Core** | `Core/*` | Design system, networking, persistence, sync, storage, navigation, common |

## Rules (enforced by convention)

1. Views are mostly stateless; they render state and send intents.
2. View models are `@Observable`, `@MainActor`, expose read-only `state`, and receive intents as methods.
3. Repositories hide data sources behind protocols defined in the domain layer.
4. DTO / persistence model / domain model are separate, with mappers between them.
5. **Single source of truth**: the UI observes SwiftData; the network only writes into it.
6. Type-safe navigation via a `Route` enum + `navigationDestination`; detail screens are never tab roots.
7. Every async surface models loading / success / empty / error (+ stale / offline).
8. UI-facing types are `@MainActor`; shared value types are `nonisolated Sendable`.

## Concurrency model (Swift 6)

- Strict concurrency, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`.
- Stores, repositories, view models: `@MainActor` (they touch `@Model` objects and UI state).
- Value types (DTOs, domain models): `nonisolated Sendable`.
- Services and the network monitor: `nonisolated` so they run off the main actor; the broadcaster is `@unchecked Sendable` guarded by a lock.
- **Observation is structured**: view models run their `AsyncStream` loops with `async let` tied to the view's `.task`, so they cancel and clean up together. (An early bug where an unstructured `Task` inside a stream builder leaked and hung the test host is documented in `PHASE_5_SUMMARY.md`.)

## Composition root

`AppEnvironment` (`@Observable @MainActor`) is the single place concrete types are wired: the `ModelContainer`, stores, the API client and session (7A), the `LocalWriter`, `PackSync`, `SyncEngine` and `SyncScheduler`, the network monitor, settings store, and the repositories. It's injected via the SwiftUI environment and has `.live()` / `.preview()` factories.

See `OFFLINE_FIRST.md`, `SYNC_STRATEGY.md`, `CACHE_POLICY.md`, and `DATA_MODEL.md` for the offline-first specifics.
