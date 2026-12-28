///|
/// A small independent model for 2026-11-09. Vancouver 16:00 maps to
/// the next midnight with 2026a, and to 23:00 on the same day with 2026b.
/// All offsets below are minutes relative to 23:00 UTC.
priv struct Slot {
  id : String
  room : String
  old_minute : Int32
  new_minute : Int32
  minutes : Int32
}

///|
fn common_minutes(a : Slot, b : Slot, candidate : Bool) -> Int32 {
  let first = if candidate { a.new_minute } else { a.old_minute }
  let second = if candidate { b.new_minute } else { b.old_minute }
  let start = if first > second { first } else { second }
  let end_a = first + a.minutes
  let end_b = second + b.minutes
  let finish = if end_a < end_b { end_a } else { end_b }
  finish - start
}

///|
test "compare complete pair sets and durations to independent all-pairs enumeration" {
  let old = test_snapshot("2026a", "America/Vancouver")
  let current = test_snapshot("2026b", "America/Vancouver")
  let starts = ["00", "15", "30", "45"]
  let mut confirmed = 0
  for seed in 0..<16 {
    let slots : Array[Slot] = []
    let rows : Array[Booking] = []
    for i in 0..<32 {
      let id = "event-\{i}"
      let room = "room-\{(i * 7 + seed) % 3}"
      let tick = (i * 3 + i / 5 + seed) % 4
      let minutes = ((seed + i * 5) % 7 + 1) * 10
      let is_wall = (seed + i) % 2 == 0
      let start = tick * 15
      slots.push({
        id,
        room,
        old_minute: if is_wall {
          start + 60
        } else {
          start
        },
        new_minute: start,
        minutes,
      })
      rows.push(
        if is_wall {
          Local(
            id,
            room,
            "2026-11-09T16:" + starts[tick] + ":00",
            "America/Vancouver",
            minutes * 60,
          )
        } else {
          Utc(id, room, "2026-11-09T23:" + starts[tick] + ":00Z", minutes * 60)
        },
      )
    }
    let expected : Map[String, Int32] = Map([])
    let mut persistent = 0
    for i, a in slots {
      for j in 0..<i {
        let b = slots[j]
        if a.room != b.room {
          continue
        }
        let duration = common_minutes(a, b, true)
        if duration <= 0 {
          continue
        }
        if common_minutes(a, b, false) > 0 {
          persistent += 1
        } else {
          let ids = [a.id, b.id]
          ids.sort_by(String::lexical_compare)
          expected.set(a.room + "/" + ids.join("/"), duration * 60)
        }
      }
    }
    let result = check_bytes(encode_bookings(rows), old, current)
    assert_true(result.complete)
    assert_eq(result.impact().changed_events, 16)
    assert_eq(result.comparison.persisting, persistent)
    assert_eq(result.comparison.checked, persistent + expected.length())
    let actual = result.new_overlaps()
    assert_eq(actual.length(), expected.length())
    let mut previous = ""
    for pair in actual {
      let key = pair.resource_id + "/" + pair.first_id + "/" + pair.second_id
      guard key.lexical_compare(previous) > 0 else {
        fail("out of order: " + previous + " then " + key)
      }
      previous = key
      assert_eq(expected.get(key), Some(pair.duration_seconds.to_int()))
      confirmed += 1
    }
    let same = check_bytes(encode_bookings(rows), current, current)
    assert_eq(same.exit_code(), 0)
    assert_eq(same.comparison.persisting, result.comparison.checked)
  }
  assert_true(confirmed > 0)
}

///|
test "swapping the old and candidate snapshots turns an introduction into a removal" {
  let raw = example("vancouver-conflict.json")
  let original = test_snapshot("2026a", "America/Vancouver")
  let candidate = test_snapshot("2026b", "America/Vancouver")
  let forward = check_bytes(raw, original, candidate)
  let reverse = check_bytes(raw, candidate, original)
  assert_eq(forward.new_overlaps().length(), 1)
  assert_eq(reverse.impact().introduced_conflicts, 0)
  assert_eq(reverse.impact().changed_events, forward.impact().changed_events)
}
