"""Exercise the shipped executable against Python zoneinfo and independent pair checks."""
from __future__ import annotations

import argparse
import csv
from datetime import datetime, timedelta, timezone
import hashlib
from io import StringIO
from itertools import combinations
import json
import os
from pathlib import Path
import platform
import random
import re
import shutil
import subprocess
import sys
import tempfile
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[1]
EXAMPLES = ROOT / "examples"
OLD, NEW = (EXAMPLES / "tzdb" / tag for tag in ("2024b", "2025a"))
UTC = timezone.utc


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def utc_text(point: datetime) -> str:
    return point.isoformat(timespec="seconds").removesuffix("+00:00") + "Z"


def case_bytes(rows: list[dict]) -> bytes:
    return (json.dumps({"schema_version": 1, "events": rows}, ensure_ascii=False) + "\n").encode()


def csv_bytes(rows: list[dict]) -> bytes:
    records = StringIO(newline="")
    fields = (
        "event_id", "resource_id", "anchor", "start", "duration_seconds", "tzid",
        "fold", "end", "end_fold", "new_tzid", "baseline_start_utc", "baseline_end_utc",
    )
    writer = csv.DictWriter(records, fields)
    writer.writeheader()
    for row in rows:
        flat = dict(row)
        for key, value in flat.pop("baseline", {}).items():
            flat[f"baseline_{key}"] = value
        writer.writerow(flat)
    return records.getvalue().encode("utf-8")


def fixture(name: str) -> list[dict]:
    return json.loads((EXAMPLES / name).read_bytes())["events"]


def event(event_id: str, resource_id: str, start: str, duration: int, tzid: str | None = None, fold: str | None = None) -> dict:
    row = {
        "event_id": event_id,
        "resource_id": resource_id,
        "anchor": "utc" if start.endswith("Z") else "local",
        "start": start,
        "duration_seconds": duration,
    }
    if tzid is not None:
        row["tzid"] = tzid
    if fold is not None:
        row["fold"] = fold
    return row


def load_reference(snapshot: Path) -> tuple[dict, dict[str, ZoneInfo]]:
    data = (snapshot / "manifest.json").read_bytes()
    manifest = json.loads(data)
    zones = {}
    for key, expected in manifest["zones"].items():
        zone_path = snapshot / "zones" / key
        assert sha(zone_path.read_bytes()) == expected
        with zone_path.open("rb") as file:
            zones[key] = ZoneInfo.from_file(file, key=key)
    return manifest, zones


def wall_clock(text: str, zone: ZoneInfo, fold: str | None) -> tuple[str, list[datetime], datetime | None]:
    civil = datetime.fromisoformat(text)
    roundtrips = [civil.replace(tzinfo=zone, fold=f).astimezone(UTC) for f in (0, 1)]
    candidates = sorted({t for t in roundtrips if t.astimezone(zone).replace(tzinfo=None) == civil})
    if not candidates:
        return "gap", [], None
    if len(candidates) == 1:
        return "unique", candidates, candidates[0]
    if fold == "earlier":
        return "fold_earlier", candidates, candidates[0]
    if fold == "later":
        return "fold_later", candidates, candidates[-1]
    return "fold_requires_policy", candidates, None


def timing(row: dict, zones: dict[str, ZoneInfo], side: str) -> tuple:
    text = row["start"]
    key = row.get("tzid")
    if side == "new":
        key = row.get("new_tzid", key)
    if key is not None and key not in zones:
        points = [datetime.fromisoformat(text)] if row["anchor"] == "utc" else []
        return "zone_not_in_manifest", points, "not_evaluated", [], None
    zone = UTC if key is None else zones[key]
    if row["anchor"] == "utc":
        point = datetime.fromisoformat(text)
        status, candidates = "utc", [point]
    else:
        status, candidates, point = wall_clock(text, zone, row.get("fold"))
    if point is None:
        return status, candidates, "not_evaluated", [], None
    if "end" in row:
        end_status, end_points, end = wall_clock(row["end"], zone, row.get("end_fold"))
        if end is None:
            return "end_" + end_status, candidates, end_status, end_points, None
        if end <= point:
            return "nonpositive_interval", candidates, end_status, end_points, None
        if end - point > timedelta(days=7):
            return "duration_outside_limit", candidates, end_status, end_points, None
    else:
        end = point + timedelta(seconds=row["duration_seconds"])
        end_status, end_points = "elapsed", [end]
    return status, candidates, end_status, end_points, (
        point,
        end,
        int(point.astimezone(zone).utcoffset().total_seconds()),
        int(end.astimezone(zone).utcoffset().total_seconds()),
    )



