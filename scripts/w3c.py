"""Validate a bounded four-week reconstruction against W3C meeting pages."""
from datetime import datetime, timedelta, timezone
from pathlib import Path
import argparse
import time
import hashlib
import json
import re
import tempfile
from urllib.request import Request, urlopen
from build import ROOT, moon_path

DATA = ROOT/"scripts/calendar/w3c"
UID = "f7fc20fd-5d9e-4427-94cd-34268db72ca8"
DATES = ["20261021","20261028","20261104","20261111"]
SERIES = f"https://www.w3.org/events/meetings/{UID}/"
MAIL = "https://lists.w3.org/Archives/Public/www-style/2026"
URLS = {"mail0":MAIL+"Jul/0002.html","mail1":MAIL+"Oct/0007.html","mail2":MAIL+"Oct/0009.html",
        **{d[4:]:SERIES+d+"T120000/" for d in DATES}}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def from_notices(raw):
    series = raw["mail0"]
    require("Event Invitation:" in series and UID in series and
            "Weekly on Wednesday, starting from 4 December 2024, until 1 January 2029" in series and
            "12:00 -13:00 America/New_York" in series, "invite changed")
    base = datetime(2024,12,4,12)
    start = datetime(2026,10,21,12)
    require((start-base).days%7 == 0, "not on cadence")
    cancelled = []
    for name, label in [("mail1","28 October 2026"),("mail2","04 November 2026")]:
        text = raw[name]
        require("Event Canceled:" in text and label+", 12:00 -13:00 America/New_York" in text, name)
        target = re.search(re.escape(SERIES)+r"(\d{8}T120000)/",text)[1]
        require(target[:8] in DATES and target not in cancelled, target)
        cancelled.append(target)
    lines = ["BEGIN:VCALENDAR","VERSION:2.0","PRODID:-//TzScheduleCheck//Four-week projection//EN",
             "BEGIN:VEVENT","UID:"+UID,"DTSTART;TZID=America/New_York:"+start.strftime("%Y%m%dT%H%M%S"),
             "DURATION:PT1H","LOCATION:Online","RRULE:FREQ=WEEKLY;COUNT=4","END:VEVENT"]
    for rid in cancelled:
        lines.extend(["BEGIN:VEVENT","UID:"+UID,"RECURRENCE-ID;TZID=America/New_York:"+rid,
                      "STATUS:CANCELLED","END:VEVENT"])
    return "\n".join(lines+["END:VCALENDAR",""])


def from_details(raw):
    result = {}
    for d in DATES:
        page = raw[d[4:]]
        require(URLS[d[4:]] in page, d)
        fields = re.search(r'<span class="date-orig">(.*?)</span>',page,re.S)[1]
        begin, end = [datetime.fromisoformat(t) for t in re.findall(r'datetime="([^"]+)"',fields)]
        state = re.search(r'id="event--tag-status"[^>]*>\s*<span[^>]*>(Confirmed|Canceled)</span>',page)[1]
        rid = begin.strftime("%Y%m%dT%H%M%S")
        require(rid.startswith(d) and end-begin==timedelta(hours=1),d)
        def utc(dt):
            return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        result[rid] = dict(state="included" if state=="Confirmed" else "cancelled",
                           start=utc(begin),end=utc(end),offset_seconds=int(begin.utcoffset().total_seconds()))
    return result


def project(raw):
    decoded = {k:v.decode("utf8").replace("\\_", "_") for k,v in raw.items()}
    return from_notices(decoded), from_details(decoded)


def compare(report, expected):
    require(report.get("complete") and report["exit_code"] == 0, str(report)[:500])
    audit = {a["recurrence_id"]:a["state"] for a in report["audit"]}
    require(len(audit) == len(report["audit"]) == 4 and all(a["uid"]==UID for a in report["audit"]), "lost identity")
    events = {e["event_id"]:e for e in report["report"]["events"]}
    require(len(events)==len(report["report"]["events"]), "duplicate output")
    bad = []
    for rid, truth in expected.items():
        event = events.pop(UID+"#"+rid, None)
        active = truth["state"]=="included"
        if audit.get(rid)!=truth["state"] or (event is not None)!=active:
            bad.append(rid)
        elif active:
            for side in ("old","new"):
                span = event[side]["interval"]
                if (span["start_utc"], span["end_utc"], span["start_offset_seconds"]) != (
                        truth["start"], truth["end"], truth["offset_seconds"]):
                    bad.append(rid)
    require(not events, "unexpected occurrence")
    return bad


def verify(cli, root, live=False, output=None):
    from calendar_app import SNAP, invoke, digest
    evidence = json.loads((DATA/"sources.json").read_bytes())
    path = DATA/"four-weeks.ics"
    expected = json.loads((DATA/"reference.json").read_bytes())
    if live:
        raw = {}
        for key,url in URLS.items():
            for attempt in range(3):
                try:
                    with urlopen(Request(url,headers={"User-Agent":"TzScheduleCheck calendar verification"}),timeout=35) as r:
                        raw[key] = r.read(1000001)
                    break
                except OSError:
                    if attempt == 2:
                        raise
                    time.sleep(1 + attempt)
            require(len(raw[key])<=1000000,("response too large",url))
        series, truth = project(raw)
        require(series == path.read_text("utf8") and truth == expected, "W3C source fields changed")
        print(json.dumps({"current_sha256":{k:hashlib.sha256(v).hexdigest() for k,v in raw.items()}}))
    require(digest(expected) == evidence["fields_sha256"] and
            hashlib.sha256(path.read_bytes()).hexdigest()==evidence["input_sha256"], "fixture changed")
    def check(p):
        return invoke(cli,p, DATA/"mapping.json",SNAP/"2024b",SNAP/"2025a")
    r = check(path)
    require(not compare(r,expected), "wrong weekly status or UTC")
    probe = root/"missing-cancellation.ics"
    probe.write_bytes(re.sub(r"BEGIN:VEVENT\nUID:[^\n]+\nRECURRENCE-ID[^\n]+\nSTATUS:CANCELLED\nEND:VEVENT\n",
                             "",path.read_text("utf8"),count=1).encode())
    bad = compare(check(probe),expected)
    require(bad == ["20261028T120000"],("missing notice not detected",bad))
    if output:
        with output.open("x",encoding="utf8") as stream:
            json.dump(dict(scope="attendance_schedule_only",expected=expected,calendar=r),stream,indent=2)
    return dict(included=r["included"],cancelled=4-r["included"],unmatched=0,
                missing_notice_detected=bad,fields_sha256=digest(expected),scope="schedule_only")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--candidate",action="store_true")
    p.add_argument("--live",action="store_true")
    p.add_argument("--output",type=Path)
    args=p.parse_args()
    from calendar_app import compile_app
    with tempfile.TemporaryDirectory() as tmp:
        folder=Path(tmp)
        print(json.dumps(verify(compile_app(folder,args.candidate,moon_path(None)),folder,args.live,args.output),indent=2))
