///|
let simple_header = "event_id,resource_id,anchor,start,duration_seconds"

///|
fn csv_invalid(input : String, fragment : String) -> Unit raise {
  let outcome = try {
    ignore(parse_workload_csv(@utf8.encode(input)))
    ""
  } catch {
    InvalidInput(message) => message
  }
  assert_true(outcome.contains(fragment))
}

///|
test "CSV handles quoted IDs, doubled quotes, a BOM and mixed separators" {
  let raw = @utf8.encode(
    "\uFEFF" +
    simple_header +
    "\r\n\"right, \"\"wing\"\"\",场地,utc,2026-11-09T23:30:00Z,60\n" +
    "left,场地,utc,2026-11-09T23:29:00Z,60",
  )
  let w = parse_workload_csv(raw)
  assert_eq(w.input_format, "csv")
  assert_eq(w.events.length(), 2)
  assert_eq(w.events[0].id, "left")
  assert_eq(w.events[1].id, "right, \"wing\"")
  assert_eq(w.events[1].resource, "场地")
  let snap = test_snapshot("2026a", "America/Vancouver")
  let result = check_bytes(raw, snap, snap, csv=true)
  assert_eq(result.exit_code(), 0)
  assert_eq(result.comparison.checked, 0)
  assert_eq(result.workload_sha256, content_sha256(raw))
}

///|
test "CSV tokenizer preserves embedded lines but the event schema rejects controls" {
  let records = csv_records("\"a\r\nb\",,\"c\"\"d\"\r\n,,")
  assert_eq(records.length(), 2)
  assert_eq(records[0].length(), 3)
  assert_eq(records[0][0], "a\r\nb")
  assert_eq(records[0][1], "")
  assert_eq(records[0][2], "c\"d")
  assert_eq(records[1].length(), 3)
  csv_invalid(
    simple_header + "\n\"a\nb\",R,utc,2026-11-09T23:00:00Z,60",
    "invalid event_id",
  )
}

///|
test "CSV syntax errors remain distinguishable from validation errors" {
  for
    (bad, reason) in [
      ("a\"b", "unexpected quote"),
      ("\"a\"b", "expected delimiter"),
      ("\"a", "unfinished"),
      ("a\rb", "separator"),
      ("a\r", "unfinished"),
      (",,,,,,,,,,,,", "too many cells"),
      ("", "expected one header"),
      (simple_header, "expected one header"),
      (simple_header + "\nx,y", "record 2"),
      (simple_header + ",start\nx", "duplicate column"),
      (simple_header + ",timezone\nx", "unknown"),
      ("resource_id,start,anchor,end\nx", "missing required"),
      ("event_id,resource_id,start,anchor\nx", "header must include"),
      (simple_header + "\nx,r,utc,2026-11-09T23:00:00Z,1.5", "duration_seconds"),
      (
        simple_header +
        ",baseline_end_utc\nx,r,utc,2026-11-09T23:00:00Z,1,2026-11-09T23:00:01Z",
        "both baseline",
      ),
    ] {
    csv_invalid(bad, reason)
  }
  let err = try {
    ignore(parse_workload_csv(b"\xFF"))
    ""
  } catch {
    InvalidInput(s) => s
  }
  assert_true(err.contains("invalid UTF-8"))
}

///|
test "CSV wall endpoints and the two baseline fields share JSON semantics" {
  let row = "resource_id,event_id,start,anchor,end,tzid,baseline_start_utc,baseline_end_utc\n" +
    "R,course,2026-11-09T16:00:00,local,2026-11-09T17:00:00,America/Vancouver,"
  let old = test_snapshot("2026a", "America/Vancouver")
  let current = test_snapshot("2026b", "America/Vancouver")
  let good = check_bytes(
    @utf8.encode(row + "2026-11-10T00:00:00Z,2026-11-10T01:00:00Z"),
    old,
    current,
    csv=true,
  )
  assert_eq(good.exit_code(), 0)
  assert_eq(good.impact().changed_events, 1)
  assert_true(
    good.report_json().stringify().contains("\"baseline_checks_matched\":1"),
  )
  let stale = check_bytes(
    @utf8.encode(row + "2026-11-09T23:00:00Z,2026-11-10T00:00:00Z"),
    old,
    current,
    csv=true,
  )
  assert_eq(stale.exit_code(), 2)
  assert_eq(stale.review_issues()[0].code, "baseline_mismatch")
  assert_true(stale.report_text().contains("baseline_mismatch"))
}

///|
test "CSV accepts reordered headers and independently selects zones per snapshot" {
  let raw = @utf8.encode(
    "anchor,resource_id,event_id,tzid,new_tzid,duration_seconds,start\n" +
    "local,A,a,America/Vancouver,America/New_York,60,2026-11-09T12:00:00",
  )
  let w = parse_workload_csv(raw)
  assert_eq(w.zones().join(","), "America/Vancouver")
  assert_eq(w.zones(candidate=true).join(","), "America/New_York")
}