def interval_json(interval: tuple | None) -> dict | None:
    if interval is None:
        return None
    start, end, start_offset, end_offset = interval
    return {
        "start_utc": utc_text(start),
        "end_utc": utc_text(end),
        "start_offset_seconds": start_offset,
        "end_offset_seconds": end_offset,
    }


def overlap(a: tuple | None, b: tuple | None) -> tuple[datetime, datetime] | None:
    if a is None or b is None:
        return None
    lo = max(a[0], b[0])
    hi = min(a[1], b[1])
    return (lo, hi) if lo < hi else None


def check_against_oracle(report: dict, rows: list[dict], old: Path, new: Path) -> None:
    refs = [load_reference(side)[1] for side in (old, new)]
    intervals = {}
    compared = {item["event_id"]: item for item in report["events"]}
    assert len(compared) == len(rows)
    for row in rows:
        item = compared[row["event_id"]]
        assert item["resource_id"] == row["resource_id"]
        assert item["anchor"] == row["anchor"] and item["input_start"] == row["start"]
        assert item["tzid"] == row.get("tzid")
        assert item["new_tzid"] == row.get("new_tzid", row.get("tzid"))
        old_interval, new_interval = None, None
        for side, ref in zip(("old", "new"), refs):
            state, points, end_state, end_points, interval = timing(row, ref, side)
            if side == "old":
                baseline = row.get("baseline")
                if baseline is None:
                    assert item["baseline"] is None
                else:
                    observed = interval_json(interval)
                    if interval is None:
                        status = "unresolved"
                    elif {key: observed[key] for key in baseline} == baseline:
                        status = "matched"
                    else:
                        status = "mismatch"
                        state, interval = "baseline_mismatch", None
                    assert item["baseline"] == {
                        "status": status,
                        "expected_old": baseline,
                        "observed_old": observed,
                    }
            verdict = item[side]
            assert verdict["status"] == state, (item["event_id"], side, state, verdict)
            assert verdict["utc_candidates"] == [utc_text(p) for p in points], (item["event_id"], side, points, verdict)
            assert verdict["end_status"] == end_state
            assert verdict["utc_end_candidates"] == [utc_text(p) for p in end_points]
            assert verdict["interval"] == interval_json(interval), (item["event_id"], side, interval, verdict)
            assert (verdict["problem"] is None) == (interval is not None)
            if side == "old":
                old_interval = interval
            else:
                new_interval = interval
        intervals[row["event_id"]] = old_interval, new_interval
        if old_interval is not None and new_interval is not None:
            assert item["change"] == {
                "start_shift_seconds": int((new_interval[0] - old_interval[0]).total_seconds()),
                "start_offset_delta_seconds": new_interval[2] - old_interval[2],
                "end_offset_delta_seconds": new_interval[3] - old_interval[3],
            }
        else:
            assert item["change"] is None

    introduced = {}
    persisting = uncertain = examined = 0
    for first, second in combinations(rows, 2):
        resource = first["resource_id"]
        if resource != second["resource_id"]:
            continue
        a, b = sorted((first["event_id"], second["event_id"]))
        a_old, a_new = intervals[a]
        b_old, b_new = intervals[b]
        candidate = overlap(a_new, b_new)
        if candidate is None:
            continue
        examined += 1
        if a_old is None or b_old is None:
            uncertain += 1
        elif overlap(a_old, b_old) is not None:
            persisting += 1
        else:
            lo, hi = candidate
            introduced[(resource, a, b)] = {
                "start_utc": utc_text(lo),
                "end_utc": utc_text(hi),
                "duration_seconds": int((hi - lo).total_seconds()),
            }
    actual = {}
    for row in report["new_conflicts"]:
        a, b = row["event_ids"]
        assert row["old_overlap"] is None
        assert row["events"] == [compared[a], compared[b]]
        actual[(row["resource_id"], a, b)] = row["new_overlap"]
    assert actual == introduced, (actual, introduced)
    from collections import Counter
    degree = Counter(key for _, a, b in introduced for key in (a, b))
    affected = {}
    for row in rows:
        key = row["event_id"]
        a, b = intervals[key]
        review = a is None or b is None
        changed = not review and a[:2] != b[:2]
        if changed or review or degree[key]:
            affected[key] = dict(
                event_id=key, resource_id=row["resource_id"], time_changed=changed,
                new_conflict_count=degree[key], needs_review=review,
                old_start_utc=utc_text(a[0]) if a else None, old_end_utc=utc_text(a[1]) if a else None,
                new_start_utc=utc_text(b[0]) if b else None, new_end_utc=utc_text(b[1]) if b else None)
    assert len(report["affected_events"]) == len(affected)
    assert {e["event_id"]: e for e in report["affected_events"]} == affected
    assert not report["summary"]["truncated"], report["summary"]
    resolved = sum(old_i is not None and new_i is not None for old_i, new_i in intervals.values())
    assert report["summary"]["resolved_in_both"] == resolved
    assert report["summary"]["unresolved_events"] == len(rows) - resolved
    assert report["summary"]["changed_events"] == sum(
        a is not None and b is not None and a[:2] != b[:2] for a, b in intervals.values()
    )
    assert report["summary"]["baseline_checks_requested"] == sum("baseline" in row for row in rows)
    assert report["summary"]["baseline_checks_matched"] == sum(
        item["baseline"] is not None and item["baseline"]["status"] == "matched"
        for item in compared.values()
    )
    assert report["summary"]["new_side_overlaps_examined"] == examined
    assert report["summary"]["persisting_overlaps"] == persisting
    assert report["summary"]["overlaps_without_old_baseline"] == uncertain
    assert report["summary"]["introduced_conflicts"] == len(introduced)
    assert report["complete"] == (resolved == len(rows))


