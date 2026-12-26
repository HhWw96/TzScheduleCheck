"""Reproduce a public negative control and, on request, an online rule comparison.

Only URLs, hashes and aggregate findings are published. No campus page or
extracted schedule is saved. The room's local wall-clock anchor is a model.
"""
import argparse
from datetime import datetime, timezone
from hashlib import sha256
from html.parser import HTMLParser
import json
from pathlib import Path
import subprocess
import tempfile
from urllib.request import urlopen

from import_pycon import import_rows, SOURCE_SHA256
from verify import ROOT, EXAMPLES, case_bytes, check_against_oracle

PYCON = "https://us.pycon.org/2025/schedule/conference.json"
PAGES = ["https://phas.ubc.ca/astro-colloquium-" + slug
         for slug in ("wendy-freedman", "lisa-dang")]
RECEIPT = Path(__file__).with_name("public-evidence.json")


class Fields(HTMLParser):
    """Accept exactly one structured start, end and location on a UBC event page."""

    def __init__(self):
        super().__init__()
        self.stack = []
        self.fields = {}

    def handle_starttag(self, tag, attrs):
        if tag != "div":
            return
        classes = dict(attrs).get("class", "").split()
        key = None
        for name in ("event-date", "event-end-date", "events-location"):
            if "field--name-field-" + name in classes:
                key = name
        if ("field__item" in classes and self.stack
                and self.stack[-1] == "events-location"):
            key = "room"
        if key:
            if key in self.fields:
                raise ValueError("Duplicate field: " + key)
            self.fields[key] = ""
        self.stack.append(key)

    def handle_endtag(self, tag):
        if tag == "div" and self.stack:
            self.stack.pop()

    def handle_data(self, data):
        if self.stack and self.stack[-1]:
            self.fields[self.stack[-1]] += data


def parse(data):
    doc = Fields()
    doc.feed(data.decode("utf-8"))
    doc.close()
    start, end, room = (doc.fields.get(k, "").strip()
                        for k in ("event-date", "event-end-date", "room"))
    if not start or not end or not room:
        raise ValueError("Missing field. Recheck source before replaying.")
    a, b = map(datetime.fromisoformat, (start, end))
    if a.tzinfo or b.tzinfo or b <= a or a.microsecond or b.microsecond:
        raise ValueError("Expected a positive local interval with second precision")
    return a, b, room


def download(url):
    with urlopen(url, timeout=30) as response:
        if response.status != 200 or response.geturl() != url:
            raise ValueError(f"Source changed: {url}")
        data = response.read(2_000_001)
        if not data or len(data) > 2_000_000:
            raise ValueError("Unexpected source size")
        return data


def replay(rows, before, after):
    old, new = (EXAMPLES / "tzdb" / v for v in (before, after))
    with tempfile.TemporaryDirectory(prefix="public-check-") as work:
        path = Path(work) / "input.json"
        path.write_bytes(case_bytes(rows))
        process = subprocess.run(
            ["node", ROOT / "dist/tzschedule.js", "check", "--old", old,
             "--new", new, "--workload", path, "--format", "json"],
            cwd=ROOT, capture_output=True, timeout=30)
    if process.returncode or process.stderr:
        raise ValueError("Unexpected decision, review the source and both snapshots")
    result = json.loads(process.stdout)
    check_against_oracle(result, rows, old, new)
    if not result["complete"] or result["new_conflicts"]:
        raise ValueError("Public control did not reproduce")
    return result


