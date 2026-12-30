# Race Lab

**An F1 race-analysis surface the agent composes per question — with the app computing every number.**

Unofficial. Data from [OpenF1](https://openf1.org) and [MultiViewer](https://multiviewer.app) circuit geometry.

[![CI](https://github.com/pfonseca/f1-race-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/pfonseca/f1-race-lab/actions/workflows/ci.yml)

<p align="center">
  <img src="docs/screenshots/01-overview.png" width="280" alt="Session overview: result, circuit, conditions">
  <img src="docs/screenshots/02-pace.png" width="280" alt="Pace question: median lap ranking and lap traces">
  <img src="docs/screenshots/03-undercut.png" width="280" alt="Undercut verdict with the stint ribbon that explains it">
</p>

## The idea

A dashboard answers the questions its author had. This app answers the one you
typed:

| You ask | You get |
| --- | --- |
| *"Who had the best race pace?"* | median-clean-lap ranking + per-lap traces for the top four |
| *"Was the undercut worth it?"* | a priced verdict, the stint ribbon, and the laps around the stop |
| *"Show me the last 10 laps"* | gap to the leader at the flag + the run to it |
| *"Show me the strategy"* | compound ribbon for the top four plus the busiest pit lane |
| *"How hot was the track?"* | weather strip, peak track temperature, circuit map |

Three of those cannot exist in a fixed layout. That is the argument for
generative UI here — and it is the only one being made.

## The rule that keeps it honest

**The agent picks, the app computes.**

An answer is a list of panels whose props are *selectors* — `{"component":
"PaceChart", "props": {"drivers": "1,4,16", "fromLap": 2, "toLap": 58}}`. No lap
time, gap or temperature ever travels from the model to the screen. `PaceChart`
resolves those drivers and laps against the committed fixture and draws what it
finds. A model that hallucinates a 1:23.4 has nowhere to put it.

Two things fall out of this:

- The app is fully functional **with no model at all** — `lib/agent/router.dart`
  is a deterministic question→panel router, and it is what the screenshots and
  the CI run use.
- Swapping in a real model (`server/`) changes the *plan*, not the plumbing:
  the server returns the same `Answer` JSON, validated against an allow-list of
  components before it can reach the surface.

## Data

One race is committed as a fixture: **2026 Abu Dhabi Grand Prix, Yas Marina**
(`app/assets/fixtures/session.json`, 154 KB). Fetch any other session with:

```bash
python3 scripts/fetch_session.py --year 2026 --last-race
python3 scripts/fetch_session.py --session-key 11436
```

The script trims OpenF1 (3 req/s cap, closed during live sessions) into a small
schema:

```jsonc
{
  "meta":    { "race": "...", "circuit": "...", "date": "2026-12-06", "pit_loss_s": {"normal": "22.71", ...} },
  "drivers": [{ "n": 1, "code": "NOR", "name": "...", "team": "McLaren", "colour": "#F47600" }],
  "laps":    [{ "d": 1, "lap": 1, "t": 94.265, "s1": 21.5, "s2": 37.7, "s3": 34.9, "out": false, "at": "..." }],
  "stints":  [{ "d": 16, "n": 1, "from": 1, "to": 21, "compound": "SOFT", "age": 0 }],
  "pits":    [{ "d": 3, "lap": 14, "stop": 2.5, "lane": 21.464 }],
  "weather": [{ "at": "13:05", "air": 26.8, "track": 32.6, "rain": false, "wind": 0.9 }],
  "result":  [{ "pos": 1, "d": 3, "laps": 58, "pts": 25, "gap": 0, "gapText": "+2 LAPS", "status": "classified" }],
  "track":   { "rotation": 280, "points": [[x, y], ...], "corners": [{ "n": 1, "x": ..., "y": ... }] }
}
```

Licensing: OpenF1 data is free to use with attribution; circuit geometry from
MultiViewer's public API. No F1 logos, no official timing, no live mirror. This
repo is a data-visualisation exercise, not a timing service.

## How it is built

```
app/lib/
  core/session.dart        typed view over the fixture (selectors resolve here)
  core/analysis.dart       the arithmetic: gaps, median pace, undercut pricing
  agent/router.dart        deterministic question → Answer (the offline agent)
  agent/answer.dart        Answer shape + A2UI v1.0 message builder
  surface/catalog.dart     the racing catalog: 8 selector-driven components
  ui/panels.dart           PaceChart, GapChart, StintRibbon, TrackMap, WeatherStrip…
  ui/race_lab_page.dart    prompt bar + presets + one A2uiSurface
server/                    optional Genkit agent (Gemini), same Answer shape
scripts/fetch_session.py   OpenF1 → fixture
```

A2UI does the layout work: `RaceHeader` and the panels are composed into a
`Column` with a stable surface id, so a follow-up question replaces the view in
place rather than stacking a second one. Rendering is `MessageProcessor` +
`A2uiSurface` from `a2ui_flutter`, with the basic catalog registered alongside
the racing one so the agent can also use plain `Text`/`Row`/`Card`.

## Two intelligences, one seam

The app asks an `Intelligence` for a screen. There are two:

| | Picks the panels | Key | Status |
| --- | --- | --- | --- |
| `LocalIntelligence` | `RaceRouter` — keyword intents, deterministic | none | **default**, what the screenshots and CI run |
| `ServerIntelligence` | the Genkit agent in `server/`, i.e. a model | `GEMINI_API_KEY` on the server | wired and tested against a mocked server; **not yet run against a live model** |

```bash
# local (default)
fvm flutter run

# a model chooses the panels
GEMINI_API_KEY=... dart run bin/server.dart --port 8080 --live   # in server/
fvm flutter run --dart-define=SERVER=http://localhost:8080
```

Honest status: `ServerIntelligence` is covered by tests that stand in a mock
transport — request shape, trailing-slash handling, non-200 handling, and the
validator's behaviour on a model answer — but the last mile (a real Gemini
response driving real panels) has not been run, because that needs a key this
repo does not have. The toolbar badge says which intelligence answered, so a
screenshot can never quietly claim the other one.

## Run it

The app pins its SDK with FVM (`.fvmrc` → Flutter 3.50.4):

```bash
cd app
fvm install
fvm flutter pub get
fvm flutter run -d chrome      # or an emulator
```

Optional server (needs your own key; free AI Studio tier is enough):

```bash
cd server
dart pub get
GEMINI_API_KEY=... dart run bin/server.dart --port 8080
```

The app never reads that key — it is server-side by construction, and the
deterministic router covers the case where there is no server.

## What the tests pin

`fvm flutter test` → 21 tests. The interesting ones:

- **gaps are measured against the leader, not against zero** (`gapsAtLap`)
- **median pace ignores pit-out laps** — a 120 s out-lap must not move the pace number
- **a driver who never completed the lap is absent, not level with the leader**
- **the undercut is priced from lap deltas**, over a fixed window either side of the stop
- **every component the router emits exists in the racing catalog** (a typo in a
  component name renders nothing, silently)
- **every child id in the A2UI message graph resolves, and is a valid UAX #31 identifier**
- **every driver selector resolves against the committed fixture**
- **the server path is exercised with a mocked transport**: request shape, a
  trailing slash in the base URL, a 503 from the server, and a model answer
  whose panels are all unrenderable
- **fixture sanity**: ≥20 drivers, >1000 laps, weather rows, geometry, pit loss

`dart run tool/check.dart` in `server/` covers the validator that keeps a model's
answer to known components.

## Known limits

- **One race, committed.** Switching races is `scripts/fetch_session.py`, not a UI.
- **No live race data.** OpenF1's free tier closes during sessions and live
  timing is auth-gated; a live data path is a separate decision, not a flag.
  (Live *agent* mode is wired — see "Two intelligences" — but unproven against a
  real model.)
- **No telemetry.** Speed traces need FastF1 pre-extraction, not a browser fetch.
- **Gaps are computed from lap durations**, which is exact at lap boundaries and
  blind inside them. Fine for "who was ahead at lap 40", wrong for a 3-second
  in-lap battle.

MIT.
