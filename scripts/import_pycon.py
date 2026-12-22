"""Normalize the pinned public PyCon US 2025 tutorial schedule into v1 input."""
from __future__ import annotations

import argparse
import csv
from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path

SOURCE_SHA256 = "469359039797262ab090ad51c03c804a5ceba02258f966b5aea06dfced571349"


def import_rows(data: bytes) -> list[dict]:
    if hashlib.sha256(data).hexdigest() != SOURCE_SHA256:
        raise ValueError("this demo importer expects the documented snapshot of conference.json")
    rows = json.loads(data)["schedule"]
    result = []
    for row in rows:
        if (row["section"], row["kind"]) != ("tutorials", "tutorial"):
            continue
        if not row["released"] or row.get("cancelled", False):
            continue
        if row["rooms"] != [row["room"]]:
            raise ValueError("a composite room needs a verified resource mapping")
        start, end = (datetime.fromisoformat(row[name]) for name in ("start", "end"))
        if start.utcoffset() != timedelta(hours=-4) or end.utcoffset() != timedelta(hours=-4):
            raise ValueError("unexpected venue offset")
        duration = int((end - start).total_seconds())
        if duration <= 0 or duration != 60 * row["duration"]:
            raise ValueError("unexpected interval in conference source")
        result.append({
            "event_id": f"pycon-2025/{row['conf_key']}",
            "resource_id": row["room"],
            "anchor": "local",
            "start": start.replace(tzinfo=None).isoformat(timespec="seconds"),
            "duration_seconds": duration,
            "tzid": "America/New_York",
            "baseline": {
                "start_utc": start.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "end_utc": end.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            },
        })
    return sorted(result, key=lambda row: row["event_id"])


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("source", type=Path)
    p.add_argument("out", type=Path)
    p.add_argument("--format", choices=("json", "csv"), default="json")
    args = p.parse_args()
    rows = import_rows(args.source.read_bytes())
    with args.out.open("x", encoding="utf-8", newline="") as file:
        if args.format == "json":
            file.write(json.dumps({"schema_version": 1, "events": rows}, indent=2) + "\n")
        else:
            keys = ("event_id", "resource_id", "anchor", "start", "duration_seconds", "tzid", "baseline_start_utc", "baseline_end_utc")
            writer = csv.DictWriter(file, keys)
            writer.writeheader()
            for row in rows:
                flat = dict(row)
                for key, value in flat.pop("baseline").items():
                    flat[f"baseline_{key}"] = value
                writer.writerow(flat)
    print(f"{len(rows)} tutorial bookings")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
