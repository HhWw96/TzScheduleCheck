///|
/// The display adapter requires an explicit viewer. No host time-zone fallback.
fn display(args : ArrayView[String]) -> Reply raise CliError {
  let opts : Map[String, String] = Map([])
  let mut i = 1
  while i < args.length() {
    let k = args[i]
    guard i + 1 < args.length() &&
      !opts.contains(k) &&
      !args[i + 1].is_empty() &&
      !args[i + 1].has_prefix("--") &&
      (
        k == "--old" ||
        k == "--new" ||
        k == "--zone" ||
        k == "--utc" ||
        k == "--workload"
      ) else {
      raise ErrorWithCode(
        "bad_arguments",
        "unexpected or incomplete option " + k,
      )
    }
    opts.set(k, args[i + 1])
    i += 2
  }
  guard opts.get("--old") is Some(old) &&
    opts.get("--new") is Some(new_) &&
    opts.get("--zone") is Some(zone) &&
    opts.length() == 4 else {
    raise ErrorWithCode(
      "bad_arguments", "display requires --old --new --zone and one of --utc or --workload",
    )
  }
  if opts.get("--utc") is Some(utc) {
    let a = load_snapshot(old, [zone], "old")
    let b = load_snapshot(new_, [zone], "new")
    let point = @check.compare_instant(utc, zone, a, b) catch {
      e => raise ErrorWithCode("invalid_display", e.message())
    }
    return { out: @json.to_json(point).stringify(), err: "", status: 0, }
  }
  let r = run_check(
    {
      old,
      new_,
      workload: opts["--workload"],
      input_format: "json",
      json: true,
    },
    viewer=zone,
  )
  let changes = r.display_changes(zone) catch {
    e => raise ErrorWithCode("invalid_display", e.message())
  }
  let result : Json = {
    "zone": Json::string(zone),
    "display_changes": @json.to_json(changes),
    "check": r.report_json(),
  }
  { out: result.stringify(), err: "", status: r.exit_code(), }
}