def conference(live):
    rows = json.loads((EXAMPLES / "pycon-us-2025-tutorials.json").read_bytes())["events"]
    # The source is checksum-pinned. Only an online run can recount exclusions.
    selection = {"source_total": 205, "other_programs": 181,
                 "unreleased_tutorials": 0, "cancelled_released_tutorials": 0}
    if live:
        data = download(PYCON)
        if import_rows(data) != rows:
            raise ValueError("Re-import differs from the reviewed sample")
        schedule = json.loads(data)["schedule"]
        tutorials = [r for r in schedule if (r["section"], r["kind"]) == ("tutorials", "tutorial")]
        observed = {
            "source_total": len(schedule), "other_programs": len(schedule) - len(tutorials),
            "unreleased_tutorials": sum(not r["released"] for r in tutorials),
            "cancelled_released_tutorials": sum(bool(r["released"] and r.get("cancelled"))
                                                 for r in tutorials),
        }
        if observed != selection or sum(v for k, v in observed.items() if k != "source_total") + len(rows) != len(schedule):
            raise ValueError("Review the tutorial selection")
    summary = replay(rows, "2024b", "2025a")["summary"]
    if summary["baseline_checks_matched"] != 24 or summary["changed_events"]:
        raise ValueError("PyCon UTC control changed")
    return {"source": PYCON, "source_sha256": SOURCE_SHA256, "selection": selection,
            "included": len(rows), "old_intervals_matched": 24,
            "changed": 0, "new_conflicts": 0}


def campus():
    fields = [parse(download(url)) for url in PAGES]
    first, second = fields
    if (first[2] != second[2] or first[0].time() != second[0].time()
            or first[1].time() != second[1].time()
            or (second[0] - first[0]).days != 7):
        raise ValueError("No longer comparable. Review public event details.")
    rows = [dict(event_id=f"session-{i}", resource_id="same-room", anchor="local",
                 tzid="America/Vancouver", start=start.isoformat(), end=end.isoformat())
            for i, (start, end, _) in enumerate(fields)]
    result = replay(rows, "2026a", "2026b")
    events = sorted(result["events"], key=lambda e: e["event_id"])
    shifts = [e["change"]["start_shift_seconds"] for e in events]
    dates = [e["old"]["interval"]["start_utc"][:10] !=
             e["new"]["interval"]["start_utc"][:10] for e in events]
    if shifts != [0, -3600] or dates != [False, True] or result["summary"]["baseline_checks_requested"]:
        raise ValueError("Expected an unchanged control and one cross-date shift")
    return {"sources": PAGES, "observed_fields_sha256": sha256(
                json.dumps(fields, default=str, separators=(",", ":")).encode()).hexdigest(),
            "model": "fixed local start and end, no original UTC, no claim of room exclusivity",
            "rules": ["2026a", "2026b"], "included": len(rows), "excluded": 0,
            "source_old_utc_count": 0, "start_shifts_seconds": shifts,
            "utc_date_changed": dates, "changed": result["summary"]["changed_events"],
            "new_conflicts": len(result["new_conflicts"])}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--live", action="store_true", help="Read the three public URLs and replay both controls")
    parser.add_argument("--record", type=Path, help="Write a new aggregate receipt, requires --live")
    args = parser.parse_args()
    if not __debug__ or (args.record and not args.live):
        parser.error("Use normal Python mode. Only a live run may create a receipt.")
    pycon = conference(args.live)
    if args.live:
        ubc = campus()
        receipt = {"observed_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
                   "pycon": pycon, "ubc": ubc}
        if args.record:
            with args.record.open("x", encoding="utf8", newline="\n") as f:
                json.dump(receipt, f, indent=2)
                f.write("\n")
        else:
            old = json.loads(RECEIPT.read_bytes())
            if old["pycon"] != pycon or old["ubc"] != ubc:
                raise ValueError("Live evidence differs from the recorded observations")
        print("Live UBC model: 2 included, shifts 0/-3600 s, one UTC date changed, 0 new pairs")
    else:
        if json.loads(RECEIPT.read_bytes())["pycon"] != pycon:
            raise ValueError("PyCon summary differs")
        print("Offline: campus pages not requested")
    print("PyCon: 24 observed intervals matched, 0 new pairs")


if __name__ == "__main__":
    main()
