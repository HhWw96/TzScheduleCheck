"""Offline differential test. Only the four UTC instants are source facts."""
from datetime import datetime, timedelta
from pathlib import Path
from tempfile import TemporaryDirectory
from zoneinfo import ZoneInfo
import hashlib
import json
import subprocess

ROOT = Path(__file__).resolve().parents[1]
CASES = json.loads((ROOT / "scripts/display_cases.json").read_bytes())
ZONE = CASES["zone"]


def run(*args, status=0):
    cmd = ["node", "dist/tzschedule.js", "display", "--old", "examples/tzdb/2026a",
           "--new", "examples/tzdb/2026b", "--zone", ZONE, *args]
    proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, timeout=15)
    if proc.returncode != status:
        raise ValueError((args, proc.returncode, proc.stdout[:250], proc.stderr[:250]))
    return json.loads(proc.stdout)


def reference(stamp, zones):
    def label(name):
        dt = stamp.astimezone(zones[name])
        return dict(release=name, tzif_sha256=CASES["snapshots"][name],
                    wall_time=dt.replace(tzinfo=None).isoformat(), offset_seconds=int(dt.utcoffset().total_seconds()))
    a, b = label("2026a"), label("2026b")
    return dict(utc=stamp.strftime("%Y-%m-%dT%H:%M:%SZ"), zone=ZONE, before=a, after=b,
                delta_seconds=b["offset_seconds"] - a["offset_seconds"],
                date_changed=a["wall_time"][:10] != b["wall_time"][:10])


def verify():
    zones = {}
    for name, digest in CASES["snapshots"].items():
        path = ROOT / "examples/tzdb" / name / "zones" / ZONE
        if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError("Unexpected TZif")
        with path.open("rb") as f:
            zones[name] = ZoneInfo.from_file(f)
    events, changed, points = [], {}, {}
    for row in CASES["points"]:
        key, utc = row["id"], row["utc"]
        t = datetime.fromisoformat(utc.replace("Z", "+00:00"))
        start, end = reference(t, zones), reference(t + timedelta(seconds=1), zones)
        if any(start[k]["wall_time"] != row[k] for k in ("before", "after")) or run("--utc", utc) != start:
            raise ValueError(key)
        points[key] = start
        events.append(dict(event_id=key, resource_id=key, anchor="utc", start=utc, duration_seconds=1))
        if start["delta_seconds"] or end["delta_seconds"]:
            changed[key] = dict(event_id=key, resource_id=key, start=start, end=end)
    with TemporaryDirectory() as folder:
        path = Path(folder) / "workload.json"
        path.write_text(json.dumps(dict(schema_version=1, events=events)), encoding="utf8")
        result = run("--workload", path)
        diffs = result["display_changes"]
        check = result["check"]
        if (len(diffs) != 7 or {d["event_id"]: d for d in diffs} != changed or check["affected_events"]
                or check["summary"]["changed_events"] or check["new_conflicts"] or not check["complete"]):
            raise ValueError("Display review changed the schedule decision")
        events.extend([dict(event_id="meeting", resource_id="room", anchor="local", tzid=ZONE,
                            start="2026-11-09T16:00:00", duration_seconds=3600),
                       dict(event_id="hold", resource_id="room", anchor="utc",
                            start="2026-11-09T23:30:00Z", duration_seconds=900)])
        path.write_text(json.dumps(dict(schema_version=1, events=events)), encoding="utf8")
        mixed = run("--workload", path, status=1)
        if len(mixed["check"]["new_conflicts"]) != 1 or len(mixed["display_changes"]) != 8:
            raise ValueError("Lost confirmed overlap or notification")
    run("--utc", "2026-02-29T10:00:00Z", status=2)
    if points["winter-ctrl"]["after"]["offset_seconds"] == -7 * 3600:
        raise ValueError("Incorrectly applied permanent UTC-7 to a historical winter")
    totals = [len(points), sum(bool(x["source"]) for x in CASES["points"]),
              sum(bool(x["delta_seconds"]) for x in points.values()),
              sum(x["date_changed"] for x in points.values()),
              sum(not x["start"]["delta_seconds"] for x in changed.values())]
    if totals != [9, 4, 6, 1, 1]:
        raise ValueError(totals)
    payload = json.dumps([points, changed], sort_keys=True).encode()
    return dict(points=9, public=4, changed_starts=6, date_changes=1, end_only=1,
                result_sha256=hashlib.sha256(payload).hexdigest())


if __name__ == "__main__":
    print(json.dumps(verify()))
