"""Compare FOSDEM 2026 iCalendar via MoonBit against independent Pentabarf XML fields."""
import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path
import re
import tempfile
from urllib.request import Request, urlopen
import xml.etree.ElementTree as ET

from build import ROOT, moon_path

DATA = ROOT/"scripts/calendar/fosdem"
BASE = "https://archive.fosdem.org/2026/schedule/"
URLS = {k: BASE+v for k,v in (("ical","ical"), ("xml","xml"), ("rooms","rooms/"))}
ZONE = "Europe/Brussels"
UTC = timezone.utc


def require(value, detail):
    if not value:
        raise ValueError(detail)


def iso(dt):
    return dt.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def reference(raw):
    if b"<!ENTITY" in raw or b"<!DOCTYPE" in raw:
        raise ValueError("unexpected XML declaration")
    doc = ET.fromstring(raw)
    require(doc.findtext("conference/time_zone_name") == ZONE, "unknown zone")
    rows = {}
    for day in doc.findall("day"):
        for loc in day.findall("room"):
            for ev in loc.findall("event"):
                uid = ev.attrib["id"]+"@fosdem-2026@fosdem.org"
                require(uid not in rows, ("duplicate XML", uid))
                dt = datetime.fromisoformat(ev.findtext("date"))
                require(dt.utcoffset() == timedelta(hours=1) and
                        dt.date().isoformat() == day.attrib["date"] and
                        dt.strftime("%H:%M") == ev.findtext("start"), ("XML time", uid))
                h,m = map(int,ev.findtext("duration").split(":"))
                end = dt + timedelta(hours=h,minutes=m)
                room = loc.attrib["name"]
                require(room == ev.findtext("room") and dt < end, ("XML room/duration", uid))
                rows[uid] = dict(location=room, zone=ZONE,
                                 start=dt.replace(tzinfo=None).isoformat(),
                                 end=end.replace(tzinfo=None).isoformat(),
                                 utc_start=iso(dt), utc_end=iso(end))
    require(len(rows) == len(doc.findall(".//event")) == 1079, "XML count changed")
    return rows


def reduce_ics(raw):
    # Keep identifiers and scheduling fields. Never copy attendee or abstract data.
    text = re.sub(r"\r?\n[ \t]", "", raw.decode("utf8"))
    keep = {"BEGIN","END","VERSION","PRODID","CALSCALE","METHOD","X-WR-TIMEZONE","UID",
            "TZID","DTSTART","DTEND","STATUS","LOCATION","DURATION","TRANSP","EXDATE",
            "RECURRENCE-ID","RRULE","RDATE","EXRULE"}
    return ("\n".join(line for line in text.splitlines()
                      if re.split(r"[;:]",line,1)[0].upper() in keep)+"\n").encode()


def diff(expected, observed):
    issues = {}
    for uid in sorted(expected.keys() | observed.keys()):
        if uid not in observed:
            issues[uid] = ["missing"]
        elif uid not in expected:
            issues[uid] = ["unexpected"]
        else:
            fields = [k for k,v in expected[uid].items() if observed[uid].get(k) != v]
            if fields:
                issues[uid] = fields
    return issues


def compare(result, expected, room_ids):
    require(result.get("complete") and not result.get("issues") and result["scope"] == "schedule_only",
            ("incomplete calendar", result.get("error"), str(result.get("issues"))[:300]))
    ids = [r["uid"] for r in result["audit"] if r["state"] == "included"]
    require(len(result["audit"]) == len(ids) == len(set(ids)) == result["included"], "unaccounted VEVENT")
    reverse = {v:k for k,v in room_ids.items()}
    observed = {}
    for ev in result["report"]["events"]:
        uid = ev["event_id"]
        require(uid not in observed and ev["old"]["interval"] == ev["new"]["interval"], ("duplicate or UTC shift", uid))
        utc = ev["old"]["interval"]
        observed[uid] = dict(location=reverse[ev["resource_id"]], zone=ev["tzid"],
                             start=ev["input_start"], end=ev["input_end"],
                             utc_start=utc["start_utc"], utc_end=utc["end_utc"])
    require(set(ids) == observed.keys(), "audit / report mismatch")
    differences = diff(expected, observed)
    require(not differences, differences)
    uid = sorted(expected)[0]
    sample = observed[uid]
    controls = {}
    for kind, change in [("missing", None), ("location", {"location":"wrong"}),
                         ("utc_start", {"utc_start":iso(datetime.fromisoformat(sample["utc_start"].replace("Z","+00:00"))+timedelta(hours=1))})]:
        altered = dict(observed)
        if change is None:
            del altered[uid]
        else:
            altered[uid] = {**sample, **change}
        require(diff(expected, altered) == {uid:[kind]}, ("missed mutation", kind))
        controls[kind] = uid
    from calendar_app import digest
    return dict(included=len(ids), locations=len(reverse), unmatched=0, controls=controls,
                checked_sha256=digest(observed), scope="schedule_only")


def verify(cli, tmp, live=False, output=None):
    from calendar_app import invoke, SNAP
    evidence = json.loads((DATA/"sources.json").read_bytes())
    calendar = DATA/"schedule.ics"
    expected = json.loads((DATA/"reference.json").read_bytes())
    if live:
        raw = {}
        for key,url in URLS.items():
            with urlopen(Request(url, headers={"User-Agent":"TzScheduleCheck calendar verification"}),timeout=55) as r:
                data = r.read(12000001)
            require(len(data) <= 12000000, ("oversize",key))
            require(hashlib.sha256(data).hexdigest() == evidence[key]["sha256"], ("source changed",url))
            raw[key] = data
        require(b"CET (UTC+1)" in raw["rooms"], "CET reference changed")
        require(reference(raw["xml"]) == expected, "XML snapshot changed")
        require(reduce_ics(raw["ical"]) == calendar.read_bytes(), "calendar projection changed")
        calendar = tmp/"full.ics"
        calendar.write_bytes(raw["ical"])
    labels = sorted(set(x["location"] for x in expected.values()))
    require(len(labels) == 37 and len(expected) == 1079, "fixture count changed")
    rooms = {loc:f"site-{i}" for i,loc in enumerate(labels)}
    mapping = tmp/"sites.json"
    mapping.write_bytes(json.dumps(rooms).encode())
    r = invoke(cli,calendar,mapping,SNAP/"brussels-2026a",SNAP/"brussels-2026b","--fosdem-2026")
    summary = compare(r,expected,rooms)
    require(summary["checked_sha256"] == evidence["normalized_sha256"], "fixture fields changed")
    if output:
        with output.open("x",encoding="utf8") as dest:
            json.dump(dict(rooms=rooms, result=r),dest,ensure_ascii=False,indent=2)
    return summary


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--live",action="store_true")
    ap.add_argument("--candidate",action="store_true")
    ap.add_argument("--output", type=Path)
    args = ap.parse_args()
    from calendar_app import compile_app
    with tempfile.TemporaryDirectory() as td:
        tmp = Path(td)
        print(json.dumps(verify(compile_app(tmp,args.candidate,moon_path(None)),tmp,args.live,args.output),indent=2))
