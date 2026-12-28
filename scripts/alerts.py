"""Build the stand-alone notice review app and test its public decisions."""
from pathlib import Path
import argparse
import json
import tempfile
from calendar_app import APP, SNAP, compile_app, digest, export, invoke, moon_path, version

VIEWER = "America/Vancouver"


def verify(cli, root):
    # The published UTC start is the only source-derived field in this example.
    base = (APP / "weekly/original.ics").read_text("utf8")
    fixed = base[:base.index("BEGIN:VEVENT")] + base[base.rindex("BEGIN:VEVENT"):]
    fixed = fixed.replace("20261109T233000Z", "20261101T200000Z")
    logs = {}
    for key, code, action, notices, pairs, errors in [
        ("winter", 0, "KEEP", 0, 0, 0),
        ("notice", 0, "REVIEW_NOTICE", 1, 0, 0),
        ("original", 1, "RESCHEDULE", 1, 1, 0),
        ("moved", 0, "REVIEW_NOTICE", 1, 0, 0),
        ("cancelled", 0, "REVIEW_NOTICE", 1, 0, 0),
        ("unmatched", 2, "REVIEW_INPUT", 1, 1, 1),
        ("unmapped", 2, "REVIEW_INPUT", 0, 0, 1),
    ]:
        path = APP / "weekly" / (key + ".ics")
        if key in ("winter", "notice", "unmapped"):
            path = root / (key + ".ics")
            content = fixed
            if key == "winter":
                content = content.replace("20261101", "20240115")
            if key == "unmapped":
                content = content.replace("LOCATION:Lab", "LOCATION:Unknown")
            path.write_bytes(content.replace("\n", "\r\n").encode())
        def run(zone):
            return invoke(cli, path, APP/"rooms.json", SNAP/"2026a", SNAP/"2026b", zone)
        row = run(VIEWER)
        if (row["version"] != version() or row["exit_code"] != code or row["action"] != action
                or len(row["notices"]) != notices or len(row["overlaps"]) != pairs or len(row["issues"]) != errors):
            raise ValueError((key, row))
        if pairs and (row["overlaps"][0]["seconds"] != 900 or "fixed" not in row["affected"]):
            raise ValueError(("missing confirmed pair",row))
        if key == "notice":
            start = row["notices"][0]["start"]
            if (row["affected"] or start["before"]["wall_time"] != "2026-11-01T12:00:00"
                    or start["after"]["wall_time"] != "2026-11-01T13:00:00" or start["delta_seconds"] != 3600):
                raise ValueError("wrong display review")
            if run("Missing/Zone")["complete"]:
                raise ValueError("missing zone must fail")
        if key in ("moved", "cancelled"):
            state = "replaced" if key == "moved" else "cancelled"
            if row["exceptions"] != [dict(id="meeting#20261109T160000", state=state)]:
                raise ValueError("lost exception identity")
        if key == "unmatched" and "unmatched exception" not in row["issues"][0]["reason"]:
            raise ValueError("missing exception diagnosis")
        logs[key] = row
    return dict(version=version(), cases={k:r["action"] for k,r in logs.items()}, result_sha256=digest(logs))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidate", action="store_true")
    parser.add_argument("--export", type=Path, help="write a stand-alone MoonBit project to a new directory")
    parser.add_argument("--build", type=Path, help="save the tested JS application in a new file")
    args = parser.parse_args()
    if args.export:
        export(args.export, notify=True)
        return
    with tempfile.TemporaryDirectory(prefix="tz-notify-") as tmp:
        root = Path(tmp)
        cli = compile_app(root, args.candidate, moon_path(None), notify=True)
        report = verify(cli, root)
        if args.build:
            with args.build.open("xb") as f:
                f.write(cli.read_bytes())
        print(json.dumps(report, sort_keys=True))


if __name__ == "__main__":
    main()
