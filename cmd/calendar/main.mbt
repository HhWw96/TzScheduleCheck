///|
extern "js" fn argument(i : Int32) -> String =
  #| i => process.argv[2+i] ?? ""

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
fn run() -> (Json, Int32) raise {
  let fosdem = argument(4) == "--fosdem-2026"
  guard argument(3) != "" && argument(6) == "" else {
    fail(
      "usage: node calendar.js INPUT.ics ROOMS.json OLD_DIR NEW_DIR [FROM TO | --fosdem-2026]",
    )
  }
  @icalcheck.preflight(
    read(argument(0), 16 * 1024 * 1024),
    read(argument(1), 512 * 1024),
    read(argument(2) + "/manifest.json", @check.max_manifest_bytes),
    read(argument(3) + "/manifest.json", @check.max_manifest_bytes),
    (candidate, zone) => {
      let dir = if candidate { argument(3) } else { argument(2) }
      read(dir + "/zones/" + zone, @check.max_zone_bytes)
    },
    from_date=if fosdem { "" } else { argument(4) },
    until_date=argument(5),
    fosdem~,
  )
}

///|
fn main {
  try {
    let (result, code) = run()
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