class Verification:
    def __init__(self, cli: Path, node: str, scratch: Path):
        self.cli = cli
        self.node = node
        self.scratch = scratch
        self.results: dict[str, dict] = {}
        version = self.invoke("--version")
        match = re.fullmatch(rb"TzScheduleCheck v(0\.0\.[1-9][0-9]*)\r?\n", version.stdout)
        assert version.returncode == 0 and match, (version.returncode, version.stdout, version.stderr)
        self.version = match.group(1).decode("ascii")

    def invoke(self, *args: str, env_tz: str | None = None) -> subprocess.CompletedProcess:
        env = os.environ.copy()
        if env_tz:
            env["TZ"] = env_tz
        return subprocess.run(
            [self.node, str(self.cli), *args],
            cwd=self.scratch,
            env=env,
            capture_output=True,
            timeout=30,
        )

    def raw_case(self, name: str, data: bytes, code: int, old: Path = OLD, new: Path = NEW, env_tz: str | None = None, input_format: str = "json") -> dict:
        assert name not in self.results
        path = self.scratch / f"脱敏日程.{input_format}"
        path.write_bytes(data)
        flags = ["--input-format", input_format] if input_format != "json" else []
        process = self.invoke("check", "--old", str(old), "--new", str(new), "--workload", str(path), "--format", "json", *flags, env_tz=env_tz)
        assert process.returncode == code, (name, process.returncode, process.stderr.decode("utf-8", "replace"), process.stdout[:500])
        assert not process.stderr, (name, process.stderr)
        report = json.loads(process.stdout)
        assert report["schema_version"] == 1 and report["exit_code"] == code
        assert report["tool_version"] == self.version
        assert report["complete"] == (code != 2)
        if "summary" in report:
            assert report["input_format"] == input_format
            assert report["workload_sha256"] == sha(data)
            for side, directory in (("old", old), ("new", new)):
                assert report[side]["manifest_sha256"] == sha((directory / "manifest.json").read_bytes())
                for receipt in report[side]["zones_used"]:
                    if receipt["actual_sha256"] is not None:
                        path = directory / "zones" / receipt["tzid"]
                        assert sha(path.read_bytes()) == receipt["actual_sha256"]
        self.results[name] = {
            "exit": code,
            "complete": report["complete"],
            "summary": report.get("summary"),
            "issue_codes": [issue["code"] for issue in report["issues"]],
        }
        return report

    def oracle_case(self, name: str, rows: list[dict], code: int, old: Path = OLD, new: Path = NEW, raw: bytes | None = None, env_tz: str | None = None, input_format: str = "json") -> dict:
        generate = csv_bytes if input_format == "csv" else case_bytes
        document = raw if raw is not None else generate(rows)
        report = self.raw_case(name, document, code, old, new, env_tz, input_format)
        check_against_oracle(report, rows, old, new)
        return report

    def invalid(self, name: str, data: bytes, issue: str = "invalid_workload", input_format: str = "json") -> None:
        report = self.raw_case(name, data, 2, input_format=input_format)
        assert report["issues"][0]["code"] == issue and not report["new_conflicts"]

    def broken_snapshot(self, name: str, transform, expected: str) -> None:
        new = self.scratch / name
        shutil.copytree(NEW, new)
        transform(new)
        data = (EXAMPLES / "paraguay.json").read_bytes()
        report = self.raw_case(name, data, 2, new=new)
        assert not report["new_conflicts"]
        for item in report["events"]:
            assert item["new"]["problem"]["code"] == expected, item["new"]


