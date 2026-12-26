"""Independent interval checks for a simulated Vancouver room, never real occupancy."""
from pathlib import Path
from datetime import datetime, timedelta, timezone
import itertools
from zoneinfo import ZoneInfo

DATA = Path(__file__).resolve().parent/"calendar/weekly"
RID = "20261109T160000"
KEY = "meeting#"+RID
DATES = ["20261102","20261109","20261116"]


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def cases():
    base = (DATA/"original.ics").read_text("utf8")
    cancel = (DATA/"cancelled.ics").read_text("utf8")
    moved = (DATA/"moved.ics").read_text("utf8")
    orphan = (DATA/"unmatched.ics").read_text("utf8")
    exclude = base.replace("RRULE:", "EXDATE;TZID=America/Vancouver:"+RID+"\nRRULE:")
    return {
        "original":(base,1), "cancelled":(cancel,0), "moved":(moved,0), "unmatched":(orphan,2),
        "exclude":(exclude,0), "unknown":(base.replace("Vancouver","Unknown"),2),
        "daily":(base.replace("WEEKLY","DAILY"),2),
        "unbounded":(base.replace(";COUNT=3",""),2), "limit":(base.replace("COUNT=3","COUNT=53"),2),
        "range":(cancel.replace("RECURRENCE-ID;", "RECURRENCE-ID;RANGE=THISANDFUTURE;"),2),
        "contradiction":(cancel.replace("END:VCALENDAR",moved[moved.rfind("BEGIN:VEVENT"):].strip()),2),
        "two_actions":(cancel.replace("RRULE:", "EXDATE;TZID=America/Vancouver:"+RID+"\nRRULE:"),2),
    }


def reference(kind):
    from calendar_app import SNAP
    slots = {}
    for tag in ("2026a","2026b"):
        with (SNAP/tag/"zones/America/Vancouver").open("rb") as stream:
            zone = ZoneInfo.from_file(stream)
        start = datetime(2026,11,9,23,30,tzinfo=timezone.utc)
        table = {"fixed": (start,start+timedelta(minutes=15))}
        for d in DATES:
            if d==DATES[1] and kind in ("cancelled","exclude"):
                continue
            hr = 17 if kind=="moved" and d==DATES[1] else 16
            local = datetime(2026,11,int(d[-2:]),hr,tzinfo=zone)
            left = local.astimezone(timezone.utc)
            table["meeting#"+d+"T160000"] = (left,left+timedelta(hours=1))
        slots[tag] = table
    return slots


def pairs(table):
    output = {}
    for a,b in itertools.combinations(sorted(table.keys()),2):
        t = max(table[a][0], table[b][0])
        u = min(table[a][1], table[b][1])
        if t<u:
            output[(a,b)] = int((u-t).total_seconds())
    return output


def verify_table(rows,expected):
    require(len(rows)==len(expected) and {r["event_id"] for r in rows} == set(expected),
            "missing or duplicate instance")
    for row in rows:
        require(row["resource_id"]=="lab-1","room")
        for side,tag in (("old","2026a"),("new","2026b")):
            span=row[side]["interval"]
            require([span["start_utc"],span["end_utc"]] ==
                    [t.strftime("%Y-%m-%dT%H:%M:%SZ") for t in expected[row["event_id"]][tag]], (side,row["event_id"]))


def verify(cli, root, output=None):
    from calendar_app import invoke, APP, SNAP, digest
    results = {}
    target = root/"test-calendar.ics"
    for name,(body,code) in cases().items():
        target.write_bytes(body.encode())
        result = invoke(cli,target)
        require(result["exit_code"]==code,(name,str(result)[:350]))
        results[name] = result
        if name not in ("original","cancelled","moved","exclude","unmatched"):
            continue
        slots = reference(name)
        expectation = {key:{tag:v[key] for tag,v in slots.items()} for key in slots["2026a"]}
        events = result["report"]["events"]
        verify_table(events,expectation)
        before,after = map(pairs,slots.values())
        expected = {k:v for k,v in after.items() if k not in before}
        actual = {tuple(sorted(c["event_ids"])):c["new_overlap"]["duration_seconds"]
                  for c in result["report"]["new_conflicts"]}
        require(actual==expected and len(actual)==len(result["report"]["new_conflicts"]), (name,expected,actual))
        require(actual==({("fixed",KEY):900} if name in ("original","unmatched") else {}),name)
        if name=="moved":
            try:
                verify_table(events+[next(x for x in events if x["event_id"]==KEY)],expectation)
            except ValueError:
                pass
            else:
                raise AssertionError("duplicate replacement not detected")
        if output and name!="exclude":
            import json
            (output/(name+".json")).write_bytes((json.dumps(result,indent=2)+"\n").encode())
    # Resolve by original identity before filtering on the effective date.
    moved = cases()["moved"][0].replace("20261109T170000","20261112T170000")
    target.write_bytes(moved.encode())
    for window,expected in [(("2026-11-09","2026-11-10"),["fixed"]),
                            (("2026-11-12","2026-11-13"),[KEY]),
                            (("2026-11-01","2026-11-02"),[])]:
        r = invoke(cli,target,APP/"rooms.json",SNAP/"2026a",SNAP/"2026b",*window)
        require(r["exit_code"]==0 and r["included"]==len(expected),("window",window,str(r)[:400]))
        if expected:
            require([e["event_id"] for e in r["report"]["events"]]==expected,window)
    return dict(cases={k:v["exit_code"] for k,v in results.items()},windows=3,
                duplicate_detected=True, overlap_seconds=900,
                result_sha256=digest({k:results[k] for k in ("original","cancelled","moved","unmatched")}))
