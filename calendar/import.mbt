///|
priv struct Imported {
  from_date : String
  until_date : String
  rows : Array[Json]
  log : Array[Occurrence]
  issues : Array[Occurrence]
}

///|
fn property(event : @model.Component, name : String) -> @text.ContentLine raise {
  let fields = event.properties_named(name)
  guard fields.length() == 1 && !fields[0].value.trim().is_empty() else {
    fail("missing or repeated " + name)
  }
  fields[0]
}

///|
fn time(raw : String) -> String raise {
  let utc = raw.has_suffix("Z")
  guard raw.length() == (if utc { 16 } else { 15 }) && raw[8] == 'T' else {
    fail("expected DATE-TIME with seconds")
  }
  ignore(@model.parse_single_date_time(raw, @model.ZoneTable::empty()))
  raw[:4].to_owned() +
  "-" +
  raw[4:6].to_owned() +
  "-" +
  raw[6:11].to_owned() +
  ":" +
  raw[11:13].to_owned() +
  ":" +
  raw[13:].to_owned()
}

///|
fn zone_of(line : @text.ContentLine, fosdem : Bool) -> String? raise {
  if line.params.filter(p => p.name == "TZID").length() > 1 {
    fail("multiple time zones")
  }
  for param in line.params {
    if param.name != "TZID" &&
      !(param.name == "VALUE" && param.value == "DATE-TIME") {
      fail("unsupported time parameter")
    }
  }
  let zone = line.param("TZID")
  if fosdem {
    guard zone is None && !line.value.has_suffix("Z") else {
      fail("unexpected FOSDEM time")
    }
    return Some("Europe/Brussels")
  }
  if line.value.has_suffix("Z") {
    if zone is Some(_) {
      fail("UTC with TZID")
    }
    return None
  }
  guard zone is Some(id) && id != "" else { fail("missing time zone") }
  zone
}

///|
fn interval(
  event : @model.Component,
  id : String,
  rooms : Map[String, Json],
  fosdem : Bool,
  week : Int32,
) -> Json raise {
  let location = @text.unescape_value(property(event, "LOCATION").value)
  guard rooms.get(location) is Some(String(room)) && !room.trim().is_empty() else {
    fail("unmapped LOCATION")
  }
  let start = property(event, "DTSTART")
  if fosdem &&
    (
      property(event, "TZID").value != "Europe-Brussels" ||
      !id.has_suffix("@fosdem-2026@fosdem.org") ||
      property(event, "STATUS").value != "CONFIRMED"
    ) {
    fail("wrong FOSDEM fields")
  }
  let zone = zone_of(start, fosdem)
  let out : Map[String, Json] = Map([])
  out.set("event_id", Json::string(id))
  out.set("resource_id", Json::string(room))
  out.set("start", Json::string(shifted(start.value, week)))
  match zone {
    Some(name) => {
      out.set("anchor", "local")
      out.set("tzid", Json::string(name))
    }
    None => out.set("anchor", "utc")
  }
  if event.property("DTEND") is Some(_) {
    if event.property("DURATION") is Some(_) {
      fail("both DTEND and DURATION")
    }
    let finish = property(event, "DTEND")
    guard zone_of(finish, fosdem) == zone else {
      fail("mismatched start/end zones")
    }
    let end = shifted(finish.value, week)
    if zone is Some(_) {
      out.set("end", Json::string(end))
    } else {
      let zones = @model.ZoneTable::empty()
      let delta = @model.parse_single_date_time(finish.value, zones).instant_seconds() -
        @model.parse_single_date_time(start.value, zones).instant_seconds()
      guard delta > 0L && delta <= 604800L else { fail("invalid UTC duration") }
      out.set("duration_seconds", @json.to_json(delta.to_int()))
    }
  } else {
    let d = property(event, "DURATION")
    guard d.value.has_prefix("PT") else { fail("use elapsed time PT...") }
    let n = @model.parse_duration(d.value, line_no=d.line_no, raw=d.value)
    guard n > 0L && n <= 604800L else { fail("invalid duration") }
    out.set("duration_seconds", @json.to_json(n.to_int()))
  }
  let row = Json::object(out)
  let single : Json = { "schema_version": 1, "events": [row] }
  ignore(@check.parse_workload(@utf8.encode(single.stringify())))
  row
}
