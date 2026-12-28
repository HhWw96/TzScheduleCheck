"""Build, verify, archive, and replay a local 0.0.x delivery."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from zipfile import ZipFile

from build import ROOT, moon_path, tool_environment
from package import DIST, package, version_from_project


def run(command: list[str], **options) -> subprocess.CompletedProcess:
    return subprocess.run(command, cwd=ROOT, check=True, **options)


def replay_bundle(archive: Path, report_dir: Path, node: str) -> dict[str, int]:
    outcomes = {}
    with tempfile.TemporaryDirectory(prefix="tzschedule-runtime-") as scratch:
        with ZipFile(archive) as installed:
            installed.extractall(scratch)
        run_review = subprocess.run([node, "scripts/review.mjs", "--json"], cwd=scratch,
                                    capture_output=True, timeout=90)
        if run_review.returncode:
            raise RuntimeError(run_review.stderr.decode('utf-8', errors='replace'))
        review = json.loads(run_review.stdout)
        if len(review["checks"]) != 8 or not review["files_verified"] or not review["report_matches"]:
            raise ValueError("Runtime self-check incomplete")
        manifest = Path(scratch) / "SHA256SUMS.txt"
        if review["files_verified"] != len(manifest.read_bytes().splitlines()):
            raise ValueError("Runtime file count differs from the manifest")
        cases = {"paraguay": 1, "dst": 2, "pycon-us-2025-tutorials": 0, "chile": 1, "pycon-us-2025-tutorials-csv": 0}
        cases.update({"vancouver-control": 0, "vancouver-conflict": 1, "vancouver-fixed": 0})
        for fixture, code in cases.items():
            before, after = ("chile-2025a", "chile-2025b") if fixture == "chile" else ("2024b", "2025a")
            if fixture.startswith("vancouver-"):
                before, after = "2026a", "2026b"
            workload = f"examples/{fixture}.json"
            options = []
            if fixture.endswith("-csv"):
                workload = f"examples/{fixture.removesuffix('-csv')}.csv"
                options = ["--input-format", "csv"]
            process = subprocess.run([
                node, "dist/tzschedule.js", "check",
                "--old", f"examples/tzdb/{before}", "--new", f"examples/tzdb/{after}",
                "--workload", workload, "--format", "json", *options,
            ], cwd=scratch, capture_output=True, timeout=30)
            actual = json.loads(process.stdout)
            expected = json.loads((report_dir / f"{fixture}.json").read_bytes())
            if process.returncode != code or process.stderr or actual != expected:
                raise RuntimeError(f"archived {fixture} CLI result did not match the verified result")
            outcomes[fixture] = code
    return outcomes


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon")
    parser.add_argument("--node", default="node")
    parser.add_argument("--frozen", action="store_true")
    args = parser.parse_args()
    moon = moon_path(args.moon)
    env = tool_environment(moon)
    base = ROOT / "verification"
    version = version_from_project()
    archive_reports = base / "releases" / ("v" + version)
    frozen = ["--frozen"] if args.frozen else []
    run([str(moon), "fmt", "--check"], env=env)
    run([str(moon), "info", "--target", "js", *frozen], env=env)
    run([str(moon), "test", "--target", "js", *frozen], env=env)
    run([sys.executable, "scripts/build.py", "--moon", str(moon), *frozen])
    with tempfile.TemporaryDirectory(prefix="tzschedule-results-") as scratch:
        results = Path(scratch)
        run([sys.executable, "scripts/verify.py", "--node", args.node, "--report-dir", scratch])
        from consumer_check import check
        check(moon, candidate=True, reports=results)
        from portability import check_portability
        portability = check_portability(args.node)
        from calendar_app import compile_app, self_test
        with tempfile.TemporaryDirectory(prefix="calendar-release-") as temp:
            folder = Path(temp)
            app = compile_app(folder, True, moon)
            self_test(app,folder)
        with tempfile.TemporaryDirectory(prefix="calendar-cli-") as temp:
            self_test(DIST/"calendar.js", Path(temp))
        delivery = package(results, args.node)
        delivery["portability"] = portability
        delivery["extracted_bundle_exit_codes"] = replay_bundle(
            DIST / delivery["runtime"]["file"], results, args.node
        )
        compiler = subprocess.check_output([str(moon.parent / ("moonc.exe" if moon.suffix == ".exe" else "moonc")), "-v"], env=env, text=True).strip()
        delivery["compiler"] = compiler
        archive_reports.mkdir(parents=True, exist_ok=True)
        for item in results.glob("*.json"):
            shutil.copyfile(item, archive_reports / item.name)
            shutil.copyfile(item, base / item.name)
        (archive_reports / "delivery.json").write_text(
            json.dumps(delivery, indent=2) + "\n", encoding="utf-8", newline="\n"
        )
    print(f"Verified local v{version} delivery")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
