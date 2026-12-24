///|
/// UTC interval changes are counted once per event. Overlap counts are pairs.
/// Always check completeness: a scan limit can leave zero unresolved events.
pub struct Impact {
  changed_events : Int32
  unresolved_events : Int32
  introduced_conflicts : Int32
  truncated : Bool
  complete : Bool
}

///|
pub fn CheckResult::impact(self : CheckResult) -> Impact {
  let mut changed = 0
  for item in self.events {
    if (item.old.interval, item.new_.interval) is (Some(old), Some(current)) {
      if old.start != current.start || old.end != current.end {
        changed += 1
      }
    }
  }
  {
    changed_events: changed,
    unresolved_events: self.events.length() - self.resolved_both,
    introduced_conflicts: self.comparison.conflicts.length(),
    truncated: self.comparison.truncated,
    complete: self.complete,
  }
}
