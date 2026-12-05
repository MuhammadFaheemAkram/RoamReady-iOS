# Roadmap

RoamReady was built in six strict phases, each a single commit; Phase 7 connects it to the RoamReady API.

## Shipped

- ✅ **Phase 1 — Foundation**: project config (iOS 17, Swift 6), folder structure, design-system base, `AppEnvironment`, `Route`/`Router`, five-tab shell.
- ✅ **Phase 2 — Core Data + Offline Foundation**: domain models, DTOs, SwiftData `@Model` entities + `SyncMetadata`, mappers, stores, fake service, network monitor, cache policy, repositories, DI, seed, DAO/store tests.
- ✅ **Phase 3 — Explore + City Details**: observe cities from the store, refresh into the store, search, sync/offline/stale banners, loading/empty/error preserving cache.
- ✅ **Phase 4 — Places + Saved Places**: observe places, category filter + search, save/unsave, fully-offline Saved screen grouped by city.
- ✅ **Phase 5 — Itinerary + Sync Center**: offline itinerary CRUD (add/remove/visit/reorder), Sync Center (state, manual sync, clear cache, activity log, demo connectivity toggle).
- ✅ **Phase 6 — Settings + Docs + CI**: appearance/auto-sync/cache-expiration settings, reset demo data, full docs, GitHub templates, CI.
- ✅ **Phase 7A — The RoamReady API** (`feature/api-binding`): accounts and a session gate; the catalog from city packs (manifest + SHA-256-checked downloads); saved places and trips synced through an outbox and a pull cursor; v1's data kept and uploaded; trip rename, delete and drag reorder; viewer trips read-only. See [PHASE_7A_SUMMARY.md](PHASE_7A_SUMMARY.md).

- ✅ **Phase 7B — Shared trips, planning, Near me, reminders** (`feature/api-binding`): invite links and members; dates, days, notes, the route computed on the phone, Optimize / Split as outbox operations, Open in Maps; Near me with an offline fallback; local trip reminders; account settings on the server. See [PHASE_7B_SUMMARY.md](PHASE_7B_SUMMARY.md).

## Next

- **Push on iOS** (APNs through Firebase): collaborators' changes and server-sent reminders.

## Future

- **Background sync** with `BGTaskScheduler`, honoring the `autoSync` setting.
- **Richer offline**: pre-download images for saved places; download only the cities marked for offline use.
- **Itinerary**: dates/day grouping, multiple itineraries per city, share/export.
- **Persisted sync log** (currently session-only) in SwiftData.
- **Undo** for destructive actions (remove saved place, clear cache).
- **Accessibility & localization** passes; snapshot tests; SwiftLint config.