def randomized_rows() -> list[dict]:
    rng = random.Random(714532)
    days = (datetime(2025, 4, 1, 9), datetime(2025, 2, 4, 9))
    rows = []
    for i in range(160):
        anchor = rng.choice(("local", "utc"))
        start = rng.choice(days) + timedelta(minutes=rng.randrange(-90, 150))
        if anchor == "utc":
            start += timedelta(hours=4)
        text = start.isoformat() + ("Z" if anchor == "utc" else "")
        rows.append(event(f"seed/{i}", f"resource-{rng.randrange(10)}", text, rng.randrange(30, 3600), "America/Asuncion"))
    return rows


def run_suite(v: Verification) -> dict[str, dict]:
    asu = "America/Asuncion"
    ny = "America/New_York"
    primary = fixture("paraguay.json")
    baseline = (EXAMPLES / "paraguay.json").read_bytes()
    main = v.oracle_case("paraguay_2024b_to_2025a", primary, 1, raw=baseline)
    assert main["new_conflicts"][0]["event_ids"] == ["local-appointment", "utc-reservation"]
    assert main["new_conflicts"][0]["new_overlap"] == {
        "start_utc": "2025-04-01T12:30:00Z",
        "end_utc": "2025-04-01T12:45:00Z",
        "duration_seconds": 900,
    }
    assert main["events"][0]["old"]["interval"]["start_utc"] == "2025-04-01T13:00:00Z"
    assert main["events"][0]["new"]["interval"]["start_utc"] == "2025-04-01T12:00:00Z"
    assert main["events"][1]["change"]["start_shift_seconds"] == 0
    for env_tz in ("UTC", "Pacific/Auckland"):
        assert main == v.oracle_case(f"ignore_host_tz_{env_tz}", primary, 1, raw=baseline, env_tz=env_tz)

    reordered = v.oracle_case("reordered_input", list(reversed(primary)), 1)
    assert main["workload_sha256"] != reordered["workload_sha256"]
    assert {k: w for k, w in main.items() if k != "workload_sha256"} == {
        k: w for k, w in reordered.items() if k != "workload_sha256"
    }
    v.oracle_case("same_snapshot", primary, 0, old=OLD, new=OLD)
    v.oracle_case("reverse_releases", primary, 0, old=NEW, new=OLD)
    v.oracle_case("different_resources", [primary[0], {**primary[1], "resource_id": "room-02"}], 0)
    persist = v.oracle_case("persisting_overlap", [
        event("a", "room", "2025-04-01T09:00:00", 3600, asu),
        event("b", "room", "2025-04-01T09:20:00", 3600, asu),
    ], 0)
    assert persist["summary"]["persisting_overlaps"] == 1
    v.oracle_case("touching_utc_intervals", [
        event("访问", "机柜-1", "2025-04-01T12:00:00Z", 1800),
        event("补丁", "机柜-1", "2025-04-01T12:30:00Z", 1800),
    ], 0)

    public_data = (EXAMPLES / "pycon-us-2025-tutorials.json").read_bytes()
    public = v.oracle_case("pycon_public_schedule", json.loads(public_data)["events"], 0, raw=public_data)
    assert public["summary"]["resolved_in_both"] == 24
    assert public["summary"]["baseline_checks_matched"] == 24
    csv_file = (EXAMPLES / "pycon-us-2025-tutorials.csv").read_bytes()
    public_csv = v.oracle_case("pycon_public_csv", json.loads(public_data)["events"], 0, raw=csv_file, input_format="csv")
    assert public_csv["workload_sha256"] != public["workload_sha256"]
    skip = {"workload_sha256", "input_format"}
    assert {k: val for k, val in public.items() if k not in skip} == {
        k: val for k, val in public_csv.items() if k not in skip
    }
    matched = {
        "start_utc": "2025-04-01T13:00:00Z",
        "end_utc": "2025-04-01T13:45:00Z",
    }
    v.oracle_case("recorded_old_interval_confirmed", [{**primary[0], "baseline": matched}, primary[1]], 1)
    mismatch = v.oracle_case("recorded_old_end_mismatch_is_incomplete", [
        {**primary[0], "baseline": {**matched, "end_utc": "2025-04-01T13:30:00Z"}},
        primary[1],
    ], 2)
    assert not mismatch["new_conflicts"]
    assert mismatch["summary"]["overlaps_without_old_baseline"] == 1
    assert mismatch["events"][0]["baseline"]["observed_old"]["end_utc"] == matched["end_utc"]
    v.invalid("invalid_recorded_old_interval", case_bytes([
        {**primary[0], "baseline": {"start_utc": matched["start_utc"], "end_utc": matched["start_utc"]}}
    ]))
    dst_fixture = fixture("dst.json")
    dst = v.oracle_case("dst_gap_and_fold", dst_fixture, 2, raw=(EXAMPLES / "dst.json").read_bytes())
    states = {x["event_id"]: x["new"]["status"] for x in dst["events"]}
    assert states == {"gap-requires-review": "gap", "fold-requires-choice": "fold_requires_policy", "fold-explicit-later": "fold_later"}
    both = v.oracle_case("confirmed_pair_survives_unrelated_gap", primary + dst_fixture, 2)

    before = event("old-clock-fold", "same-resource", "2025-03-22T23:30:00", 1200, asu)
    fixed = event("fixed-space", "same-resource", "2025-03-23T02:35:00Z", 600)
    unclassified = v.oracle_case("old_fold_is_not_clean_baseline", [before, fixed], 2)
    assert unclassified["summary"]["overlaps_without_old_baseline"] == 1 and not unclassified["new_conflicts"]
    v.oracle_case("old_fold_explicit_later", [{**before, "fold": "later"}, fixed], 1)
    v.oracle_case("old_fold_explicit_earlier", [{**before, "fold": "earlier"}, fixed], 0)
    v.oracle_case("elapsed_duration_across_dst", [
        event("spring", "room", "2025-03-09T01:45:00", 3600, ny),
        event("fall", "room", "2025-11-02T01:30:00", 3600, ny, "earlier"),
        event("exact-transition-utc", "room", "2025-03-09T07:00:00Z", 60, ny),
        event("limit", "room", "2099-12-31T23:59:59Z", 604800, ny),
    ], 0)
    wall = event("spring-booking", "room", "2025-03-09T01:30:00", 1, ny)
    del wall["duration_seconds"]
    spring = v.oracle_case("wall_end_across_spring_transition", [
        {**wall, "end": "2025-03-09T03:30:00"},
        event("adjacent", "room", "2025-03-09T07:30:00Z", 1800),
    ], 0)
    assert spring["events"][1]["new"]["interval"]["end_utc"] == "2025-03-09T07:30:00Z"
    v.oracle_case("wall_end_gap", [{**wall, "end": "2025-03-09T02:30:00"}], 2)
    fall = {**wall, "start": "2025-11-02T01:30:00", "end": "2025-11-02T01:30:00", "fold": "earlier"}
    v.oracle_case("wall_end_fold_unselected", [fall], 2)
    v.oracle_case("same_wall_reading_different_fold_is_positive", [{**fall, "end_fold": "later"}], 0)
    v.oracle_case("wall_end_same_instant_is_not_positive", [{**fall, "end_fold": "earlier"}], 2)
    v.oracle_case("wall_end_exceeds_duration_bound", [
        {**wall, "start": "2025-04-01T09:00:00", "end": "2025-04-08T09:00:01"}
    ], 2)
    v.invalid("wall_end_and_duration_are_exclusive", case_bytes([{**primary[0], "end": "2025-04-01T10:00:00"}]))
    randomized = v.oracle_case("seeded_pair_differential", randomized_rows(), 1)
    assert randomized["summary"]["introduced_conflicts"] > 2
    v.oracle_case("utf8_bom", primary, 1, raw=b"\xef\xbb\xbf" + baseline)

    v.invalid("invalid_utf8", b"{\xff}")
    v.invalid("duplicate_json_key", b'{"schema_version":1,"schema_version":1,"events":[]}')
    v.invalid("json_depth_bound", b"[" * 48 + b"0" + b"]" * 48)
    v.invalid("zero_events", case_bytes([]))
    v.invalid("duplicate_id", case_bytes([primary[0], primary[0]]))
    v.invalid("timezone_path_escape", case_bytes([{**primary[0], "tzid": "America/../New_York"}]))
    v.invalid("utc_without_z", case_bytes([{**primary[1], "start": "2025-04-01T12:30:00+00:00"}]))
    v.invalid("impossible_date", case_bytes([{**primary[0], "start": "2025-02-29T09:00:00"}]))
    v.invalid("invalid_hour", case_bytes([{**primary[0], "start": "2025-04-01T24:00:00"}]))
    v.invalid("leap_second", case_bytes([{**primary[1], "start": "2025-04-01T12:30:60Z"}]))
    v.invalid("duration_decimal", case_bytes([{**primary[0], "duration_seconds": 2700.0}]))
    v.invalid("duration_outside_contract", case_bytes([{**primary[0], "duration_seconds": 604801}]))
    v.invalid("utc_disallows_fold", case_bytes([{**primary[1], "fold": "earlier"}]))
    v.invalid("unknown_anchor", case_bytes([{**primary[0], "anchor": "floating"}]))
    v.invalid("unsafe_new_tzid", case_bytes([{**primary[0], "new_tzid": "America/../New_York"}]))
    v.invalid("mapped_utc_requires_old_display_zone", case_bytes([
        {**event("utc-only", "room", "2025-04-01T12:30:00Z", 600), "new_tzid": "America/Asuncion"},
    ]))

    def modify_snapshot(directory: Path, data: bytes | None, update_hash: bool) -> None:
        zone = directory / "zones" / asu
        with (directory / "manifest.json").open(encoding="utf-8") as file:
            manifest = json.load(file)
        if data is None:
            manifest["zones"].pop(asu)
        else:
            zone.write_bytes(data)
            if update_hash:
                manifest["zones"][asu] = sha(data)
        (directory / "manifest.json").write_text(json.dumps(manifest) + "\n", encoding="utf-8")

    v.broken_snapshot("zone_missing_manifest_entry", lambda d: modify_snapshot(d, None, False), "zone_not_in_manifest")
    v.broken_snapshot("zone_file_missing", lambda d: (d / "zones" / asu).unlink(), "zone_read_error")
    v.broken_snapshot("zone_hash_mismatch", lambda d: modify_snapshot(d, b"corruption", False), "zone_digest_mismatch")
    v.broken_snapshot("verified_invalid_tzif", lambda d: modify_snapshot(d, b"invalid" * 12, True), "invalid_tzif")
    zone_bytes = (NEW / "zones" / asu).read_bytes()
    v.broken_snapshot("unsupported_tzif_v4", lambda d: modify_snapshot(d, b"TZif4" + zone_bytes[5:], True), "unsupported_tzif_version")
    missing_footer = zone_bytes[:zone_bytes.rindex(b"\n", 0, len(zone_bytes) - 1)] + b"\n\n"
    v.broken_snapshot("missing_posix_footer", lambda d: modify_snapshot(d, missing_footer, True), "missing_posix_footer")

    dense_rows = [event(f"dense-{i:03}", "room", "2025-04-01T12:30:00Z", 600) for i in range(400)]
    dense = v.raw_case("dense_overlap_budget_takes_precedence", case_bytes(dense_rows), 2)
    assert dense["summary"]["truncated"] and dense["summary"]["new_side_overlaps_examined"] == 50000
    assert dense["summary"]["persisting_overlaps"] == 50000 and not dense["new_conflicts"]
    numerous = [{**primary[0], "event_id": f"local-{i}"} for i in range(50)] + [
        {**primary[1], "event_id": f"utc-{i}"} for i in range(21)
    ]
    partial = v.raw_case("conflict_report_limit_takes_precedence", case_bytes(numerous), 2)
    assert partial["summary"]["truncated"] and len(partial["new_conflicts"]) == 1000

    limit_rows = [
        event(f"run-{i:05}", f"resource-{i:05}", "2025-04-01T12:30:00Z", 600)
        for i in range(10000)
    ]
    at_limit = v.raw_case("event_count_limit_accepted", case_bytes(limit_rows), 0)
    assert at_limit["summary"]["resolved_in_both"] == len(limit_rows)
    assert at_limit["summary"]["new_side_overlaps_examined"] == 0
    v.invalid("event_count_limit_exceeded", case_bytes(limit_rows + [fixed]))

    chile_old, chile_new = (EXAMPLES / "tzdb" / name for name in ("chile-2025a", "chile-2025b"))
    chile_raw = (EXAMPLES / "chile.json").read_bytes()
    chile_rows = json.loads(chile_raw)["events"]
    chile = v.oracle_case("chile_split_zone_explicit", chile_rows, 1, chile_old, chile_new, raw=chile_raw)
    assert chile["new_conflicts"][0]["event_ids"] == ["aysen-appointment", "utc-block"]
    assert chile["new_conflicts"][0]["new_overlap"]["duration_seconds"] == 900
    assert chile["summary"]["baseline_checks_matched"] == 2
    assert [zone["tzid"] for zone in chile["old"]["zones_used"]] == ["America/Santiago"]
    assert [zone["tzid"] for zone in chile["new"]["zones_used"]] == ["America/Coyhaique", "America/Santiago"]
    v.oracle_case("chile_never_guesses_zone_split", [
        {key: value for key, value in row.items() if key != "new_tzid"} for row in chile_rows
    ], 0, chile_old, chile_new)
    missing = v.oracle_case("chile_new_mapping_missing_from_snapshot", [
        {**chile_rows[0], "new_tzid": "America/Asuncion"}, *chile_rows[1:],
    ], 2, chile_old, chile_new)
    assert missing["events"][0]["new"]["problem"]["code"] == "zone_not_in_manifest"
    v.oracle_case("utc_display_mapping_leaves_utc_fixed", [
        {**chile_rows[1], "tzid": "America/Santiago", "new_tzid": "America/Coyhaique"},
    ], 0, chile_old, chile_new)
    quoted = [{**row, "resource_id": '会议室, "中文"'} for row in primary]
    v.oracle_case("csv_bom_quotes_comma_and_final_cell", quoted, 1, raw=b"\xef\xbb\xbf" + csv_bytes(quoted).removesuffix(b"\r\n"), input_format="csv")
    v.oracle_case("csv_wall_end_mapping_and_utc_baseline", chile_rows, 1, chile_old, chile_new, input_format="csv")
    header = b"event_id,resource_id,anchor,start,duration_seconds"
    utf8_start = b"valid,room,utc,2025-05-05T12:30:00Z"
    for label, bad in {
        "csv_wrong_width": header + b"\n" + utf8_start,
        "csv_unknown_header": header + b",extra\n" + utf8_start + b",20,yes",
        "csv_duplicate_header": header + b",event_id\n" + utf8_start + b",20,dup",
        "csv_unclosed_quote": header + b'\n"broken,room,utc,2025-05-05T12:30:00Z,30',
        "csv_junk_after_quote": header + b'\n"closed"oops,room,utc,2025-05-05T12:30:00Z,30',
        "csv_bare_cr": header + b"\r" + utf8_start + b",30",
        "csv_half_baseline": header + b",baseline_start_utc\n" + utf8_start + b",30,2025-05-05T12:30:00Z",
        "csv_duration_not_integer": header + b"\n" + utf8_start + b",1e3",
        "csv_bad_utf8": header + b"\n" + utf8_start + b",\xff",
    }.items():
        v.invalid(label, bad, input_format="csv")

    text = v.invoke("check", "--old", str(OLD), "--new", str(NEW), "--workload", str(EXAMPLES / "paraguay.json"))
    assert text.returncode == 1 and "NEW CONFLICTS" in text.stdout.decode()
    help_args = v.invoke("--help")
    assert help_args.returncode == 0 and b"--workload" in help_args.stdout
    version = v.invoke("--version")
    assert version.returncode == 0 and version.stdout.decode().strip() == f"TzScheduleCheck v{v.version}"
    invalid_args = v.invoke("check", "--old", str(OLD), "--old", str(NEW))
    assert invalid_args.returncode == 2 and b"bad_arguments" in invalid_args.stderr
    v.results["cli_exit_and_text_contract"] = {"observed_exit_codes": [text.returncode, help_args.returncode, version.returncode, invalid_args.returncode]}
    # All vancouver workloads are simulations. Keep fixed UTC and local time distinct.
    series = {}
    for suffix, expected_code in [("control", 0), ("conflict", 1), ("fixed", 0)]:
        key = "vancouver-" + suffix
        data = (EXAMPLES / (key + ".json")).read_bytes()
        result = v.oracle_case(key, fixture(key+".json"), expected_code,
                               EXAMPLES/"tzdb/2026a", EXAMPLES/"tzdb/2026b", raw=data)
        assert result["summary"]["changed_events"] == 2
        assert result["summary"]["unresolved_events"] == 0
        assert result["summary"]["introduced_conflicts"] == expected_code
        if expected_code:
            assert result["new_conflicts"][0]["new_overlap"]["duration_seconds"] == 900
        series[key] = result
    end_only = v.oracle_case("wall_end_only_moves", [{
        "event_id":"night", "resource_id":"room", "anchor":"local",
        "start":"2026-11-01T00:00:00", "end":"2026-11-01T04:00:00", "tzid":"America/Vancouver",
    }], 0, EXAMPLES/"tzdb/2026a", EXAMPLES/"tzdb/2026b")
    assert end_only["summary"]["changed_events"] == 1
    assert end_only["events"][0]["change"]["start_shift_seconds"] == 0
    assert both["summary"]["introduced_conflicts"] >= 1 and both["summary"]["unresolved_events"] == 2
    assert dense["summary"]["unresolved_events"] == 0 and dense["exit_code"] == 2
    # Distinguish a change to the display offset from a real UTC move.
    a, b, fixed = fixture("vancouver-conflict.json")
    vc_old, vc_new = EXAMPLES/"tzdb/2026a", EXAMPLES/"tzdb/2026b"
    def vc(label, events, code):
        return v.oracle_case("vc_"+label, events, code, vc_old, vc_new)
    display = vc("utc_display_only", [{**fixed, "tzid": "America/Vancouver"}], 0)
    assert display["summary"]["changed_events"] == 0
    assert display["events"][0]["change"]["start_offset_delta_seconds"] == 3600
    vc("different_resource", [a,b,{**fixed, "resource_id": "separate-room"}], 0)
    one = vc("one_second", [a,b,{**fixed, "duration_seconds": 901}], 1)
    assert one["new_conflicts"][0]["new_overlap"]["duration_seconds"] == 1
    chain = vc("one_occupancy_two_pairs", [a,b,{**fixed,"duration_seconds": 3600}],1)
    assert chain["summary"]["introduced_conflicts"] == chain["summary"]["changed_events"] == 2
    old = vc("old_conflict_continues", [a,b,{**fixed,"duration_seconds":7200}], 0)
    assert old["summary"]["persisting_overlaps"] == 2
    under = vc("untrusted_prior_interval", [{**a,"baseline":{
        "start_utc":"2026-11-17T19:10:00Z","end_utc":"2026-11-17T19:40:00Z"}},b,fixed],2)
    assert under["summary"]["changed_events"] == 1
    assert under["summary"]["unresolved_events"] == 1 and under["summary"]["introduced_conflicts"] == 0
    assert under["summary"]["overlaps_without_old_baseline"] == 1
    return {**series, "paraguay": main, "pycon-us-2025-tutorials": public, "dst": dst, "chile": chile, "pycon-us-2025-tutorials-csv": public_csv}


