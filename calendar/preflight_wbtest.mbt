///|
extern "js" fn fixture(name : String) -> Bytes =
  #| name => new Uint8Array(require("node:fs").readFileSync(name))

///|
fn field(obj : Json, name : String) -> Json raise {
  guard obj is Object(fields) && fields.get(name) is Some(value) else {
    fail("missing " + name)
  }
  value
}

///|
fn sample(name : String) -> Bytes {
  fixture("scripts/calendar/weekly/" + name + ".ics")
}

///|
fn snapshot_file(
  candidate : Bool,
  name : String,
  fosdem~ : Bool = false,
) -> Bytes {
  fixture(
    "examples/tzdb/" +
    (if fosdem { "brussels-" } else { "" }) +
    (if candidate { "2026b/" } else { "2026a/" }) +
    name,
  )
}

///|
fn inspect_calendar(
  raw : Bytes,
  from_date~ : String = "",
  until_date~ : String = "",
  rooms~ : Bytes = b"{\"Lab\":\"lab-1\"}",
  fosdem~ : Bool = false,
) -> (Json, Int32) raise {
  preflight(
    raw,
    rooms,
    snapshot_file(false, "manifest.json", fosdem~),
    snapshot_file(true, "manifest.json", fosdem~),
    (candidate, id) => snapshot_file(candidate, "zones/" + id, fosdem~),
    from_date~,
    until_date~,
    fosdem~,
  )
}

///|
fn envelope(events : String, header~ : String = "") -> Bytes {
  @utf8.encode(
    "BEGIN:VCALENDAR\r\nVERSION:2.0\r\n" + header + events + "END:VCALENDAR\r\n",
  )
}

///|
fn appointment(id : String, details : String) -> String {
  "BEGIN:VEVENT\r\nUID:" +
  id +
  "\r\n" +
  details +
  "\r\nLOCATION:Lab\r\nEND:VEVENT\r\n"
}

///|
let vancouver = "DTSTART;TZID=America/Vancouver:20261102T160000\r\nDURATION:PT1H"

///|
let hold = "DTSTART:20261109T233000Z\r\nDTEND:20261109T234500Z"

///|
let recurring : String = vancouver + "\r\nRRULE:FREQ=WEEKLY;COUNT=3"

///|
test "original, cancelled, moved and orphaned exceptions preserve the underlying decision" {
  for
    (name, code, count, state) in [
      ("original", 1, 4, "included"),
      ("cancelled", 0, 3, "cancelled"),
      ("moved", 0, 4, "replaced"),
      ("unmatched", 2, 4, "review"),
    ] {
    let raw = sample(name)
    let (doc, actual) = inspect_calendar(raw)
    assert_eq(actual, code)
    assert_eq(
      field(doc, "calendar_sha256").stringify(),
      Json::string(@check.content_sha256(raw)).stringify(),
    )
    assert_eq(field(doc, "included").stringify(), count.to_string())
    assert_eq(field(doc, "complete").stringify(), (code != 2).to_string())
    let log = field(doc, "audit").stringify()
    assert_true(log.contains("\"state\":\"" + state + "\""))
    assert_true(log.contains("\"recurrence_id\":\"20261109T160000\""))
    let report = field(doc, "report")
    let summary = field(report, "summary")
    let conflict = name == "original" || name == "unmatched"
    assert_eq(
      field(summary, "introduced_conflicts").stringify(),
      if conflict {
        "1"
      } else {
        "0"
      },
    )
    if conflict {
      let pairs = field(report, "new_conflicts").stringify()
      assert_true(pairs.contains("meeting#20261109T160000"))
      assert_true(pairs.contains("\"duration_seconds\":900"))
    }
    if name == "unmatched" {
      assert_true(
        field(doc, "issues").stringify().contains("unmatched exception"),
      )
      assert_eq(field(report, "exit_code").stringify(), "1")
    }
  }
}

