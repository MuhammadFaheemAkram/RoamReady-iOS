# Backend integration (Phase 7A)

RoamReady talks to the **RoamReady API**, a FastAPI + PostGIS backend in
`~/BitFuse/Python/roamready-api`. This branch (`feature/api-binding`) holds
the integration; `main` keeps the original fake-service version. The Android
app (`~/AndroidStudioProjects/RoamReady`, same branch name) talks to the same
API with the same operations.

## Run the API

From `roamready-api` (its README has the full setup):

```bash
.venv/bin/uvicorn app.main:app --port 8010
```

Or the whole production-like stack in Docker (nginx on 8090): see its README, "Run it all in Docker".

## Point the app at it

The default base URL is `http://127.0.0.1:8010/api/v1/`: the simulator shares
the Mac's network, so `127.0.0.1` is the Mac. To use another server, set the
`ROAMREADY_API_BASE_URL` environment variable in the scheme
(Product › Scheme › Edit Scheme › Run › Arguments):

| Where | Base URL |
| --- | --- |
| Simulator → API on the Mac | `http://127.0.0.1:8010/api/v1/` (default) |
| Simulator → Docker stack (nginx) | `http://127.0.0.1:8090/api/v1/` |
| iPhone on the same Wi-Fi | `http://<the Mac's .local name or IP>:8010/api/v1/` (start uvicorn with `--host 0.0.0.0`) |

`Info.plist` sets `NSAllowsLocalNetworking`: plain HTTP is allowed to hosts on
the local network (such as `127.0.0.1` and `.local` names); a server on the
internet needs HTTPS.

## Accounts

Sign up in the app, or use the API's demo accounts (`demo@roamready.app`,
`friend@roamready.app`; the password is `DEMO_USER_PASSWORD` in the API's `.env`).
Tokens are kept in the Keychain (service `BitFuse.RoamReady.auth`).

## What the app calls

| When | Request |
| --- | --- |
| Sign in / up / out | `POST /auth/login` (form, + `X-Installation-ID`), `/auth/register`, `/auth/refresh`, `/auth/logout`; `GET /me` |
| Every sync, 1 | `POST /me/sync/push` (the outbox, ≤ 100 operations per request) |
| Every sync, 2 | `GET /me/sync/pull?cursor=&limit=200` (pages until `hasMore` is false) |
| Every sync, 3 | `GET /packs/manifest` (`If-None-Match`), then `GET /static/packs/<city>.<hash>.json.gz` for changed cities only |

The catalog comes ONLY from packs; the app doesn't call `/cities` or `/places`.

## When it syncs

iOS has no WorkManager, so syncs run while the app is open:

- 2 s after a change (`SyncScheduler.requestSync()`, debounced);
- at sign-in, and at launch when Auto sync is on;
- whenever the app comes back to the foreground;
- Sync Now in the Sync Center.

Changes made offline wait in the outbox ("Waiting to send" in the Sync Center)
and go out at the next of these.

## Checking it from the server

The API's database shows what the app sent. For example, the last operations of
the demo account:

```sql
SELECT so.type, so.status, so.reason
FROM sync_operations so JOIN users u ON u.id = so.user_id
WHERE u.email = 'demo@roamready.app'
ORDER BY so.created_at DESC LIMIT 10;
```

## Upgrading from v1

The first launch of this version keeps v1's trips and saved places and queues
them (`LegacyDataQueue`); the first sign-in uploads them to that account. The
operations are idempotent: a place the account had already saved is not saved twice.
