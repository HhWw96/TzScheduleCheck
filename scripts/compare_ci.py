"""Compare two independently produced CI artifacts for the same commit."""
import copy
import json
import os
from pathlib import Path
import sys


def compare(jobs, sha):
    if len(jobs) != 2 or {j["system"] for j in jobs} != {"Windows", "Linux"}:
        raise ValueError("Both runner reports are required")
    for j in jobs:
        if j["commit"] != sha or not sha:
            raise ValueError("Wrong commit in the CI artifact")
        demo = j["browser"]
        if (demo["cases"], demo["times"], demo["version"]) != (4, 13, j["version"]):
            raise ValueError("Incomplete browser demo checks")
        metrics = j["coverage"]
        if not 0 < metrics["covered"] <= metrics["total"] or metrics["covered"] * 100 < metrics["total"] * 90:
            raise ValueError("Insufficient MoonBit coverage")
        p = j["portability"]
        if p["runs"] != 21 or len(p["scenarios"]) != 7 or len(p["host_offsets_minutes"]) != 3:
            raise ValueError("Incomplete host zone checks")
    for key in ("version", "checks", "reports", "result_sha256", "timeline_sha256", "portability", "calendar", "coverage", "browser"):
        if jobs[0][key] != jobs[1][key]:
            raise ValueError(f"Windows and Linux disagree on {key}")


def main():
    jobs = [json.loads(p.read_bytes()) for p in Path(sys.argv[1]).rglob("ci-result.json")]
    sha = os.environ["GITHUB_SHA"]
    compare(jobs, sha)
    # Exercise the comparison without modifying the uploaded files.
    changed = copy.deepcopy(jobs)
    changed[0]["portability"]["scenarios"]["pair-limit"]["exit"] = 1
    try:
        compare(changed, sha)
    except ValueError:
        print("Negative control: detected incorrect release of an incomplete schedule")
    else:
        raise AssertionError("Ignored a change in exit code")
    print("Windows and Linux agree", sha, jobs[0]["result_sha256"])
    print("Three host zones", jobs[0]["portability"]["result_sha256"])


if __name__ == "__main__":
    main()
