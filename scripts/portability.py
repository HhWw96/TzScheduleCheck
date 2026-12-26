"""Compare full CLI decisions across Node host time zones using only pinned files."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

from verify import ROOT, EXAMPLES, OLD, NEW, Verification, case_bytes, event, fixture, sha


# JS Date.getTimezoneOffset() has the opposite sign of the local offset.
HOSTS = {"UTC": 0, "America/Vancouver": 480, "Asia/Kathmandu": -345}
VC = (EXAMPLES / "tzdb/2026a", EXAMPLES / "tzdb/2026b")


def workloads():
    # Independent demonstration, no calendar data taken from the two campus pages.
    local = event("class", "lab", "2026-11-09T16:00:00", 3600, "America/Vancouver")
    hold = event("hold", "lab", "2026-11-09T23:30:00Z", 900)
    yield "cross-date", [local], 0, VC
    yield "added", [local, hold], 1, VC
    yield "adjacent", [local, {**hold, "start": "2026-11-09T22:45:00Z"}], 0, VC
    yield "fixed-utc", [hold], 0, VC
    yield "gap-fold", fixture("dst.json"), 2, (OLD, NEW)
    dense = [event(f"fixed-{i:03}", "lab", "2026-11-09T23:30:00Z", 600)
             for i in range(400)]
    yield "scan-limit", dense, 2, VC
    many = [{**local, "event_id": f"class-{i}"} for i in range(50)]
    many += [{**hold, "event_id": f"hold-{i}"} for i in range(21)]
    yield "pair-limit", many, 2, VC


def canonical(data):
    return sha(json.dumps(data, sort_keys=True, separators=(",", ":")).encode())


def check_facts(name, r):
    summary = r["summary"]
    affected = {e["event_id"]: e for e in r["affected_events"]}
    pairs = r["new_conflicts"]
    if name in ("cross-date", "added", "adjacent"):
        row = affected["class"]
        assert row["old_start_utc"] == "2026-11-10T00:00:00Z"
        assert row["new_start_utc"] == "2026-11-09T23:00:00Z"
        assert row["new_end_utc"] == row["old_start_utc"]
        if name == "added":
            assert len(pairs) == 1 and pairs[0]["new_overlap"]["duration_seconds"] == 900
            assert not affected["hold"]["time_changed"]
            assert affected["hold"]["new_conflict_count"] == 1
        else:
            assert not pairs and set(affected) == {"class"}
    elif name == "fixed-utc":
        assert not affected and not pairs
    elif name == "gap-fold":
        assert summary["unresolved_events"] == 2 and len(affected) == 2
        assert all(e["needs_review"] for e in affected.values())
    elif name == "scan-limit":
        assert summary["truncated"] and not r["complete"] and not pairs and not affected
        assert summary["new_side_overlaps_examined"] == summary["persisting_overlaps"] == 50000
    elif name == "pair-limit":
        assert summary["truncated"] and not r["complete"] and len(pairs) == 1000
        assert len({tuple(sorted(p["event_ids"])) for p in pairs}) == len(pairs)
        counts = {}
        for pair in pairs:
            assert pair["new_overlap"]["duration_seconds"] == 900
            for key in pair["event_ids"]:
                counts[key] = counts.get(key, 0) + 1
        assert set(counts) <= set(affected)
        assert all(e["new_conflict_count"] == counts.get(key, 0)
                   for key, e in affected.items())
    return {"exit": r["exit_code"], "complete": r["complete"],
            "truncated": summary["truncated"], "affected": len(affected),
            "pairs": len(pairs), "sha256": canonical(r)}

def check_portability(node="node"):
    if not __debug__:
        raise RuntimeError("Run Python without -O to enable assertions")
    reference = None
    with tempfile.TemporaryDirectory(prefix="tz-portability-") as scratch:
        v = Verification(ROOT / "dist/tzschedule.js", node, Path(scratch))
        for host, offset in HOSTS.items():
            # Detect Node configurations that silently disregard TZ.
            got = subprocess.check_output(
                [node, "-p", "new Date('2025-01-15T00:00:00Z').getTimezoneOffset()"],
                env=dict(os.environ, TZ=host), timeout=15)
            if int(got) != offset:
                raise RuntimeError(f"Host zone probe failed for {host}: {got}")
            actual = {}
            for name, rows, code, (old, new) in workloads():
                key = host + "/" + name
                if name.endswith("-limit"):
                    r = v.raw_case(key, case_bytes(rows), code, old, new, host)
                else:
                    r = v.oracle_case(key, rows, code, old, new, env_tz=host)
                actual[name] = check_facts(name, r)
            if reference is None:
                reference = actual
            elif reference != actual:
                raise ValueError(f"Host zone changed a result: {host}")
    return {"host_offsets_minutes": HOSTS, "scenarios": reference,
            "runs": len(v.results), "result_sha256": canonical(reference)}


if __name__ == "__main__":
    print(json.dumps(check_portability(), indent=2))
