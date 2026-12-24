///|
extern "js" fn example(name : String) -> Bytes =
  #| (name) => new Uint8Array(require("node:fs").readFileSync("examples/" + name))

///|
extern "js" fn hash_example(bytes : Bytes) -> String =
  #| (bytes) => require("node:crypto").createHash("sha256").update(bytes).digest("hex")

///|
fn test_snapshot(release : String, tzid : String) -> Snapshot raise InputError {
  let prefix = "tzdb/" + release + "/"
  let data = example(prefix + "manifest.json")
  let manifest = parse_manifest(data)
  let zones : Map[String, ZoneInput] = Map([])
  if manifest.expected_hash(tzid) is Some(expected) {
    let raw = example(prefix + "zones/" + tzid)
    let sha = hash_example(raw)
    zones.set(tzid, {
      expected_hash: Some(expected),
      actual_hash: Some(sha),
      loaded: verify_zone(expected, sha, raw),
    })
  }
  { manifest, manifest_sha256: hash_example(data), zones, }
}

///|
fn check_room(name : String) -> CheckResult raise InputError {
  let data = example("vancouver-" + name + ".json")
  check(
    parse_workload(data),
    hash_example(data),
    test_snapshot("2026a", "America/Vancouver"),
    test_snapshot("2026b", "America/Vancouver"),
  )
}

///|
test "two local shifts preserve adjacency" {
  let r = check_room("control")
  assert_eq(r.exit_code(), 0)
  assert_eq(r.impact().changed_events, 2)
  assert_eq(r.new_overlaps().length(), 0)
}

///|
test "a UTC reservation creates a new pair but does not move" {
  let r = check_room("conflict")
  let found = r.new_overlaps()
  assert_eq(r.exit_code(), 1)
  assert_eq(r.impact().changed_events, 2)
  assert_eq(found.length(), 1)
  assert_eq(found[0].first_id, "local-a")
  assert_eq(found[0].second_id, "simulated-utc")
  assert_eq(found[0].start_utc, "2026-11-17T18:15:00Z")
  assert_eq(found[0].duration_seconds, 900L)
  found.clear()
  assert_eq(r.impact().introduced_conflicts, 1)
}

///|
test "adjusted occupancy is half-open" {
  let r = check_room("fixed")
  assert_eq(r.exit_code(), 0)
  assert_true(r.impact().complete)
}

///|
test "replay of an existing conflict is not a new pair" {
  let data = example("vancouver-conflict.json")
  let snap = test_snapshot("2026b", "America/Vancouver")
  let r = check(parse_workload(data), hash_example(data), snap, snap)
  assert_eq(r.exit_code(), 0)
  assert_eq(r.comparison.persisting, 1)
  assert_eq(r.impact().changed_events, 0)
}

///|
test "fold and gap require review on each side" {
  let snap = test_snapshot("2024b", "America/New_York")
  let data = example("dst.json")
  let r = check(parse_workload(data), hash_example(data), snap, snap)
  assert_eq(r.exit_code(), 2)
  assert_eq(r.impact().unresolved_events, 2)
  let issues = r.review_issues()
  assert_eq(issues.length(), 4)
  assert_eq(issues[0].side, "old")
  assert_eq(issues[0].code, "fold_requires_policy")
  assert_eq(issues[0].candidates_utc.length(), 2)
  assert_eq(issues[3].code, "gap")
}

///|
test "old UTC mismatch blocks approval" {
  let data = @utf8.encode(
    (
      #|{"schema_version":1,"events":[{"event_id":"x","resource_id":"r","anchor":"utc","start":"2026-01-01T10:00:00Z","duration_seconds":60,"baseline":{"start_utc":"2026-01-01T11:00:00Z","end_utc":"2026-01-01T11:01:00Z"}}]}
    ),
  )
  let snap = test_snapshot("2024b", "")
  let r = check(parse_workload(data), hash_example(data), snap, snap)
  assert_eq(r.exit_code(), 2)
  assert_eq(r.review_issues()[0].code, "baseline_mismatch")
  assert_eq(r.impact().unresolved_events, 1)
}

///|
test "truncation has priority even if every interval was resolved" {
  let rows : Array[String] = []
  for i in 0..<318 {
    rows.push(
      (
        $|{"event_id":"e\{i}","resource_id":"r","anchor":"utc","start":"2026-01-01T10:00:00Z","duration_seconds":60}
      ),
    )
  }
  let data = @utf8.encode(
    "{\"schema_version\":1,\"events\":[" + rows.join(",") + "]}",
  )
  let s = test_snapshot("2024b", "")
  let r = check(parse_workload(data), hash_example(data), s, s)
  assert_true(r.impact().truncated)
  assert_eq(r.impact().unresolved_events, 0)
  assert_eq(r.review_issues().length(), 0)
  assert_eq(r.exit_code(), 2)
}
