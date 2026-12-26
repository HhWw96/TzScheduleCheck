///|
fn utc_text(seconds : Int64) -> String {
  match @tzif.format_iso_utc(seconds) {
    Ok(text) => text
    Err(_) => seconds.to_string() + " Unix seconds"
  }
}

///|
fn offset_text(seconds : Int32) -> String {
  match @tzif.format_numeric_offset(seconds) {
    Ok(text) => text
    Err(_) => seconds.to_string() + "s"
  }
}

///|
fn signed_seconds(seconds : Int64) -> String {
  if seconds > 0L {
    "+" + seconds.to_string() + "s"
  } else {
    seconds.to_string() + "s"
  }
}

///|
fn string_or_null(value : String?) -> Json {
  match value {
    Some(value) => @json.to_json(value)
    None => Json::null()
  }
}

///|
fn problem_json(p : Problem) -> Json {
  { "code": @json.to_json(p.code), "detail": @json.to_json(p.detail) }
}

///|
fn interval_json(interval : Interval) -> Json {
  {
    "start_utc": @json.to_json(utc_text(interval.start)),
    "end_utc": @json.to_json(utc_text(interval.end)),
    "start_offset_seconds": @json.to_json(interval.start_offset),
    "end_offset_seconds": @json.to_json(interval.end_offset),
  }
}

///|
fn timing_json(timing : Timing) -> Json {
  {
    "status": @json.to_json(timing.status),
    "end_status": @json.to_json(timing.end_status),
    "utc_end_candidates": Json::array(
      timing.end_candidates.map(point => @json.to_json(utc_text(point))),
    ),
    "utc_candidates": Json::array(
      timing.candidates.map(point => @json.to_json(utc_text(point))),
    ),
    "interval": match timing.interval {
      Some(interval) => interval_json(interval)
      None => Json::null()
    },
    "problem": match timing.problem {
      Some(p) => problem_json(p)
      None => Json::null()
    },
  }
}

///|
fn change_json(item : ComparedEvent) -> Json {
  match (item.old.interval, item.new_.interval) {
    (Some(old), Some(new_)) =>
      {
        "start_shift_seconds": @json.to_json(
          (new_.start - old.start).to_double(),
        ),
        "start_offset_delta_seconds": @json.to_json(
          new_.start_offset - old.start_offset,
        ),
        "end_offset_delta_seconds": @json.to_json(
          new_.end_offset - old.end_offset,
        ),
      }
    _ => Json::null()
  }
}

///|
fn anchor_json(start : Start) -> (String, String?, String?) {
  match start {
    Local(_, tzid, fold) =>
      (
        "local",
        Some(tzid),
        match fold {
          Some(Earlier) => Some("earlier")
          Some(Later) => Some("later")
          None => None
        },
      )
    Utc(_, tzid) => ("utc", tzid, None)
  }
}

///|
fn baseline_json(baseline : BaselineCheck?) -> Json {
  match baseline {
    None => Json::null()
    Some(item) =>
      {
        "status": @json.to_json(item.status),
        "expected_old": {
          "start_utc": @json.to_json(utc_text(item.expected.start)),
          "end_utc": @json.to_json(utc_text(item.expected.end)),
        },
        "observed_old": match item.observed {
          None => Json::null()
          Some(interval) => interval_json(interval)
        },
      }
  }
}

///|
fn compared_event_json(item : ComparedEvent) -> Json {
  let event = item.event
  let (anchor, tzid, fold) = anchor_json(event.start)
  let (end_mode, duration, end, end_fold) = match event.end {
    Elapsed(seconds) => ("elapsed", @json.to_json(seconds), None, None)
    WallEnd(_, text, choice) =>
      (
        "local",
        Json::null(),
        Some(text),
        match choice {
          Some(Earlier) => Some("earlier")
          Some(Later) => Some("later")
          None => None
        },
      )
  }
  {
    "event_id": @json.to_json(event.id),
    "resource_id": @json.to_json(event.resource),
    "anchor": @json.to_json(anchor),
    "tzid": string_or_null(tzid),
    "new_tzid": string_or_null(event.timezone(true)),
    "fold": string_or_null(fold),
    "input_start": @json.to_json(event.start_text),
    "end_mode": @json.to_json(end_mode),
    "duration_seconds": duration,
    "input_end": string_or_null(end),
    "end_fold": string_or_null(end_fold),
    "baseline": baseline_json(item.baseline),
    "old": timing_json(item.old),
    "new": timing_json(item.new_),
    "change": change_json(item),
  }
}

///|
fn snapshot_json(snapshot : Snapshot) -> Json {
  let names : Array[String] = []
  for name, _ in snapshot.zones {
    names.push(name)
  }
  names.sort_by(String::lexical_compare)
  let zones : Array[Json] = []
  for tzid in names {
    if snapshot.zones.get(tzid) is Some(input) {
      zones.push({
        "tzid": @json.to_json(tzid),
        "expected_sha256": string_or_null(input.expected_hash),
        "actual_sha256": string_or_null(input.actual_hash),
        "problem": match input.loaded {
          Ok(_) => Json::null()
          Err(p) => problem_json(p)
        },
      })
    }
  }
  {
    "release": @json.to_json(snapshot.manifest.release),
    "manifest_sha256": @json.to_json(snapshot.manifest_sha256),
    "zones_used": Json::array(zones),
  }
}

///|
fn conflict_json(conflict : Conflict) -> Json {
  {
    "resource_id": @json.to_json(conflict.first.event.resource),
    "event_ids": Json::array([
      @json.to_json(conflict.first.event.id),
      @json.to_json(conflict.second.event.id),
    ]),
    "old_overlap": Json::null(),
    "new_overlap": {
      "start_utc": @json.to_json(utc_text(conflict.start)),
      "end_utc": @json.to_json(utc_text(conflict.end)),
      "duration_seconds": @json.to_json(
        (conflict.end - conflict.start).to_double(),
      ),
    },
    "events": Json::array([
      compared_event_json(conflict.first),
      compared_event_json(conflict.second),
    ]),
  }
}

