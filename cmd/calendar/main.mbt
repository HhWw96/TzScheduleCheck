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
fn run(args : ArrayView[String]) -> (Json, Int32) raise {
  let fosdem = args.length() == 5 && args[4] == "--fosdem-2026"
  let window = args.length() == 6 && !args[4].is_empty() && !args[5].is_empty()
  guard (args.length() == 4 || window || fosdem) && !args[3].is_empty() else {
    fail(
      "usage: node calendar.js INPUT.ics ROOMS.json OLD_DIR NEW_DIR [FROM TO | --fosdem-2026]",
    )
  }
  @icalcheck.preflight(
    read(args[0], 16 * 1024 * 1024),
    read(args[1], 512 * 1024),
    read(args[2] + "/manifest.json", @check.max_manifest_bytes),
    read(args[3] + "/manifest.json", @check.max_manifest_bytes),
    (candidate, zone) => {
      let dir = if candidate { args[3] } else { args[2] }
      read(dir + "/zones/" + zone, @check.max_zone_bytes)
    },
    from_date=if window { args[4] } else { "" },
    until_date=if window { args[5] } else { "" },
    fosdem~,
  )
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
