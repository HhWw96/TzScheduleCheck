///|
fn typed_example(raw : Bytes, display_zone? : String) -> CalendarResult raise {
  audit_schedule(
    raw,
    b"{\"Lab\":\"lab-1\"}",
    snapshot_file(false, "manifest.json"),
    snapshot_file(true, "manifest.json"),
    (candidate, id) => snapshot_file(candidate, "zones/" + id),
    display_zone?,
  )
}

///|
test "typed exceptions keep original IDs and confirmed pairs on incomplete input" {
  for
    (name, code, count) in [
      ("original", 1, 1),
      ("moved", 0, 0),
      ("cancelled", 0, 0),
      ("unmatched", 2, 1),
    ] {
    let raw = sample(name)
    let r = typed_example(raw, display_zone="America/Vancouver")
    assert_eq(r.complete, code != 2)
    assert_eq(r.exit_code, code)
    assert_eq(r.new_overlaps().length(), count)
    assert_eq(r.display_changes.length(), 1)
    assert_eq(r.display_changes[0].event_id, "fixed")
    if name == "unmatched" {
      assert_eq(r.issues[0].uid, "meeting")
      assert_true(
        r.issues[0].reason.unwrap_or("").contains("unmatched exception"),
      )
      assert_true(r.affected_events().length() >= 2)
    }
    if name == "moved" || name == "cancelled" {
      let item = r.audit.filter(x => x.exception_index is Some(_))[0]
      assert_eq(item.event_id.unwrap_or(""), "meeting#20261109T160000")
      assert_eq(
        item.state,
        if name == "moved" {
          "replaced"
        } else {
          "cancelled"
        },
      )
    }
    let (legacy, _) = inspect_calendar(raw)
    assert_eq(typed_example(raw).document.stringify(), legacy.stringify())
  }
}

///|
test "a viewer is explicit and does not edit the UTC event" {
  let raw = envelope(appointment("hold", hold))
  assert_true(typed_example(raw).display_changes.is_empty())
  let r = typed_example(raw, display_zone="America/Vancouver")
  assert_eq(r.exit_code, 0)
  assert_true(r.affected_events().is_empty())
  assert_eq(r.display_changes[0].start.after.wall_time, "2026-11-09T16:30:00")
  let rejected = try {
    ignore(typed_example(raw, display_zone="Mars/Lab"))
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}

///|
test "unsupported location is incomplete even with an empty notification list" {
  let r = typed_example(
    envelope(
      "BEGIN:VEVENT\r\nUID:x\r\n" +
      hold +
      "\r\nLOCATION:Other\r\nEND:VEVENT\r\n",
    ),
    display_zone="America/Vancouver",
  )
  assert_eq(r.exit_code, 2)
  assert_true(r.check is None)
  assert_eq(r.issues.length(), 1)
  assert_true(r.new_overlaps().is_empty() && r.affected_events().is_empty())
}
