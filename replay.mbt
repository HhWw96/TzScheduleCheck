///|
fn problem(code : String, detail : String) -> Problem {
  { code, detail, }
}

///|
fn tzif_detail(error : @tztypes.TzifError) -> String {
  match error {
    InvalidMagic(detail)
    | ResourceLimitExceeded(detail)
    | InvalidTransitionTable(detail)
    | PosixParseError(detail)
    | InvalidIso8601(detail) => detail
    UnsupportedVersion(_) => "unsupported TZif version"
    TruncatedData => "truncated TZif data"
    TimestampOutOfRange(_) => "timestamp outside the conversion range"
    InvalidLocalTime(_) => "nonexistent or invalid civil time"
    AmbiguousLocalTime(_, _) => "ambiguous civil time"
  }
}

///|
/// The adapter supplies the digest of these exact bytes. File access and
/// snapshot manifest selection stay outside the replay engine.
pub fn verify_zone(
  expected_hash : String,
  actual_hash : String,
  bytes : Bytes,
) -> Result[Zone, Problem] {
  if actual_hash != expected_hash {
    return Err(
      problem(
        "zone_digest_mismatch", "TZif bytes do not match the snapshot manifest",
      ),
    )
  }
  if bytes.length() > max_zone_bytes {
    return Err(
      problem("zone_too_large", "TZif exceeds the supported byte limit"),
    )
  }
  match @tzif.load(bytes) {
    Ok(data) =>
      if !data.leap_seconds.is_empty() {
        Err(
          problem(
            "unsupported_leap_seconds", "use a POSIX TZif rather than a right/ file",
          ),
        )
      } else if data.posix_rule is None {
        Err(
          problem(
            "missing_posix_footer", "the data must declare how to resolve times after the last transition",
          ),
        )
      } else {
        Ok({ data, })
      }
    Err(UnsupportedVersion(_)) =>
      Err(problem("unsupported_tzif_version", "expected TZif v2 or v3"))
    Err(error) => Err(problem("invalid_tzif", tzif_detail(error)))
  }
}

///|
fn lookup_zone(snapshot : Snapshot, tzid : String) -> Result[Zone, Problem] {
  match snapshot.zones.get(tzid) {
    Some(input) => input.loaded
    None =>
      Err(problem("zone_not_loaded", "no checked TZif supplied for this TZID"))
  }
}

///|
fn blocked(problem_ : Problem, candidates : Array[Int64]) -> Timing {
  {
    status: problem_.code,
    candidates,
    interval: None,
    problem: Some(problem_),
  }
}

///|
fn offsets(
  zone : Zone?,
  start : Int64,
  end : Int64,
) -> Result[(Int32, Int32), Problem] {
  match zone {
    None => Ok((0, 0))
    Some(zone) =>
      match
        (
          @tzif.active_offset(zone.data, start),
          @tzif.active_offset(zone.data, end),
        ) {
        (Ok(a), Ok(b)) => Ok((a.utoff, b.utoff))
        (Err(error), _) | (_, Err(error)) =>
          Err(problem("offset_lookup_failed", tzif_detail(error)))
      }
  }
}

///|
fn resolved(
  point : Int64,
  duration : Int32,
  zone : Zone?,
  status : String,
  candidates : Array[Int64],
) -> Timing {
  let end = point + duration.to_int64()
  match offsets(zone, point, end) {
    Ok((start_offset, end_offset)) =>
      {
        status,
        candidates,
        interval: Some({ start: point, end, start_offset, end_offset, }),
        problem: None,
      }
    Err(problem_) => blocked(problem_, candidates)
  }
}

///|
fn resolve_local(
  zone : Zone,
  civil : @tztypes.LocalDateTime,
  fold : FoldChoice?,
  duration : Int32,
) -> Timing {
  match @tzif.resolve_local(zone.data, civil) {
    Ok(Unique(point)) =>
      resolved(point, duration, Some(zone), "unique", [point])
    Ok(Gap) => blocked(problem("gap", "the local clock skips this start"), [])
    Ok(Ambiguous(candidates)) =>
      match fold {
        Some(Earlier) =>
          resolved(
            candidates[0],
            duration,
            Some(zone),
            "fold_earlier",
            candidates,
          )
        Some(Later) =>
          resolved(
            candidates[candidates.length() - 1],
            duration,
            Some(zone),
            "fold_later",
            candidates,
          )
        None =>
          blocked(
            problem(
              "fold_requires_policy", "select earlier or later for this repeated start",
            ),
            candidates,
          )
      }
    Err(error) =>
      blocked(problem("time_resolution_failed", tzif_detail(error)), [])
  }
}

