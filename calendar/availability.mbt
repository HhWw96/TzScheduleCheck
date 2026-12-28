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
    for i, item in input.log {
      let id = item.event_id.unwrap_or(item.uid)
      if missing.get(id) is Some(zone) {
        let issue = {
          ..item,
          state: "review",
          reason: Some("unavailable time zone: " + zone),
        }
        input.log[i] = issue
        input.issues.push(issue)
      }
    }
    if input.issues.is_empty() {
      fail("missing time zone")
    }
  }
  { ..input, rows, }
}