///|
test "the calendar package requests each listed zone once per snapshot" {
  let calls : Array[String] = []
  let (doc, status) = preflight(
    sample("original"),
    fixture("scripts/calendar/rooms.json"),
    snapshot_file(false, "manifest.json"),
    snapshot_file(true, "manifest.json"),
    (candidate, id) => {
      calls.push(candidate.to_string() + "/" + id)
      snapshot_file(candidate, "zones/" + id)
    },
  )
  assert_eq(status, 1)
  assert_eq(calls.join(","), "false/America/Vancouver,true/America/Vancouver")
  assert_eq(field(doc, "scope").stringify(), "\"mapped_resources\"")
  assert_eq(field(doc, "window").stringify(), "null")
}

///|
test "UTC-only rows and empty windows never request zone data" {
  let raw = envelope(appointment("utc", hold))
  for
    (from_date, until_date, n) in [
      ("2026-11-08", "2026-11-09", 0),
      ("2026-11-09", "2026-11-10", 1),
      ("2026-11-10", "2026-11-11", 0),
    ] {
    let (doc, code) = preflight(
      raw,
      fixture("scripts/calendar/rooms.json"),
      snapshot_file(false, "manifest.json"),
      snapshot_file(true, "manifest.json"),
      (_, _) => fail("requested a zone"),
      from_date~,
      until_date~,
    )
    assert_eq(code, 0)
    assert_eq(field(doc, "included").stringify(), n.to_string())
    assert_eq(field(doc, "report") is Null, n == 0)
  }
}

///|
test "window filters effective starts and keeps the original occurrence identity" {
  let moved = appointment(
    "course",
    "RECURRENCE-ID;TZID=America/Vancouver:20261109T160000\r\nSTATUS:CONFIRMED\r\n" +
    "DTSTART;TZID=America/Vancouver:20261112T160000\r\nDURATION:PT1H",
  )
  let raw = envelope(
    moved + appointment("course", recurring) + appointment("fixed", hold),
  )
  for
    (from_date, until_date, id) in [
      ("2026-11-09", "2026-11-10", "fixed"),
      ("2026-11-12", "2026-11-13", "course#20261109T160000"),
    ] {
    let (out, code) = inspect_calendar(raw, from_date~, until_date~)
    assert_eq(code, 0)
    assert_eq(field(out, "included").stringify(), "1")
    let rows = field(field(out, "report"), "events")
    assert_true(rows.stringify().contains("\"event_id\":\"" + id + "\""))
  }
}

///|
test "unknown zones do not hide a confirmed overlap in a different row" {
  let missing = appointment(
    "other", "DTSTART;TZID=Test/Unknown:20261102T120000\r\nDURATION:PT1H",
  )
  let raw = envelope(
    appointment("course", recurring) + missing + appointment("fixed", hold),
  )
  let (audit, status) = inspect_calendar(raw)
  assert_eq(status, 2)
  assert_eq(field(audit, "included").stringify(), "4")
  assert_eq(field(field(audit, "report"), "exit_code").stringify(), "1")
  let issues = field(audit, "issues").stringify()
  assert_true(issues.contains("Test/Unknown"))
  assert_true(issues.contains("\"uid\":\"other\""))
}

///|
test "reject an unreadable provider or mismatched snapshot before issuing a decision" {
  for wrong_bytes in [false, true] {
    let rejected = try {
      ignore(
        preflight(
          sample("original"),
          fixture("scripts/calendar/rooms.json"),
          snapshot_file(false, "manifest.json"),
          snapshot_file(true, "manifest.json"),
          (_, zone) => {
            if wrong_bytes {
              snapshot_file(true, "zones/" + zone)
            } else {
              fail("unavailable")
            }
          },
        ),
      )
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}

///|
test "calendar bounds must be ordered valid dates in pairs" {
  for
    (from_date, until_date) in [
      ("", "2026-01-01"),
      ("2026-02-29", "2026-03-02"),
      ("2026-11-03", "2026-11-03"),
      ("2026-11-03", "2026-11-01"),
      ("2026-1-01", "2026-02-01"),
      ("2026-11-03", ""),
    ] {
    let rejected = try {
      ignore(inspect_calendar(sample("original"), from_date~, until_date~))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}
