///|
pub let version : String = "0.0.16"

///|
pub let max_workload_bytes : Int32 = 4 * 1024 * 1024

///|
pub let max_manifest_bytes : Int32 = 512 * 1024

///|
pub let max_zone_bytes : Int32 = 128 * 1024

///|
let max_events : Int32 = 10000

///|
let max_manifest_zones : Int32 = 2048

///|
let max_workload_zones : Int32 = 64

///|
let max_duration_seconds : Int32 = 7 * 24 * 60 * 60

///|
let max_overlap_checks : Int32 = 50000

///|
let max_conflicts : Int32 = 1000

///|
pub(all) suberror InputError {
  InvalidInput(String)
}

///|
pub fn InputError::message(self : InputError) -> String {
  let InvalidInput(message) = self
  message
}

///|
priv enum FoldChoice {
  Earlier
  Later
}

///|
priv enum Start {
  Local(@tztypes.LocalDateTime, String, FoldChoice?)
  Utc(Int64, String?)
}

///|
fn Start::tzid(self : Start) -> String? {
  match self {
    Local(_, name, _) => Some(name)
    Utc(_, name) => name
  }
}

///|
priv enum End {
  Elapsed(Int32)
  WallEnd(@tztypes.LocalDateTime, String, FoldChoice?)
}

///|
priv struct Baseline {
  start : Int64
  end : Int64
}

///|
struct Event {
  id : String
  resource : String
  start : Start
  start_text : String
  end : End
  baseline : Baseline?
  new_tzid : String?
}

///|
fn Event::timezone(self : Event, candidate : Bool) -> String? {
  if candidate && self.new_tzid is Some(name) {
    Some(name)
  } else {
    self.start.tzid()
  }
}

///|
pub struct Workload {
  events : Array[Event]
  input_format : String
  zone_ids : Array[String]
  new_zone_ids : Array[String]
}

///|
pub fn Workload::zones(
  self : Workload,
  candidate~ : Bool = false,
) -> Array[String] {
  if candidate {
    self.new_zone_ids.copy()
  } else {
    self.zone_ids.copy()
  }
}

///|
pub struct Manifest {
  release : String
  zones : Map[String, String]
}

///|
pub fn Manifest::expected_hash(self : Manifest, tzid : String) -> String? {
  self.zones.get(tzid)
}

///|
pub struct Zone {
  data : @tztypes.TzifData
}

///|
pub(all) struct Problem {
  code : String
  detail : String
}

///|
pub(all) struct ZoneInput {
  expected_hash : String?
  actual_hash : String?
  loaded : Result[Zone, Problem]
}

///|
pub(all) struct Snapshot {
  manifest : Manifest
  manifest_sha256 : String
  zones : Map[String, ZoneInput]
}

///|
priv struct Interval {
  start : Int64
  end : Int64
  start_offset : Int32
  end_offset : Int32
}

///|
priv struct Timing {
  status : String
  candidates : Array[Int64]
  end_status : String
  end_candidates : Array[Int64]
  interval : Interval?
  problem : Problem?
}

///|
priv struct Clock {
  status : String
  candidates : Array[Int64]
  selected : Int64?
  failure : Problem?
}

///|
priv struct BaselineCheck {
  expected : Baseline
  observed : Interval?
  status : String
}

///|
struct ComparedEvent {
  event : Event
  old : Timing
  new_ : Timing
  baseline : BaselineCheck?
}

///|
priv struct Resolved {
  event : ComparedEvent
  timing : Interval
}

///|
priv struct Conflict {
  first : ComparedEvent
  second : ComparedEvent
  start : Int64
  end : Int64
}

///|
struct Scan {
  conflicts : Array[Conflict]
  checked : Int32
  persisting : Int32
  unknown_baseline : Int32
  truncated : Bool
}

///|
pub struct CheckResult {
  workload_sha256 : String
  input_format : String
  before : Snapshot
  after : Snapshot
  events : Array[ComparedEvent]
  comparison : Scan
  complete : Bool
  resolved_both : Int32
}

///|
pub fn CheckResult::exit_code(self : CheckResult) -> Int32 {
  if !self.complete {
    2
  } else if !self.comparison.conflicts.is_empty() {
    1
  } else {
    0
  }
}
