///|
/// Browser host passes six byte buffers. The same preflight engine also
/// handles files in cmd/calendar and library calls from other MoonBit apps.
extern "js" fn mount(
  invoke : (Bytes, Bytes, Bytes, Bytes, Bytes, Bytes) -> String,
) -> Unit =
  #| fn => { globalThis.runCalendar = fn }

///|
fn compare(
  raw : Bytes,
  rooms : Bytes,
  old_manifest : Bytes,
  new_manifest : Bytes,
  old_zone : Bytes,
  new_zone : Bytes,
) -> String {
  try {
    let (audit, _) = @icalcheck.preflight(
      raw,
      rooms,
      old_manifest,
      new_manifest,
      (candidate, name) => {
        guard name == "America/Vancouver" else { fail("zone outside demo") }
        if candidate {
          new_zone
        } else {
          old_zone
        }
      },
    )
    audit.stringify()
  } catch {
    e => {
      let error : Json = {
        "complete": false,
        "exit_code": 2,
        "error": Json::string(e.to_string()),
      }
      error.stringify()
    }
  }
}

///|
fn main {
  mount(compare)
}