///|
pub fn CheckResult::report_json(self : CheckResult) -> Json {
  let comparison = self.comparison
  let impact = self.impact()
  let mut baselines = 0
  let mut matched_baselines = 0
  for item in self.events {
    if item.baseline is Some(check) {
      baselines += 1
      if check.status == "matched" {
        matched_baselines += 1
      }
    }
  }
  {
    "schema_version": @json.to_json(1),
    "tool_version": @json.to_json(version),
    "input_format": @json.to_json(self.input_format),
    "complete": @json.to_json(self.complete),
    "exit_code": @json.to_json(self.exit_code()),
    "workload_sha256": @json.to_json(self.workload_sha256),
    "old": snapshot_json(self.before),
    "new": snapshot_json(self.after),
    "summary": {
      "events": @json.to_json(self.events.length()),
      "resolved_in_both": @json.to_json(self.resolved_both),
      "changed_events": @json.to_json(impact.changed_events),
      "unresolved_events": @json.to_json(impact.unresolved_events),
      "baseline_checks_requested": @json.to_json(baselines),
      "baseline_checks_matched": @json.to_json(matched_baselines),
      "new_side_overlaps_examined": @json.to_json(comparison.checked),
      "persisting_overlaps": @json.to_json(comparison.persisting),
      "overlaps_without_old_baseline": @json.to_json(
        comparison.unknown_baseline,
      ),
      "introduced_conflicts": @json.to_json(impact.introduced_conflicts),
      "truncated": @json.to_json(comparison.truncated),
    },
    "issues": Json::array(
      if comparison.truncated {
        [
          problem_json(
            problem(
              "overlap_budget_exhausted", "scan or report bound reached; counts are partial",
            ),
          ),
        ]
      } else {
        []
      },
    ),
    "affected_events": Json::array(self.affected_events().map(e => e.as_json())),
    "events": Json::array(self.events.map(compared_event_json)),
    "new_conflicts": Json::array(comparison.conflicts.map(conflict_json)),
  }
}

///|
fn interval_text(interval : Interval) -> String {
  "[\{utc_text(interval.start)}, \{utc_text(interval.end)}) offset \{offset_text(interval.start_offset)} / \{offset_text(interval.end_offset)}"
}

///|
fn show_event(report : StringBuilder, event : ComparedEvent) -> Unit {
  if (event.old.interval, event.new_.interval) is (Some(old), Some(new_)) {
    report.write_string("  \{Json::string(event.event.id).stringify()}:\n")
    if event.event.timezone(false) != event.event.timezone(true) {
      let old_name = event.event.timezone(false).unwrap_or("UTC")
      let new_name = event.event.timezone(true).unwrap_or("UTC")
      report.write_string("    TZID \{old_name} -> \{new_name}\n")
    }
    report.write_string("    old \{interval_text(old)}\n")
    report.write_string("    new \{interval_text(new_)}\n")
    report.write_string(
      "    UTC shift \{signed_seconds(new_.start - old.start)}, start offset delta \{signed_seconds((new_.start_offset - old.start_offset).to_int64())}\n",
    )
  }
}

///|
pub fn CheckResult::report_text(self : CheckResult) -> String {
  let out = StringBuilder()
  let comparison = self.comparison
  let impact = self.impact()
  let verdict = match self.exit_code() {
    0 => "PASS"
    1 => "NEW CONFLICTS"
    _ => "INCOMPLETE"
  }
  out.write_string(
    "\{verdict}: tzdb \{self.before.manifest.release} -> \{self.after.manifest.release}\n",
  )
  out.write_string(
    "\{self.resolved_both}/\{self.events.length()} events resolved in both; \{comparison.conflicts.length()} confirmed new conflict(s), \{comparison.persisting} persisting, \{comparison.unknown_baseline} new-side overlap(s) without a usable old baseline.\n",
  )
  out.write_string(
    "UTC intervals changed: \{impact.changed_events}; unresolved events: \{impact.unresolved_events}; complete: \{impact.complete}.\n",
  )
  if comparison.truncated {
    out.write_string(
      "Overlap budget exhausted; findings and counts are partial.\n",
    )
  }
  let affected = self.affected_events()
  out.write_string(
    "Affected bookings: \{affected.length()} (including fixed partners and unresolved bookings).\n",
  )
  for conflict in comparison.conflicts {
    out.write_string(
      "\nResource \{Json::string(conflict.first.event.resource).stringify()} overlaps [\{utc_text(conflict.start)}, \{utc_text(conflict.end)}) UTC only under the new snapshot.\n",
    )
    show_event(out, conflict.first)
    show_event(out, conflict.second)
  }
  let mut unresolved = 0
  for item in self.events {
    for (side, timing) in [("old", item.old), ("new", item.new_)] {
      if timing.problem is Some(p) {
        if unresolved < 20 {
          out.write_string(
            "\{side} \{Json::string(item.event.id).stringify()}: \{p.code} — \{p.detail}",
          )
          let points = if p.code.has_prefix("end_") {
            timing.end_candidates
          } else {
            timing.candidates
          }
          if !points.is_empty() {
            let candidates = points.map(utc_text)
            out.write_string(" (\{candidates.join(", ")})")
          }
          out.write_char('\n')
        }
        unresolved += 1
      }
    }
  }
  if unresolved > 20 {
    out.write_string(
      "Additional unresolved events are listed in --format json.\n",
    )
  }
  out.to_string()
}
