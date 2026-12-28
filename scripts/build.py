"""Compile the MoonBit JS executable and materialize the local CLI."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]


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
    env["TZ_MOON"] = str(moon)
    command = ["node", "scripts/build.mjs", "--binaries"]
    if args.frozen:
        command.append("--frozen")
    return subprocess.run(command, cwd=ROOT, env=env).returncode


if __name__ == "__main__":
    raise SystemExit(main())
