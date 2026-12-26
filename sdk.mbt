///|
/// A normalized reservation for a calendar importer. Local starts are wall times.
pub(all) enum Booking {
  Local(String, String, String, String, Int32)
  Utc(String, String, String, Int32)
}

///|
/// Hash the input bytes using the same algorithm as the CLI.
pub fn content_sha256(data : Bytes) -> String {
  @crypto.bytes_to_hex_string(@crypto.sha256(data))
}

///|
/// Convert typed rows into the portable, validated JSON input accepted by the CLI.
/// Local(id, resource, wall_start, tzid, seconds) or Utc(id, resource, start_z, seconds).
pub fn encode_bookings(bookings : Array[Booking]) -> Bytes raise InputError {
  if bookings.is_empty() || bookings.length() > max_events {
    raise InvalidInput("expected 1 to \{max_events} bookings")
  }
  let rows : Array[Json] = []
  for booking in bookings {
    let (id, resource, start, tzid, duration) = match booking {
      Local(id, r, s, zone, d) => (id, r, s, Some(zone), d)
      Utc(id, r, s, d) => (id, r, s, None, d)
    }
    let fields : Map[String, Json] = Map([])
    fields.set("event_id", Json::string(id))
    fields.set("resource_id", Json::string(resource))
    fields.set("start", Json::string(start))
    fields.set("duration_seconds", @json.to_json(duration))
    if tzid is Some(zone) {
      fields.set("anchor", Json::string("local"))
      fields.set("tzid", Json::string(zone))
    } else {
      fields.set("anchor", Json::string("utc"))
    }
    rows.push(Json::object(fields))
  }
  let doc : Json = { "schema_version": 1, "events": Json::array(rows) }
  let data = @utf8.encode(doc.stringify())
  ignore(parse_workload(data))
  data
}

///|
/// Callers supply bytes by zone ID, without needing to calculate any hashes.
/// Refuse a missing file, corrupt TZif or mismatched manifest before evaluating.
pub fn snapshot_from_bytes(
  manifest_bytes : Bytes,
  required : Array[String],
  files : Map[String, Bytes],
) -> Snapshot raise InputError {
  let manifest = parse_manifest(manifest_bytes)
  let zones : Map[String, ZoneInput] = Map([])
  for id in required {
    if zones.contains(id) {
      continue
    }
    let expected = match manifest.expected_hash(id) {
      Some(hash) => hash
      None => raise InvalidInput("no manifest entry for " + id)
    }
    let bytes = match files.get(id) {
      Some(bytes) => bytes
      None => raise InvalidInput("missing TZif bytes for " + id)
    }
    if bytes.length() > max_zone_bytes {
      raise InvalidInput("oversized TZif for " + id)
    }
    let actual = content_sha256(bytes)
    let loaded = verify_zone(expected, actual, bytes)
    if loaded is Err(issue) {
      raise InvalidInput(id + ": " + issue.code)
    }
    zones.set(id, {
      expected_hash: Some(expected),
      actual_hash: Some(actual),
      loaded,
    })
  }
  { manifest, manifest_sha256: content_sha256(manifest_bytes), zones, }
}

///|
/// Preflight a portable workload and bind the report to exactly those bytes.
pub fn check_bytes(
  data : Bytes,
  before : Snapshot,
  after : Snapshot,
  csv~ : Bool = false,
) -> CheckResult raise InputError {
  let work = if csv { parse_workload_csv(data) } else { parse_workload(data) }
  check(work, content_sha256(data), before, after)
}
