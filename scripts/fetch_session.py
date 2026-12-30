#!/usr/bin/env python3
"""Pull one F1 session from OpenF1 into a small, committed fixture.

    python3 scripts/fetch_session.py --year 2026 --last-race
    python3 scripts/fetch_session.py --session-key 11436

Why a fixture instead of live calls: OpenF1's free tier is closed during live
sessions (±30 min, historical included) and caps at 3 req/s, so an app that
depends on it offline is an app that only works on some Sundays. The repo ships
one race's data and the app runs with no network at all.

Fields are trimmed and renamed on the way in — see SCHEMA in the README.
OpenF1 data is free to use with attribution: https://openf1.org
"""
from __future__ import annotations

import argparse
import json
import pathlib
import sys
import time
import urllib.parse
import urllib.request

API = "https://api.openf1.org/v1"
TRACK_API = "https://api.multiviewer.app/api/v1/circuits"
SLEEP = 0.45  # OpenF1 caps at 3 req/s; stay well under it


def get(url: str):
    # A UA is required: MultiViewer answers 403 to urllib's default.
    req = urllib.request.Request(url, headers={"User-Agent": "f1-race-lab/0.1 (+https://github.com/pfonseca)"})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                return json.loads(r.read() or b"[]")
        except Exception as exc:  # noqa: BLE001 - retry once, then surface it
            if attempt == 2:
                sys.exit(f"GET failed: {url} ({exc})")
            time.sleep(0.6)
    return []


def resource(name: str, **params):
    query = urllib.parse.urlencode({k: v for k, v in params.items() if v is not None})
    data = get(f"{API}/{name}?{query}")
    time.sleep(SLEEP)
    return data


def pick_race(year: int, session_key: int | None):
    races = resource("sessions", year=year, session_name="Race")
    if not races:
        sys.exit(f"no Race sessions for {year}")
    if session_key:
        match = [s for s in races if s["session_key"] == session_key]
        if not match:
            sys.exit(f"session_key {session_key} is not a Race in {year}")
        return match[0]
    return races[-1]  # the most recent race of that season


def _result_row(row: dict) -> dict:
    """OpenF1 gives gap as 0 / 1.672 / "+2 LAPS", and no position for DNFs."""
    raw_gap = row.get("gap_to_leader")
    gap = raw_gap if isinstance(raw_gap, (int, float)) else None
    if gap is None and isinstance(raw_gap, str):
        try:
            gap = float(raw_gap.replace("+", "").strip())
        except ValueError:
            gap = None
    status = "classified"
    if row.get("dnf"):
        status = "DNF"
    elif row.get("dsq"):
        status = "DSQ"
    elif row.get("dns"):
        status = "DNS"
    return {
        "pos": row.get("position"),
        "d": row["driver_number"],
        "laps": row.get("number_of_laps") or 0,
        "pts": row.get("points") or 0,
        "gap": gap,
        "gapText": raw_gap if isinstance(raw_gap, str) else None,
        "status": status,
    }


def compact_lap(row: dict) -> dict:
    return {
        "d": row["driver_number"],
        "lap": row["lap_number"],
        "t": row.get("lap_duration"),
        "s1": row.get("duration_sector_1"),
        "s2": row.get("duration_sector_2"),
        "s3": row.get("duration_sector_3"),
        "out": bool(row.get("is_pit_out_lap")),
        "at": row.get("date_start"),
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--year", type=int, default=2026)
    ap.add_argument("--session-key", type=int)
    ap.add_argument("--last-race", action="store_true")
    ap.add_argument("--out", default="app/assets/fixtures/session.json")
    args = ap.parse_args()

    session = pick_race(args.year, args.session_key)
    sk = session["session_key"]
    print(f"session {sk}: {session['location']} {session['date_start'][:10]}")

    meetings = resource("meetings", meeting_key=session["meeting_key"])
    meeting = meetings[0] if meetings else {}
    drivers = resource("drivers", session_key=sk)
    laps = resource("laps", session_key=sk)
    stints = resource("stints", session_key=sk)
    pits = resource("pit", session_key=sk)
    weather = resource("weather", session_key=sk)
    results = resource("session_result", session_key=sk)

    circuit_key = session.get("circuit_key") or meeting.get("circuit_key")
    track = get(f"{TRACK_API}/{circuit_key}/{args.year}") or get(
        f"{TRACK_API}/{circuit_key}/{args.year - 1}"
    )

    # 771 outline points is more than a phone can show; every 3rd keeps the shape.
    step = max(1, len(track.get("x", [])) // 260)
    points = [
        [round(x), round(y)]
        for x, y in list(zip(track.get("x", []), track.get("y", [])))[::step]
    ]

    fixture = {
        "meta": {
            "session_key": sk,
            "race": f"{meeting.get('meeting_name', session.get('location', ''))}",
            "circuit": session.get("circuit_short_name"),
            "location": session.get("location"),
            "country": session.get("country_name"),
            "date": session.get("date_start", "")[:10],
            "year": args.year,
            "round": track.get("round"),
            "pit_loss_s": track.get("pitLoss"),
            "source": "OpenF1 (openf1.org) + MultiViewer circuit geometry",
        },
        "drivers": [
            {
                "n": d["driver_number"],
                "code": d["name_acronym"],
                "name": d["full_name"],
                "team": d["team_name"],
                "colour": f"#{d['team_colour']}" if d.get("team_colour") else "#888888",
            }
            for d in drivers
        ],
        "laps": [compact_lap(r) for r in laps if r.get("lap_duration")],
        "stints": [
            {
                "d": s["driver_number"],
                "n": s["stint_number"],
                "from": s["lap_start"],
                "to": s["lap_end"],
                "compound": s.get("compound"),
                "age": s.get("tyre_age_at_start", 0),
            }
            for s in stints
        ],
        "pits": [
            {
                "d": p["driver_number"],
                "lap": p.get("lap_number"),
                "stop": p.get("stop_duration"),
                "lane": p.get("lane_duration"),
            }
            for p in pits
        ],
        "weather": [
            {
                "at": w.get("date", "")[11:16],
                "air": w.get("air_temperature"),
                "track": w.get("track_temperature"),
                "rain": bool(w.get("rainfall")),
                "wind": w.get("wind_speed"),
            }
            for w in weather
        ],
        "result": [_result_row(r) for r in results],
        "track": {
            "rotation": track.get("rotation", 0),
            "corners": [
                {"n": c["number"], "x": round(c["trackPosition"]["x"]), "y": round(c["trackPosition"]["y"])}
                for c in track.get("corners", [])
            ],
            "points": points,
        },
    }

    out = pathlib.Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(fixture, separators=(",", ":")))
    print(
        f"wrote {out} — {out.stat().st_size // 1024} KB: "
        f"{len(fixture['laps'])} laps, {len(fixture['stints'])} stints, "
        f"{len(fixture['pits'])} pit stops, {len(fixture['drivers'])} drivers"
    )


if __name__ == "__main__":
    main()
