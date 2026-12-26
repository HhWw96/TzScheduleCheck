"""Compare the two CI artifacts for one commit, ignoring OS-specific metadata."""
import json
import os
from pathlib import Path
import sys


def main():
    jobs = [json.loads(p.read_bytes()) for p in Path(sys.argv[1]).rglob("ci-result.json")]
    if len(jobs) != 2 or {j["system"] for j in jobs} != {"Windows", "Linux"}:
        raise ValueError("Both runner reports are required")
    for j in jobs:
        if j["commit"] != os.environ["GITHUB_SHA"] or not j["commit"]:
            raise ValueError("Wrong commit in the CI artifact")
    for k in ("version", "checks", "reports", "result_sha256"):
        if jobs[0][k] != jobs[1][k]:
            raise ValueError(f"Windows and Linux disagree on {k}")
    print("Windows and Linux agree", jobs[0]["commit"], jobs[0]["result_sha256"])


if __name__ == "__main__":
    main()
