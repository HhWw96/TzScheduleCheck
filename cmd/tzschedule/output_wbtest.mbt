///|
test "help, version and usage errors do not run an upgrade check" {
  let forms : Array[Array[String]] = [[], ["-h"], ["--help"]]
  for form in forms {
    let help = dispatch(form[:])
    assert_eq(help.out, usage())
    assert_eq(help.status, 0)
    assert_true(help.err.is_empty())
  }
  assert_eq(dispatch(["--version"]).out, "TzScheduleCheck v" + @check.version)
  let usage_error = dispatch(["check", "--workload"])
  assert_true(usage_error.out.is_empty())
  assert_true(usage_error.err.contains("bad_arguments"))
  assert_true(usage_error.err.contains(usage()))
  assert_eq(usage_error.status, 2)
}

///|
test "structured errors use stdout, human errors use stderr and both return 2" {
  let args = [
    "check", "--old", "examples/tzdb/2026a", "--new", "examples/tzdb/2026b", "--workload",
    "examples/not-present",
  ]
  let plain = dispatch(args[:])
  assert_eq(plain.status, 2)
  assert_true(plain.out.is_empty())
  assert_true(plain.err.contains("INCOMPLETE: workload_read_error"))
  let structured = dispatch((args + ["--format", "json"])[:])
  assert_eq(structured.status, 2)
  assert_true(structured.err.is_empty())
  guard @json.parse(structured.out) is Object(doc) else {
    fail("invalid error JSON")
  }
  assert_true(doc.get("complete") is Some(False))
  assert_true(doc.get("new_conflicts") is Some(Array([])))
  assert_true(structured.out.contains("\"code\":\"workload_read_error\""))
}

///|
test "structured and human CLI modes have identical decisions" {
  let args = [
    "check", "--old", "examples/tzdb/2026a", "--new", "examples/tzdb/2026b", "--workload",
  ]
  for
    (file, code, prefix) in [
      ("vancouver-fixed.json", 0, "PASS"),
      ("vancouver-conflict.json", 1, "NEW CONFLICTS"),
      ("dst.json", 2, "INCOMPLETE"),
    ] {
    let base = args + ["examples/" + file]
    let text = dispatch(base[:])
    let json = dispatch((base + ["--format", "json"])[:])
    assert_eq(text.status, code)
    assert_eq(json.status, code)
    assert_true(text.err.is_empty() && json.err.is_empty())
    assert_true(text.out.has_prefix(prefix))
    assert_true(json.out.contains("\"exit_code\":" + code.to_string()))
  }
}
