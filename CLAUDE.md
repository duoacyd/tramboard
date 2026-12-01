# CLAUDE.md

Project context and conventions for Claude Code working in this repo.

## What this project is

Real-time tram departure board for Brno, Czech Republic. Pulls GTFS schedule data and the GTFS-Realtime vehicle-positions feed from KORDIS. No database — everything is in-memory. No build step — pure ES6 modules.

Deployed on a self-hosted Linux server as a Docker container. GitHub Actions builds the image on push to `main` and pushes it to GHCR; the server pulls it from cron.

## Tech stack

- **Node.js 24**, ES modules (`"type": "module"` in package.json)
- No framework — custom CSV parser, custom HTTP server (`http` stdlib), no transpilation
- One external dep: `adm-zip` (parse GTFS zip); HTTP uses the built-in `fetch`, always with `AbortSignal.timeout`
- Web display polls `/api/rows` with plain `fetch`, no client libraries and no CDN; no frontend build pipeline

## Key architecture

```
index.js          polling loop (POLL_INTERVAL_MS, default 30s)
  └─ kordis.js    fetchDepartures() — merges GTFS + realtime delays
       ├─ kordis-gtfs-cache.js   in-memory GTFS (stops, routes, trips, calendar, stop_times)
       │    └─ gtfs-schedule.js  pure: active services per day (calendar + calendar_dates), trips in a window
       └─ kordis-realtime.js     GTFS-RT vehicle positions → per-trip delay, cached 30s
  └─ openmeteo.js  weather, cached 10min
  └─ display/     terminal.js | web.js + web-data.js + web-renderer.js
```

Data flow: GTFS cache → scheduled times → merge realtime delays → filter by stop config → render.

## Conventions

- **No TypeScript, no JSDoc types** — keep it plain JS
- **No comments unless the why is non-obvious** — names should be self-documenting
- **No new dependencies** unless absolutely necessary — this project deliberately stays minimal
- Prague timezone (`Europe/Prague`) for all time handling — use helpers in `src/utils/time.js`
- Accent-insensitive string matching via `src/utils/string.js` (`normalizeForSearch`)

- Static files served from `res/` must be on the explicit allowlist in `web.js` — never serve arbitrary paths

## Running locally

```bash
npm install
DISPLAY_MODE=web npm start     # web only at http://localhost:3000
npm start                      # terminal only
```

Tests use the built-in `node:test` runner (`npm test`, files in `test/`). They cover the pure timetable logic — service days, midnight, DST, holidays, the realtime merge. Keep that logic in pure functions (`gtfs-schedule.js`, `mergeWithRealtime`) so it stays testable without downloading the feed; check the web display manually.

## CI/CD

- **ci.yml**: syntax check of every file, import of every module, and `npm test` on every push/PR. On a push to `main`, the `image` job then builds the image and pushes `ghcr.io/duoacyd/tramboard:main` and `:sha-<commit>`
- The server (`/home/sysadmin/services/brno-tram-display`) runs `scripts/update.sh` from cron every 5 min: pull `:main`, restart if it changed. Log in `update.log` next to it
- Nothing on GitHub can reach or run commands on the server, and there is no self-hosted runner. Keep it that way: no `runs-on: self-hosted`, and `update.sh` must never `git pull` (the server checkout is updated by hand)
- Repo: `https://github.com/duoacyd/tramboard`

## Docker port binding

`docker-compose.yml` publishes `${BIND_IP:-0.0.0.0}:3001:3000`. Keep the explicit IP: a bare `3001:3000` also listens on IPv6 and can be reachable from the internet. `BIND_IP` comes from a gitignored `.env` on the server (see `.env.example`). Binding to a specific LAN IP makes the container fail to start after a reboot if that address isn't up yet — see README "Binding to a LAN address".

## Stop configuration

Stops are defined in `src/config/stops.js` or overridden via `STOPS` env var (JSON array). Each stop object:

```js
{ stopId: "U1398Z2", name: "Mostecká",    direction: "", minMinutes: 2, logo: "City-icon.png" },
{ stopId: "U1782Z1", name: "Zdráhalova",  direction: "", minMinutes: 2, lines: ["5"], logo: "Albert_logo.svg.png" },
{ stopId: "U1667Z1", name: "Tomanova",    direction: "", minMinutes: 3, lines: ["9"], logo: "Lidl-Logo.svg.png" },
{ stopId: "U1211Z8", name: "Jugoslávská", direction: "", minMinutes: 2, lines: ["3"], logo: "City-icon.png" },
```

Fields: `stopId` (GTFS stop_id), `name` (display label), `direction` (headsign substring, `""` = all), `lines` (line whitelist, omit = all), `minMinutes` (hide departures sooner than N min), `logo` (filename in `res/`).

## Useful commands

```bash
# Docker
docker compose up --build -d
docker compose logs -f
docker compose down

# On the server: deploy now instead of waiting for cron
./scripts/update.sh

# Debug verbose trip logging
DEBUG=1 npm start
```

## File locations for common tasks

| Task | File |
|------|------|
| Add/change a data source | `src/adapters/` |
| Change default stops | `src/config/stops.js` |
| Change URLs or timeouts | `src/config/constants.js` |
| Change terminal output | `src/display/terminal.js` |
| Change web HTML/CSS/JS | `src/display/web-renderer.js` |
| Change web data assembly | `src/display/web-data.js` |
| Timezone or GTFS time parsing | `src/utils/time.js` |
