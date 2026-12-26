///|
test "affected events include the fixed partner just once" {
  let r = check_room("conflict")
  let rows = r.affected_events(resource_id="demo-room")
  assert_eq(rows.length(), 3)
  assert_eq(r.affected_events(resource_id="DEMO-ROOM").length(), 0)
  let fixed = rows.filter(e => e.event_id == "simulated-utc")[0]
  assert_false(fixed.time_changed)
  assert_false(fixed.needs_review)
  assert_eq(fixed.new_conflict_count, 1)
  assert_eq(fixed.old_start_utc, fixed.new_start_utc)
  let first = rows.filter(e => e.event_id == "local-a")[0]
  assert_true(first.time_changed)
  assert_eq(first.old_start_utc, Some("2026-11-17T19:15:00Z"))
  assert_eq(first.new_end_utc, Some("2026-11-17T18:45:00Z"))
  rows.clear()
  assert_eq(r.affected_events().length(), 3)
  assert_eq(check_room("fixed").affected_events().length(), 2)
}

///|
test "unresolved bookings appear once per event even with two problems" {
  let snap = test_snapshot("2024b", "America/New_York")
  let data = example("dst.json")
  let r = check(parse_workload(data), hash_example(data), snap, snap)
  let rows = r.affected_events()
  assert_eq(rows.length(), 2)
  for x in rows {
    assert_true(x.needs_review)
    assert_false(x.time_changed)
    assert_eq(x.old_start_utc, None)
    assert_eq(x.new_conflict_count, 0)
  }
}

///|
test "one booking can affect two new pairs in one room" {
  let data = @utf8.encode(
    (
      #|{"schema_version":1,"events":[
      #|{"event_id":"a","resource_id":"r","anchor":"local","start":"2026-11-09T16:00:00","tzid":"America/Vancouver","duration_seconds":3600},
      #|{"event_id":"b","resource_id":"r","anchor":"utc","start":"2026-11-09T23:00:00Z","duration_seconds":900},
      #|{"event_id":"c","resource_id":"r","anchor":"utc","start":"2026-11-09T23:15:00Z","duration_seconds":900},
      #|{"event_id":"d","resource_id":"other","anchor":"utc","start":"2026-11-09T23:00:00Z","duration_seconds":900}]}
    ),
  )
  let r = check(
    parse_workload(data),
    hash_example(data),
    test_snapshot("2026a", "America/Vancouver"),
    test_snapshot("2026b", "America/Vancouver"),
  )
  assert_eq(r.impact().changed_events, 1)
  assert_eq(r.impact().introduced_conflicts, 2)
  assert_eq(r.affected_events(resource_id="other").length(), 0)
  assert_eq(r.affected_events().length(), 3)
  assert_eq(
    r.affected_events().filter(e => e.event_id == "a")[0].new_conflict_count,
    2,
  )
}
