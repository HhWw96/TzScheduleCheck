"""Compile the MoonBit JS executable and materialize the local CLI."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = "HhWw96/tzschedulecheck/cmd/tzschedule"


def tool_environment(executable: Path) -> dict[str, str]:
    env = os.environ.copy()
    env.pop("MOON_WORK", None)
    env["PATH"] = os.pathsep.join((str(executable.parent), env["PATH"]))
    home = executable.parent.parent
    if (home / "lib" / "core").is_dir():
        env["MOON_HOME"] = str(home)
    return env


def moon_path(value: str | None) -> Path:
    if value:
        path = Path(value)
        if path.is_file():
            return path.resolve()
        found = shutil.which(value)
    else:
        found = shutil.which("moon")
        if not found:
            exe = "moon.exe" if os.name == "nt" else "moon"
            tool = ROOT / ".work" / "moon-home" / "bin" / exe
            if tool.is_file():
                return tool
    if not found:
        raise SystemExit("MoonBit toolchain not found; install it or use --moon")
    return Path(found).resolve()


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--moon")
    p.add_argument("--frozen", action="store_true", help="use an already prepared dependency cache")
    args = p.parse_args()
    moon = moon_path(args.moon)
    env = tool_environment(moon)
    subprocess.run([str(moon), "version", "--all"], cwd=ROOT, env=env, check=True)
    command = [str(moon), "build", "cmd/tzschedule", "--target", "js", "--release", "--deny-warn", "--output-json"]
    if args.frozen:
        command.append("--frozen")
    build = subprocess.run(command, cwd=ROOT, env=env, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if build.stderr:
        print(build.stderr, end="")
    if build.returncode:
        print(build.stdout, end="")
        return build.returncode
    paths = []
    for line in build.stdout.splitlines():
        if not line.startswith("{"):
            continue
        item = json.loads(line)
        if item.get("$message_type") == "artifact" and item.get("package") == PACKAGE:
            paths.append(Path(item["path"]))
    if len(paths) != 1 or paths[0].suffix != ".js" or not paths[0].is_file():
        raise SystemExit("Moon did not identify a single executable JS artifact")
    out = ROOT / "dist" / "tzschedule.js"
    out.parent.mkdir(exist_ok=True)
    shutil.copyfile(paths[0], out)
    print(out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
