///|
fn object(value : Json, context : String) -> Map[String, Json] raise InputError {
  match value {
    Object(fields) => fields
    _ => raise InvalidInput("\{context}: expected an object")
  }
}

///|
fn field(
  fields : Map[String, Json],
  key : String,
  context : String,
) -> Json raise InputError {
  match fields.get(key) {
    Some(value) => value
    None => raise InvalidInput("\{context}: missing \{key}")
  }
}

///|
fn string_field(
  fields : Map[String, Json],
  key : String,
  context : String,
) -> String raise InputError {
  match field(fields, key, context) {
    String(text) => text
    _ => raise InvalidInput("\{context}.\{key}: expected a string")
  }
}

///|
fn integer_field(
  fields : Map[String, Json],
  key : String,
  context : String,
  limit : Int32,
) -> Int32 raise InputError {
  let error = InvalidInput(
    "\{context}.\{key}: expected a decimal integer from 1 to \{limit}",
  )
  let digits = match field(fields, key, context) {
    Number(_, repr=Some(digits)) => digits
    _ => raise error
  }
  decimal_value(digits, limit, error)
}

///|
fn decimal_value(
  digits : String,
  limit : Int32,
  error : InputError,
) -> Int32 raise InputError {
  let mut result = 0
  for char in digits {
    if char < '0' || char > '9' {
      raise error
    }
    result = result * 10 + char.to_int() - '0'.to_int()
    if result > limit {
      raise error
    }
  }
  if result == 0 {
    raise error
  }
  result
}

///|
fn fields_only(
  fields : Map[String, Json],
  allowed : Array[String],
  context : String,
) -> Unit raise InputError {
  for key, _ in fields {
    if !allowed.contains(key) {
      raise InvalidInput(
        "\{context}: unexpected field \{Json::string(key).stringify()}",
      )
    }
  }
}

///|
/// Bound nesting before invoking the generic JSON parser. Quotes and escapes
/// are tracked here; the parser still decides whether the document is valid.
fn check_json_depth(text : String, context : String) -> Unit raise InputError {
  let mut depth = 0
  let mut inside_string = false
  let mut escaped = false
  for ch in text {
    if inside_string {
      if escaped {
        escaped = false
      } else if ch == '\\' {
        escaped = true
      } else if ch == '"' {
        inside_string = false
      }
    } else {
      match ch {
        '"' => inside_string = true
        '[' | '{' => {
          depth += 1
          if depth > 12 {
            raise InvalidInput("\{context}: JSON nesting exceeds 12")
          }
        }
        ']' | '}' => {
          depth -= 1
          if depth < 0 {
            raise InvalidInput("\{context}: unbalanced JSON")
          }
        }
        _ => ()
      }
    }
  }
}

///|
fn parse_json(
  bytes : Bytes,
  limit : Int32,
  label : String,
) -> Json raise InputError {
  if bytes.length() > limit {
    raise InvalidInput("\{label}: exceeds \{limit} bytes")
  }
  let text = @utf8.decode(bytes[:], ignore_bom=true) catch {
    _ => raise InvalidInput("\{label}: invalid UTF-8")
  }
  check_json_depth(text, label)
  @json.parse(text[:], reject_duplicate_keys=true, preserve_number_repr=true) catch {
    err => raise InvalidInput("\{label}: \{err.to_string()}")
  }
}

///|
fn is_alpha(ch : Char) -> Bool {
  ('A' <= ch && ch <= 'Z') || ('a' <= ch && ch <= 'z')
}

///|
fn is_digit(ch : Char) -> Bool {
  '0' <= ch && ch <= '9'
}

///|
fn is_release(text : String) -> Bool {
  if text.length() != 5 {
    return false
  }
  let mut at = 0
  for ch in text {
    if at < 4 {
      if !is_digit(ch) {
        return false
      }
    } else if ch < 'a' || ch > 'z' {
      return false
    }
    at += 1
  }
  at == 5
}

///|
fn is_sha256(text : String) -> Bool {
  if text.length() != 64 {
    return false
  }
  for ch in text {
    if !is_digit(ch) && (ch < 'a' || ch > 'f') {
      return false
    }
  }
  true
}

