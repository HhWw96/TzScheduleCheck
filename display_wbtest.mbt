///|
fn viewer_snapshot(release : String) -> Snapshot raise InputError {
  let id = "America/Vancouver"
  let path = "tzdb/" + release + "/"
  let files : Map[String, Bytes] = Map([])
  files.set(id, example(path + "zones/" + id))
  snapshot_from_bytes(example(path + "manifest.json"), [id], files)
}

///|
test "published UTC examples, distinct historical offsets and exact transition" {
  let a = viewer_snapshot("2026a")
  let b = viewer_snapshot("2026b")
  for
    (instant, old_label, new_label) in [
      ("2026-11-01T20:00:00Z", "2026-11-01T12:00:00", "2026-11-01T13:00:00"),
      ("2026-11-23T00:00:00Z", "2026-11-22T16:00:00", "2026-11-22T17:00:00"),
      ("2026-11-23T01:00:00Z", "2026-11-22T17:00:00", "2026-11-22T18:00:00"),
      ("2026-12-01T18:00:00Z", "2026-12-01T10:00:00", "2026-12-01T11:00:00"),
      ("2024-01-15T20:00:00Z", "2024-01-15T12:00:00", "2024-01-15T12:00:00"),
      ("2026-10-25T20:00:00Z", "2026-10-25T13:00:00", "2026-10-25T13:00:00"),
      ("2026-11-23T07:30:00Z", "2026-11-22T23:30:00", "2026-11-23T00:30:00"),
      ("2026-11-01T08:59:59Z", "2026-11-01T01:59:59", "2026-11-01T01:59:59"),
      ("2026-11-01T09:00:00Z", "2026-11-01T01:00:00", "2026-11-01T02:00:00"),
    ] {
    let p = compare_instant(instant, "America/Vancouver", a, b)
    assert_eq(p.before.wall_time, old_label)
    assert_eq(p.after.wall_time, new_label)
    assert_eq(p.date_changed, old_label[:10] != new_label[:10])
    let reverse = compare_instant(instant, "America/Vancouver", b, a)
    assert_eq(reverse.delta_seconds, -p.delta_seconds)
  }
}

///|
test "only the end changes and a second notice coexists with an overlap" {
  let a = viewer_snapshot("2026a")
  let b = viewer_snapshot("2026b")
  let zone = "America/Vancouver"
  let row : Booking = Utc("edge", "X", "2026-11-01T08:59:59Z", 1)
  let one = check_bytes(encode_bookings([row]), a, b)
  assert_eq(one.exit_code(), 0)
  assert_true(one.affected_events().is_empty())
  let diff = one.display_changes(zone)
  assert_eq(diff.length(), 1)
  assert_eq(diff[0].start.delta_seconds, 0)
  assert_eq(diff[0].end.delta_seconds, 3600)
  let r = check_bytes(
    encode_bookings([
      row,
      Local("meeting", "Y", "2026-11-09T16:00:00", zone, 3600),
      Utc("hold", "Y", "2026-11-09T23:30:00Z", 900),
      Utc("stable", "Z", "2024-01-15T20:00:00Z", 60),
    ]),
    a,
    b,
  )
  assert_eq(r.exit_code(), 1)
  assert_eq(r.display_changes(zone).length(), 2)
  assert_eq(r.new_overlaps()[0].duration_seconds, 900L)
}

///|
test "reject guesses, invalid dates, missing viewer data or inconsistent digest" {
  let a = viewer_snapshot("2026a")
  let b = viewer_snapshot("2026b")
  let zone = "America/Vancouver"
  let valid = "2026-11-01T20:00:00Z"
  for
    (s, name) in [
      ("2026-11-01T20:00:00", zone),
      ("2026-02-29T01:00:00Z", zone),
      ("1970-01-01T00:00:60Z", zone),
      ("2100-01-01T00:00:00Z", zone),
      (valid, ""),
      (valid, "Etc/UTC"),
    ] {
    let rejected = try {
      ignore(compare_instant(s, name, a, b))
      false
    } catch {
      InvalidInput(_) => true
    }
    assert_true(rejected)
  }
  let f = b.zones[zone]
  b.zones.set(zone, { ..f, actual_hash: None, })
  let missing = try {
    ignore(compare_instant(valid, zone, a, b))
    false
  } catch {
    InvalidInput(_) => true
  }
  assert_true(missing)
  b.zones.set(zone, { ..f, loaded: Err({ code: "bad", detail: "bad TZif", }), })
  let bad = try {
    ignore(compare_instant(valid, zone, a, b))
    false
  } catch {
    InvalidInput(_) => true
  }
  assert_true(bad)
}
