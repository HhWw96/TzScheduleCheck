///|
fn fixture_options(name : String, format~ : String = "json") -> CheckOptions {
  {
    old: if name.has_prefix("pycon-") {
      "examples/tzdb/2024b"
    } else {
      "examples/tzdb/2026a"
    },
    new_: if name.has_prefix("pycon-") {
      "examples/tzdb/2025a"
    } else {
      "examples/tzdb/2026b"
    },
    workload: "examples/" + name,
    input_format: format,
    json: true,
  }
}

///|
test "CLI takes each option once in any order with predictable defaults" {
  let cfg = options([
    "check", "--workload", "日程 a.json", "--new", "after", "--old", "before",
  ])
  assert_eq(cfg.old, "before")
  assert_eq(cfg.new_, "after")
  assert_eq(cfg.workload, "日程 a.json")
  assert_false(cfg.json)
  assert_eq(cfg.input_format, "json")
  let csv = options([
    "check", "--input-format", "csv", "--old", "a", "--format", "json", "--workload",
    "c", "--new", "b",
  ])
  assert_true(csv.json)
  assert_eq(csv.input_format, "csv")
  assert_true(usage().contains("--input-format"))
  assert_true(usage().contains("2 incomplete"))
}

///|
test "CLI flags reject missing values, duplicates, unknown formats and subcommands" {
  let samples : Array[Array[String]] = [
    [],
    ["run"],
    ["check"],
    ["check", "--old"],
    ["check", "--old", ""],
    ["check", "--new", "--old"],
    ["check", "--old", "a", "--new", "b"],
  ]
  let base = ["check", "--old", "a", "--new", "b", "--workload", "file"]
  for
    extra in [
      ["--old", "b"],
      ["--workload", "file"],
      ["--new", "b"],
      ["--input-format", "ics"],
      ["--format", "csv"],
      ["--bad", "json"],
      ["--format", "json", "--format", "text"],
      ["--input-format", "csv", "--input-format", "csv"],
    ] {
    samples.push(base + extra)
  }
  for sample in samples {
    let code = try {
      ignore(options(sample[:]))
      ""
    } catch {
      ErrorWithCode(code, _) => code
    }
    assert_eq(code, "bad_arguments")
  }
}

///|
test "CLI validates both file adapters using the same PyCon schedule" {
  let a = run_check(fixture_options("pycon-us-2025-tutorials.json"))
  let b = run_check(
    fixture_options("pycon-us-2025-tutorials.csv", format="csv"),
  )
  assert_eq(a.resolved_both, 24)
  assert_eq(a.resolved_both, b.resolved_both)
  assert_eq(b.input_format, "csv")
  assert_eq(a.exit_code(), 0)
  assert_eq(b.exit_code(), 0)
  assert_false(a.workload_sha256 == b.workload_sha256)
  assert_eq(a.before.manifest_sha256, b.before.manifest_sha256)
  assert_eq(a.after.manifest_sha256, b.after.manifest_sha256)
}

///|
test "CLI distinguishes a missing input, a malformed schedule and missing snapshots" {
  let cfg = fixture_options("vancouver-conflict.json")
  for
    (o, expected) in [
      ({ ..cfg, workload: "examples/no-such-file", }, "workload_read_error"),
      ({ ..cfg, workload: cfg.old + "/manifest.json", }, "invalid_workload"),
      ({ ..cfg, old: "examples", }, "manifest_read_error"),
      ({ ..cfg, new_: "examples", }, "manifest_read_error"),
    ] {
    let actual = try {
      ignore(run_check(o))
      ""
    } catch {
      ErrorWithCode(code, _) => code
    }
    assert_eq(actual, expected)
  }
  assert_true(
    read_file(cfg.old, "manifest.json", 1).error().contains("exceeds"),
  )
  assert_true(read_file(cfg.old, "", 10000).error().contains("regular file"))
}

///|
test "CLI keeps absent manifest entries distinct from missing TZif files" {
  let cfg = fixture_options("vancouver-control.json")
  let meta = load_snapshot(cfg.old, [], "old").manifest
  let unlisted = load_zone(cfg.old, meta, "Unknown/City")
  assert_true(unlisted.expected_hash is None)
  guard unlisted.loaded is Err(e) else { fail("accepted unlisted zone") }
  assert_eq(e.code, "zone_not_in_manifest")
  let missing = load_zone("examples", meta, "America/Vancouver")
  assert_true(missing.expected_hash is Some(_))
  assert_true(missing.actual_hash is None)
  guard missing.loaded is Err(problem) else { fail("accepted missing zone") }
  assert_eq(problem.code, "zone_read_error")
}

///|
test "CLI reports the upgrade and the repair against the same snapshots" {
  let conflict = run_check(fixture_options("vancouver-conflict.json"))
  let repair = run_check(fixture_options("vancouver-fixed.json"))
  assert_eq(conflict.exit_code(), 1)
  assert_eq(repair.exit_code(), 0)
  assert_eq(conflict.new_overlaps()[0].duration_seconds, 900L)
  assert_eq(conflict.before.manifest_sha256, repair.before.manifest_sha256)
  assert_eq(conflict.after.manifest_sha256, repair.after.manifest_sha256)
  assert_false(conflict.workload_sha256 == repair.workload_sha256)
}
