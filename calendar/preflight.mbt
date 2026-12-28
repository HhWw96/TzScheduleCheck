///|
fn snapshot(
  raw : Bytes,
  ids : Array[String],
  candidate : Bool,
  load_zone : (Bool, String) -> Bytes raise,
) -> @check.Snapshot raise {
  let meta = @check.parse_manifest(raw)
  let data : Map[String, Bytes] = Map([])
  for zone in ids {
    guard meta.expected_hash(zone) is Some(_) else {
      fail("zone unavailable: " + zone)
    }
    data.set(zone, load_zone(candidate, zone))
  }
  @check.snapshot_from_bytes(raw, ids, data)
}

///|
/// Normalize a complete iCalendar export and compare two pinned TZif snapshots.
/// The provider receives (is_candidate, zone_id) only for listed zones.
/// Date bounds apply to the effective local start and exclude the upper date.
/// Return the audit document and a status of 0 (clear), 1 (new overlaps) or
/// 2 (incomplete audit). Malformed files raise before a decision is available.
pub fn preflight(
  raw : Bytes,
  mapping : Bytes,
  old_manifest : Bytes,
  new_manifest : Bytes,
  load_zone : (Bool, String) -> Bytes raise,
  from_date~ : String = "",
  until_date~ : String = "",
  fosdem~ : Bool = false,
) -> (Json, Int32) raise {
  guard raw.length() <= 16 * 1024 * 1024 && mapping.length() <= 512 * 1024 else {
    fail("calendar or mapping exceeds size limit")
  }
  guard (from_date == "" && until_date == "") ||
    (
      !fosdem &&
      date_bound(from_date) &&
      date_bound(until_date) &&
      from_date < until_date
    ) else {
    fail("expected ordered date bounds, or no window")
  }
  guard @json.parse(@utf8.decode(mapping)) is Object(rooms) else {
    fail("expected a location-to-room object")
  }
  let doc = @ical.parse_calendar(@utf8.decode(raw))
  guard doc.length() == 1 && doc[0].kind == "VCALENDAR" else {
    fail("expected one VCALENDAR")
  }
  let input = available_zones(
    collect(doc[0], rooms, fosdem, from_date, until_date),
    @check.parse_manifest(old_manifest),
    @check.parse_manifest(new_manifest),
  )
  let normalized : Json = {
    "schema_version": 1,
    "events": Json::array(input.rows),
  }
  let data = @utf8.encode(normalized.stringify())
  let mut code = 2
  let mut report = Json::null()
  if !input.rows.is_empty() {
    let workload = @check.parse_workload(data)
    let before = snapshot(old_manifest, workload.zones(), false, load_zone)
    let after = snapshot(
      new_manifest,
      workload.zones(candidate=true),
      true,
      load_zone,
    )
    let result = @check.check_bytes(data, before, after)
    report = result.report_json()
    if input.issues.is_empty() {
      code = result.exit_code()
    }
  }
  if input.rows.is_empty() && input.issues.is_empty() {
    code = 0
  }
  let answer : Json = {
    "version": @json.to_json(@check.version),
    "window": if until_date == "" {
      Json::null()
    } else {
      Json::array([Json::string(from_date), Json::string(until_date)])
    },
    "scope": Json::string(
      if fosdem {
        "schedule_only"
      } else {
        "mapped_resources"
      },
    ),
    "calendar_sha256": @json.to_json(@check.content_sha256(raw)),
    "mapping_sha256": @json.to_json(@check.content_sha256(mapping)),
    "normalized_sha256": @json.to_json(@check.content_sha256(data)),
    "complete": @json.to_json(code != 2),
    "exit_code": @json.to_json(code),
    "included": @json.to_json(input.rows.length()),
    "audit": Json::array(input.log),
    "issues": Json::array(input.issues),
    "report": report,
  }
  (answer, code)
}
