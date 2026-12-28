///|
fn expect_workload_error(data : String) -> Unit raise {
  let error = try {
    ignore(parse_workload(@utf8.encode(data)))
    ""
  } catch {
    InvalidInput(message) => message
  }
  assert_false(error.is_empty())
}

///|
test "JSON validation rejects duplicate members, unexpected types and overdeep documents" {
  for
    bad in [
      "[]", "}", "null", "[[[[[[[[[[[[[0]]]]]]]]]]]]]", "{\"schema_version\":1,\"schema_version\":1,\"events\":[]}",
      "{\"schema_version\":1,\"events\":{}}", "{\"schema_version\":1,\"events\":[\"booking\"]}",
      "{\"schema_version\":\"1\",\"events\":[]}", "{\"schema_version\":1.0,\"events\":[]}",
      "{\"schema_version\":1,\"events\":[],\"silent\":true}",
    ] {
    expect_workload_error(bad)
  }
  let valid = encode_bookings([
    Utc("escaped-\"[[[{{{", "r", "2026-01-01T00:00:00Z", 1),
  ])
  assert_eq(parse_workload(valid).events[0].id, "escaped-\"[[[{{{")
}

///|
test "event validation distinguishes a wall end, elapsed duration and saved interval" {
  let prefix = "{\"schema_version\":1,\"events\":[{\"event_id\":\"a\",\"resource_id\":\"r\","
  for
    fields in [
      "", "\"anchor\":\"utc\",\"start\":\"2026-11-09T23:30:00Z\",\"end\":\"2026-11-10T00:00:00\"",
      "\"anchor\":\"utc\",\"start\":\"2026-11-09T23:30:00Z\",\"duration_seconds\":60,\"fold\":\"earlier\"",
      "\"anchor\":\"utc\",\"start\":\"2026-11-09T23:30:00Z\",\"duration_seconds\":60,\"new_tzid\":\"America/Vancouver\"",
      "\"anchor\":\"utc\",\"start\":\"2026-11-09T23:30:00Z\",\"duration_seconds\":60,\"baseline\":{\"start_utc\":\"2026-11-09T23:30:00Z\",\"end_utc\":\"2026-11-09T22:00:00Z\"}",
      "\"anchor\":\"floating\",\"start\":\"2026-11-09T23:30:00\",\"duration_seconds\":60",
    ] {
    expect_workload_error(prefix + fields + "}]}")
  }
  let wall = prefix +
    "\"anchor\":\"local\",\"start\":\"2026-11-09T23:30:00\",\"tzid\":\"America/Vancouver\","
  for
    tail in [
      "\"duration_seconds\":60,\"end\":\"2026-11-10T00:00:00\"", "\"duration_seconds\":60,\"end_fold\":\"later\"",
      "\"end\":\"2026-11-10T00:00:00\",\"end_fold\":\"first\"", "\"duration_seconds\":604801",
      "\"duration_seconds\":0", "\"end\":\"invalid\"", "\"duration_seconds\":1.1",
    ] {
    expect_workload_error(wall + tail + "}]}")
  }
}

///|
test "manifest requires an unambiguous zone name, version and lowercase digest" {
  let expected = content_sha256(b"example")
  for
    (release, tzid, hash) in [
      ("2025A", "America/Toronto", expected),
      ("202a", "America/Toronto", expected),
      ("202xa", "America/Toronto", expected),
      ("2025a", "America/", expected),
      ("2025a", "America//Toronto", expected),
      ("2025a", "America/Toronto", "xyz"),
      ("2025a", "America/Toronto", "A" + expected[1:].to_owned()),
    ] {
    let raw =
      $|{"schema_version":1,"release":"\{release}","zones":{"\{tzid}":"\{hash}"}}
    let rejected = try {
      ignore(parse_manifest(@utf8.encode(raw)))
      false
    } catch {
      InvalidInput(_) => true
    }
    assert_true(rejected)
  }
}

///|
test "snapshot loading distinguishes a byte mismatch from a malformed TZif file" {
  let id = "America/Vancouver"
  let zone = example("tzdb/2026a/zones/" + id)
  let real = content_sha256(zone)
  guard verify_zone(real, real, zone) is Ok(_) else {
    fail("valid zone rejected")
  }
  let wrong = b"TZif"
  let other = content_sha256(wrong)
  guard verify_zone(real, other, wrong) is Err(mismatch) else {
    fail("digest ignored")
  }
  assert_eq(mismatch.code, "zone_digest_mismatch")
  guard verify_zone(other, other, wrong) is Err(invalid) else {
    fail("truncated data accepted")
  }
  assert_eq(invalid.code, "invalid_tzif")
}
