///|
extern "js" fn sample(path : String) -> Bytes =
  #| path => new Uint8Array(require("node:fs").readFileSync(path))

///|
test "browser adapter returns the same audit without Node file access in the engine" {
  let a = "examples/tzdb/2026a/"
  let b = "examples/tzdb/2026b/"
  let zone = "zones/America/Vancouver"
  for
    (name, code) in [
      ("original", 1),
      ("cancelled", 0),
      ("moved", 0),
      ("unmatched", 2),
    ] {
    let raw = compare(
      sample("scripts/calendar/weekly/" + name + ".ics"),
      sample("scripts/calendar/rooms.json"),
      sample(a + "manifest.json"),
      sample(b + "manifest.json"),
      sample(a + zone),
      sample(b + zone),
    )
    let expected = sample("scripts/calendar/replays/" + name + ".json")
    assert_true(@json.parse(raw) == @json.parse(@utf8.decode(expected)))
    assert_true(raw.contains("\"exit_code\":" + code.to_string()))
  }
  let failure = compare(b"", b"", b"", b"", b"", b"")
  assert_true(failure.contains("\"exit_code\":2"))
}
