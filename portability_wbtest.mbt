///|
test "a UTC date changes even if the reservation keeps its local clock" {
  let data = @utf8.encode(
    (
      #|{"schema_version":1,"events":[
      #|{"event_id":"class","resource_id":"r","anchor":"local","start":"2026-11-09T16:00:00","tzid":"America/Vancouver","duration_seconds":3600}]}
    ),
  )
  let r = check(
    parse_workload(data),
    hash_example(data),
    test_snapshot("2026a", "America/Vancouver"),
    test_snapshot("2026b", "America/Vancouver"),
  )
  let a = r.affected_events()[0]
  assert_eq(a.old_start_utc, Some("2026-11-10T00:00:00Z"))
  assert_eq(a.new_start_utc, Some("2026-11-09T23:00:00Z"))
  assert_eq(a.new_end_utc, a.old_start_utc)
  assert_true(a.time_changed)
  assert_eq(r.exit_code(), 0)
}

///|
test "a partial pair list must retain both endpoints and still block approval" {
  let rows : Array[String] = []
  for i in 0..<50 {
    rows.push(
      (
        $|{"event_id":"class-\{i}","resource_id":"r","anchor":"local","start":"2026-11-09T16:00:00","tzid":"America/Vancouver","duration_seconds":3600}
      ),
    )
  }
  for i in 0..<21 {
    rows.push(
      (
        $|{"event_id":"hold-\{i}","resource_id":"r","anchor":"utc","start":"2026-11-09T23:30:00Z","duration_seconds":900}
      ),
    )
  }
  let data = @utf8.encode(
    "{\"schema_version\":1,\"events\":[" + rows.join(",") + "]}",
  )
  let r = check(
    parse_workload(data),
    hash_example(data),
    test_snapshot("2026a", "America/Vancouver"),
    test_snapshot("2026b", "America/Vancouver"),
  )
  let impact = r.impact()
  assert_true(impact.truncated)
  assert_false(impact.complete)
  assert_true(r.report_text().contains("findings and counts are partial"))
  assert_eq(impact.introduced_conflicts, 1000)
  assert_eq(impact.changed_events, 50)
  assert_eq(impact.unresolved_events, 0)
  assert_eq(r.exit_code(), 2)
  let mut endpoints = 0
  for row in r.affected_events() {
    endpoints += row.new_conflict_count
  }
  assert_eq(endpoints, impact.introduced_conflicts * 2)
}
