///|
extern "js" fn file(path : String, limit : Int32) -> Bytes =
  #| (path, limit) => {
  #|   const fs=process.getBuiltinModule('fs')
  #|   try {
  #|     const st=fs.statSync(path)
  #|     if(!st.isFile() || st.size>limit) return new Uint8Array()
  #|     return new Uint8Array(fs.readFileSync(path))
  #|   } catch { return new Uint8Array() }
  #| }

///|
extern "js" fn status(code : Int32) -> Unit =
  #| n => {process.exitCode=n}

///|
fn read(path : String, limit : Int32) -> Bytes raise {
  let b = file(path, limit)
  guard !b.is_empty() && b.length() <= limit else {
    fail("missing, empty or oversized input: " + path)
  }
  b
}

///|
/// Workflow priority controls the primary action. Never discard other findings.
fn action(code : Int32, count : Int32) -> String {
  if code == 2 {
    "REVIEW_INPUT"
  } else if code == 1 {
    "RESCHEDULE"
  } else if count > 0 {
    "REVIEW_NOTICE"
  } else {
    "KEEP"
  }
}

///|
fn queue(result : @icalcheck.CalendarResult) -> Json {
  let overlaps = result.new_overlaps()
  let notices = result.display_changes
  let diagnostics = result.issues.map(item => {
    let row : Json = {
      "uid": Json::string(item.uid),
      "index": @json.to_json(item.source_index),
      "reason": Json::string(item.reason.unwrap_or("review")),
    }
    row
  })
  if result.check is Some(r) {
    for issue in r.review_issues() {
      diagnostics.push({
        "event_id": Json::string(issue.event_id),
        "side": Json::string(issue.side),
        "reason": Json::string(issue.code),
      })
    }
  }
  let pairs = overlaps.map(pair => {
    let row : Json = {
      "resource": Json::string(pair.resource_id),
      "first": Json::string(pair.first_id),
      "second": Json::string(pair.second_id),
      "seconds": @json.to_json(pair.duration_seconds.to_int()),
    }
    row
  })
  let exceptions = []
  for item in result.audit {
    if item.exception_index is Some(_) {
      let row : Json = {
        "id": Json::string(item.event_id.unwrap_or(item.uid)),
        "state": Json::string(item.state),
      }
      exceptions.push(row)
    }
  }
  {
    "version": Json::string(@check.version),
    "complete": @json.to_json(result.complete),
    "exit_code": @json.to_json(result.exit_code),
    "action": Json::string(action(result.exit_code, notices.length())),
    "overlaps": Json::array(pairs),
    "notices": @json.to_json(notices),
    "issues": Json::array(diagnostics),
    "exceptions": Json::array(exceptions),
    "affected": @json.to_json(
      result.affected_events().map(item => item.event_id),
    ),
  }
}

///|
fn run(args : ArrayView[String]) -> (Json, Int32) raise {
  guard args.length() == 5 && !args[4].is_empty() else {
    fail(
      "usage: node notify.js INPUT.ics ROOMS.json OLD_DIR NEW_DIR VIEWER_TZID",
    )
  }
  let result = @icalcheck.audit_schedule(
    read(args[0], 16 * 1024 * 1024),
    read(args[1], 512 * 1024),
    read(args[2] + "/manifest.json", @check.max_manifest_bytes),
    read(args[3] + "/manifest.json", @check.max_manifest_bytes),
    (candidate, zone) => {
      let dir = if candidate { args[3] } else { args[2] }
      read(dir + "/zones/" + zone, @check.max_zone_bytes)
    },
    display_zone=args[4],
  )
  (queue(result), result.exit_code)
}

///|
fn main {
  try {
    let (result, code) = run(@env.args()[2:])
    println(result.stringify())
    status(code)
  } catch {
    err => {
      let reason : Json = {
        "complete": false,
        "exit_code": 2,
        "error": @json.to_json(err.to_string()),
      }
      println(reason.stringify())
      status(2)
    }
  }
}
