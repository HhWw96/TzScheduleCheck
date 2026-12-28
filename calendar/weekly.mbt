///|
/// Calendar expansion works on wall labels. Conversion to UTC happens only
/// after cancellation, substitution and start-date filtering.
fn shifted(value : String, week : Int32) -> String raise {
  let wall = @model.parse_single_date_time(value, @model.ZoneTable::empty())
  if week == 0 {
    return time(value)
  }
  wall.shift_seconds(week.to_int64() * 604800L).to_string()
}

///|
fn stamp(value : String) -> String {
  value[:4].to_owned() +
  value[5:7].to_owned() +
  value[8:13].to_owned() +
  value[14:16].to_owned() +
  value[17:].to_owned()
}

///|
fn in_window(input : Imported, label : String) -> Bool {
  let day = label[:10].to_owned()
  input.until_date == "" || (day >= input.from_date && day < input.until_date)
}

///|
fn date_bound(s : String) -> Bool raise {
  guard s.length() == 10 && s[4] == '-' && s[7] == '-' else { return false }
  let v = s[:4].to_owned() + s[5:7].to_owned() + s[8:].to_owned()
  time(v + "T000000") == s + "T00:00:00"
}

///|
fn count_weeks(event : @model.Component) -> Int32 raise {
  let r = property(event, "RRULE")
  guard r.params.is_empty() else { fail("unsupported rule parameter") }
  for n in 1..<53 {
    let token = "COUNT=" + n.to_string()
    if r.value == "FREQ=WEEKLY;" + token || r.value == token + ";FREQ=WEEKLY" {
      return n
    }
  }
  fail("only FREQ=WEEKLY with COUNT between 1 and 52 is supported")
}

///|
fn reject_extra(e : @model.Component) -> Unit raise {
  for tag in ["RDATE", "EXRULE"] {
    if e.property(tag) is Some(_) {
      fail("unsupported recurrence: " + tag)
    }
  }
  if e.property("TRANSP") is Some(_) && property(e, "TRANSP").value != "OPAQUE" {
    fail("not an opaque event")
  }
}

///|
fn record_event(
  input : Imported,
  row : Json,
  info : Map[String, Json],
  effective : String,
  state : String,
) -> Unit {
  info.set("effective_start", Json::string(effective))
  if in_window(input, effective) {
    info.set("state", Json::string(state))
    input.rows.push(row)
  } else {
    info.set("state", "outside")
    info.set("action", Json::string(state))
  }
  input.log.push(Json::object(info))
}

///|
fn issue(input : Imported, i : Int32, uid : String, message : String) -> Unit {
  let info : Json = {
    "uid": Json::string(uid),
    "source_index": @json.to_json(i),
    "state": "review",
    "reason": Json::string(message),
  }
  input.log.push(info)
  input.issues.push(info)
}

///|
fn expand_weekly(
  input : Imported,
  calendar : @model.Component,
  i : Int32,
  uid : String,
  rooms : Map[String, Json],
  changes : Array[Int32],
  used : Map[Int32, Bool],
) -> Unit raise {
  let base = calendar.children[i]
  let start = property(base, "DTSTART")
  let zone = zone_of(start, false)
  let n = count_weeks(base)
  guard input.log.length() + n <= 10000 else { fail("too many occurrences") }
  let stamps : Array[String] = []
  for w in 0..<n {
    stamps.push(stamp(shifted(start.value, w)))
  }
  let excluded : Map[String, Bool] = Map([])
  for ex in base.properties_named("EXDATE") {
    guard zone_of(ex, false) == zone else { fail("EXDATE zone mismatch") }
    for dt in ex.value.split(",") {
      let key = dt.to_owned()
      guard stamps.contains(key) && !excluded.contains(key) else {
        fail("unmatched or duplicate EXDATE")
      }
      excluded.set(key, true)
    }
  }
  let replacements : Map[String, Int32] = Map([])
  for j in changes {
    let e = calendar.children[j]
    let line = property(e, "RECURRENCE-ID")
    if !stamps.contains(line.value) {
      continue
    }
    guard e.kind == "VEVENT" &&
      property(e, "UID").value == uid &&
      zone_of(line, false) == zone else {
      fail("invalid occurrence identity")
    }
    guard !replacements.contains(line.value) && !excluded.contains(line.value) else {
      fail("conflicting exceptions")
    }
    reject_extra(e)
    if e.property("RRULE") is Some(_) || e.property("EXDATE") is Some(_) {
      fail("rule on exception")
    }
    replacements.set(line.value, j)
  }
  for w, original in stamps {
    let id = uid + "#" + original
    let info : Map[String, Json] = Map([])
    info.set("uid", Json::string(uid))
    info.set("source_index", @json.to_json(i))
    info.set("recurrence_id", Json::string(original))
    info.set("event_id", Json::string(id))
    if excluded.contains(original) {
      info.set("state", "excluded")
      input.log.push(Json::object(info))
    } else if replacements.get(original) is Some(j) {
      let replacement = calendar.children[j]
      let disposition = property(replacement, "STATUS").value
      info.set("exception_index", @json.to_json(j))
      if disposition == "CANCELLED" {
        if replacement.property("DTSTART") is Some(_) {
          let on = property(replacement, "DTSTART")
          if on.value != original || zone_of(on, false) != zone {
            fail("cancellation has another start")
          }
        }
        info.set("state", "cancelled")
        input.log.push(Json::object(info))
      } else {
        let moved = property(replacement, "DTSTART")
        guard disposition == "CONFIRMED" && zone_of(moved, false) == zone else {
          fail("check replacement status or zone")
        }
        let row = interval(replacement, id, rooms, false, 0)
        record_event(input, row, info, time(moved.value), "replaced")
      }
      used.set(j, true)
    } else {
      let row = interval(base, id, rooms, false, w)
      record_event(input, row, info, time(original), "included")
    }
  }
}

