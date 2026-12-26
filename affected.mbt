///|
/// One affected booking, including a fixed UTC partner in a new pair.
/// Missing intervals mean a booking must be reviewed. Counts may be partial
/// when the result's global impact().truncated flag is true.
pub struct AffectedEvent {
  resource_id : String
  event_id : String
  old_start_utc : String?
  old_end_utc : String?
  new_start_utc : String?
  new_end_utc : String?
  time_changed : Bool
  needs_review : Bool
  new_conflict_count : Int32
}

///|
fn ComparedEvent::utc_changed(item : ComparedEvent) -> Bool {
  match (item.old.interval, item.new_.interval) {
    (Some(a), Some(b)) => a.start != b.start || a.end != b.end
    _ => false
  }
}

///|
/// Select a single resource by exact ID or omit the filter for all resources.
/// Existing overlaps alone do not imply an upgrade impact. Inspect exit_code()
/// even when this list is empty, since an incomplete scan may miss new pairs.
pub fn CheckResult::affected_events(
  self : CheckResult,
  resource_id? : String,
) -> Array[AffectedEvent] {
  let counts : Map[String, Int32] = Map([])
  for pair in self.comparison.conflicts {
    for id in [pair.first.event.id, pair.second.event.id] {
      counts.set(id, counts.get(id).unwrap_or(0) + 1)
    }
  }
  let out : Array[AffectedEvent] = []
  for item in self.events {
    if resource_id is Some(key) && key != item.event.resource {
      continue
    }
    let count = counts.get(item.event.id).unwrap_or(0)
    let changed = item.utc_changed()
    let review = item.old.interval is None || item.new_.interval is None
    if changed || review || count != 0 {
      out.push({
        resource_id: item.event.resource,
        event_id: item.event.id,
        old_start_utc: item.old.interval.map(i => utc_text(i.start)),
        old_end_utc: item.old.interval.map(i => utc_text(i.end)),
        new_start_utc: item.new_.interval.map(i => utc_text(i.start)),
        new_end_utc: item.new_.interval.map(i => utc_text(i.end)),
        time_changed: changed,
        needs_review: review,
        new_conflict_count: count,
      })
    }
  }
  out
}

///|
fn AffectedEvent::as_json(item : AffectedEvent) -> Json {
  {
    "resource_id": @json.to_json(item.resource_id),
    "event_id": @json.to_json(item.event_id),
    "old_start_utc": string_or_null(item.old_start_utc),
    "old_end_utc": string_or_null(item.old_end_utc),
    "new_start_utc": string_or_null(item.new_start_utc),
    "new_end_utc": string_or_null(item.new_end_utc),
    "time_changed": @json.to_json(item.time_changed),
    "needs_review": @json.to_json(item.needs_review),
    "new_conflict_count": @json.to_json(item.new_conflict_count),
  }
}
