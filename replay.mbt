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
    end_status: "not_evaluated",
    end_candidates: [],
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
fn clock(point : Int64, status : String, candidates : Array[Int64]) -> Clock {
  { status, candidates, selected: Some(point), failure: None, }
}

///|
fn unresolved_clock(failure : Problem, candidates : Array[Int64]) -> Clock {
  { status: failure.code, candidates, selected: None, failure: Some(failure), }
}

///|
fn resolve_wall(
  zone : Zone,
  civil : @tztypes.LocalDateTime,
  fold : FoldChoice?,
) -> Clock {
  match @tzif.resolve_local(zone.data, civil) {
    Ok(Unique(point)) => clock(point, "unique", [point])
    Ok(Gap) =>
      unresolved_clock(problem("gap", "the local clock skips this time"), [])
    Ok(Ambiguous(candidates)) =>
      match fold {
        Some(Earlier) => clock(candidates[0], "fold_earlier", candidates)
        Some(Later) =>
          clock(candidates[candidates.length() - 1], "fold_later", candidates)
        None =>
          unresolved_clock(
            problem(
              "fold_requires_policy", "select earlier or later for this repeated time",
            ),
            candidates,
          )
      }
    Err(error) =>
      unresolved_clock(problem("time_resolution_failed", tzif_detail(error)), [])
  }
}

///|
fn endpoint_failure(p : Problem, start : Clock, end : Clock) -> Timing {
  {
    status: p.code,
    candidates: start.candidates,
    end_status: end.status,
    end_candidates: end.candidates,
    interval: None,
    problem: Some(p),
  }
}

///|
fn resolve_interval(start : Clock, end_spec : End, zone : Zone?) -> Timing {
  guard start.selected is Some(point) else {
    let p = start.failure.unwrap_or(
      problem("time_resolution_failed", "start could not resolve"),
    )
    return blocked(p, start.candidates)
  }
  let end = match end_spec {
    Elapsed(seconds) => {
      let point = point + seconds.to_int64()
      clock(point, "elapsed", [point])
    }
    WallEnd(civil, _, fold) =>
      match zone {
        Some(zone) => resolve_wall(zone, civil, fold)
        None =>
          unresolved_clock(
            problem("zone_required", "wall end requires a zone"),
            [],
          )
      }
  }
  guard end.selected is Some(end_point) else {
    let unselected = end.failure.unwrap_or(
      problem("time_resolution_failed", "end could not resolve"),
    )
    return endpoint_failure(
      problem("end_" + unselected.code, unselected.detail),
      start,
      end,
    )
  }
  if end_point <= point {
    return endpoint_failure(
      problem("nonpositive_interval", "UTC end must be later than UTC start"),
      start,
      end,
    )
  }
  if end_point - point > max_duration_seconds.to_int64() {
    return endpoint_failure(
      problem("duration_outside_limit", "resolved duration exceeds seven days"),
      start,
      end,
    )
  }
  match offsets(zone, point, end_point) {
    Ok((start_offset, end_offset)) =>
      {
        status: start.status,
        candidates: start.candidates,
        end_status: end.status,
        end_candidates: end.candidates,
        interval: Some({
          start: point,
          end: end_point,
          start_offset,
          end_offset,
        }),
        problem: None,
      }
    Err(p) => endpoint_failure(p, start, end)
  }
}

///|
fn event_timing(event : Event, snapshot : Snapshot, candidate : Bool) -> Timing {
  match event.start {
    Utc(point, None) =>
      resolve_interval(clock(point, "utc", [point]), event.end, None)
    Utc(point, Some(tzid)) =>
      match lookup_zone(snapshot, event.timezone(candidate).unwrap_or(tzid)) {
        Ok(zone) =>
          resolve_interval(clock(point, "utc", [point]), event.end, Some(zone))
        Err(p) => blocked(p, [point])
      }
    Local(civil, tzid, fold) =>
      match lookup_zone(snapshot, event.timezone(candidate).unwrap_or(tzid)) {
        Ok(zone) =>
          resolve_interval(
            resolve_wall(zone, civil, fold),
            event.end,
            Some(zone),
          )
        Err(p) => blocked(p, [])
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
          {
            status: "baseline_mismatch",
            candidates: timing.candidates,
            end_status: timing.end_status,
            end_candidates: timing.end_candidates,
            interval: None,
            problem: Some(
              problem(
                "baseline_mismatch", "old replay differs from the recorded UTC interval",
              ),
            ),
          },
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
      event_timing(event, before, false),
      event.baseline,
    )
    let new_ = event_timing(event, after, true)
    if old.interval is Some(_) && new_.interval is Some(_) {
      resolved_both += 1
    }
    events.push({ event, old, new_, baseline, })
  }
  let comparison = scan(events)
  {
    workload_sha256,
    input_format: workload.input_format,
    before,
    after,
    events,
    comparison,
    complete: resolved_both == events.length() && !comparison.truncated,
    resolved_both,
  }
}
