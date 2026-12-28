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
/// Bind the same fixed-instant operation as the CLI to the two embedded zones.
extern "js" fn mount_display(
  invoke : (String, Bytes, Bytes, Bytes, Bytes) -> String,
) -> Unit =
  #| fn => { globalThis.compareInstant = fn }

///|
fn render_instant(
  utc : String,
  old_manifest : Bytes,
  new_manifest : Bytes,
  old_zone : Bytes,
  new_zone : Bytes,
) -> String {
  try {
    let name = "America/Vancouver"
    fn snap(
      raw : Bytes,
      data : Bytes,
    ) -> @check.Snapshot raise @check.InputError {
      let files : Map[String, Bytes] = Map([])
      files.set(name, data)
      @check.snapshot_from_bytes(raw, [name], files)
    }
    let point = @check.compare_instant(
      utc,
      name,
      snap(old_manifest, old_zone),
      snap(new_manifest, new_zone),
    )
    @json.to_json(point).stringify()
  } catch {
    e => {
      let result : Json = {
        "complete": false,
        "exit_code": 2,
        "error": Json::string(e.message()),
      }
      result.stringify()
    }
  }
}

///|
fn main {
  mount_display(render_instant)
  mount(compare)
}