///|
/// Restrict TZIDs to safe relative path segments. In particular a segment can
/// never be a dot, double dot, drive name, or absolute path.
fn valid_tzid(text : String) -> Bool {
  if text.length() > 100 || text.is_empty() {
    return false
  }
  let mut at_start = true
  for ch in text {
    if at_start {
      if !is_alpha(ch) && !is_digit(ch) {
        return false
      }
      at_start = false
    } else if ch == '/' {
      at_start = true
    } else if !is_alpha(ch) &&
      !is_digit(ch) &&
      ch != '_' &&
      ch != '+' &&
      ch != '-' {
      return false
    }
  }
  !at_start
}

///|
fn valid_id(text : String) -> Bool {
  if text.trim().is_empty() || text.length() > 128 {
    return false
  }
  for ch in text {
    let n = ch.to_int()
    if n < 32 ||
      (127 <= n && n <= 159) ||
      n == 0x2028 ||
      n == 0x2029 ||
      (0xD800 <= n && n <= 0xDFFF) {
      return false
    }
  }
  true
}

///|
pub fn parse_manifest(bytes : Bytes) -> Manifest raise InputError {
  let fields = object(
    parse_json(bytes, max_manifest_bytes, "manifest"),
    "manifest",
  )
  fields_only(fields, ["schema_version", "release", "zones"], "manifest")
  ignore(integer_field(fields, "schema_version", "manifest", 1))
  let release = string_field(fields, "release", "manifest")
  if !is_release(release) {
    raise InvalidInput(
      "manifest.release: expected an IANA release such as 2025a",
    )
  }
  let rows = object(field(fields, "zones", "manifest"), "manifest.zones")
  if rows.length() > max_manifest_zones {
    raise InvalidInput("manifest.zones: at most \{max_manifest_zones} entries")
  }
  let zones : Map[String, String] = Map([])
  for name, value in rows {
    if !valid_tzid(name) {
      raise InvalidInput(
        "manifest.zones: invalid TZID \{Json::string(name).stringify()}",
      )
    }
    match value {
      String(hash) if is_sha256(hash) => zones.set(name, hash)
      _ =>
        raise InvalidInput("manifest.zones.\{name}: expected lowercase SHA-256")
    }
  }
  { release, zones, }
}

///|
fn parse_fold(
  fields : Map[String, Json],
  key : String,
  context : String,
) -> FoldChoice? raise InputError {
  match fields.get(key) {
    None => None
    Some(String("earlier")) => Some(Earlier)
    Some(String("later")) => Some(Later)
    _ => raise InvalidInput("\{context}.\{key}: expected earlier or later")
  }
}

///|
fn parse_civil(
  text : String,
  context : String,
) -> @tztypes.LocalDateTime raise InputError {
  match @tzif.parse_iso_local(text) {
    Ok(civil) if civil.year >= 1970 && civil.year <= 2099 && civil.second < 60 =>
      civil
    _ =>
      raise InvalidInput(
        "\{context}: expected YYYY-MM-DDTHH:MM:SS (1970–2099)",
      )
  }
}

///|
fn parse_tzid(
  fields : Map[String, Json],
  key : String,
  context : String,
) -> String? raise InputError {
  match fields.get(key) {
    None => None
    Some(String(name)) if valid_tzid(name) => Some(name)
    _ => raise InvalidInput("\{context}.\{key}: expected a valid IANA TZID")
  }
}

///|
fn parse_start(
  fields : Map[String, Json],
  context : String,
  text : String,
) -> Start raise InputError {
  let zone = parse_tzid(fields, "tzid", context)
  let anchor = string_field(fields, "anchor", context)
  match anchor {
    "local" => {
      let tzid = match zone {
        Some(name) => name
        None => raise InvalidInput("\{context}.tzid: required for local start")
      }
      let fold = parse_fold(fields, "fold", context)
      Local(parse_civil(text, "\{context}.start"), tzid, fold)
    }
    "utc" => {
      if fields.contains("fold") {
        raise InvalidInput(
          "\{context}.fold: only local events can select a fold",
        )
      }
      match @tzif.parse_iso_utc(text) {
        Ok(seconds) if seconds >= 0L && seconds < 4102444800L =>
          Utc(seconds, zone)
        _ =>
          raise InvalidInput(
            "\{context}.start: expected YYYY-MM-DDTHH:MM:SSZ (1970–2099)",
          )
      }
    }
    _ => raise InvalidInput("\{context}.anchor: expected local or utc")
  }
}

