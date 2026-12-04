# Cache Policy

Cache freshness is a **first-class, explicit** part of the UI. The user always knows how current their offline data is.

## The states

`CacheStatus` has four cases:

| Status | Meaning | UI |
|---|---|---|
| `fresh` | Recently synced, well within the window | Green chip |
| `stale` | Past the halfway point of the window — usable, worth refreshing | Yellow chip + banner warning |
| `expired` | Older than the window — usable offline, refresh ASAP | Orange chip + banner warning |
| `empty` | Nothing cached yet | Neutral chip / empty state |

## The rule

`CachePolicy` owns a single knob, `expiration: Duration`, and a pure function:

```swift
func status(lastUpdated: Date?, now: Date) -> CacheStatus {
    guard let lastUpdated else { return .empty }
    let age = now.timeIntervalSince(lastUpdated)
    if age < 0 { return .fresh }                 // clock skew → treat as just-synced
    if age >= expirationSeconds { return .expired }
    if age >= expirationSeconds / 2 { return .stale }
    return .fresh
}
```

- `fresh` until the halfway point of the window.
- `stale` from the halfway point until the window elapses.
- `expired` afterward.
- `empty` when there's no timestamp.

Keeping this pure and injecting `now` (via `DateProvider`) makes every transition deterministically unit-testable — see `CachePolicyTests`.

## Configurable expiration

The window is user-configurable in Settings (`AppSettings.cacheExpirationHours`): 1h, 6h, 12h, 1 day (default), 2 days, 7 days. `AppSettings.cachePolicy` converts the stored hours into a `CachePolicy`.

Freshness is computed **at read time** in the mappers/repositories, so changing the expiration or simply the passage of time is reflected the next time data is emitted — the stored `lastUpdated` never changes, only its interpretation.

## Per-item vs. overall freshness

- **Per city**: `City.cacheStatus` is derived from that city's `lastUpdated`.
- **Overall** (Sync Center): computed from the *oldest* cached city's `lastUpdated`, so the dashboard reflects the least-fresh data.

## Clearing vs. expiring

- **Expiring** is passive: data stays and is labeled stale/expired; it remains fully usable offline.
- **Clearing** (Sync Center / Settings) is active: cached cities and unsaved places are deleted, but **saved places are preserved** (detached from their city before the cascade delete). Trips are kept too. Clearing also forgets the manifest ETag, so the next sync downloads every city pack again. (Phase 7A removed Reset Demo Data; signing out is what removes my saved places and trips from the device.)
