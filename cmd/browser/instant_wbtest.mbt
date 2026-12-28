///|
extern "js" fn point_file(path : String) -> Bytes =
  #| p => new Uint8Array(require('node:fs').readFileSync('examples/tzdb/'+p))

///|
test "the browser projects a UTC instant and rejects invalid dates and unverified bytes" {
  let a = point_file("2026a/manifest.json")
  let b = point_file("2026b/manifest.json")
  let x = point_file("2026a/zones/America/Vancouver")
  let y = point_file("2026b/zones/America/Vancouver")
  let when_ = "2026-11-23T07:30:00Z"
  let ok = render_instant(when_, a, b, x, y)
  assert_true(
    ok.contains("2026-11-22T23:30:00") && ok.contains("2026-11-23T00:30:00"),
  )
  for
    failure in [
      render_instant(when_, a, b, y, x),
      render_instant("2026-02-29T20:00:00Z", a, b, x, y),
    ] {
    assert_true(failure.contains("\"exit_code\":2"))
  }
}