///|
fn parse_end(
  fields : Map[String, Json],
  start : Start,
  context : String,
) -> End raise InputError {
  match (fields.contains("end"), fields.contains("duration_seconds")) {
    (false, true) => {
      if fields.contains("end_fold") {
        raise InvalidInput("\{context}.end_fold: requires a wall-clock end")
      }
      Elapsed(
        integer_field(fields, "duration_seconds", context, max_duration_seconds),
      )
    }
    (true, false) => {
      guard start is Local(_, _, _) else {
        raise InvalidInput(
          "\{context}.end: only local events can specify a wall-clock end",
        )
      }
      let text = string_field(fields, "end", context)
      WallEnd(
        parse_civil(text, "\{context}.end"),
        text,
        parse_fold(fields, "end_fold", context),
      )
    }
    _ =>
      raise InvalidInput(
        "\{context}: provide exactly one of duration_seconds and end",
      )
  }
}

///|
fn parse_baseline(
  fields : Map[String, Json],
  context : String,
) -> Baseline? raise InputError {
  guard fields.get("baseline") is Some(value) else { return None }
  let scope = "\{context}.baseline"
  let saved = object(value, scope)
  fields_only(saved, ["start_utc", "end_utc"], scope)
  let start = string_field(saved, "start_utc", scope)
  let end = string_field(saved, "end_utc", scope)
  match (@tzif.parse_iso_utc(start), @tzif.parse_iso_utc(end)) {
    (Ok(start), Ok(end)) if end > start => Some({ start, end, })
    _ =>
      raise InvalidInput(
        "\{scope}: expected increasing YYYY-MM-DDTHH:MM:SSZ endpoints",
      )
  }
}

///|
pub fn parse_workload(bytes : Bytes) -> Workload raise InputError {
  let fields = object(
    parse_json(bytes, max_workload_bytes, "workload"),
    "workload",
  )
  fields_only(fields, ["schema_version", "events"], "workload")
  ignore(integer_field(fields, "schema_version", "workload", 1))
  let rows = match field(fields, "events", "workload") {
    Array(rows) => rows
    _ =>
      raise InvalidInput("workload.events: expected 1 to \{max_events} events")
  }
  parse_events(rows, "json")
}

///|
fn parse_events(
  rows : Array[Json],
  input_format : String,
) -> Workload raise InputError {
  if rows.is_empty() || rows.length() > max_events {
    raise InvalidInput("workload.events: expected 1 to \{max_events} events")
  }
  let events : Array[Event] = []
  let ids : Map[String, Bool] = Map([])
  let zones : Map[String, Bool] = Map([])
  let new_zones : Map[String, Bool] = Map([])
  for row in rows {
    let context = "events[\{events.length()}]"
    let fields = object(row, context)
    fields_only(
      fields,
      [
        "event_id", "resource_id", "anchor", "start", "duration_seconds", "tzid",
        "fold", "baseline", "end", "end_fold", "new_tzid",
      ],
      context,
    )
    let id = string_field(fields, "event_id", context)
    let resource = string_field(fields, "resource_id", context)
    if !valid_id(id) || !valid_id(resource) {
      raise InvalidInput("\{context}: invalid event_id or resource_id")
    }
    if ids.contains(id) {
      raise InvalidInput(
        "\{context}: duplicate event_id \{Json::string(id).stringify()}",
      )
    }
    ids.set(id, true)
    let start_text = string_field(fields, "start", context)
    let start = parse_start(fields, context, start_text)
    let end = parse_end(fields, start, context)
    let new_tzid = parse_tzid(fields, "new_tzid", context)
    if new_tzid is Some(_) && start.tzid() is None {
      raise InvalidInput("\{context}.new_tzid: requires the old tzid")
    }
    let baseline = parse_baseline(fields, context)
    let event = { id, resource, start, start_text, end, baseline, new_tzid, }
    if event.timezone(false) is Some(name) {
      zones.set(name, true)
    }
    if event.timezone(true) is Some(name) {
      new_zones.set(name, true)
    }
    if zones.length() > max_workload_zones ||
      new_zones.length() > max_workload_zones {
      raise InvalidInput(
        "workload: at most \{max_workload_zones} distinct TZIDs per snapshot",
      )
    }
    events.push(event)
  }
  events.sort_by((a, b) => a.id.lexical_compare(b.id))
  {
    events,
    input_format,
    zone_ids: sorted_zones(zones),
    new_zone_ids: sorted_zones(new_zones),
  }
}

///|
fn sorted_zones(zones : Map[String, Bool]) -> Array[String] {
  let zone_ids : Array[String] = []
  for name, _ in zones {
    zone_ids.push(name)
  }
  zone_ids.sort_by(String::lexical_compare)
  zone_ids
}