///|
fn event_timing(event : Event, snapshot : Snapshot) -> Timing {
  match event.start {
    Utc(point, None) => resolved(point, event.duration, None, "utc", [point])
    Utc(point, Some(tzid)) =>
      match lookup_zone(snapshot, tzid) {
        Ok(zone) => resolved(point, event.duration, Some(zone), "utc", [point])
        Err(problem_) => blocked(problem_, [point])
      }
    Local(civil, tzid, fold) =>
      match lookup_zone(snapshot, tzid) {
        Ok(zone) => resolve_local(zone, civil, fold, event.duration)
        Err(problem_) => blocked(problem_, [])
      }
  }
}

///|
fn intersects(first : Interval, second : Interval) -> Bool {
  first.start < second.end && second.start < first.end
}

///|
fn later(a : Int64, b : Int64) -> Int64 {
  if a > b {
    a
  } else {
    b
  }
}

///|
fn earlier(a : Int64, b : Int64) -> Int64 {
  if a < b {
    a
  } else {
    b
  }
}

///|
/// Visit only pairs that overlap in the new version. For each pair, the
/// same two event IDs can be queried directly on the old version. This
/// computes the difference without storing the full old overlap graph.
fn scan(events : Array[ComparedEvent]) -> Scan {
  let new_intervals : Array[Resolved] = []
  for event in events {
    if event.new_.interval is Some(timing) {
      new_intervals.push({ event, timing, })
    }
  }
  new_intervals.sort_by((a, b) => {
    let by_resource = a.event.event.resource.lexical_compare(
      b.event.event.resource,
    )
    if by_resource != 0 {
      by_resource
    } else {
      let by_time = a.timing.start.compare(b.timing.start)
      if by_time != 0 {
        by_time
      } else {
        a.event.event.id.lexical_compare(b.event.event.id)
      }
    }
  })
  let conflicts : Array[Conflict] = []
  let mut checked = 0
  let mut persisting = 0
  let mut unknown_baseline = 0
  let mut truncated = false
  for i in 0..<new_intervals.length() {
    let a = new_intervals[i]
    for j in (i + 1)..<new_intervals.length() {
      let b = new_intervals[j]
      if a.event.event.resource != b.event.event.resource ||
        b.timing.start >= a.timing.end {
        break
      }
      if checked == max_overlap_checks {
        truncated = true
        break
      }
      match (a.event.old.interval, b.event.old.interval) {
        (Some(old_a), Some(old_b)) =>
          if intersects(old_a, old_b) {
            persisting += 1
          } else {
            if conflicts.length() == max_conflicts {
              truncated = true
              break
            }
            let (first, second) = if a.event.event.id.lexical_compare(
                b.event.event.id,
              ) <
              0 {
              (a.event, b.event)
            } else {
              (b.event, a.event)
            }
            conflicts.push({
              first,
              second,
              start: later(a.timing.start, b.timing.start),
              end: earlier(a.timing.end, b.timing.end),
            })
          }
        _ => unknown_baseline += 1
      }
      checked += 1
    }
    if truncated {
      break
    }
  }
  conflicts.sort_by((a, b) => {
    let by_resource = a.first.event.resource.lexical_compare(
      b.first.event.resource,
    )
    if by_resource != 0 {
      by_resource
    } else {
      let by_first = a.first.event.id.lexical_compare(b.first.event.id)
      if by_first != 0 {
        by_first
      } else {
        a.second.event.id.lexical_compare(b.second.event.id)
      }
    }
  })
  { conflicts, checked, persisting, unknown_baseline, truncated, }
}

///|
fn check_baseline(
  timing : Timing,
  baseline : Baseline?,
) -> (Timing, BaselineCheck?) {
  guard baseline is Some(expected) else { return (timing, None) }
  match timing.interval {
    None => (timing, Some({ expected, observed: None, status: "unresolved", }))
    Some(actual) => {
      let same = actual.start == expected.start && actual.end == expected.end
      let checked = Some({
        expected,
        observed: Some(actual),
        status: if same {
          "matched"
        } else {
          "mismatch"
        },
      })
      if same {
        (timing, checked)
      } else {
        (
          blocked(
            problem(
              "baseline_mismatch", "old replay differs from the recorded UTC interval",
            ),
            timing.candidates,
          ),
          checked,
        )
      }
    }
  }
}

///|
pub fn check(
  workload : Workload,
  workload_sha256 : String,
  before : Snapshot,
  after : Snapshot,
) -> CheckResult {
  let events : Array[ComparedEvent] = []
  let mut resolved_both = 0
  for event in workload.events {
    let (old, baseline) = check_baseline(
      event_timing(event, before),
      event.baseline,
    )
    let new_ = event_timing(event, after)
    if old.interval is Some(_) && new_.interval is Some(_) {
      resolved_both += 1
    }
    events.push({ event, old, new_, baseline, })
  }
  let comparison = scan(events)
  {
    workload_sha256,
    before,
    after,
    events,
    comparison,
    complete: resolved_both == events.length() && !comparison.truncated,
    resolved_both,
  }
}
