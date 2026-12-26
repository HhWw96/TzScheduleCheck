"""Bootstrap a private, checksum-checked MoonBit SDK in a temporary directory."""
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
from tarfile import open as open_tar
import tempfile
import time
from urllib.request import urlopen
from zipfile import ZipFile

from build import ROOT


def fetch(url, path, checksum):
    cache = os.environ.get("TZ_CI_DOWNLOADS")
    cached = Path(cache) / path.name if cache else None
    for trial in range(3):
        try:
            if cached and cached.is_file():
                payload = cached.read_bytes()
            else:
                with urlopen(url, timeout=90) as download:
                    payload = download.read()
            break
        except OSError:
            if trial == 2:
                raise
            time.sleep(3 * (trial + 1))
    if hashlib.sha256(payload).hexdigest() != checksum:
        raise ValueError(f"Unexpected archive: {url}. Check toolchain.json before updating.")
    path.write_bytes(payload)
    return path


def install(home, lock):
    windows = platform.system() == "Windows"
    archive = "moonbit-windows-x86_64.zip" if windows else "moonbit-linux-x86_64.tar.gz"
    pins = lock if windows else lock["linux"]
    sdk = fetch(pins["binary_url"], home / archive, pins["archive_sha256"])
    if windows:
        with ZipFile(sdk) as z:
            z.extractall(home)
    else:
        with open_tar(sdk) as tar:
            tar.extractall(home, filter="data")
        for tool in (home / "bin").rglob("*"):
            if tool.is_file():
                tool.chmod(0o755)
    compiler = home / "bin" / ("moonc.exe" if windows else "moonc")
    if hashlib.sha256(compiler.read_bytes()).hexdigest() != pins["moonc_sha256"]:
        raise ValueError("Compiler does not match the selected platform")
    core = fetch(lock["core_url"], home / "core-latest.zip", lock["core_sha256"])
    with ZipFile(core) as z:
        z.extractall(home / "lib")

    # Populate only the pinned registry entries used by this checkout.
    for item in lock["dependencies"]:
        module, version = item["name"], item["version"]
        index = home / "registry/index/user" / (module + ".index")
        index.parent.mkdir(parents=True, exist_ok=True)
        with index.open("ab") as stream:
            stream.write((json.dumps(item) + "\n").encode())
        target = home / "registry/cache" / module / (version + ".zip")
        target.parent.mkdir(parents=True, exist_ok=True)
        fetch("https://download.mooncakes.io/user/" + module + "/" + target.name,
              target, item["checksum"])


def main():
    lock = json.loads((ROOT / "toolchain.json").read_bytes())
    with tempfile.TemporaryDirectory(prefix="tz-moon-") as tmp:
        home = Path(tmp)
        install(home, lock)
        env = dict(os.environ, MOON_HOME=tmp, PYTHONUTF8="1",
                   PATH=str(home / "bin") + os.pathsep + os.environ["PATH"])
        env.pop("MOON_WORK", None)
        moon = home / "bin" / ("moon.exe" if os.name == "nt" else "moon")
        subprocess.run([moon, "bundle", "--warn-list", "-a", "--target", "js"],
                       cwd=home / "lib/core", env=env, check=True)
        subprocess.run([sys.executable, "scripts/ci.py"], cwd=ROOT, env=env, check=True)


if __name__ == "__main__":
    main()
