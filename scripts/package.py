"""Build reproducible local runtime and source archives for one verified version."""
from __future__ import annotations

import argparse
import hashlib
import io
import json
from pathlib import Path
import re
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
SHARED = ("README.md", "USAGE.md", "REVIEW.md", "CHANGELOG.md", "LICENSE", "THIRD_PARTY.md", "toolchain.json")
RUNTIME = ("scripts/alerts.py", "scripts/test_display.py", "scripts/display_cases.json", "dist/index.html", "dist/calendar.js", "scripts/w3c.py", "scripts/weekly_cases.py", "scripts/fosdem.py", "scripts/calendar_app.py", "scripts/check_packages.py", "scripts/portability.py", "scripts/public_audit.py", "scripts/public-evidence.json", "scripts/review.mjs", "scripts/report.mjs", "scripts/timeline.html", "dist/review.html", "scripts/build.py", "scripts/consumer.mbt.in", "scripts/consumer_check.py", "dist/tzschedule.js", "scripts/prepare_snapshot.py", "scripts/import_pycon.py", "scripts/verify.py")


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def version_from_project() -> str:
    text = (ROOT / "moon.mod").read_text(encoding="utf-8")
    match = re.search(r'^version = "(0\.0\.[1-9][0-9]*)"$', text, re.MULTILINE)
    if match is None:
        raise ValueError("moon.mod must declare a 0.0.x version")
    return match.group(1)


def directory_inputs(directory: Path) -> dict[str, bytes]:
    return {
        p.relative_to(ROOT).as_posix(): p.read_bytes()
        for p in directory.rglob("*")
        if p.is_file() and "__pycache__" not in p.parts
    }


def write_zip(path: Path, data: dict[str, bytes]) -> dict:
    data = dict(data)
    data["SHA256SUMS.txt"] = "".join(
        f"{sha(value)}  {name}\n" for name, value in sorted(data.items())
    ).encode("utf-8")
    output = io.BytesIO()
    with ZipFile(output, "w", compression=ZIP_DEFLATED) as archive:
        for name, value in sorted(data.items()):
            entry = ZipInfo(name, date_time=(2026, 12, 2, 0, 0, 0))
            entry.compress_type = ZIP_DEFLATED
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, value, compress_type=ZIP_DEFLATED, compresslevel=9)
    payload = output.getvalue()
    with ZipFile(io.BytesIO(payload)) as archive:
        if sorted(archive.namelist()) != sorted(data) or any(
            sha(archive.read(name)) != sha(value) for name, value in data.items()
        ):
            raise ValueError("archive differs from its input")
    temporary = path.with_suffix(".zip.tmp")
    temporary.write_bytes(payload)
    temporary.replace(path)
    digest = sha(payload)
    (path.parent / (path.name + ".sha256")).write_text(
        f"{digest}  {path.name}\n", encoding="utf-8", newline="\n"
    )
    print(f"{path.name}: {len(data)} files, SHA-256 {digest}")
    return {"file": path.name, "sha256": digest, "files": len(data)}


def package(report_dir: Path, node: str = "node") -> dict:
    subprocess.run([node, "scripts/site.mjs"], cwd=ROOT, check=True)
    subprocess.run([node, "scripts/report.mjs", "--demo", "dist/review.html", str(report_dir.resolve())], cwd=ROOT, check=True)
    version = version_from_project()
    shared = {name: (ROOT / name).read_bytes() for name in SHARED}
    for directory in ("examples", "licenses"):
        shared.update(directory_inputs(ROOT / directory))
    reports = {
        "verification/" + p.name: p.read_bytes()
        for p in report_dir.glob("*.json")
        if p.name != "delivery.json"
    }
    evidence = json.loads(reports["verification/acceptance.json"])
    runtime = {name: (ROOT / name).read_bytes() for name in RUNTIME}
    runtime.update(directory_inputs(ROOT / "scripts/calendar"))
    runtime.update(directory_inputs(ROOT / "cmd/calendar"))
    runtime.update(directory_inputs(ROOT / "cmd/notify"))
    if evidence["tool_version"] != version or evidence["cli_sha256"] != sha(runtime["dist/tzschedule.js"]):
        raise ValueError("verification report does not match the built CLI and version")
    if evidence["fixtures"] != {
        name: sha(data) for name, data in shared.items() if name.startswith("examples/")
    }:
        raise ValueError("verification fixtures do not match the archive inputs")

    source = {
        name: (ROOT / name).read_bytes()
        for name in ("moon.mod", "moon.pkg", ".gitignore", ".gitattributes")
    }
    source.update({
        p.name: p.read_bytes()
        for p in ROOT.iterdir()
        if p.is_file() and p.suffix in (".mbt", ".mbti")
    })
    source.update(directory_inputs(ROOT / "cmd"))
    source.update(directory_inputs(ROOT / "calendar"))
    source.update(directory_inputs(ROOT / "scripts"))
    source.update(directory_inputs(ROOT / ".github"))
    return {
        "tool_version": version,
        "cli_sha256": evidence["cli_sha256"],
        "calendar_sha256": sha(runtime["dist/calendar.js"]),
        "site_sha256": sha(runtime["dist/index.html"]),
        "checks_passed": evidence["checks_passed"],
        "runtime": write_zip(DIST / f"TzScheduleCheck-{version}.zip", {**shared, **runtime, **reports}),
        "source": write_zip(DIST / f"TzScheduleCheck-{version}-source.zip", {**shared, **source, **reports}),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report-dir", type=Path, default=ROOT / "verification")
    package(parser.parse_args().report_dir)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
