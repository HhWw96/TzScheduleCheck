"""Check the current checkout and compare fresh reports with the reviewed fixtures."""
from pathlib import Path
from tempfile import TemporaryDirectory
import hashlib
import json
import os
import platform
import re
import subprocess
import sys

from build import ROOT, moon_path, tool_environment
from consumer_check import check
from portability import check_portability


def compare(actual: dict, expected: dict, name: str) -> None:
    if actual != expected:
        raise ValueError(f"Replay differs from the reviewed result: {name}")


def verify_reports(reports: Path) -> dict:
    acceptance = json.loads((reports / "acceptance.json").read_bytes())
    current = hashlib.sha256((ROOT / "dist/tzschedule.js").read_bytes()).hexdigest()
    if current != acceptance["cli_sha256"]:
        raise ValueError("CLI changed during verification")
    baseline = ROOT / "verification"
    names = {f.name for f in baseline.glob("*.json")} - {"acceptance.json"}
    fresh = {f.name for f in reports.glob("*.json")} - {"acceptance.json"}
    if names != fresh or not names:
        raise ValueError(f"Unexpected replay set: {sorted(names ^ fresh)}")
    result = {}
    for name in sorted(names):
        actual = json.loads((reports / name).read_bytes())
        expected = json.loads((baseline / name).read_bytes())
        compare(actual, expected, name)
        result[name] = actual

    # Prove the comparison fails closed without touching the reference files.
    key = "vancouver-conflict.json"
    wrong = dict(result[key], exit_code=0)
    try:
        compare(result[key], wrong, key)
    except ValueError:
        print("Negative control: incorrect conflict decision detected")
    else:
        raise AssertionError("Unexpectedly accepted a changed decision")
    compare(result[key], json.loads((baseline / key).read_bytes()), key)
    canonical = json.dumps(result, sort_keys=True, separators=(",", ":")).encode()
    return {
        "system": platform.system(),
        "version": acceptance["tool_version"],
        "commit": os.getenv("GITHUB_SHA"),
        "reports": len(result),
        "checks": acceptance["checks_passed"],
        "cli_sha256": current,
        "result_sha256": hashlib.sha256(canonical).hexdigest(),
    }


def main():
    moon = moon_path(None)
    env = tool_environment(moon)

    def run(*args):
        subprocess.run(args, cwd=ROOT, env=env, check=True, timeout=300)

    run(moon, "fmt", "--check")
    run(moon, "check", "--target", "js", "--deny-warn")
    run(moon, "test", "--target", "js", "--release", "--frozen")
    run(moon, "coverage", "clean")
    run(moon, "test", "--target", "js", "--enable-coverage", "--frozen")
    summary = subprocess.check_output(
        [moon, "coverage", "report", "-f", "summary"], cwd=ROOT, env=env, text=True
    )
    print(summary)
    match = re.search(r"^Total:\s*(\d+)/(\d+)\s*$", summary, re.M)
    if not match:
        raise ValueError("MoonBit coverage totals missing")
    hit, total = map(int, match.groups())
    if not (0 < hit <= total and hit * 100 >= total * 90):
        raise ValueError(f"MoonBit coverage below 90%: {hit}/{total}")
    env["TZ_MOON"] = str(moon)
    run("node", "scripts/build.mjs", "--frozen")
    run("node", "scripts/review.mjs")
    run(sys.executable, "scripts/test_public_audit.py")
    run(sys.executable, "scripts/test_packages.py")
    run(sys.executable, "scripts/public_audit.py")
    with TemporaryDirectory(prefix="tz-ci-") as tmp:
        reports = Path(tmp)
        run(sys.executable, "scripts/verify.py", "--report-dir", reports)
        check(moon, candidate=True, reports=reports)
        proof = verify_reports(reports)
        proof["coverage"] = {"covered": hit, "total": total}
        timeline = reports / "review.html"
        run("node", "scripts/report.mjs", "--demo", timeline, reports)
        proof["timeline_sha256"] = hashlib.sha256(timeline.read_bytes()).hexdigest()
    proof["browser"] = json.loads(subprocess.check_output(
        ["node", "scripts/site.mjs"], cwd=ROOT, env=env, timeout=90))
    proof["site_sha256"] = hashlib.sha256((ROOT / "dist/index.html").read_bytes()).hexdigest()
    proof["alerts"] = json.loads(subprocess.check_output(
        [sys.executable, "scripts/alerts.py", "--candidate"], cwd=ROOT, env=env, timeout=210))
    proof["display"] = json.loads(subprocess.check_output(
        [sys.executable, "scripts/test_display.py"], cwd=ROOT, env=env, timeout=90))
    proof["portability"] = check_portability()
    with TemporaryDirectory(prefix="calendar-ci-") as app_dir:
        app = Path(app_dir)/"calendar.js"
        proof["calendar"] = json.loads(subprocess.check_output(
            [sys.executable, "scripts/calendar_app.py", "--candidate", "--self-test", "--build", app],
            cwd=ROOT, env=env, timeout=210))
        proof["calendar_cli_sha256"] = hashlib.sha256((ROOT / "dist/calendar.js").read_bytes()).hexdigest()
    run(sys.executable, "scripts/test_calendar_report.py")
    print("Host timezone checks:", proof["portability"]["runs"], proof["portability"]["result_sha256"])
    print(json.dumps({k: v for k, v in proof.items() if k != "portability"}, indent=2))
    (ROOT / "dist/ci-result.json").write_text(
        json.dumps(proof, indent=2) + "\n", encoding="utf8", newline="\n"
    )


if __name__ == "__main__":
    main()
