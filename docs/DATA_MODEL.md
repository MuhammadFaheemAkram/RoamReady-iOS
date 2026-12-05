# Data Model

RoamReady keeps three representations of its data, separated by mappers so each can change for its own reasons.

```
CityDTO   (Codable, wire shape)   ── CityMapper ──▶   CityEntity   (@Model, SwiftData)   ── CityMapper ──▶   City   (domain, Sendable)
PlaceDTO  (Codable, wire shape)   ── PlaceMapper ─▶   PlaceEntity  (@Model, SwiftData)   ── PlaceMapper ─▶   Place  (domain, Sendable)
```

- **DTO** — matches the RoamReady API (7A: city packs, sync records; the bundled JSON for previews uses the same shape). Decodable only.
- **Entity** — the on-device SwiftData `@Model`. Adds persistence concerns (`lastUpdated`, `isSaved`, relationships, denormalized `cityName`).
- **Domain** — a plain `Sendable` value type the UI observes. Adds derived state (`City.cacheStatus`).

## SwiftData entities

### `CityEntity`
| Field | Notes |
|---|---|
| `id` | `@Attribute(.unique)` |
| `name`, `country`, `summary` | `summary` avoids the `NSObject.description` clash (SwiftData bridges to Core Data) |
| `imageURLString`, `travelTips` | |
| `lastUpdated` | basis for cache freshness |
| `latitude`, `longitude`, `timeZone`, `placeCount`, `version` | 7A, from the city pack |
| `places` | `@Relationship(deleteRule: .cascade, inverse: \PlaceEntity.city)` |

### `PlaceEntity`
| Field | Notes |
|---|---|
| `id` | `@Attribute(.unique)` |
| `cityId`, `cityName` | `cityName` is denormalized so saved places survive a city-cache clear and group offline |
| `name`, `summary`, `categoryRaw`, `imageURLString`, `rating` | |
| `isSaved` | user-owned; never overwritten by a refresh |
| `lastUpdated` | |
| `latitude`, `longitude`, `attribution` | 7A (`attribution`: "© OpenStreetMap contributors" for imported places) |
| `city` | inverse to `CityEntity.places` |

### `ItineraryEntity` / `ItineraryPlaceEntity`
A trip plan and its ordered stops. `ItineraryEntity.places` cascades to `ItineraryPlaceEntity`; each stop stores `placeId`, `name`, `isVisited`, and `order`.

Phase 7A: ids are the server's (lowercase UUIDs). `ItineraryEntity.role` is my role in the trip (OWNER / EDITOR / VIEWER). Each stop gains `sortKey` (a fractional key: stops are ordered by `sortKey`, then `id`, in byte order), `visitedAt`, and its coordinates. `order` is v1's position, used once to give v1's stops their first keys.

### `SyncMetadata`
A single-row model holding `lastSuccessfulSync` / `lastFailedSync`, observed by the Sync Center. Phase 7A adds the pull cursor, the manifest ETag, the last refused change (`lastError`) and `legacyQueued` (v1's data was queued for upload).

### `PendingOperationEntity` (7A)
The outbox: one row per operation not yet accepted by the server. `opId` (`@Attribute(.unique)`, made once, so a retried push is the same push), `type`, `entityId`, `payload` (the exact JSON sent), `createdAt`, and `sequence` (send order).

### `CityPackEntity` (7A)
Which pack of each city is installed: `cityId` (unique), `version`, `sha256`, `installedAt`. A city whose manifest hash differs is downloaded again.

### Phase 7B
- `ItineraryEntity` + `startDate`, `endDate` (plain dates in the city, both or neither).
- `ItineraryPlaceEntity` + `dayIndex` (1 = the first day; nil = not scheduled), `note`.
- `TripMemberEntity` (new): `key` "<tripId>:<userId>" (unique), `tripId`, `userId`, `name`, `role`, `joinedAt`. Written only by the pull.
- `SyncMetadata` + `storedFieldsVersion` (see `SYNC_STRATEGY.md`: pull everything once).

All optional or defaulted, so the 7A store upgrades in place too.

### Upgrading v1's store
Every new property has a default value, so SwiftData migrates the v1 store in place (lightweight migration). v1's data is then queued for upload once, at start-up, by `LegacyDataQueue` (see `PHASE_7A_SUMMARY.md`).

## Domain types

- `City`, `Place`, `Itinerary`/`ItineraryPlace`, `PlaceCategory`, `CacheStatus`, `CachePolicy`, `SyncState`, `AppSettings`/`AppTheme` — all `nonisolated Sendable` value types.

## Mappers

Pure functions in `Data/Mapper/`:
- `makeEntity(from:)`, `update(_:from:)` — DTO → entity (create/upsert), preserving `isSaved`.
- `toDomain(_:)` — entity → domain (`CityMapper.toDomain` also computes `cacheStatus` from `lastUpdated` + policy + now).

## SwiftData → Core Data

SwiftData is a modern, Swift-native layer built **on top of Core Data**:

| SwiftData | Core Data |
|---|---|
| `@Model` class | `NSManagedObject` entity |
| `ModelContainer` | `NSPersistentContainer` |
| `ModelContext` | `NSManagedObjectContext` |
| `@Attribute(.unique)` | unique constraint |
| `@Relationship(deleteRule:inverse:)` | relationship + delete rule |
| `FetchDescriptor` + `#Predicate` | `NSFetchRequest` + `NSPredicate` |

Choosing SwiftData gives Core Data's proven storage engine with type-safe, declarative Swift APIs. A team needing custom migrations, `NSFetchedResultsController`, or complex predicates could drop to Core Data without changing the *persistence concept* used here (a local single source of truth the UI observes).

One practical consequence we hit: **batch deletes** (`delete(model:where:)`) can't satisfy the mandatory inverse-relationship nullify on `PlaceEntity.city`, so deletes that touch related places are performed per-object to let SwiftData apply the cascade/nullify rules.
