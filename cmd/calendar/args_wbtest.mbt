///|
fn demo_args(name : String) -> Array[String] {
  [
    "scripts/calendar/weekly/" + name + ".ics",
    "scripts/calendar/rooms.json",
    "examples/tzdb/2026a",
    "examples/tzdb/2026b",
  ]
}

///|
test "calendar CLI accepts exactly a complete window or a single named profile" {
  let args = demo_args("original")
  let (_, original) = run(args[:])
  assert_eq(original, 1)
  let just_second = args + ["2026-11-09", "2026-11-10"]
  let (_, conflict) = run(just_second[:])
  assert_eq(conflict, 1)
  let just_first = args + ["2026-11-02", "2026-11-09"]
  let (_, clear) = run(just_first[:])
  assert_eq(clear, 0)
  let (_, partial) = run(demo_args("unmatched")[:])
  assert_eq(partial, 2)
}

///|
test "calendar CLI rejects missing files and surplus or empty arguments" {
  let base = demo_args("original")
  for
    args in [
      [],
      ["a", "b", "c"],
      demo_args("missing"),
      base + [""],
      base + ["", ""],
      base + ["2026-11-09"],
      base + ["--fosdem-2026", ""],
      base + ["2026-11-09", "2026-11-10", "", "extra"],
    ] {
    let rejected = try {
      ignore(run(args[:]))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
  assert_true(file(base[0], 1).is_empty())
  assert_true(file(base[2], 1024).is_empty())
}
