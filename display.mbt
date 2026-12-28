///|
/// A projection of one UTC instant into an explicitly requested viewer zone.
#derive(ToJson)
pub struct LocalLabel {
  release : String
  tzif_sha256 : String
  wall_time : String
  offset_seconds : Int32
}

///|
/// Pure display difference. The instant itself never changes.
#derive(ToJson)
pub struct DisplayPoint {
  utc : String
  zone : String
  before : LocalLabel
  after : LocalLabel
  delta_seconds : Int32
  date_changed : Bool
}

///|
/// One notification to review. Both labels refer to the very same UTC interval.
#derive(ToJson)
pub struct DisplayChange {
  event_id : String
  resource_id : String
  start : DisplayPoint
  end : DisplayPoint
}

///|
priv struct Viewer {
  data : Zone
  release : String
  digest : String
}

///|
fn viewer(snapshot : Snapshot, name : String) -> Viewer raise InputError {
  guard snapshot.manifest.expected_hash(name) is Some(hash) &&
    snapshot.zones.get(name) is Some(input) &&
    input.actual_hash == Some(hash) &&
    input.expected_hash == Some(hash) else {
    raise InvalidInput("missing or unverified display zone: " + name)
  }
  guard input.loaded is Ok(data) else {
    raise InvalidInput("unusable display zone: " + name)
  }
  { data, release: snapshot.manifest.release, digest: hash, }
}

///|
fn Viewer::label(self : Viewer, at : Int64) -> LocalLabel raise InputError {
  let offset = match @tzif.active_offset(self.data.data, at) {
    Ok(o) => o.utoff
    Err(e) => raise InvalidInput(tzif_detail(e))
  }
  // Format the shifted epoch as an ISO wall clock, without the UTC suffix.
  let text = utc_text(at + offset.to_int64())
  {
    release: self.release,
    tzif_sha256: self.digest,
    wall_time: text[:19].to_owned(),
    offset_seconds: offset,
  }
}

///|
fn project_point(
  at : Int64,
  zone : String,
  old : Viewer,
  new_ : Viewer,
) -> DisplayPoint raise InputError {
  let before = old.label(at)
  let after = new_.label(at)
  {
    utc: utc_text(at),
    zone,
    before,
    after,
    delta_seconds: after.offset_seconds - before.offset_seconds,
    date_changed: before.wall_time[:10] != after.wall_time[:10],
  }
}

///|
/// Compare a single fixed instant without inventing a duration or a room.
/// UTC must be canonical YYYY-MM-DDTHH:MM:SSZ between 1970 and 2099.
pub fn compare_instant(
  utc : String,
  zone : String,
  before : Snapshot,
  after : Snapshot,
) -> DisplayPoint raise InputError {
  guard utc.length() == 20 &&
    @tzif.parse_iso_utc(utc) is Ok(at) &&
    at >= 0L &&
    at < 4102444800L &&
    utc_text(at) == utc else {
    raise InvalidInput("expected YYYY-MM-DDTHH:MM:SSZ in 1970..2099")
  }
  project_point(at, zone, viewer(before, zone), viewer(after, zone))
}

///|
/// Project both endpoints for resolved UTC bookings. A new wall-clock booking
/// or an unresolved instant must be handled via the regular preflight result.
/// The caller must check completeness even if this array is empty.
pub fn CheckResult::display_changes(
  self : CheckResult,
  zone : String,
) -> Array[DisplayChange] raise InputError {
  let old = viewer(self.before, zone)
  let new_ = viewer(self.after, zone)
  let notices = []
  for item in self.events {
    guard item.event.start is Utc(_, _) &&
      item.old.interval is Some(a) &&
      item.new_.interval is Some(b) &&
      a.start == b.start &&
      a.end == b.end else {
      continue
    }
    let start = project_point(a.start, zone, old, new_)
    let end = project_point(a.end, zone, old, new_)
    if start.delta_seconds != 0 || end.delta_seconds != 0 {
      notices.push({
        event_id: item.event.id,
        resource_id: item.event.resource,
        start,
        end,
      })
    }
  }
  notices
}
