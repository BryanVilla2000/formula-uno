# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Didactic offline-first F1 lap-timing game. The full spec is `prompt.md` (Spanish); `README.md` documents commands, the API contract and every decision the spec left open. Code comments and user-facing text are in Spanish.

- `backend/` — Rust API (workspace member `funo-backend`): axum + sqlx/PostgreSQL.
- `mobile/` — Flutter app (`funo_mobile`), sqflite + http + model_viewer_plus.
- `scripts/` — `smoke_test.sh` (API checks) and `serve_web.py` (serves the web build to a phone).
- `blender/` — headless Blender scripts that generate `mobile/assets/models/car.glb` and the fallback image.

## Commands

```sh
cargo test                                      # business tests, no PostgreSQL needed
cargo test <name>                               # single test, e.g. cargo test ties_are_broken
cargo clippy --all-targets -- -D warnings       # must stay warning-free
docker compose up --build                       # API on :8080 + PostgreSQL
./scripts/smoke_test.sh                         # curl checks of every endpoint against the running API

cd mobile && flutter analyze && flutter test    # Flutter SDK lives in ~/development/flutter/bin
flutter test test/sync_service_test.dart --plain-name 'fallo de red'

cd mobile && flutter build web --release --no-web-resources-cdn   # then, from the root: ./scripts/serve_web.py (:8090)

blender --background --factory-startup --python blender/build_car.py -- mobile/assets/models/car.glb
```

## Architecture rules

Backend dependencies point one way: `presentation → business ← persistence`; `main.rs` only wires them.
- `business/` must never import `axum` or `sqlx`. It owns the `RaceRepository` trait (RPITIT methods returning `Send` futures, so `RaceService<R>` is generic, not `dyn`), all rules (`MIN_LAP_MS`, points table, batch size, tie-breaks) and `DomainError`. Tests use an in-memory repo in `business/tests.rs`.
- `presentation/` maps `DomainError` to HTTP status codes and the `{ "error": { code, message } }` envelope; DTOs are separate from domain types.
- `persistence/` uses `sqlx::query` (never `query!` macros) so the crate builds without a database; migrations are embedded with `sqlx::migrate!` and run at startup.

Idempotency is the core invariant: the phone generates the lap UUID; the server inserts with `ON CONFLICT DO NOTHING` and compares the existing row (`Lap::same_data_as`) to answer duplicate (200) vs conflict (409). Timestamps are truncated to microseconds in the domain so resends compare equal.

Mobile layers: `ui/` (widgets, no SQL/HTTP) → `logic/` (ChangeNotifier controllers, `SyncService`, `mergeLeaderboard`) → `data/` (`LapStore` is the only SQL, `ApiClient` the only HTTP). The leaderboard always reads SQLite; `SyncService` sends pending laps in chunks of 500, then stores each track's leaderboard and `server_time` in one transaction.

The web build is an extra outside the spec, for viewing the app in iPhone Safari over plain HTTP. `main.dart` picks `databaseFactoryFfiWebNoWebWorker` there (needs `mobile/web/sqlite3.wasm`), and `serve_web.py` proxies the API paths so the page and API share an origin; a new endpoint must be added to its `API_PATHS`.

The catalog IDs (`drv-01`…`drv-12`, `trk-costa`/`trk-sierra`/`trk-bahia`) are duplicated in `backend/migrations/0002_catalog.sql` and `mobile/lib/data/catalog.dart`; change both together.