def main() -> int:
    if not __debug__:
        raise SystemExit("Run verification without Python's -O option")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cli", type=Path, default=ROOT / "dist" / "tzschedule.js")
    parser.add_argument("--node", default="node")
    parser.add_argument("--report-dir", type=Path)
    args = parser.parse_args()
    cli = args.cli.resolve(strict=True)
    examples_before = {p: sha(p.read_bytes()) for p in EXAMPLES.rglob("*") if p.is_file()}
    with tempfile.TemporaryDirectory(prefix="tzschedule-check-") as tmp:
        v = Verification(cli, args.node, Path(tmp))
        examples = run_suite(v)
    assert examples_before == {p: sha(p.read_bytes()) for p in examples_before}
    if args.report_dir:
        args.report_dir.mkdir(parents=True, exist_ok=True)
        evidence = {
            "schema_version": 1,
            "tool_version": v.version,
            "cli_sha256": sha(cli.read_bytes()),
            "node": subprocess.check_output([args.node, "--version"], text=True).strip(),
            "python": sys.version.split()[0],
            "system": platform.system(),
            "fixtures": {p.relative_to(ROOT).as_posix(): digest for p, digest in sorted(examples_before.items())},
            "checks_passed": len(v.results),
            "checks": v.results,
        }
        for name, report in {**examples, "acceptance": evidence}.items():
            (args.report_dir / f"{name}.json").write_text(
                json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n"
            )
    print(f"{len(v.results)} CLI checks passed against pinned TZif snapshots; example input hashes unchanged.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
