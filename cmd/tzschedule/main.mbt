///|
suberror CliError {
  ErrorWithCode(String, String)
}

///|
struct CheckOptions {
  old : String
  new_ : String
  workload : String
  input_format : String
  json : Bool
}

///|
fn usage() -> String {
  let text =
    #|Usage:
    #|  tzschedule check --old DIR --new DIR --workload FILE [--input-format json|csv] [--format text|json]
    #|  tzschedule --version
    #|
    #|Compare the same frozen schedule against two pinned TZif snapshots.
    #|Each snapshot contains manifest.json and a zones/ directory.
    #|Exit: 0 complete and no new conflicts; 1 complete with new conflicts; 2 incomplete or invalid input.
  text
}

///|
fn options(args : ArrayView[String]) -> CheckOptions raise CliError {
  if args.is_empty() || args[0] != "check" {
    raise ErrorWithCode("bad_arguments", "expected the check subcommand")
  }
  let mut old = None
  let mut new_ = None
  let mut workload = None
  let mut format = None
  let mut input_format = None
  let mut at = 1
  while at < args.length() {
    let key = args[at]
    if at + 1 >= args.length() {
      raise ErrorWithCode("bad_arguments", "missing value for \{key}")
    }
    let value = args[at + 1]
    if value.is_empty() || value.has_prefix("--") {
      raise ErrorWithCode("bad_arguments", "missing value for \{key}")
    }
    match key {
      "--old" if old is None => old = Some(value)
      "--new" if new_ is None => new_ = Some(value)
      "--workload" if workload is None => workload = Some(value)
      "--input-format" if input_format is None &&
        (value == "json" || value == "csv") => input_format = Some(value)
      "--format" if format is None && (value == "text" || value == "json") =>
        format = Some(value)
      _ =>
        raise ErrorWithCode(
          "bad_arguments",
          "unexpected, duplicate, or invalid option \{key}",
        )
    }
    at += 2
  }
  match (old, new_, workload) {
    (Some(old), Some(new_), Some(workload)) =>
      {
        old,
        new_,
        workload,
        input_format: input_format.unwrap_or("json"),
        json: format == Some("json"),
      }
    _ =>
      raise ErrorWithCode(
        "bad_arguments", "provide --old, --new, and --workload",
      )
  }
}

///|
fn load_zone(
  directory : String,
  manifest : @check.Manifest,
  name : String,
) -> @check.ZoneInput {
  match manifest.expected_hash(name) {
    None =>
      {
        expected_hash: None,
        actual_hash: None,
        loaded: Err({
          code: "zone_not_in_manifest",
          detail: "this TZID is missing from the pinned snapshot",
        }),
      }
    Some(expected) => {
      let read = read_file(directory, "zones/\{name}", @check.max_zone_bytes)
      let error = read.error()
      if !error.is_empty() {
        {
          expected_hash: Some(expected),
          actual_hash: None,
          loaded: Err({ code: "zone_read_error", detail: error, }),
        }
      } else {
        let bytes = read.bytes()
        let actual = sha256(bytes)
        {
          expected_hash: Some(expected),
          actual_hash: Some(actual),
          loaded: @check.verify_zone(expected, actual, bytes),
        }
      }
    }
  }
}

///|
fn load_snapshot(
  directory : String,
  names : Array[String],
  side : String,
) -> @check.Snapshot raise CliError {
  let read = read_file(directory, "manifest.json", @check.max_manifest_bytes)
  let error = read.error()
  if !error.is_empty() {
    raise ErrorWithCode("manifest_read_error", "\{side}: \{error}")
  }
  let bytes = read.bytes()
  let manifest = @check.parse_manifest(bytes) catch {
    err => raise ErrorWithCode("invalid_manifest", "\{side}: \{err.message()}")
  }
  let zones : Map[String, @check.ZoneInput] = Map([])
  for name in names {
    zones.set(name, load_zone(directory, manifest, name))
  }
  { manifest, manifest_sha256: sha256(bytes), zones, }
}

///|
fn run_check(options : CheckOptions) -> @check.CheckResult raise CliError {
  let read = read_file(options.workload, "", @check.max_workload_bytes)
  let error = read.error()
  if !error.is_empty() {
    raise ErrorWithCode("workload_read_error", error)
  }
  let bytes = read.bytes()
  let workload = try {
    if options.input_format == "csv" {
      @check.parse_workload_csv(bytes)
    } else {
      @check.parse_workload(bytes)
    }
  } catch {
    err => raise ErrorWithCode("invalid_workload", err.message())
  }
  let old = load_snapshot(options.old, workload.zones(), "old")
  let new_ = load_snapshot(options.new_, workload.zones(candidate=true), "new")
  @check.check(workload, sha256(bytes), old, new_)
}

///|
fn report_error(json : Bool, code : String, detail : String) -> Unit {
  if json {
    let report : Json = {
      "schema_version": @json.to_json(1),
      "tool_version": @json.to_json(@check.version),
      "exit_code": @json.to_json(2),
      "complete": @json.to_json(false),
      "issues": Json::array([
        { "code": @json.to_json(code), "detail": @json.to_json(detail) },
      ]),
      "new_conflicts": Json::array([]),
    }
    println(report.stringify())
  } else {
    write_stderr("INCOMPLETE: \{code} — \{detail}")
  }
  set_exit_status(2)
}

///|
fn main {
  let argv = @env.args()
  let args = argv[2:]
  if args.is_empty() ||
    (args.length() == 1 && (args[0] == "--help" || args[0] == "-h")) {
    println(usage())
    return
  }
  if args.length() == 1 && args[0] == "--version" {
    println("TzScheduleCheck v\{@check.version}")
    return
  }
  let options = options(args) catch {
    ErrorWithCode(code, detail) => {
      report_error(false, code, detail)
      write_stderr(usage())
      return
    }
  }
  let result = run_check(options) catch {
    ErrorWithCode(code, detail) => {
      report_error(options.json, code, detail)
      return
    }
  }
  if options.json {
    println(result.report_json().stringify())
  } else {
    println(result.report_text().trim_end().to_owned())
  }
  set_exit_status(result.exit_code())
}
