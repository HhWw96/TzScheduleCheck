///|
test "typed bookings and in-memory snapshots reproduce the CLI decision" {
  let id = "America/Vancouver"
  let data = encode_bookings([
    Local("lecture", "R", "2026-11-09T16:00:00", id, 3600),
    Utc("hold", "R", "2026-11-09T23:30:00Z", 900),
  ])
  fn snap(release : String) -> Snapshot raise InputError {
    let prefix = "tzdb/" + release + "/"
    let files : Map[String, Bytes] = Map([])
    files.set(id, example(prefix + "zones/" + id))
    snapshot_from_bytes(example(prefix + "manifest.json"), [id, id], files)
  }
  let r = check_bytes(data, snap("2026a"), snap("2026b"))
  assert_eq(r.workload_sha256, hash_example(data))
  assert_eq(r.exit_code(), 1)
  assert_eq(r.new_overlaps()[0].duration_seconds, 900L)
  assert_eq(r.affected_events().length(), 2)
}

///|
test "typed reservations must satisfy the public workload contract" {
  let row : Booking = Utc("id", "r", "2026-11-09T23:00:00Z", 60)
  for
    rows in [
      [],
      [row, row],
      [Utc("a", "r", "2026-11-09T23:00:00", 5)],
      [Local("a", "r", "2026-11-09T23:00:00", "../x", 60)],
      [Utc("a", "r", "2026-11-09T23:00:00Z", 0)],
    ] {
    let bad = try {
      ignore(encode_bookings(rows))
      false
    } catch {
      InvalidInput(_) => true
    }
    assert_true(bad)
  }
}

///|
test "snapshot bytes must match every requested entry" {
  let meta = example("tzdb/2026a/manifest.json")
  let id = "America/Vancouver"
  let files : Map[String, Bytes] = Map([])
  for _ in 0..<2 {
    let bad = try {
      ignore(snapshot_from_bytes(meta, [id], files))
      false
    } catch {
      InvalidInput(_) => true
    }
    assert_true(bad)
    files.set(id, example("tzdb/2026b/zones/" + id))
  }
}
