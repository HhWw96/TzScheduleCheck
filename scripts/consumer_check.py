"""Install the released library in an empty project and compare typed results to the CLI.
--candidate tests the source tree via a private scratch workspace before publication.
"""
from pathlib import Path
import os, sys, argparse, tempfile, shutil, subprocess, json
from build import moon_path, tool_environment, ROOT

MODULE = "HhWw96/tzschedulecheck"

def validate(result, expected):
    if not expected.get("summary"):
        raise ValueError("CLI did not complete input validation")
    pairs = [dict(resource=c["resource_id"], left=c["event_ids"][0], right=c["event_ids"][1],
                  start=c["new_overlap"]["start_utc"], end=c["new_overlap"]["end_utc"],
                  seconds=c["new_overlap"]["duration_seconds"]) for c in expected["new_conflicts"]]
    issues = [dict(event=e["event_id"], side=side, reason=e[side]["problem"]["code"])
              for e in expected["events"] for side in ("old","new") if e[side]["problem"]]
    code = expected["exit_code"]
    want = dict(affected=expected['affected_events'], name=result["name"], version=expected["tool_version"], pairs=pairs, issues=issues,
                exit=code, decision=["CONTINUE","RESCHEDULE","REVIEW"][code],
                changed=expected["summary"]["changed_events"], truncated=expected["summary"]["truncated"])
    if result != want:
        raise RuntimeError(f"Library/CLI disagreement: {result!r}, expected {want!r}")

def check(moon, candidate=False, reports=ROOT/"verification"):
    version = json.loads((reports/"acceptance.json").read_bytes())["tool_version"]
    env = tool_environment(moon)
    env["TZ_EXAMPLES"] = str(ROOT/"examples")
    with tempfile.TemporaryDirectory(prefix="tz-consumer-") as tmp:
        root = Path(tmp)
        app = root/"consumer"
        app.mkdir()
        def run(*args, cwd=app):
            return subprocess.run([moon,*args],env=env, cwd=cwd, check=True,
                                  stdout=subprocess.PIPE, timeout=150).stdout
        dependency = MODULE+"@"+version
        manifest = 'name = "local/verify_schedule"\nversion = "0.1.0"\npreferred_target = "js"\n'
        if candidate:
            lib = root/"candidate"
            lib.mkdir()
            for pattern in ["*.mbt", "moon.mod", "moon.pkg"]:
                for src in ROOT.glob(pattern):
                    shutil.copyfile(src,lib/src.name)
        manifest += 'import {\n  "justinwongcn/moon-ical@0.6.0",\n'
        if candidate:
            manifest += '  "'+dependency+'",\n'
        manifest += '}\n'
        (app/"moon.mod").write_text(manifest, encoding="utf8")
        (app/"moon.pkg").write_text('import {\n  "'+MODULE+'" @check,\n  "justinwongcn/moon-ical" @ical,\n  "moonbitlang/core/json",\n}\n\npkgtype(kind: "executable")\n', encoding="utf8")
        shutil.copyfile(ROOT/"scripts/consumer.mbt.in",app/"main.mbt")
        if candidate:
            run("work","init","candidate","consumer",cwd=root)
        else:
            run("add","--no-update",dependency)
            if dependency not in (app/"moon.mod").read_text(encoding="utf8"):
                raise RuntimeError("Registry index missing requested version. Run moon update.")
        output = run("run",".","--target","js")
        results = [json.loads(line) for line in output.splitlines() if line.strip()]
        expected = {"paraguay.json","chile.json","dst.json","pycon-us-2025-tutorials.json",
                    "pycon-us-2025-tutorials.csv","vancouver-control.json",
                    "vancouver-conflict.json","vancouver-fixed.json"}
        if {item["name"] for item in results} != expected or len(results) != len(expected):
            raise RuntimeError("Consumer fixture set differs")
        for row in results:
            name = row["name"].replace(".csv","-csv.json")
            validate(row,json.loads((reports/name).read_bytes()))
            print(row["name"],row["decision"],len(row["pairs"]),"new",len(row["issues"]),"issues")
        print("Verified",dependency,"workspace" if candidate else "registry","8/8")

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidate",action="store_true")
    parser.add_argument("--moon")
    args=parser.parse_args()
    check(moon_path(args.moon),args.candidate)
