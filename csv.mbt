///|
priv enum CsvCell {
  CellStart
  PlainCell
  QuotedCell
  AfterQuote
}

///|
let csv_columns : Array[String] = [
  "event_id", "resource_id", "anchor", "start", "duration_seconds", "tzid", "fold",
  "end", "end_fold", "new_tzid", "baseline_start_utc", "baseline_end_utc",
]

///|
fn csv_records(text : String) -> Array[Array[String]] raise InputError {
  let records : Array[Array[String]] = []
  let mut row : Array[String] = []
  let mut cell = StringBuilder()
  let mut state = CellStart
  let mut expecting_lf = false
  for ch in text {
    if expecting_lf {
      if ch != '\n' {
        raise InvalidInput("CSV: a record separator must be LF or CRLF")
      }
      expecting_lf = false
      continue
    }
    match (state, ch) {
      (QuotedCell, '"') => state = AfterQuote
      (QuotedCell, _) => cell.write_char(ch)
      (AfterQuote, '"') => {
        cell.write_char('"')
        state = QuotedCell
      }
      (CellStart, '"') => state = QuotedCell
      (PlainCell, '"') =>
        raise InvalidInput("CSV: unexpected quote inside an unquoted cell")
      (_, ',') => {
        row.push(cell.to_string())
        if row.length() >= csv_columns.length() {
          raise InvalidInput("CSV: too many cells in one record")
        }
        cell = StringBuilder()
        state = CellStart
      }
      (_, '\n' | '\r') => {
        row.push(cell.to_string())
        records.push(row)
        if records.length() > max_events + 1 {
          raise InvalidInput("CSV: at most \{max_events} event records")
        }
        row = []
        cell = StringBuilder()
        state = CellStart
        expecting_lf = ch == '\r'
      }
      (AfterQuote, _) =>
        raise InvalidInput("CSV: expected delimiter after a closing quote")
      _ => {
        cell.write_char(ch)
        state = PlainCell
      }
    }
  }
  if expecting_lf || state is QuotedCell {
    raise InvalidInput("CSV: unfinished quoted cell or CRLF at end of file")
  }
  if !row.is_empty() || !(state is CellStart) {
    row.push(cell.to_string())
    records.push(row)
  }
  records
}

///|
fn csv_rows_to_events(
  records : Array[Array[String]],
) -> Array[Json] raise InputError {
  if records.length() < 2 || records.length() > max_events + 1 {
    raise InvalidInput("CSV: expected one header and 1 to \{max_events} events")
  }
  let header = records[0]
  let names : Map[String, Bool] = Map([])
  for column in header {
    if !csv_columns.contains(column) || names.contains(column) {
      raise InvalidInput(
        "CSV: unknown or duplicate column \{Json::string(column).stringify()}",
      )
    }
    names.set(column, true)
  }
  for required in ["event_id", "resource_id", "anchor", "start"] {
    if !names.contains(required) {
      raise InvalidInput("CSV: missing required column \{required}")
    }
  }
  if !names.contains("duration_seconds") && !names.contains("end") {
    raise InvalidInput("CSV: header must include duration_seconds or end")
  }
  let events : Array[Json] = []
  for n in 1..<records.length() {
    let row = records[n]
    let context = "CSV record \{n + 1}"
    if row.length() != header.length() {
      raise InvalidInput("\{context}: cell count differs from header")
    }
    let event : Map[String, Json] = Map([])
    let baseline : Map[String, Json] = Map([])
    for i in 0..<header.length() {
      let value = row[i]
      if value.is_empty() {
        continue
      }
      match header[i] {
        "duration_seconds" => {
          let duration = decimal_value(
            value,
            max_duration_seconds,
            InvalidInput("\{context}: invalid duration_seconds"),
          )
          event.set(
            "duration_seconds",
            Json::number(duration.to_double(), repr=value),
          )
        }
        "baseline_start_utc" => baseline.set("start_utc", Json::string(value))
        "baseline_end_utc" => baseline.set("end_utc", Json::string(value))
        key => event.set(key, Json::string(value))
      }
    }
    if !baseline.is_empty() {
      if baseline.length() != 2 {
        raise InvalidInput("\{context}: provide both baseline UTC endpoints")
      }
      event.set("baseline", Json::object(baseline))
    }
    events.push(Json::object(event))
  }
  events
}

///|
pub fn parse_workload_csv(bytes : Bytes) -> Workload raise InputError {
  if bytes.length() > max_workload_bytes {
    raise InvalidInput("workload: exceeds \{max_workload_bytes} bytes")
  }
  let text = @utf8.decode(bytes[:], ignore_bom=true) catch {
    _ => raise InvalidInput("workload: invalid UTF-8")
  }
  parse_events(csv_rows_to_events(csv_records(text)), "csv")
}
