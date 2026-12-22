"""Create a pinned TZif directory from a local zoneinfo tree or a tzdata wheel."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import zipfile

MAX_ZONE_BYTES = 128 * 1024
MAX_WHEEL_BYTES = 16 * 1024 * 1024
ZONE = re.compile(r"[A-Za-z0-9][A-Za-z0-9_+-]*(?:/[A-Za-z0-9][A-Za-z0-9_+-]*)*")


def read_bounded(path: Path, limit: int) -> bytes:
    if not path.is_file():
        raise ValueError(f"not a regular file: {path}")
    with path.open("rb") as file:
        data = file.read(limit + 1)
    if len(data) > limit:
        raise ValueError(f"file exceeds {limit} bytes: {path}")
    return data


def check_release(version_line: bytes, release: str) -> None:
    if version_line.strip() != f"# version {release}".encode("ascii"):
        raise ValueError(f"source version line {version_line!r} does not identify {release}")


def from_wheel(wheel: Path, expected: str, release: str, zones: list[str]) -> dict[str, bytes]:
    data = read_bounded(wheel, MAX_WHEEL_BYTES)
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("wheel SHA-256 does not match")
    from io import BytesIO

    with zipfile.ZipFile(BytesIO(data)) as archive:
        with archive.open("tzdata/zoneinfo/tzdata.zi") as version_file:
            check_release(version_file.readline(64), release)
        selected = {}
        for zone in zones:
            with archive.open(f"tzdata/zoneinfo/{zone}") as file:
                selected[zone] = file.read(MAX_ZONE_BYTES + 1)
        return selected


def from_zoneinfo(directory: Path, release: str, zones: list[str]) -> dict[str, bytes]:
    directory = directory.resolve(strict=True)
    version_file = directory / "tzdata.zi"
    if version_file.is_file():
        with version_file.open("rb") as file:
            check_release(file.readline(64), release)
    selected = {}
    for zone in zones:
        source = (directory / zone).resolve(strict=True)
        if not source.is_relative_to(directory):
            raise ValueError(f"zone points outside the selected tree: {zone}")
        selected[zone] = read_bounded(source, MAX_ZONE_BYTES)
    return selected


def write_snapshot(out: Path, release: str, selected: dict[str, bytes]) -> None:
    hashes = {}
    for zone, data in selected.items():
        if not 44 <= len(data) <= MAX_ZONE_BYTES or data[:5] not in (b"TZif2", b"TZif3"):
            raise ValueError(f"expected a bounded TZif v2/v3 file: {zone}")
        hashes[zone] = hashlib.sha256(data).hexdigest()
    # Write the manifest last. An interrupted export cannot appear complete.
    out.mkdir(parents=True, exist_ok=False)
    for zone, data in selected.items():
        path = out / "zones" / zone
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    manifest = {"schema_version": 1, "release": release, "zones": hashes}
    with (out / "manifest.json").open("x", encoding="utf-8", newline="\n") as manifest_file:
        manifest_file.write(json.dumps(manifest, indent=2) + "\n")


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    src = p.add_mutually_exclusive_group(required=True)
    src.add_argument("--zoneinfo", type=Path)
    src.add_argument("--wheel", type=Path)
    p.add_argument("--wheel-sha256")
    p.add_argument("--release", required=True)
    p.add_argument("--zone", action="append", required=True)
    p.add_argument("--out", type=Path, required=True)
    args = p.parse_args()
    if not re.fullmatch(r"[0-9]{4}[a-z]", args.release):
        p.error("expected an IANA tag such as 2025a")
    zones = sorted(set(args.zone))
    if len(zones) > 2048 or any(len(zone) > 100 or not ZONE.fullmatch(zone) for zone in zones):
        p.error("provide at most 2048 safe TZIDs of at most 100 characters")
    if args.wheel and not re.fullmatch(r"[a-f0-9]{64}", args.wheel_sha256 or ""):
        p.error("--wheel requires the publisher's lowercase --wheel-sha256")
    if not args.wheel and args.wheel_sha256:
        p.error("--wheel-sha256 only applies to --wheel")
    try:
        if args.wheel:
            selected = from_wheel(args.wheel, args.wheel_sha256, args.release, zones)
        else:
            selected = from_zoneinfo(args.zoneinfo, args.release, zones)
        write_snapshot(args.out, args.release, selected)
    except (KeyError, OSError, ValueError, zipfile.BadZipFile) as exc:
        p.exit(2, f"snapshot export failed: {exc}\n")
    print(f"{args.release}: wrote {len(zones)} zones to {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
