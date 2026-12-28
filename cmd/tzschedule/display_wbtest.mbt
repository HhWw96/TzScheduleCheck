///|
test "viewer command takes one explicit mode and preserves exit status" {
  let base = [
    "display", "--new", "examples/tzdb/2026b", "--old", "examples/tzdb/2026a", "--zone",
    "America/Vancouver",
  ]
  for
    (extra, expected) in [
      (["--utc", "2026-11-01T20:00:00Z"], 0),
      (["--utc", "bad"], 2),
      (["--workload", "missing.json"], 2),
      (["--zone", "UTC"], 2),
      (["--utc"], 2),
      (["--utc", "a", "--workload", "b"], 2),
    ] {
    let args = base + extra
    assert_eq(dispatch(args[:]).status, expected)
  }
}
