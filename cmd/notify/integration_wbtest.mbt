///|
test "notification command preserves notices when a room or data issue takes priority" {
  for
    (name, expected) in [
      ("original", 1),
      ("moved", 0),
      ("cancelled", 0),
      ("unmatched", 2),
    ] {
    let args = [
      "scripts/calendar/weekly/" + name + ".ics",
      "scripts/calendar/rooms.json",
      "examples/tzdb/2026a",
      "examples/tzdb/2026b",
      "America/Vancouver",
    ]
    let (result, status) = run(args[:])
    assert_eq(status, expected)
    assert_true(result.stringify().contains("2026-11-09T16:30:00"))
  }
  let args : Array[String] = []
  let bad = try {
    ignore(run(args[:]))
    false
  } catch {
    _ => true
  }
  assert_true(bad)
}