///|
fn uid_of(event : @model.Component) -> String {
  match event.property("UID") {
    Some(v) => v.value
    None => ""
  }
}

///|
fn collect(
  calendar : @model.Component,
  rooms : Map[String, Json],
  fosdem : Bool,
  from_date : String,
  until_date : String,
) -> Imported raise {
  guard property(calendar, "VERSION").value == "2.0" else {
    fail("expected version 2.0")
  }
  if calendar.property("METHOD") is Some(_) &&
    property(calendar, "METHOD").value != "PUBLISH" {
    fail("use a complete calendar export")
  }
  if fosdem && property(calendar, "X-WR-TIMEZONE").value != "Europe/Brussels" {
    fail("unknown FOSDEM zone")
  }
  let result : Imported = {
    from_date,
    until_date,
    rows: [],
    log: [],
    issues: [],
  }
  let seen : Map[String, Bool] = Map([])
  let overrides : Map[String, Array[Int32]] = Map([])
  let used : Map[Int32, Bool] = Map([])
  guard !calendar.children.is_empty() && calendar.children.length() <= 10000 else {
    fail("invalid component count")
  }
  for i, e in calendar.children {
    if e.property("RECURRENCE-ID") is Some(_) {
      let uid = uid_of(e)
      match overrides.get(uid) {
        Some(indices) => indices.push(i)
        None => overrides.set(uid, [i])
      }
    }
  }
  for i, event in calendar.children {
    if event.property("RECURRENCE-ID") is Some(_) {
      continue
    }
    let uid = uid_of(event)
    try {
      guard event.kind == "VEVENT" else {
        fail("unsupported calendar component " + event.kind)
      }
      ignore(property(event, "UID"))
      if seen.contains(uid) {
        fail("duplicate UID")
      }
      seen.set(uid, true)
      reject_extra(event)
      if event.property("STATUS") is Some(_) &&
        property(event, "STATUS").value != "CONFIRMED" {
        fail("check event status")
      }
      if event.property("RRULE") is Some(_) {
        guard !fosdem else { fail("unexpected FOSDEM recurrence") }
        let indices = match overrides.get(uid) {
          Some(v) => v
          None => []
        }
        expand_weekly(result, calendar, i, uid, rooms, indices, used)
      } else {
        if event.property("EXDATE") is Some(_) {
          fail("EXDATE requires RRULE")
        }
        let row = interval(event, uid, rooms, fosdem, 0)
        let info : Map[String, Json] = Map([])
        info.set("uid", Json::string(uid))
        info.set("source_index", @json.to_json(i))
        record_event(
          result,
          row,
          info,
          time(property(event, "DTSTART").value),
          "included",
        )
      }
    } catch {
      err => issue(result, i, uid, err.to_string())
    }
  }
  for i, event in calendar.children {
    if event.property("RECURRENCE-ID") is Some(_) && !used.contains(i) {
      issue(
        result,
        i,
        uid_of(event),
        "unmatched exception: " + property_value(event, "RECURRENCE-ID"),
      )
    }
  }
  result
}

///|
fn property_value(event : @model.Component, name : String) -> String {
  match event.property(name) {
    Some(v) => v.value
    None => ""
  }
}
