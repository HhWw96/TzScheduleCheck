///|
/// A new overlap on one exclusive resource. The end is exclusive.
pub struct Overlap {
  resource_id : String
  first_id : String
  second_id : String
  start_utc : String
  end_utc : String
  duration_seconds : Int64
}

///|
/// One problem for one side of a comparison. An event can have two issues.
pub struct ReviewIssue {
  event_id : String
  resource_id : String
  side : String
  code : String
  detail : String
  candidates_utc : Array[String]
}

///|
/// Copies the confirmed pairs. A partial scan may still have findings.
pub fn CheckResult::new_overlaps(self : CheckResult) -> Array[Overlap] {
  self.comparison.conflicts.map(c => {
    resource_id: c.first.event.resource,
    first_id: c.first.event.id,
    second_id: c.second.event.id,
    start_utc: utc_text(c.start),
    end_utc: utc_text(c.end),
    duration_seconds: c.end - c.start,
  })
}

///|
/// Read impact().truncated separately for comparison-wide scan limits.
pub fn CheckResult::review_issues(self : CheckResult) -> Array[ReviewIssue] {
  let issues : Array[ReviewIssue] = []
  for item in self.events {
    for (side, timing) in [("old", item.old), ("new", item.new_)] {
      if timing.problem is Some(p) {
        let candidates = if p.code.has_prefix("end_") {
          timing.end_candidates
        } else {
          timing.candidates
        }
        issues.push({
          event_id: item.event.id,
          resource_id: item.event.resource,
          side,
          code: p.code,
          detail: p.detail,
          candidates_utc: candidates.map(utc_text),
        })
      }
    }
  }
  issues
}
