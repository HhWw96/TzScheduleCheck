"""Build a stand-alone MoonBit application. Uses the registry unless --candidate is explicit."""
from pathlib import Path
from build import ROOT, moon_path, tool_environment
import argparse, json, tempfile, shutil, subprocess, re, hashlib

APP = ROOT/"scripts/calendar"
SNAP = ROOT/"examples/tzdb"
LIB = "HhWw96/tzschedulecheck"
NAME = "local/tz_calendar"


def version():
    if (ROOT/"moon.mod").is_file():
        return re.search(r'^version = "(.*?)"', (ROOT/"moon.mod").read_text("utf8"), re.M)[1]
    return json.loads((ROOT/"verification/acceptance.json").read_bytes())["tool_version"]


def export(app, notify=False):
    app.mkdir()
    name = "local/tz_notify" if notify else NAME
    (app/"moon.mod").write_text(f'''name = "{name}"
version = "0.1.0"
preferred_target = "js"
import {{
  "{LIB}@{version()}",
}}
''', encoding="utf8", newline="\n")
    folder = ROOT/"cmd"/("notify" if notify else "calendar")
    for filename in ["moon.pkg", "main.mbt"] + (["notify_wbtest.mbt"] if notify else []):
        shutil.copyfile(folder/filename, app/filename)


def compile_app(root, candidate, moon, notify=False):
    sub = "notify" if notify else "calendar"
    app = root/sub
    name = "local/tz_notify" if notify else NAME
    if notify and not candidate:
        # Start with an empty module. Add exactly the released registry dependency.
        app.mkdir()
        (app/"moon.mod").write_text(f'name = "{name}"\nversion = "0.1.0"\npreferred_target = "js"\n', encoding="utf8")
    else:
        export(app, notify)
    env = tool_environment(moon)
    def run(*args, cwd=app):
        p = subprocess.run([moon, *args], env=env, cwd=cwd, stdout=subprocess.PIPE, timeout=150)
        if p.returncode:
            raise RuntimeError(p.stdout.decode("utf8", "replace"))
        return p.stdout
    if candidate:
        lib = root/"candidate"
        lib.mkdir()
        for pattern in ["*.mbt", "moon.mod", "moon.pkg"]:
            for src in ROOT.glob(pattern):
                shutil.copyfile(src, lib/src.name)
        shutil.copytree(ROOT/"calendar", lib/"calendar")
        run("work", "init", "candidate", sub, cwd=root)
    elif notify:
        dependency = LIB + "@" + version()
        run("add", "--no-update", dependency)
        manifest = (app/"moon.mod").read_text("utf8")
        if dependency not in manifest or "path =" in manifest or (root/"moon.work").exists():
            raise ValueError("expected exact public package")
        folder = ROOT/"cmd/notify"
        for filename in ("moon.pkg", "main.mbt", "notify_wbtest.mbt"):
            shutil.copyfile(folder/filename, app/filename)
    if notify:
        run("check", ".", "--target", "js", "--deny-warn")
        run("test", ".", "--target", "js")
    raw = run("build", ".", "--target", "js", "--release", "--deny-warn", "--output-json")
    items = [json.loads(s) for s in raw.splitlines() if s.startswith(b"{")]
    artifact, = [Path(o["path"]) for o in items if o.get("$message_type") == "artifact" and o.get("package") == name]
    if artifact.suffix != ".js" or not artifact.is_file():
        raise ValueError(sub + ".js missing")
    return artifact


def invoke(cli, path, rooms=APP/"rooms.json", old=SNAP/"2026a", new=SNAP/"2026b", *extra):
    p = subprocess.run(["node", cli, path, rooms, old, new, *extra], capture_output=True, timeout=90)
    if p.returncode not in (0,1,2) or not p.stdout:
        raise RuntimeError(p.stderr.decode("utf8", "replace")[:500])
    row = json.loads(p.stdout)
    if row["exit_code"] != p.returncode or row["complete"] != (p.returncode != 2):
        raise ValueError(row)
    if "version" in row and row["version"] != version():
        raise RuntimeError("wrong public library version")
    return row


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def self_test(cli, root, replay_dir=None):
    original = (APP/"demo.ics").read_text("utf8")
    cases = {
        "overlap": (original, 1),
        "adjacent": (original.replace("T233000Z", "T224500Z"), 0),
        "zone": (original.replace(";TZID=America/Vancouver", ""), 2),
        "room": (original.replace("LOCATION:Lab", "LOCATION:Unknown", 1), 2),
        "unsupported": (original.replace("UID:fixed", "UID:fixed\nRDATE:20261110T233000Z"), 2),
        "duplicate": (original.replace("UID:fixed", "UID:meeting"), 2),
        "unknown_in_batch": (original.replace("END:VCALENDAR",
            "BEGIN:VEVENT\nUID:bad-zone\nLOCATION:Lab\nDTSTART;TZID=Etc/Unknown:20261109T223000\nDURATION:PT1H\nEND:VEVENT\nEND:VCALENDAR"), 2),
        "partial": (original.replace("END:VCALENDAR", "BEGIN:VEVENT\nUID:incomplete\nEND:VEVENT\nEND:VCALENDAR"), 2),
    }
    results = {}
    path = root/"probe.ics"
    for key, (ics, code) in cases.items():
        path.write_bytes(ics.replace("\n", "\r\n").encode())
        r = invoke(cli, path)
        if r["exit_code"] != code or not r.get("audit") or (code == 2 and not r["issues"]):
            raise ValueError((key, str(r)[:800]))
        if key in ("overlap", "partial", "unknown_in_batch"):
            pair, = r["report"]["new_conflicts"]
            if pair["new_overlap"]["duration_seconds"] != 900:
                raise ValueError(pair)
        results[key] = r
    proof = {"version": version(), "cases": {k:v["exit_code"] for k,v in results.items()},
             "result_sha256": digest(results)}
    import fosdem
    proof["fosdem"] = fosdem.verify(cli,root)
    import w3c, weekly_cases
    proof["w3c"] = w3c.verify(cli,root)
    generated = root/"replays"
    generated.mkdir()
    proof["weekly"] = weekly_cases.verify(cli,root,generated)
    (generated/"checks.json").write_bytes((json.dumps(proof,indent=2,sort_keys=True)+"\n").encode())
    if replay_dir:
        shutil.copytree(generated,replay_dir)
    else:
        saved = APP/"replays"
        actual = {f.name:f.read_bytes() for f in generated.iterdir()}
        known = {f.name:f.read_bytes() for f in saved.iterdir() if f.is_file()}
        if actual != known:
            raise ValueError("published replay differs from the current calendar application")
    return proof


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidate", action="store_true", help="use local library sources before publication")
    parser.add_argument("--moon")
    parser.add_argument("--build", type=Path, help="output file for node")
    parser.add_argument("--export", type=Path, help="create a new standalone MoonBit project")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--replay-output",type=Path,help="write newly verified reports to a new directory")
    args = parser.parse_args()
    if args.replay_output and not args.self_test:
        parser.error("--replay-output requires --self-test")
    if not (args.export or args.build or args.self_test):
        parser.error("select --export, --build or --self-test")
    if args.export:
        export(args.export)
    if args.build or args.self_test:
        with tempfile.TemporaryDirectory(prefix="tz-calendar-") as tmp:
            root = Path(tmp)
            cli = compile_app(root, args.candidate, moon_path(args.moon))
            if args.build:
                with args.build.open("xb") as dest:
                    dest.write(cli.read_bytes())
            if args.self_test:
                print(json.dumps(self_test(cli, root, args.replay_output), sort_keys=True))


if __name__ == "__main__":
    main()
