///|
test "unsupported event semantics never produce an all-clear report" {
  for
    details in [
      "DTSTART:20261102T160000\r\nDURATION:PT1H",
      "DTSTART;VALUE=DATE:20261102\r\nDURATION:P1D",
      "DTSTART;TZID=America/Vancouver:20261102T160000Z\r\nDURATION:PT1H",
      "DTSTART:20261102T180000Z\r\nDTEND:20261102T180000Z",
      "DTSTART:20261102T180000Z\r\nDURATION:P1D",
      "DTSTART:20261102T180000Z\r\nDURATION:PT169H",
      "DTSTART:20261102T180000Z\r\nDTEND;TZID=America/Vancouver:20261102T120000",
      hold + "\r\nDURATION:PT15M",
      hold + "\r\nSTATUS:TENTATIVE",
      hold + "\r\nTRANSP:TRANSPARENT",
      hold + "\r\nRDATE:20261116T233000Z",
      hold + "\r\nEXDATE:20261109T233000Z",
      vancouver + "\r\nRRULE:FREQ=WEEKLY",
      vancouver + "\r\nRRULE:FREQ=DAILY;COUNT=2",
      vancouver + "\r\nRRULE:FREQ=WEEKLY;COUNT=53",
    ] {
    let raw = envelope(appointment("unsupported", details))
    let (doc, code) = inspect_calendar(raw)
    assert_eq(code, 2)
    assert_eq(field(doc, "included").stringify(), "0")
    assert_true(field(doc, "report") is Null)
    assert_true(field(doc, "issues").stringify().contains("unsupported"))
  }
}

///|
test "weekly exclusions match the original zone, UID and occurrence once" {
  let original = "20261109T160000"
  let ex = "\r\nEXDATE;TZID=America/Vancouver:"
  let cancellation = appointment(
    "course",
    "RECURRENCE-ID;TZID=America/Vancouver:" + original + "\r\nSTATUS:CANCELLED",
  )
  let skip = appointment("course", recurring + ex + original)
  let (ok, code) = inspect_calendar(envelope(skip + appointment("hold", hold)))
  assert_eq(code, 0)
  assert_eq(field(ok, "included").stringify(), "3")
  assert_true(field(ok, "audit").stringify().contains("excluded"))
  for
    entries in [
      skip + cancellation,
      appointment("course", recurring) + cancellation + cancellation,
      appointment("course", recurring + ex + original + "," + original),
      appointment("course", recurring + ex + "20261110T160000"),
      appointment("course", recurring + "\r\nEXDATE:" + original + "Z"),
      appointment("course", recurring) + appointment("course", vancouver),
    ] {
    let (doc, status) = inspect_calendar(envelope(entries))
    assert_eq(status, 2)
    assert_false(field(doc, "issues").stringify() == "[]")
  }
}

///|
test "local endpoints are preserved across a leap day and the 52 week limit" {
  let rows = appointment(
    "long",
    "DTSTART;TZID=America/Vancouver:20240222T110000\r\n" +
    "DTEND;TZID=America/Vancouver:20240222T120000\r\nRRULE:COUNT=52;FREQ=WEEKLY",
  )
  let (doc, status) = inspect_calendar(envelope(rows))
  assert_eq(status, 0)
  assert_eq(field(doc, "included").stringify(), "52")
  let ids = field(doc, "audit").stringify()
  assert_true(ids.contains("long#20240229T110000"))
  assert_true(ids.contains("long#20250213T110000"))
}

///|
test "room mapping must identify every location explicitly" {
  for rooms in [b"{}", b"{\"Lab\":\" \"}", b"{\"Lab\":42}"] {
    let (doc, status) = inspect_calendar(sample("original"), rooms~)
    assert_eq(status, 2)
    assert_true(field(doc, "issues").stringify().contains("unmapped LOCATION"))
  }
}

///|
test "the FOSDEM mode requires its declared source and does not imply exclusive use" {
  let header = "X-WR-TIMEZONE:Europe/Brussels\r\n"
  let row = appointment(
    "10003@fosdem-2026@fosdem.org",
    "DTSTART:20260131T110000\r\nDTEND:20260131T120000\r\n" +
    "STATUS:CONFIRMED\r\nTZID:Europe-Brussels",
  )
  let (doc, status) = inspect_calendar(envelope(row, header~), fosdem=true)
  assert_eq(status, 0)
  assert_eq(field(doc, "scope").stringify(), "\"schedule_only\"")
  assert_eq(field(doc, "included").stringify(), "1")
  for
    raw in [envelope(row), envelope(row, header="METHOD:REQUEST\r\n" + header)] {
    let rejected = try {
      ignore(inspect_calendar(raw, fosdem=true))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}
