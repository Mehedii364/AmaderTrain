#!/usr/bin/env python3
"""Convert Train Tracker BD MySQL seed files into compact JSON assets
for the Flutter app's offline-first bundled dataset.

Input : database/seeds/railway_*.sql (Time Table No. 54, TT-54)
Output: flutter/assets/data/{trains,stations,schedules,fares,dataset}.json

Rules (honesty):
- No values are invented. Station lat/lng stay null (the seeds have NULL
  for all 448 stations) — the app must show "যাচাই বাকি" for anything
  that needs coordinates until verified coordinates are added.
- Fares keep fare_updated_at when present (mostly NULL); the app labels
  them with the 2016 source note — never as current prices.
- International trains (Maitree/Bandhan/Mitali) are NOT in the seeds and
  must never be added as running trains.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SEEDS = ROOT / "database" / "seeds"
OUT = ROOT / "flutter" / "assets" / "data"

TOKEN_RE = re.compile(
    r"'(?:[^'\\]|\\.|'')*'|-?\d+(?:\.\d+)?|NULL|[A-Za-z_][A-Za-z0-9_]*\(\)"
)


def _unescape_sql_string(raw):
    """Unescape a SQL single-quoted literal ('' and backslash escapes)."""
    out = []
    i = 0
    while i < len(raw):
        ch = raw[i]
        if ch == "\\" and i + 1 < len(raw):
            out.append(raw[i + 1])
            i += 2
        elif ch == "'" and i + 1 < len(raw) and raw[i + 1] == "'":
            out.append("'")
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def split_rows(values_text):
    """Split an INSERT ... VALUES (...) , (...) block into row strings."""
    rows = []
    i, n = 0, len(values_text)
    while i < n:
        # find next '(' that starts a row
        while i < n and values_text[i] != "(":
            i += 1
        if i >= n:
            break
        depth = 0
        in_str = False
        start = i
        while i < n:
            ch = values_text[i]
            if in_str:
                if ch == "\\":
                    i += 2
                    continue
                if ch == "'":
                    if i + 1 < n and values_text[i + 1] == "'":
                        i += 2
                        continue
                    in_str = False
            else:
                if ch == "'":
                    in_str = True
                elif ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
                    if depth == 0:
                        rows.append(values_text[start : i + 1])
                        i += 1
                        break
            i += 1
    return rows


def parse_row(row_text):
    """Parse one (...) row into a list of Python values."""
    inner = row_text[1:-1]
    values = []
    for m in TOKEN_RE.finditer(inner):
        tok = m.group(0)
        if tok.startswith("'"):
            values.append(_unescape_sql_string(tok[1:-1]))
        elif tok == "NULL":
            values.append(None)
        elif tok.endswith("()"):
            values.append(None)  # function call like UTC_TIMESTAMP()
        else:
            values.append(float(tok) if "." in tok else int(tok))
    return values


def load_insert(sql_path, table):
    """Load ALL INSERT statements for [table] in a file (seeds split the
    data across several INSERTs). Returns (columns, rows)."""
    text = sql_path.read_text(encoding="utf-8")
    pattern = re.compile(
        rf"INSERT INTO {re.escape(table)} \(([^)]*)\) VALUES\s*(.*?);",
        re.S,
    )
    cols = None
    all_rows = []
    for m in pattern.finditer(text):
        file_cols = [c.strip() for c in m.group(1).split(",")]
        if cols is None:
            cols = file_cols
        elif file_cols != cols:
            raise SystemExit(f"column mismatch for {table} in {sql_path}")
        values_text = m.group(2)
        # Idempotent seeds end with ON DUPLICATE KEY UPDATE ... VALUES(col)
        # — those VALUES(...) calls are not data rows; cut them off.
        upsert = re.search(r"ON\s+DUPLICATE\s+KEY\s+UPDATE", values_text, re.I)
        if upsert:
            values_text = values_text[: upsert.start()]
        all_rows.extend(parse_row(r) for r in split_rows(values_text))
    if cols is None:
        raise SystemExit(f"no INSERT found for {table} in {sql_path}")
    return cols, all_rows


def main():
    OUT.mkdir(parents=True, exist_ok=True)

    # ---- trains ----
    cols, rows = load_insert(SEEDS / "railway_trains.sql", "railway_trains")
    idx = {c: i for i, c in enumerate(cols)}
    trains = []
    for r in rows:
        trains.append(
            [
                r[idx["id"]],
                str(r[idx["train_number"]]),
                r[idx["name_en"]],
                r[idx["name_bn"]],
                r[idx["slug"]],
                r[idx["train_type"]],
                r[idx["origin_station_id"]],
                r[idx["destination_station_id"]],
                r[idx["off_day"]],
                bool(r[idx["is_active"]]),
                r[idx["schedule_updated_at"]],
            ]
        )
    trains.sort(key=lambda t: t[0])

    # ---- stations ----
    cols, rows = load_insert(SEEDS / "railway_stations.sql", "railway_stations")
    idx = {c: i for i, c in enumerate(cols)}
    stations = []
    for r in rows:
        stations.append(
            [
                r[idx["id"]],
                r[idx["name_en"]],
                r[idx["name_bn"]],
                r[idx["code"]],
                r[idx["slug"]],
                r[idx["lat"]],
                r[idx["lng"]],
            ]
        )
    stations.sort(key=lambda s: s[0])
    n_with_coords = sum(1 for s in stations if s[5] is not None and s[6] is not None)

    # ---- schedules (stops) ----
    cols, rows = load_insert(
        SEEDS / "railway_schedules.sql", "railway_schedules"
    )
    idx = {c: i for i, c in enumerate(cols)}
    stops = []
    for r in rows:
        stops.append(
            [
                r[idx["train_id"]],
                r[idx["station_id"]],
                r[idx["stop_sequence"]],
                r[idx["arrival_time"]],
                r[idx["departure_time"]],
                r[idx["distance_km"]],
                r[idx["day_offset"]],
            ]
        )
    stops.sort(key=lambda s: (s[0], s[2]))

    # ---- fares (3 parts) ----
    fares = []
    fare_dates = set()
    for part in ("railway_fares_part1.sql", "railway_fares_part2.sql", "railway_fares_part3.sql"):
        cols, rows = load_insert(SEEDS / part, "railway_fares")
        idx = {c: i for i, c in enumerate(cols)}
        for r in rows:
            fares.append(
                [
                    r[idx["train_id"]],
                    r[idx["from_station_id"]],
                    r[idx["to_station_id"]],
                    r[idx["travel_class"]],
                    r[idx["fare_bdt"]],
                    r[idx["fare_updated_at"]],
                ]
            )
            if r[idx["fare_updated_at"]]:
                fare_dates.add(str(r[idx["fare_updated_at"]])[:10])
    fares.sort(key=lambda f: (f[0], f[1], f[2], f[3]))

    source = "Bangladesh Railway Time Table No. 54 (effective 10 March 2025)"
    (OUT / "trains.json").write_text(
        json.dumps(
            {"source": source, "columns": ["id", "number", "name_en", "name_bn", "slug", "type", "origin_id", "dest_id", "off_day", "is_active", "schedule_updated_at"], "trains": trains},
            ensure_ascii=False,
            separators=(",", ":"),
        ),
        encoding="utf-8",
    )
    (OUT / "stations.json").write_text(
        json.dumps(
            {"source": source, "columns": ["id", "name_en", "name_bn", "code", "slug", "lat", "lng"], "stations": stations},
            ensure_ascii=False,
            separators=(",", ":"),
        ),
        encoding="utf-8",
    )
    (OUT / "schedules.json").write_text(
        json.dumps(
            {"source": source, "columns": ["train_id", "station_id", "seq", "arrival", "departure", "distance_km", "day_offset"], "stops": stops},
            ensure_ascii=False,
            separators=(",", ":"),
        ),
        encoding="utf-8",
    )
    (OUT / "fares.json").write_text(
        json.dumps(
            {
                "source": "Bangladesh Railway fare lists (mostly 2016, excl. VAT)",
                "columns": ["train_id", "from_id", "to_id", "class", "fare_bdt", "fare_updated_at"],
                "fares": fares,
            },
            ensure_ascii=False,
            separators=(",", ":"),
        ),
        encoding="utf-8",
    )
    (OUT / "dataset.json").write_text(
        json.dumps(
            {
                "source": source,
                "generated": "2026-12-01",
                "trains": len(trains),
                "stations": len(stations),
                "stations_with_coordinates": n_with_coords,
                "stops": len(stops),
                "fares": len(fares),
                "fare_updated_dates_present": sorted(fare_dates),
                "notes": [
                    "Station coordinates are NOT in the source data (all NULL) — distance-based alerts stay disabled until verified coordinates are added.",
                    "Fares are mostly from 2016 fare lists, excluding VAT — shown with their source date, never as current prices.",
                    "International trains (Maitree/Bandhan/Mitali) are suspended since 18 Jul 2024 and are not in this dataset.",
                    "Live positions are user-reported estimates, never official railway data.",
                ],
            },
            ensure_ascii=False,
            indent=2,
        ),
        encoding="utf-8",
    )

    print(f"trains:   {len(trains)}")
    print(f"stations: {len(stations)} (with coords: {n_with_coords})")
    print(f"stops:    {len(stops)}")
    print(f"fares:    {len(fares)}")
    print(f"fare_updated_at dates present: {sorted(fare_dates) or 'NONE (all NULL)'}")
    for f in ("trains.json", "stations.json", "schedules.json", "fares.json", "dataset.json"):
        p = OUT / f
        print(f"{f}: {p.stat().st_size} bytes")


if __name__ == "__main__":
    sys.exit(main())
