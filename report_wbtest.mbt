///|
fn ny_check(rows : String) -> CheckResult raise InputError {
  let raw = @utf8.encode("{\"schema_version\":1,\"events\":[" + rows + "]}")
  check_bytes(
    raw,
    test_snapshot("2024b", "America/New_York"),
    test_snapshot("2025a", "America/New_York"),
  )
}

///|
fn ny_wall(
  start : String,
  end : String,
  policy : String,
) -> CheckResult raise InputError {
  let row =
    $|{"event_id":"class","resource_id":"r","anchor":"local","tzid":"America/New_York","start":"\{start}","end":"\{end}"\{policy}}
  ny_check(row)
}

///|
test "text, JSON and the typed API agree on the new pair and its UTC intersection" {
  let conflict = check_room("conflict")
  let pair = conflict.new_overlaps()[0]
  let text = conflict.report_text()
  assert_true(text.has_prefix("NEW CONFLICTS: tzdb 2026a -> 2026b"))
  assert_true(
    text.contains("[" + pair.start_utc + ", " + pair.end_utc + ") UTC"),
  )
  assert_true(text.contains("UTC shift -3600"))
  let doc = conflict.report_json().stringify()
  for
    key in [
      pair.first_id,
      pair.second_id,
      pair.start_utc,
      pair.end_utc,
      conflict.workload_sha256,
    ] {
    assert_true(doc.contains(key))
  }
  assert_true(doc.contains("\"old_overlap\":null"))
  assert_true(doc.contains("\"duration_seconds\":900"))
  assert_true(check_room("fixed").report_text().has_prefix("PASS"))
  assert_eq(doc, conflict.report_json().stringify())
}

///|
test "report a gap and a fold with the exact choices on each side" {
  let raw = example("dst.json")
  let r = check_bytes(
    raw,
    test_snapshot("2024b", "America/New_York"),
    test_snapshot("2025a", "America/New_York"),
  )
  assert_eq(r.exit_code(), 2)
  let text = r.report_text()
  assert_true(text.has_prefix("INCOMPLETE"))
  assert_true(text.contains("gap"))
  assert_true(text.contains("fold_requires_policy"))
  assert_true(text.contains("2025-11-02T05:30:00Z, 2025-11-02T06:30:00Z"))
  assert_eq(r.review_issues().length(), 4)
  let json = r.report_json().stringify()
  assert_true(json.contains("\"resolved_in_both\":1"))
  assert_true(json.contains("\"interval\":null"))
  assert_true(json.contains("\"unresolved_events\":2"))
}

///|
test "a repeated local endpoint needs its own choice of fold" {
  let start = "2025-11-02T00:30:00"
  let end = "2025-11-02T01:30:00"
  let ambiguous = ny_wall(start, end, "")
  let issue = ambiguous.review_issues()[0]
  assert_eq(issue.code, "end_fold_requires_policy")
  assert_eq(issue.candidates_utc.length(), 2)
  assert_true(ambiguous.report_text().contains(issue.candidates_utc.join(", ")))
  for
    (choice, instant) in [
      ("earlier", "2025-11-02T05:30:00Z"),
      ("later", "2025-11-02T06:30:00Z"),
    ] {
    let r = ny_wall(start, end, ",\"end_fold\":\"" + choice + "\"")
    assert_eq(r.exit_code(), 0)
    let json = r.report_json().stringify()
    assert_true(json.contains("\"end_utc\":\"" + instant + "\""))
    assert_true(json.contains("\"end_fold\":\"" + choice + "\""))
  }
}

///|
test "equal wall labels can span one real hour only in chronological fold order" {
  let t = "2025-11-02T01:30:00"
  let forward = ny_wall(t, t, ",\"fold\":\"earlier\",\"end_fold\":\"later\"")
  assert_eq(forward.exit_code(), 0)
  let json = forward.report_json().stringify()
  assert_true(json.contains("\"start_utc\":\"2025-11-02T05:30:00Z\""))
  assert_true(json.contains("\"end_utc\":\"2025-11-02T06:30:00Z\""))
  let reversed = ny_wall(t, t, ",\"fold\":\"later\",\"end_fold\":\"earlier\"")
  assert_eq(reversed.review_issues()[0].code, "nonpositive_interval")
  assert_eq(reversed.exit_code(), 2)
}

///|
test "wall duration is bounded after UTC conversion and reports nonexistent ends" {
  let gap = ny_wall("2025-03-09T01:30:00", "2025-03-09T02:30:00", "")
  assert_eq(gap.review_issues()[0].code, "end_gap")
  let long = ny_wall("2025-10-31T10:00:00", "2025-11-07T10:00:00", "")
  assert_eq(long.review_issues()[0].code, "duration_outside_limit")
  let limit = ny_wall("2025-10-31T10:00:00", "2025-11-07T09:00:00", "")
  assert_eq(limit.exit_code(), 0)
}

///|
test "an unknown old interval does not turn a candidate pair into a verified conflict" {
  let raw = encode_bookings([
    Local("course", "r", "2026-11-09T16:00:00", "America/Vancouver", 3600),
    Utc("fixed", "r", "2026-11-09T23:30:00Z", 900),
  ])
  let r = check_bytes(
    raw,
    test_snapshot("2026a", ""),
    test_snapshot("2026b", "America/Vancouver"),
  )
  assert_eq(r.exit_code(), 2)
  assert_eq(r.comparison.unknown_baseline, 1)
  assert_eq(r.new_overlaps().length(), 0)
  assert_eq(r.review_issues()[0].code, "zone_not_loaded")
  assert_true(
    r.report_json().stringify().contains("\"overlaps_without_old_baseline\":1"),
  )
}

///|
test "human output caps issue rows while retaining all machine-readable diagnostics" {
  let records : Array[Booking] = []
  for i in 0..<11 {
    records.push(
      Local("event-\{i}", "r", "2025-03-09T02:30:00", "America/New_York", 60),
    )
  }
  let s = test_snapshot("2024b", "America/New_York")
  let r = check_bytes(encode_bookings(records), s, s)
  assert_eq(r.review_issues().length(), 22)
  assert_true(r.report_text().contains("Additional unresolved events"))
  guard r.report_json() is Object(fields) &&
    fields.get("events") is Some(Array(rows)) else {
    fail("missing issues")
  }
  assert_eq(rows.length(), 11)
  for row in rows {
    guard row is Object(record) else { fail("missing event") }
    for side in ["old", "new"] {
      guard record.get(side) is Some(Object(info)) &&
        info.get("problem") is Some(problem) else {
        fail("missing event problem")
      }
      assert_true(problem.stringify().contains("\"code\":\"gap\""))
    }
  }
}

///|
test "the report retains both zone names for an explicit migration" {
  let raw = @utf8.encode(
    (
      #|{"schema_version":1,"events":[
      #|{"event_id":"course","resource_id":"lab","anchor":"local","start":"2026-11-09T16:00:00","duration_seconds":3600,"tzid":"America/New_York","new_tzid":"America/Vancouver"},
      #|{"event_id":"hold","resource_id":"lab","anchor":"utc","start":"2026-11-09T23:00:00Z","duration_seconds":60}]}
    ),
  )
  let r = check_bytes(
    raw,
    test_snapshot("2025a", "America/New_York"),
    test_snapshot("2026b", "America/Vancouver"),
  )
  assert_eq(r.exit_code(), 1)
  assert_true(
    r.report_text().contains("TZID America/New_York -> America/Vancouver"),
  )
  assert_eq(r.new_overlaps()[0].duration_seconds, 60L)
}
