"""Compare the two GitHub ZIP files to the corresponding Mooncakes download."""
import argparse
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import re
from zipfile import ZipFile


def digest(data):
    return sha256(data).hexdigest()


def require(ok, message):
    if not ok:
        raise ValueError(message)


def unpack(data, manifest):
    # All three official packages are small. Do not extract untrusted paths.
    with ZipFile(BytesIO(data)) as z:
        names = z.namelist()
        require(len(names) == len(set(names)), "Duplicate file name")
        require(sum(i.file_size for i in z.infolist()) <= 32 << 20, "Unexpected archive size")
        files = {name: z.read(name) for name in names}
    if manifest:
        expected = "".join(f"{digest(body)}  {name}\n" for name, body in sorted(files.items())
                           if name != "SHA256SUMS.txt")
        require(files.pop("SHA256SUMS.txt", None) == expected.encode(), "Invalid SHA256SUMS.txt")
    return files


def audit(runtime, source, moon):
    run = unpack(runtime, True)
    src = unpack(source, True)
    module = unpack(moon, False)
    version = json.loads(run["verification/acceptance.json"])["tool_version"]
    require(re.fullmatch(r"0\.0\.[1-9][0-9]*", version), "Unexpected version")
    prefix = f"verification/releases/v{version}/"
    receipt = json.loads(module[prefix + "delivery.json"])
    require(receipt["tool_version"] == version, "Wrong version in delivery.json")
    require(receipt["runtime"]["sha256"] == digest(runtime), "Runtime digest mismatch")
    require(receipt["source"]["sha256"] == digest(source), "Source digest mismatch")
    require(receipt["cli_sha256"] == digest(run["dist/tzschedule.js"]), "CLI digest mismatch")
    require(f'version = "{version}"' in src["moon.mod"].decode().splitlines(),
            "Wrong library version")
    require('name = "HhWw96/tzschedulecheck"' in src["moon.mod"].decode().splitlines(),
            "Wrong library name")
    # The registry skips hidden repository configuration. The release directory
    # adds copies of the reviewed reports and the archive checksums.
    expected = {k: v for k, v in src.items() if not k.startswith(".")}
    for key, value in src.items():
        if key.startswith("verification/"):
            expected[prefix + key.removeprefix("verification/")] = value
    expected[prefix + "delivery.json"] = module[prefix + "delivery.json"]
    require(set(expected) == set(module), "Unexpected or missing module file")
    for key, data in expected.items():
        require(data == module[key], "Module differs: " + key)
    common = run.keys() & src.keys()
    generated = {"dist/tzschedule.js", "dist/review.html"}
    if int(version.split(".")[-1]) >= 20:
        generated.add("dist/calendar.js")
        require(receipt["calendar_sha256"] == digest(run["dist/calendar.js"]), "Calendar digest mismatch")
    if int(version.split(".")[-1]) >= 23:
        generated.add("dist/index.html")
        require(receipt["site_sha256"] == digest(run["dist/index.html"]), "Browser demo digest mismatch")
    require(run.keys() - common == generated,
            "Unmatched runtime file")
    require({"LICENSE", "THIRD_PARTY.md", "README.md", "verification/acceptance.json"} <= common,
            "Missing attribution or acceptance report")
    for key in common:
        require(run[key] == src[key], "Runtime differs: " + key)
    return dict(version=version, shared_files=len(common), moon_files=len(module),
                runtime_sha256=digest(runtime), source_sha256=digest(source),
                moon_sha256=digest(moon))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("runtime", "source", "mooncakes"):
        parser.add_argument(arg, type=Path)
    args = parser.parse_args()
    result = audit(*(p.read_bytes() for p in (args.runtime, args.source, args.mooncakes)))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
