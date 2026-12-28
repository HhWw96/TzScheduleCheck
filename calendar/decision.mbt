///|
/// Source identity and disposition, including excluded and unmatched exceptions.
/// A single appointment uses uid as its effective event ID. For a series use
/// event_id, which retains the original recurrence identity even after a move.
pub struct Occurrence {
  uid : String
  source_index : Int32
  state : String
  event_id : String?
  recurrence_id : String?
  exception_index : Int32?
  effective_start : String?
  action : String?
  reason : String?
}

///|
fn entry(uid : String, i : Int32) -> Occurrence {
  {
    uid,
    source_index: i,
    state: "included",
    event_id: None,
    recurrence_id: None,
    exception_index: None,
    effective_start: None,
    action: None,
    reason: None,
  }
}

///|
/// Preserve the original audit format, including omission of absent fields.
fn Occurrence::document(self : Occurrence) -> Json {
  let info : Map[String, Json] = Map([])
  info.set("uid", Json::string(self.uid))
  info.set("source_index", @json.to_json(self.source_index))
  if self.recurrence_id is Some(value) {
    info.set("recurrence_id", Json::string(value))
  }
  if self.event_id is Some(value) {
    info.set("event_id", Json::string(value))
  }
  if self.exception_index is Some(value) {
    info.set("exception_index", @json.to_json(value))
  }
  if self.effective_start is Some(value) {
    info.set("effective_start", Json::string(value))
  }
  info.set("state", Json::string(self.state))
  if self.action is Some(value) {
    info.set("action", Json::string(value))
  }
  if self.reason is Some(value) {
    info.set("reason", Json::string(value))
  }
  Json::object(info)
}

///|
/// The outer decision includes import failures. Never infer completeness from
/// the inner check alone. A missing check means there are no normalized rows.
pub struct CalendarResult {
  complete : Bool
  exit_code : Int32
  check : @check.CheckResult?
  audit : Array[Occurrence]
  issues : Array[Occurrence]
  display_zone : String?
  display_changes : Array[@check.DisplayChange]
  document : Json
}

///|
/// New overlaps from known rows, including when other rows need review.
pub fn CalendarResult::new_overlaps(
  self : CalendarResult,
) -> Array[@check.Overlap] {
  match self.check {
    Some(result) => result.new_overlaps()
    None => []
  }
}

///|
pub fn CalendarResult::affected_events(
  self : CalendarResult,
) -> Array[@check.AffectedEvent] {
  match self.check {
    Some(result) => result.affected_events()
    None => []
  }
}
