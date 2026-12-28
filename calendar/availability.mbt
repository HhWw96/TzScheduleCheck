///|
/// Check availability independently of event parsing. If one zone is unknown,
/// keep verified rows in other zones and let the outer review status win.
fn available_zones(
  input : Imported,
  old : @check.Manifest,
  current : @check.Manifest,
) -> Imported raise {
  let rows : Array[Json] = []
  let missing : Map[String, String] = Map([])
  for row in input.rows {
    guard row is Object(fields) && fields.get("event_id") is Some(String(id)) else {
      fail("invalid row")
    }
    if fields.get("tzid") is Some(String(zone)) &&
      (old.expected_hash(zone) is None || current.expected_hash(zone) is None) {
      missing.set(id, zone)
    } else {
      rows.push(row)
    }
  }
  if !missing.is_empty() {
    for item in input.log {
      guard item is Object(info) else { fail("missing audit record") }
      let key = match info.get("event_id") {
        Some(id) => Some(id)
        None => info.get("uid")
      }
      if key is Some(String(id)) && missing.get(id) is Some(zone) {
        info.set("state", "review")
        info.set("reason", Json::string("unavailable time zone: " + zone))
        input.issues.push(item)
      }
    }
    if input.issues.is_empty() {
      fail("missing time zone")
    }
  }
  { ..input, rows, }
}
